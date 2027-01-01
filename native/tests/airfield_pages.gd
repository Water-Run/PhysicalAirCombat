# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Open airfield articles and check headings, facts and text layout.
## With a window: -- --out=<folder> [--site=ID] also saves pictures.
const GUIDE=preload("res://airfield_guide.gd")
const LABELS=preload("res://designations.gd")
const COPY=preload("res://ui_catalog.gd")
const C=preload("res://carbon.gd")
var failures:=0

func _initialize()->void:
    call_deferred("run")

func check(value:bool,why:String)->void:
    if value:return
    push_error(why)
    failures+=1

func run()->void:
    var folder:=""
    var only:=""
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--out="):folder=arg.trim_prefix("--out=")
        if arg.begins_with("--site="):only=arg.trim_prefix("--site=")
    var data:=ProjectSettings.globalize_path("res://../data")
    GUIDE.install(data)
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    C.apply_palette(false,0)
    root.content_scale_size=Vector2i(1520,924)
    var blank:=Image.create_empty(1024,1024,false,Image.FORMAT_RGB8)
    blank.fill(Color("1c3d45"))
    var atlas:=ImageTexture.create_from_image(blank)
    var seen:={}
    for i in fields.size():
        var f:Dictionary=fields[i]
        if seen.has(f.id) or (only!="" and f.id!=only):continue
        seen[f.id]=true
        for locale in (["zh_CN","zh_TW","en","ja"] if only!="" else ["zh_CN","en"]):
            LABELS.configure({"language":locale})
            var page:=GUIDE.new()
            root.add_child(page)
            page.theme=C.theme()
            page.size=Vector2(1520.,924.)
            page.setup(fields,i,atlas)
            for step in 3:await process_frame
            var title:Label=page.find_child("AirportTitle",true,false)
            check(title!=null and title.text!="",f.id+" title "+locale)
            for pair in [["AirportModel",1],["AirportSatellite",2],["ApronView",3]]:
                if not page.body.has_node(pair[0]):continue
                var caption:=page.body.get_node_or_null(pair[0]+"Caption") as Label
                check(caption!=null and caption.text.begins_with(preload("res://handbook_photo.gd").legend(pair[1],"")),
                    f.id+" figure caption "+pair[0]+" "+locale)
            var bottom:=0.
            for child in page.body.get_children():
                if child is Label and child.visible:
                    check(child.position.x+child.size.x<=page.body.size.x+2. or child.clip_text,"%s %s text too wide: %s"%[f.id,locale,child.text.left(24)])
                    bottom=maxf(bottom,child.position.y+child.size.y)
            check(page.body.custom_minimum_size.y>=bottom-2.,"%s %s text below the page"%[f.id,locale])
            if folder!="" and DisplayServer.get_name()!="headless":
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_png("%s/airfield-%s-%s.png"%[folder,f.id,locale])
                page.scroller.scroll_vertical=100000
                for step in 3:await process_frame
                await RenderingServer.frame_post_draw
                root.get_texture().get_image().save_png("%s/airfield-%s-%s-end.png"%[folder,f.id,locale])
            page.free()
    print("%d sites, %d failures"%[seen.size(),failures])
    quit(1 if failures else 0)
