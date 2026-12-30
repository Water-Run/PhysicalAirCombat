# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const C=preload("res://carbon.gd")
const PERF=preload("res://performance.gd")
const WIKI=preload("res://wiki_catalog.gd")
const EQUIPMENT=preload("res://equipment_manual.gd")
const LABELS=preload("res://designations.gd")
var errors:=0
var shot_dir:=""
var data_path:=""

func _initialize()->void:
    create_timer(110.).timeout.connect(func():
        push_error("engine_audition_ui watchdog timeout")
        quit(4))
    call_deferred("run")

func check(ok:bool,text:String)->void:
    if not ok:
        errors+=1
        push_error(text)

func icon_name(b:Button)->String:
    return b.icon.resource_path.get_file().get_basename() if b.icon!=null else ""

func group_count(node:Node)->int:
    var n:=0
    for item in get_nodes_in_group("engine_audition"):
        if item==node:n+=1
    return n

func verify(page:Control,playing:bool,wide_mode:bool,tag:String)->void:
    var a:Button=page.audition
    var lbl:Label=page.sample_label
    check(is_instance_valid(a) and is_instance_valid(page.sample_player),"audition controls missing "+tag)
    if not is_instance_valid(a) or not is_instance_valid(page.sample_player):return
    check(page.sample_player.playing==playing,"player.playing mismatch "+tag+" got "+str(page.sample_player.playing))
    check(page.is_in_group("engine_audition")==playing,"group membership mismatch "+tag)
    check(group_count(page)==(1 if playing else 0),"group count mismatch "+tag)
    check(icon_name(a)==("pause" if playing else "volume--up"),"icon mismatch "+tag+" "+icon_name(a))
    var texts:Array=page._audition_texts()
    check(a.tooltip_text.contains(page.sample_condition),"tooltip missing condition "+tag)
    check(texts[0] in a.tooltip_text or texts[1] in a.tooltip_text,"tooltip missing action "+tag)
    if wide_mode:
        check(a.text==(texts[1] if playing else texts[0]),"button label mismatch "+tag+" '"+a.text+"'")
        check(not a.theme_type_variation.ends_with("Icon"),"text state using icon-only variation "+tag+" "+a.theme_type_variation)
        check(a.icon_alignment==HORIZONTAL_ALIGNMENT_LEFT,"icon alignment "+tag)
        var f:Font=a.get_theme_font("font")
        var px:int=a.get_theme_font_size("font_size")
        var drawn:String=C.UI.text(a.text)
        var tw:=maxf(f.get_string_size(a.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x,f.get_string_size(drawn,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)
        var sb:=a.get_theme_stylebox("normal")
        var ml:=sb.get_content_margin(SIDE_LEFT)
        var mr:=sb.get_content_margin(SIDE_RIGHT)
        var hsep:float=a.get_theme_constant("h_separation")
        var iw:float=minf(a.icon.get_width(),float(a.get_theme_constant("icon_max_width")))
        var ih:float=iw*a.icon.get_height()/maxf(1.,a.icon.get_width())
        var group_w:=iw+hsep+tw
        var content_w:=a.size.x-ml-mr
        check(group_w<=content_w+.5,"icon+text exceeds content width "+tag+" group="+str(group_w)+" content="+str(content_w))
        var start_x:=a.global_position.x+ml+maxf(0.,(content_w-group_w)*.5)
        var icon_rect:=Rect2(start_x,a.global_position.y+(a.size.y-ih)*.5,iw,ih)
        var text_rect:=Rect2(start_x+iw+hsep,a.global_position.y,tw,a.size.y)
        check(not icon_rect.intersects(text_rect),"icon overlaps text "+tag+" "+str(icon_rect)+" vs "+str(text_rect))
        check(text_rect.end.x<=a.global_position.x+a.size.x-mr+.6,"text overflows button "+tag+" "+str(text_rect))
    else:
        check(a.text.is_empty(),"narrow button should be icon-only "+tag+" '"+a.text+"'")
        check(a.icon_alignment==HORIZONTAL_ALIGNMENT_CENTER and a.alignment==HORIZONTAL_ALIGNMENT_CENTER,"narrow icon not centered "+tag)
        check(a.theme_type_variation.ends_with("Icon"),"narrow variation should be icon "+tag)
    var r_a:Rect2=a.get_global_rect()
    for c in page.controls:
        check(not r_a.intersects(c.get_global_rect()),"audition overlaps mode button "+tag)
    var title:Control=page.get_node_or_null("ArticleTitle")
    if title!=null:check(not r_a.intersects(title.get_global_rect()),"audition overlaps title "+tag)
    check(lbl.visible==playing and lbl.is_visible_in_tree()==playing,"condition label visibility "+tag+" "+str(lbl.visible))
    if playing:
        check(lbl.text==page.sample_condition and lbl.tooltip_text==page.sample_condition,"condition text/tooltip "+tag)
    var r_l:Rect2=lbl.get_global_rect()
    check(not r_l.intersects(r_a),"condition overlaps audition "+tag+" "+str(r_l)+" vs "+str(r_a))
    for c in page.controls:
        check(not r_l.intersects(c.get_global_rect()),"condition overlaps mode button "+tag)
    if is_instance_valid(page.bar):check(not r_l.intersects(page.bar.get_global_rect()),"condition overlaps bar "+tag)
    if is_instance_valid(page.section_bar):check(not r_l.intersects(page.section_bar.get_global_rect()),"condition overlaps section_bar "+tag)
    check(lbl.clip_text,"condition label clip_text")

func capture(name:String)->void:
    if shot_dir.is_empty():return
    for _i in 6:await process_frame
    await RenderingServer.frame_post_draw
    var img:=root.get_texture().get_image()
    check(img.save_png(shot_dir+name+".png")==OK,"save screenshot "+name)

func new_page(cat:RefCounted,sim:RefCounted,id:String,sz:Vector2,lang:String)->Control:
    LABELS.configure({"language":lang})
    var p:Control=EQUIPMENT.new()
    root.add_child(p)
    p.theme=C.theme()
    p.size=sz
    p.setup(cat,id,sim,false,data_path,.75)
    return p

func run()->void:
    data_path=ProjectSettings.globalize_path("res://../data")
    shot_dir=ProjectSettings.globalize_path("res://../local/ui-work/audio/") if DisplayServer.get_name()!="headless" else ""
    if not shot_dir.is_empty():DirAccess.make_dir_recursive_absolute(shot_dir)
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data_path):
        errors+=1
        push_error("FlightRuntime open failed")
        quit(2)
        return
    PERF.install(data_path)
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data_path+"/fleet.json"))
    var cat:=WIKI.new()
    cat.build(profiles,["F-20","J-10A","MiG-29A","An-22","F-15C"])
    C.apply_palette(false,0)
    var candidates:=["engine-F404-GE-100","engine-AL31FN","engine-RD-33"]
    var engine_ids:Array[String]=[]
    for id in candidates:
        if cat.articles.has(id) and str(cat.articles[id].get("model",""))=="engine" and FileAccess.file_exists(data_path+"/engine-samples/"+id.trim_prefix("engine-")+".ogg"):
            engine_ids.append(id)
    if cat.articles.has("engine-NK12MA") and FileAccess.file_exists(data_path+"/engine-samples/NK12MA.ogg"):
        engine_ids.append("engine-NK12MA")
    check(engine_ids.size()>=2,"need at least two real engine entries with samples")
    if engine_ids.size()<2:
        quit(2)
        return
    var id_a:String=engine_ids[0]
    var id_b:String=engine_ids[engine_ids.size()-1]
    print("Audition engines: ",id_a," / ",id_b)

    for lang in ["zh_CN","zh_TW","en","fr","ru"]:
        for sz in [Vector2(1600.,900.),Vector2(1280.,720.),Vector2(1024.,720.)]:
            var page:=new_page(cat,sim,id_a,sz,lang)
            await process_frame
            check(page.sample_player!=null,"sample player created "+lang+" "+str(sz))
            verify(page,false,true,lang+" init "+str(sz))
            page.audition.pressed.emit()
            await process_frame
            verify(page,true,true,lang+" play "+str(sz))
            var w_play:float=page.audition.size.x
            var x_play:float=page.audition.position.x
            page.audition.pressed.emit()
            await process_frame
            verify(page,false,true,lang+" stop "+str(sz))
            check(is_equal_approx(page.audition.size.x,w_play) and is_equal_approx(page.audition.position.x,x_play),"button jumped between stop/play "+lang)
            page._play_audio()
            await process_frame
            verify(page,true,true,lang+" replay "+str(sz))
            check(is_equal_approx(page.audition.size.x,w_play),"replay width changed "+lang)
            page._book()
            await process_frame
            await process_frame
            check(not page.sample_player.playing and not page.is_in_group("engine_audition") and not page.sample_label.visible,"audio kept playing in article view "+lang)
            page._bench_view()
            await process_frame
            check(not page.sample_player.playing and not page.sample_label.visible,"stopped audio restarted on bench return "+lang)
            page._play_audio()
            await process_frame
            verify(page,true,true,lang+" pre-layout "+str(sz))
            page._layout(2)
            await process_frame
            await process_frame
            check(not page.sample_player.playing and not page.is_in_group("engine_audition") and not page.extra_action.visible,"audio kept playing after reading layout "+lang)
            page._layout(0)
            await process_frame
            verify(page,false,true,lang+" restored layout "+str(sz))
            page.free()
            check(get_nodes_in_group("engine_audition").is_empty(),"group leftover after free "+lang)

    for narrow_w in [480.,420.,360.]:
        var narrow:=new_page(cat,sim,id_a,Vector2(narrow_w,720.),"zh_CN")
        await process_frame
        check(narrow.controls_span<378. and narrow.audition.text.is_empty(),"narrow setup should be icon-only width="+str(narrow_w)+" controls_span="+str(narrow.controls_span))
        verify(narrow,false,false,"narrow init "+str(narrow_w))
        narrow.audition.pressed.emit()
        await process_frame
        verify(narrow,true,false,"narrow play "+str(narrow_w))
        var tip:String=narrow.audition.tooltip_text
        check(tip.contains(narrow._audition_texts()[1]) and tip.contains(narrow.sample_condition),"narrow playing full tooltip "+str(narrow_w))
        narrow.audition.pressed.emit()
        await process_frame
        verify(narrow,false,false,"narrow stop "+str(narrow_w))
        narrow._play_audio()
        narrow.size.x=1100.
        narrow._relayout_audio()
        await process_frame
        narrow._end_audio()
        narrow.size.x=narrow_w
        narrow._relayout_audio()
        await process_frame
        verify(narrow,false,false,"narrow recompute "+str(narrow_w))
        narrow.free()

    var first:=new_page(cat,sim,id_a,Vector2(1280.,720.),"zh_CN")
    await process_frame
    first._play_audio()
    await process_frame
    verify(first,true,true,"switch-away source playing")
    root.remove_child(first)
    check(not first.sample_player.playing and not first.is_in_group("engine_audition"),"audio not stopped on remove_child")
    check(get_nodes_in_group("engine_audition").is_empty(),"group not empty after remove_child")
    first.free()
    var second:=new_page(cat,sim,id_b,Vector2(1280.,720.),"zh_CN")
    await process_frame
    verify(second,false,true,"switched engine initial stopped")
    check(second.sample_name==id_b.trim_prefix("engine-"),"second engine sample name")
    second._play_audio()
    await process_frame
    verify(second,true,second.audition.text!="", "second engine play")
    second.free()
    check(get_nodes_in_group("engine_audition").is_empty(),"group non-empty at end of functional")

    if not shot_dir.is_empty():
        root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
        root.content_scale_size=Vector2i.ZERO
        root.content_scale_factor=1.
        DisplayServer.window_set_size(Vector2i(1280,720))
        for _i in 4:await process_frame
        var p_wide:=new_page(cat,sim,id_a,Vector2(1280.,720.),"zh_CN")
        p_wide.position=Vector2.ZERO
        p_wide._play_audio()
        await capture("engine-audition-wide-zh-playing")
        verify(p_wide,true,true,"shot wide zh playing")
        p_wide.audition.pressed.emit()
        await capture("engine-audition-wide-zh-stopped")
        verify(p_wide,false,true,"shot wide zh stopped")
        p_wide.free()

        var p_fr:=new_page(cat,sim,id_a,Vector2(1280.,720.),"fr")
        p_fr.position=Vector2.ZERO
        p_fr._play_audio()
        await capture("engine-audition-fr-playing")
        verify(p_fr,true,true,"shot fr playing")
        p_fr.free()

        var p_en:=new_page(cat,sim,id_a,Vector2(1280.,720.),"en")
        p_en.position=Vector2.ZERO
        p_en._play_audio()
        await capture("engine-audition-en-playing")
        verify(p_en,true,true,"shot en playing")
        p_en.free()

        DisplayServer.window_set_size(Vector2i(420,720))
        for _i in 4:await process_frame
        var p_narrow:=new_page(cat,sim,id_a,Vector2(420.,720.),"zh_CN")
        p_narrow.position=Vector2.ZERO
        p_narrow._play_audio()
        await capture("engine-audition-narrow-icon-playing")
        verify(p_narrow,true,false,"shot narrow playing")
        p_narrow.free()

    LABELS.configure({"language":"zh_CN"})
    sim.close()
    print("Engine audition UI checks finished. Errors ",errors)
    quit(1 if errors>0 else 0)
