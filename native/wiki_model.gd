# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Single reader for model-backed exhibits. The index owns selection and
## navigation. The reader owns a private viewport and never steps the sortie.
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
const ARTICLE=preload("res://handbook_model.gd")
var article:ARTICLE
var return_book:Button
var from_article:=false
var bench_subtitle:=""
var article_offset:=0
var model_path:=""
const RIG=preload("res://rig.gd")
const STUDIO=preload("res://bay.gd")
signal follow(key:String)
signal display_changed(display:int)
var stage:STUDIO
var model_view:TextureRect
var camera:Camera3D
var specimen:Node3D
var frame_centre:=Vector3.ZERO
var frame_half:=Vector3.ONE
var yaw:=0.
var tilt:=0.
var scale_view:=1.
var home_view:=Vector2(-1.21,.29)
var current:=-1
var mode:=0
var sections:Array=[]
var titles:Array=[]
var symbols:Array=[]
var tabs:Array[Button]=[]
var controls:Array[Button]=[]
var panel:Control
var scroll:ScrollContainer
var links:Dictionary={}
var heights:Array[Label]=[]
var history:Array=[]
var hint:Label
var hint_plate:ColorRect
var presets_list:Array[Button]=[]
var preset_choice:OptionButton
var preset_index:=-1
var interior_index:=-1
var interior:=false
var outside_orbit:=Vector3.ZERO
var outside_preset:=-1
var inside_orbit:=Vector3(0.,-.22,63.)
var inside_preset:=-1
var photo_subject:=""
var section_bar:ScrollContainer
var section_body:HBoxContainer
var extra_action:Control
var inset:=0.
var span:=0.
var data_y:=0.
var data_h:=0.
var custom:Dictionary={}
var scene_aircraft:=false

var controls_span:=0.
var tools:Array[Control]=[]
var bar:ColorRect
var table:ColorRect
var magnification:Label
var stage_toggle:Button
var reading_toggle:Button
var pane_mode:=0
var default_height:=0.
var section_offsets:Dictionary={}
var pending_scroll:=-1
var chapters:Dictionary={}
var reading_note:Label
var finger_points:Dictionary={}
var pinch_distance:=0.

func _gesture_help()->String:
    return BOOK.words("拖动旋转    滚轮缩放    双击复位","拖曳旋轉    滾輪縮放    按兩下復位",
        "Drag to rotate    Scroll to zoom    Double-click to reset")

func open_view(title:String,group:String,subtitle:String,back:bool,min_panel:=228.)->void:
    inset=clampf(size.x*.036,26.,56.)
    span=size.x-inset*2.
    default_height=clampf(size.y*.35,minf(min_panel,maxf(190.,size.y-318.)),355.)
    data_h=default_height
    data_y=size.y-data_h
    var count:=4 if scene_aircraft else 3
    var available:=span-BOOK.text_width(title,C.font(1),27)-35.
    controls_span=126.*count if available>=126.*count else 46.*count
    C.divider(self,0.,0.,size.x,size.y,C.CANVAS)
    var grid:=Control.new()
    grid.mouse_filter=MOUSE_FILTER_IGNORE
    grid.draw.connect(func():
        var pitch:=clampf(size.x/20.,42.,72.)
        var centre:=grid.size*.5
        for i in range(-ceili(centre.x/pitch),ceili(centre.x/pitch)+1):
            var x:=floorf(centre.x+pitch*i)
            grid.draw_line(Vector2(x,0.),Vector2(x,grid.size.y),C.GRID)
        for i in range(-ceili(centre.y/pitch),ceili(centre.y/pitch)+1):
            var y:=floorf(centre.y+pitch*i)
            grid.draw_line(Vector2(0.,y),Vector2(grid.size.x,y),C.GRID))
    grid.name="Blueprint"
    C.place(self,grid,0.,119.,size.x,data_y-162.)
    BOOK.header(self,title,BOOK.words("模型","模型","MODEL")+"    /    "+group,subtitle,back,inset,span,controls_span+15.)
    model_path=get_node("ArticlePath").text
    stage=STUDIO.new()
    add_child(stage)
    stage.choose_backdrop(3)
    if not scene_aircraft:stage.component_lighting()
    camera=stage.camera
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    model_view=TextureRect.new()
    model_view.name="ModelView"
    model_view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    model_view.mouse_default_cursor_shape=CURSOR_DRAG
    model_view.mouse_filter=MOUSE_FILTER_STOP
    model_view.texture=stage.get_texture()
    model_view.gui_input.connect(_input_model)
    C.place(self,model_view,0.,119.,size.x,maxf(60.,data_y-165.))
    stage.resize_for(model_view.size*1.5)
    bar=C.divider(self,0.,data_y-46.,size.x,46.,C.BASE)
    reading_note=C.label(self,BOOK.words("连续阅读    /    选择下方页签定位章节","連續閱讀    /    選擇下方頁籤定位章節",
        "Select a tab below to jump to a section"),inset,122.,span-245.,38.,15,C.MUTED)
    reading_note.hide()
    var x:=inset
    var presets:=[BOOK.words("正侧","正側","Side"),BOOK.words("正前","正前","Front"),
        BOOK.words("俯视","俯視","Top"),BOOK.words("仰视","仰視","Below")]
    var compact:=span<920.
    if not compact:
        for i in presets.size():
            var preset:=C.button(self,presets[i],x,data_y-42.,73.,37.,_snap.bind(i),"secondary","",15)
            preset.name="ViewPreset"+str(i)
            preset.focus_mode=Control.FOCUS_ALL
            preset.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
            presets_list.append(preset)
            tools.append(preset)
            x+=76.
    else:
        var menu:=C.field(self,[BOOK.words("观察角度","觀察角度","View")]+presets,0,x,data_y-42.,138.,37.,func(i):if i>0:_snap(i-1))
        menu.name="ViewPresets"
        preset_choice=menu
        tools.append(menu)
        x+=150.
    hint_plate=C.divider(model_view,0.,0.,8.,8.,Color(C.CANVAS,.86))
    hint_plate.name="GestureHint"
    hint_plate.mouse_filter=MOUSE_FILTER_IGNORE
    hint=C.label(hint_plate,"",10.,0.,50.,27.,13,C.MUTED)
    hint.mouse_filter=MOUSE_FILTER_IGNORE
    hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    model_view.resized.connect(_place_hint)
    _place_hint()
    var right:=size.x-inset
    var cursor:=right-(346. if compact else 452.)
    for i in 2:
        var zoom:=C.button(self,"",cursor,data_y-42.,36.,37.,_zoom.bind(1./.84 if i==0 else .84),"ghost","zoom--out" if i==0 else "zoom--in",15)
        zoom.name="ZoomOut" if i==0 else "ZoomIn"
        zoom.tooltip_text=BOOK.words("缩小","縮小","Zoom out") if i==0 else BOOK.words("放大","放大","Zoom in")
        tools.append(zoom)
        if i==0:
            magnification=C.label(self,"100%",cursor+37.,data_y-42.,56.,37.,14,C.INK,2)
            magnification.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            tools.append(magnification)
            cursor+=94.
        else:cursor+=42.
    var reset:=C.button(self,BOOK.words("复位","復位","Reset"),cursor,data_y-42.,103.,37.,_reset_view,"secondary","renew",15)
    reset.name="ResetView"
    reset.tooltip_text=BOOK.words("恢复默认视角和倍率","恢復預設視角與倍率","Reset view and zoom")
    tools.append(reset)
    cursor+=106.
    stage_toggle=C.button(self,"" if compact else BOOK.words("看模型","看模型","Model"),cursor,data_y-42.,50. if compact else 114.,37.,_layout.bind(1),"ghost","expand-all",15)
    stage_toggle.name="ExpandModel"
    stage_toggle.tooltip_text=BOOK.words("展开模型","展開模型","Expand model")
    tools.append(stage_toggle)
    cursor+=53. if compact else 117.
    reading_toggle=C.button(self,"" if compact else BOOK.words("阅读","閱讀","Read"),cursor,data_y-42.,50. if compact else 91.,37.,_layout.bind(2),"ghost","layers",15)
    reading_toggle.name="ExpandSpecs"
    reading_toggle.tooltip_text=BOOK.words("展开资料","展開資料","Expand article")
    tools.append(reading_toggle)

func _place_hint()->void:
    if not is_instance_valid(hint_plate):return
    hint.text=BOOK.words("拖动环视    滚轮缩放    双击复位","拖曳環視    滾輪縮放    按兩下復位","Drag to look around    Scroll to zoom    Double-click to reset") if interior else _gesture_help()
    var w:=minf(model_view.size.x-24.,ceilf(BOOK.text_width(hint.text,C.font(),13))+23.)
    hint_plate.size=Vector2(w,28.)
    hint_plate.position=(model_view.size-hint_plate.size-Vector2(14.,10.)).round()
    hint.size.x=maxf(1.,w-20.)

func _presets(index:int)->void:
    preset_index=index
    var names:=["左侧","前方","仪表","右侧"] if interior else ["正侧","正前","俯视","仰视"]
    for i in presets_list.size():
        var button:=presets_list[i]
        button.text=ARTICLE.term(names[i])
        button.tooltip_text=button.text
        C.skin(button,"selected" if i==index else "secondary")
        button.focus_mode=Control.FOCUS_ALL
    if is_instance_valid(preset_choice):
        for i in 4:preset_choice.set_item_text(i+1,ARTICLE.term(names[i]))
        preset_choice.select(index+1)

func _snap(index:int)->void:
    if interior:
        stage.camera.azimuth=[-1.21,0.,0.,1.21][index]
        stage.camera.elevation=[-.12,-.14,-.61,-.12][index]
        stage.camera.fov_target=54. if index==2 else 69.
    else:
        yaw=[-PI*.5,0.,0.,0.][index]
        tilt=[0.,0.,1.5706,-1.5706][index]
        scale_view=1.
    _presets(index)
    _position()

func _zoom(factor:float)->void:
    if interior:stage.camera.fov_target=clampf(stage.camera.fov_target*factor,24.,99.)
    else:scale_view=clampf(scale_view*factor,.15,2.5)
    _position()

func _inside(enable:bool)->void:
    if not scene_aircraft or not is_instance_valid(stage.rig) or enable==interior:return
    if enable:
        outside_orbit=Vector3(yaw,tilt,scale_view)
        outside_preset=preset_index
        stage.rig.inspect(0)
    else:
        inside_orbit=Vector3(stage.camera.azimuth,stage.camera.elevation,stage.camera.fov_target)
        inside_preset=preset_index
        stage.rig.inspect(RIG.WIKI_MODES[clampi(mode,0,RIG.WIKI_MODES.size()-1)])
    interior=enable
    stage.view=1 if interior else 0
    stage.camera.switch(0 if interior else 2)
    camera.projection=Camera3D.PROJECTION_PERSPECTIVE
    stage.rig.inside(interior)
    if interior:
        stage.camera.azimuth=inside_orbit.x
        stage.camera.elevation=inside_orbit.y
        stage.camera.fov_target=inside_orbit.z
    else:
        yaw=outside_orbit.x
        tilt=outside_orbit.y
        scale_view=outside_orbit.z
    for button in controls:button.visible=not interior and pane_mode!=2
    _presets(inside_preset if interior else outside_preset)
    _place_hint()
    _position()

func _layout(request:int)->void:
    from_article=false
    _bench_view()
    var previous:=pane_mode
    pane_mode=0 if request==pane_mode else request
    reading_note.visible=pane_mode==2
    data_h=0. if pane_mode==1 else maxf(120.,size.y-165.) if pane_mode==2 else default_height
    data_y=size.y-data_h
    model_view.visible=pane_mode!=2
    for button in controls:button.visible=pane_mode!=2 and not interior
    if is_instance_valid(extra_action):extra_action.visible=pane_mode!=2
    section_bar.visible=pane_mode!=1
    section_bar.position.y=data_y
    table.visible=pane_mode!=1
    table.position.y=data_y
    table.size.y=data_h
    scroll.visible=pane_mode!=1
    scroll.position.y=data_y+45.
    scroll.size.y=maxf(0.,data_h-45.)
    bar.position.y=data_y-46.
    for item in tools:
        item.position.y=data_y-42.
        item.visible=pane_mode!=2 or item in [reading_toggle,stage_toggle]
    C.skin(stage_toggle,"selected" if pane_mode==1 else "ghost")
    C.skin(reading_toggle,"selected" if pane_mode==2 else "ghost")
    if span>=920.:
        stage_toggle.text=BOOK.words("收起","收起","Close") if pane_mode==1 else BOOK.words("看模型","看模型","Model")
        reading_toggle.text=BOOK.words("还原","還原","Back") if pane_mode==2 else BOOK.words("阅读","閱讀","Read")
    stage_toggle.tooltip_text=BOOK.words("收起模型","收起模型","Collapse model") if pane_mode==1 else BOOK.words("展开模型","展開模型","Expand model")
    reading_toggle.tooltip_text=BOOK.words("还原分栏","還原分欄","Restore split view") if pane_mode==2 else BOOK.words("展开资料","展開資料","Expand article")
    var grid:=get_node("Blueprint") as Control
    grid.visible=model_view.visible
    if model_view.visible and is_instance_valid(specimen):
        model_view.size.y=maxf(60.,data_y-165.)
        grid.size.y=model_view.size.y
        stage.resize_for(model_view.size*1.5)
        _position()
    if previous!=2 and pane_mode==2:
        section_offsets[current]=scroll.scroll_vertical
        _read_all()
    elif previous==2 and pane_mode!=2:
        var which:=current
        current=-1
        show_section(which)

func step_back()->bool:
    if article!=null and article.visible:
        if article.close_photo() or article.notes.back():return true
        _bench_view()
        from_article=false
        return true
    if from_article:
        from_article=false
        _book()
        return true
    if pane_mode==0:return false
    _layout(0)
    return true

func bind_model(model:Node3D,buttons:Array,view:Vector2)->void:
    specimen=model
    if not specimen.is_inside_tree():stage.add_child(specimen)
    var bounds:Array=specimen.get_meta("extent",[]) if not scene_aircraft else stage.rig.asset.get_meta("extent",[])
    if bounds.size()==2:
        var low:=RIG.vec(bounds[0])
        var high:=RIG.vec(bounds[1])
        frame_centre=(low+high)*.5
        frame_half=(high-low)*.5
    home_view=view
    var w:=controls_span/(4. if scene_aircraft else 3.)
    var x:=size.x-inset-w*buttons.size()
    for i in buttons.size():
        var item:Array=buttons[i]
        var label:=ARTICLE.term(item[0])
        var b:=C.button(self,"" if w<50. else label,x+w*i,55.,w-3.,42.,_set_view.bind(i),"selected" if i==0 else "dark",item[1],15)
        b.name="Display"+str(RIG.WIKI_MODES[i]) if scene_aircraft else item[0]
        b.tooltip_text=label
        if w<50.:b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        controls.append(b)
    _reset_view()
    # A new world can draw once before its queued camera transforms have
    # reached the render server. Refresh the settled pose without resetting
    # a restored orbit or a drag that occurred during the first draw.
    RenderingServer.frame_post_draw.connect(_loaded,CONNECT_ONE_SHOT)

func _loaded()->void:
    if is_inside_tree() and is_instance_valid(stage):_position()

func _reset_view()->void:
    _presets(-1)
    if interior:
        stage.camera.recenter()
        stage.camera.elevation=-.22
        stage.camera.fov_target=63.
        _position()
        return
    yaw=home_view.x
    tilt=home_view.y
    scale_view=1.
    _position()

func _set_view(which:int)->void:
    _bench_view()
    if which>=controls.size() or which<0:return
    mode=which
    for i in controls.size():C.skin(controls[i],"selected" if i==which else "dark")
    if scene_aircraft:
        if interior:return
        var display:int=RIG.WIKI_MODES[which]
        stage.rig.inspect(display)
        display_changed.emit(display)
    elif specimen.has_method("display_mode"):
        specimen.display_mode(which)
        hint.text="    /    ".join(specimen.labels) if which==1 else _gesture_help()
    else:RIG.show_core(specimen,which==1)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _position()->void:
    if not is_instance_valid(specimen):return
    if interior:
        stage.camera.force_sync=true
        stage._position(0.)
        stage.rig.pose(stage.frame.own,float(stage.frame.tick)/float(stage.frame.get("hz",120)),stage.frame.state)
        magnification.text="%d°"%roundi(stage.camera.fov_target)
        stage.render_target_update_mode=SubViewport.UPDATE_ONCE
        return
    magnification.text="%d%%"%roundi(100./scale_view)
    var arm:=Vector3(sin(yaw)*cos(tilt),sin(tilt),-cos(yaw)*cos(tilt))
    var distance:=maxf(2.,frame_half.length()*3.5)
    camera.look_at_from_position(frame_centre+arm*distance,frame_centre,Vector3.UP)
    var ratio:=model_view.size.x/model_view.size.y
    # Project all eight corners. A wide engine, a seat and a complete
    # aircraft require different scale at the same orbit angle.
    var b:=camera.basis
    var width:=frame_half.dot(b.x.abs())
    var height:=frame_half.dot(b.y.abs())
    var fit:=maxf(height,width/ratio)*2.25
    if scene_aircraft and not stage.rig.framing_points.is_empty():
        var min_xy:=Vector2(INF,INF)
        var max_xy:=Vector2(-INF,-INF)
        for p in stage.rig.framing_points:
            var projected:=Vector2(p.dot(b.x),p.dot(b.y))
            min_xy=min_xy.min(projected)
            max_xy=max_xy.max(projected)
        var mid:=(min_xy+max_xy)*.5
        camera.position+=b.x*(mid.x-frame_centre.dot(b.x))+b.y*(mid.y-frame_centre.dot(b.y))
        fit=maxf((max_xy.x-min_xy.x)/ratio,max_xy.y-min_xy.y)*1.16
    camera.set_orthogonal(maxf(.01,fit)*scale_view,.005,distance*2.2)
    camera.force_update_transform()
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _input_model(e:InputEvent)->void:
    if not is_instance_valid(specimen):return
    var delta:=Vector2.ZERO
    if e is InputEventScreenTouch:
        if e.double_tap:_reset_view()
        if e.pressed:finger_points[e.index]=e.position
        else:finger_points.erase(e.index)
        pinch_distance=0.
        accept_event()
        return
    if e is InputEventMouseButton and e.pressed:
        if e.double_click:
            _reset_view()
            accept_event()
            return
        if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            _zoom(.84 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.84)
            accept_event()
            return
        else:return
    elif e is InputEventMouseMotion and e.button_mask&(MOUSE_BUTTON_MASK_LEFT|MOUSE_BUTTON_MASK_RIGHT):
        delta=e.relative
    elif e is InputEventScreenDrag:
        finger_points[e.index]=e.position
        if finger_points.size()>1:
            var points:=finger_points.values()
            var apart:float=points[0].distance_to(points[1])
            if pinch_distance>1. and apart>1.:_zoom(pinch_distance/apart)
            pinch_distance=apart
            accept_event()
            return
        delta=e.relative
    elif e is InputEventMagnifyGesture:
        _zoom(1./maxf(.01,e.factor))
        accept_event()
        return
    else:return
    _presets(-1)
    if interior:
        stage.camera.pan(delta)
        _position()
        accept_event()
        return
    yaw=wrapf(yaw-delta.x*.008,-PI,PI)
    tilt=clampf(tilt+delta.y*.008,-1.532,1.532)
    _position()
    accept_event()

func add_tab(title:String,symbol:String,text:String,values:Array=[],footnote:="")->int:
    titles.append(title)
    symbols.append(symbol)
    sections.append([text,values,footnote])
    return sections.size()-1

func finish(story:Array)->void:
    history=story
    table=C.divider(self,0.,data_y,size.x,data_h,C.PANEL)
    section_bar=ScrollContainer.new()
    section_bar.name="Chapters"
    section_bar.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    section_bar.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    section_bar.mouse_force_pass_scroll_events=false
    C.place(self,section_bar,inset,data_y,span,44.)
    section_body=HBoxContainer.new()
    section_body.add_theme_constant_override("separation",2)
    section_bar.add_child(section_body)
    var w:=floorf((span+2.)/maxi(1,titles.size()))-2.
    for i in titles.size():
        var text_:String=ARTICLE.term(titles[i])
        if is_instance_valid(specimen) and i==0:text_=BOOK.words("简介","簡介","Overview")
        var text_w:=BOOK.text_width(text_,C.font(),15)
        var width:=maxf(w,text_w+28.)
        var button:=C.button(section_body,text_,0.,0.,width,42.,_select_tab.bind(i),"secondary",symbols[i] if width>text_w+62. else "",15)
        button.custom_minimum_size=Vector2(width,42.)
        button.focus_mode=Control.FOCUS_ALL
        button.tooltip_text=text_
        if i==0:button.name="ModelTab"
        if i==interior_index:button.name="InteriorTab"
        tabs.append(button)
    if interior_index>0:section_body.move_child(tabs[interior_index],1)
    section_bar.gui_input.connect(_chapter_wheel)
    scroll=ScrollContainer.new()
    scroll.name="Specs"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,inset,data_y+45.,span,data_h-45.)
    panel=Control.new()
    panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(panel)
    show_section(0)
    if is_instance_valid(specimen):
        article=ARTICLE.new()
        C.place(self,article,0.,119.,size.x,size.y-119.)
        article.name="ModelArticle"
        var action:=ARTICLE.term("查看资料")
        return_book=C.button(self,action,
            size.x-inset-367.,6.,118.,34.,_book,"ghost","arrow--up-right",15)
        return_book.name="ReturnArticle"
        bench_subtitle=get_node("ArticleSubtitle").text
        _bench_view()

func _chapter_wheel(e:InputEvent)->void:
    if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        section_bar.scroll_horizontal+=95*(-1 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1)
        section_bar.accept_event()

func _select_tab(index:int)->void:
    from_article=false
    if index==0 and pane_mode==2:_layout(0)
    show_section(index)

func _inspect_chapter(index:int)->void:
    if index<0:
        _layout(1)
    else:show_section(index)
    from_article=true

func _book()->void:
    if article==null:return
    # Opening the 3D bench need not load photographs or shape a long article.
    if article.sheet==null:
        article.setup(str(get("story_code")) if scene_aircraft else photo_subject,titles,sections,history,
            stage.get_texture(),_inspect_chapter,follow.emit)
        BOOK.restore_scroll(article.scroll,article_offset)
    if pane_mode!=0:_layout(0)
    if custom.has(current):show_section(0)
    if is_instance_valid(extra_action):extra_action.hide()
    for child in [bar,scroll,model_view,table,reading_note,section_bar,get_node("Blueprint")]+controls+tools:
        child.hide()
    article.show()
    return_book.hide()
    get_node("ArticlePath").text=model_path.replace(BOOK.words("模型","模型","MODEL")+"    /    ",
        BOOK.words("资料","資料","Reference")+"    /    ")
    get_node("ArticlePath").size.x=span-252.
    get_node("ArticleTitle").size.x=span
    var summary:=get_node("ArticleSubtitle") as Label
    summary.size.x=span
    summary.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    summary.text=bench_subtitle

func _bench_view()->void:
    if article==null or not article.visible:return
    article.close_photo()
    article.hide()
    return_book.show()
    get_node("ArticlePath").text=model_path
    if is_instance_valid(extra_action):extra_action.show()
    for child in [bar,scroll,model_view,table,section_bar,get_node("Blueprint")]+controls+tools:
        child.show()
    if interior:
        for button in controls:button.hide()
    get_node("ArticlePath").size.x=maxf(120.,span-375.)
    get_node("ArticleTitle").size.x=span-controls_span-15.
    get_node("ArticleSubtitle").size.x=span-controls_span-15.
    get_node("ArticleSubtitle").text=bench_subtitle

func _paragraph(note:String,y:float,small:=false,x:=20.)->float:
    return BOOK.paragraph(panel,note,x,y,span-39.-x,15 if small else 17,C.MUTED if small else C.INK,heights)

func _story(y:=14.)->float:
    var col:=clampf(span*.19,160.,211.)
    for row in history:
        var dot:=C.divider(panel,21.,y+8.,7.,7.,C.PALE)
        dot.tooltip_text=row[0]
        if row!=history.back():C.divider(panel,24.,y+16.,1.,37.,C.RULE)
        C.label(panel,row[0],40.,y-3.,col-52.,30.,15,C.PALE,1).tooltip_text=row[0]
        y=_paragraph(row[1],y,row[0] in ["资料","資料","Sources"],col)+8.
        C.divider(panel,20.,y,span-55.)
        y+=12.
    return y

# A rebuilt article may be much taller than the previous tab. Scroll only
# after the container has updated its range. Discard stale tab/return requests.
func _read_position(offset:int)->void:
    if not is_inside_tree():
        scroll.set_deferred("scroll_vertical",offset)
        return
    pending_scroll=offset
    if not get_tree().process_frame.is_connected(_apply_read_position):
        get_tree().process_frame.connect(_apply_read_position,CONNECT_ONE_SHOT)

func _apply_read_position()->void:
    if pending_scroll>=0 and is_inside_tree():scroll.scroll_vertical=pending_scroll
    pending_scroll=-1

func _clear_table()->void:
    pending_scroll=-1
    for child in panel.get_children():
        panel.remove_child(child)
        child.queue_free()
    heights.clear()
    scroll.scroll_vertical=0

func _highlight(which:int)->void:
    current=which
    for i in tabs.size():
        C.skin(tabs[i],"selected" if i==which else "secondary")
        tabs[i].focus_mode=Control.FOCUS_ALL
    section_bar.ensure_control_visible.call_deferred(tabs[which])

func show_section(which:int)->void:
    if which<0 or which>=tabs.size():return
    _bench_view()
    _inside(which==interior_index)
    if pane_mode==2:
        if custom.has(which) or which==interior_index:
            _layout(0)
            show_section(which)
        else:
            _highlight(which)
            _read_position(int(chapters[which]))
        return
    if current==which:return
    if current>=0:section_offsets[current]=scroll.scroll_vertical
    _highlight(which)
    _clear_table()
    if section_offsets.has(which):_read_position(int(section_offsets[which]))
    if custom.has(which):panel.custom_minimum_size.y=float(custom[which].call())
    else:panel.custom_minimum_size.y=_section(which,13.)

func _read_all()->void:
    _clear_table()
    chapters.clear()
    var y:=6.
    for i in tabs.size():
        chapters[i]=y
        C.divider(panel,20.,y+16.,4.,22.,C.PALE)
        C.label(panel,tabs[i].text,36.,y+4.,span-85.,43.,21,C.INK,1)
        if custom.has(i):
            var caption:=BOOK.words("打开"+titles[i]+"演示" if titles[i]!="演示" else "打开交互演示",
                "開啟"+ARTICLE.term(titles[i])+"示範" if titles[i]!="演示" else "開啟互動示範","Open demo")
            var action:=C.button(panel,caption,span-206.,y+5.,165.,42.,show_section.bind(i),"secondary","arrow--up-right",15)
            action.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            y+=67.
        else:y=_section(i,y+53.)+16.
        if i+1<tabs.size():C.divider(panel,20.,y,span-57.)
    if not history.is_empty():
        C.divider(panel,20.,y,span-57.)
        C.label(panel,BOOK.words("资料与沿革","資料與沿革","Reference"),36.,y+4.,span-85.,43.,21,C.INK,1)
        y=_story(y+53.)
    panel.custom_minimum_size.y=y+13.
    _read_position(int(chapters.get(current,0.)))

func _section(which:int,y:float)->float:
    var page:Array=sections[which]
    y=_paragraph(page[0],y)+7.
    var cols:=3 if span>=760. else 2
    var minimum:=0.
    for i in page[1].size():
        var entry:Array=page[1][i]
        var linked:bool=entry.size()>3 or (i==0 and links.has(which))
        var key_w:=BOOK.text_width(entry[1],C.font(),12)+36.
        var val_w:=BOOK.text_width(str(entry[2]),C.font(0 if linked else 2),13)+(62. if linked else 10.)
        minimum=maxf(minimum,maxf(key_w,val_w))
    while cols>1 and (span-53.)/cols<minimum:cols-=1
    var w:=(span-53.)/cols
    var row_h:=68. if page[1].size()<=6 else 60.
    for i:int in range(page[1].size()):
        var row:Array=page[1][i]
        var x:=20.+(i%cols)*w
        if i%cols==0:C.divider(panel,x,y,w*cols)
        var icon:=TextureRect.new()
        icon.texture=C.icon(row[0])
        icon.modulate=C.PALE
        icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
        icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        C.place(panel,icon,x,y+10.,18.,18.)
        var key_size:=BOOK.point_size(row[1],C.font(),w-36.,14,12)
        var title:=C.label(panel,row[1],x+26.,y+3.,w-34.,30.,key_size,C.MUTED)
        title.name="SpecKey"+str(i)
        title.tooltip_text=C.UI.text(row[1])
        title.mouse_filter=MOUSE_FILTER_PASS
        var val:=str(row[2])
        var to:String=row[3] if row.size()>3 else ("wiki/"+links[which] if i==0 and links.has(which) else "")
        if not to.is_empty():
            var cap:=BOOK.point_size(val,C.font(),w-62.,16,13)
            var item:=C.button(panel,val,x,y+28.,w-12.,33.,follow.emit.bind(to),"inline","arrow--up-right",cap)
            item.alignment=HORIZONTAL_ALIGNMENT_LEFT
            item.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            item.tooltip_text=BOOK.words("查看独立词条","查看獨立條目","View article")+"    "+val
        else:
            var px:=BOOK.point_size(val,C.font(2),w-10.,18,13)
            var value:=C.label(panel,val,x,y+27.,w-7.,32.,px,C.INK,2)
            value.name="SpecValue"+str(i)
            if BOOK.text_width(val,C.font(2),px)>w-7.:
                value.tooltip_text=C.UI.text(val)
                value.mouse_filter=MOUSE_FILTER_PASS
        if (i+1)%cols==0 or i==page[1].size()-1:y+=row_h
    if page.size()>2 and not page[2].is_empty():
        C.divider(panel,20.,y,span-53.)
        y=_paragraph(page[2],y+8.,true)
    return y+10.

func save_reader()->Dictionary:
    return {"tab":current,"mode":mode,"rotation":Vector2(yaw,tilt),"zoom":scale_view,"scroll":scroll.scroll_vertical,
        "outside":outside_orbit,"preset":preset_index,"inside":Vector3(stage.camera.azimuth,stage.camera.elevation,stage.camera.fov_target) if interior else inside_orbit,
        "last_outside":outside_preset,"last_inside":inside_preset,"offsets":section_offsets.duplicate(),"layout":pane_mode,"article":article!=null and article.visible,
        "direct":from_article,"article_y":article.scroll.scroll_vertical if article!=null and article.scroll!=null else article_offset}

func restore_reader(saved:Dictionary)->void:
    if saved.is_empty():return
    section_offsets=saved.get("offsets",{}).duplicate()
    var legacy:=int(saved.tab)==tabs.size() and not history.is_empty()
    inside_orbit=saved.get("inside",inside_orbit)
    inside_preset=int(saved.get("last_inside",-1))
    show_section(0 if legacy else int(saved.tab))
    outside_orbit=saved.get("outside",outside_orbit)
    outside_preset=int(saved.get("last_outside",-1))
    _presets(int(saved.get("preset",-1)))
    if saved.get("layout",0)!=pane_mode:_layout(int(saved.get("layout",0)))
    _set_view(int(saved.mode))
    yaw=saved.rotation.x
    tilt=saved.rotation.y
    scale_view=saved.zoom
    _position()
    _read_position(int(saved.scroll))
    if article!=null:
        article_offset=int(saved.get("article_y",0))
        BOOK.restore_scroll(article.scroll,article_offset)
        from_article=saved.get("direct",false)
        if saved.get("article",false) or legacy:_book()
