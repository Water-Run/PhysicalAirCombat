# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Single reader for model-backed exhibits. The index owns selection and
## navigation. The reader owns a private viewport and never steps the sortie.
const C=preload("res://carbon.gd")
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
var inset:=0.
var span:=0.
var data_y:=0.
var data_h:=0.
var custom:Dictionary={}
var scene_aircraft:=false

func open_view(title:String,group:String,subtitle:String,back:bool,min_panel:=218.)->void:
    set_meta("fixed_preview",true)
    inset=clampf(size.x*.038,24.,56.)
    span=size.x-inset*2.
    data_h=clampf(size.y*.347,minf(min_panel,maxf(185.,size.y-315.)),366.)
    data_y=size.y-data_h-16.
    C.divider(self,0,0,size.x,size.y,Color("0c131c"))
    var pitch:=clampf(size.x/19.,42.,77.)
    for i in ceili(size.x/pitch):
        C.divider(self,pitch*(i+.5),0.,1.,data_y,Color("84b9fa0c"))
    for j in ceili(data_y/pitch):
        C.divider(self,0.,pitch*(j+.5),size.x,1.,Color("84b9fa0c"))
    C.label(self,"飞行百科    /    "+group,inset,13.,span-150.,34.,16,C.PALE,2)
    if back:C.button(self,"返回上页",size.x-inset-137.,10.,137.,39.,follow.emit.bind("back"),"ghost","arrow--left",16).name="ArticleBack"
    var title_w:=span-(185. if scene_aircraft or span<628. else 338.)
    var px:=clampi(floori(35.*title_w/maxf(1.,C.font(1).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,35).x)),19,35)
    var label:=C.label(self,title,inset-2.,46.,title_w,53.,px,C.INK,1)
    label.tooltip_text=title
    C.label(self,subtitle,inset,100.,span,26.,15,C.MUTED,2)
    stage=STUDIO.new()
    add_child(stage)
    stage.choose_backdrop(3)
    camera=stage.camera
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    model_view=TextureRect.new()
    model_view.name="ModelView"
    model_view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    model_view.mouse_default_cursor_shape=CURSOR_DRAG
    model_view.mouse_filter=MOUSE_FILTER_STOP
    model_view.texture=stage.get_texture()
    model_view.gui_input.connect(_input_model)
    C.place(self,model_view,0.,126.,size.x,maxf(60.,data_y-176.))
    stage.resize_for(model_view.size*1.5)
    hint=C.label(self,"拖动旋转    滚轮缩放    双击复位",inset,data_y-40.,span-85.,28.,14,C.MUTED)
    C.button(self,"复位",size.x-inset-82.,data_y-44.,82.,34.,_reset_view,"ghost","renew",14).name="ResetView"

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
    var w:=42. if scene_aircraft or span<628. else 108.
    var x:=size.x-inset-w*buttons.size()
    for i in buttons.size():
        var item:Array=buttons[i]
        var b:=C.button(self,"" if w<50. else item[0],x+w*i,50.,w-3.,40.,_set_view.bind(i),"selected" if i==0 else "dark",item[1],15)
        b.name="Display"+str(RIG.STATIC_MODES[i]) if scene_aircraft else item[0]
        b.tooltip_text=item[0]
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
    yaw=home_view.x
    tilt=home_view.y
    scale_view=1.
    _position()

func _set_view(which:int)->void:
    if which>=controls.size() or which<0:return
    mode=which
    for i in controls.size():C.skin(controls[i],"selected" if i==which else "dark")
    if scene_aircraft:
        var display:int=RIG.STATIC_MODES[which]
        stage.rig.inspect(display)
        display_changed.emit(display)
    elif specimen.has_method("display_mode"):
        specimen.display_mode(which)
        hint.text="    /    ".join(specimen.labels) if which==1 else "拖动旋转    滚轮缩放    双击复位"
    else:RIG.show_core(specimen,which==1)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _position()->void:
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
    if scene_aircraft:
        var extent:=0.
        for p in stage.rig.framing_points:
            var rel:=p-frame_centre
            extent=maxf(extent,maxf(absf(rel.dot(b.x))/ratio,absf(rel.dot(b.y))))
        if extent>.01:fit=extent*2.21
    camera.set_orthogonal(maxf(.01,fit)*scale_view,.005,distance*2.2)
    camera.force_update_transform()
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _input_model(e:InputEvent)->void:
    var delta:=Vector2.ZERO
    if e is InputEventMouseButton and e.pressed:
        if e.double_click:_reset_view();return
        if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            scale_view=clampf(scale_view*(.84 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.84),.15,2.5)
        else:return
    elif e is InputEventMouseMotion and e.button_mask&(MOUSE_BUTTON_MASK_LEFT|MOUSE_BUTTON_MASK_RIGHT):
        delta=e.relative
    elif e is InputEventScreenDrag:delta=e.relative
    elif e is InputEventScreenTouch and e.double_tap:_reset_view();return
    elif e is InputEventMagnifyGesture:scale_view=clampf(scale_view/maxf(.01,e.factor),.15,2.5)
    else:return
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
    if not history.is_empty():add_tab("历史","renew","")
    C.divider(self,inset,data_y,span,data_h,Color("101923fa"))
    var w:=span/float(titles.size())
    for i in titles.size():
        var button:=C.button(self,titles[i],inset+i*w,data_y,w-2.,43.,show_section.bind(i),"dark",symbols[i] if w>98. else "",16)
        tabs.append(button)
    scroll=ScrollContainer.new()
    scroll.name="Specs"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,inset,data_y+45.,span,data_h-45.)
    panel=Control.new()
    panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(panel)
    show_section(0)

func _paragraph(note:String,y:float,small:=false,x:=20.)->float:
    if note.is_empty():return y
    var w:=span-39.-x
    var px:=15 if small else 17
    var h:=ceilf(C.font(0).get_multiline_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,w-8.,px).y)+8.
    var text:=C.label(panel,note,x,y,w,h,px,C.MUTED if small else C.INK)
    text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    text.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    text.add_theme_constant_override("line_spacing",3)
    h=maxf(h,(text.get_line_height()+3.)*text.get_line_count()+6.)
    text.size.y=h
    heights.append(text)
    return y+h

func _story()->float:
    var y:=14.
    var col:=clampf(span*.19,134.,194.)
    for row in history:
        C.label(panel,row[0],20.,y-3.,col-36.,30.,15,C.PALE,2).tooltip_text=row[0]
        y=_paragraph(row[1],y,row[0]=="资料",col)+8.
        C.divider(panel,20.,y,span-55.)
        y+=12.
    return y

func show_section(which:int)->void:
    if current==which or which<0 or which>=tabs.size():return
    current=which
    for i in tabs.size():C.skin(tabs[i],"selected" if i==which else "dark")
    for child in panel.get_children():
        panel.remove_child(child)
        child.queue_free()
    heights.clear()
    scroll.scroll_vertical=0
    if not history.is_empty() and which==tabs.size()-1:
        panel.custom_minimum_size.y=_story()
        return
    if custom.has(which):
        panel.custom_minimum_size.y=float(custom[which].call())
        return
    var page:Array=sections[which]
    var y:=_paragraph(page[0],13.)+7.
    var cols:=3 if span>=760. else 2
    var w:=(span-53.)/cols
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
        C.label(panel,row[1],x+26.,y+3.,w-34.,30.,14,C.MUTED)
        var val:=str(row[2])
        var px:=clampi(floori(18.*(w-10.)/maxf(1.,C.font(2).get_string_size(val,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x)),13,18)
        var to:String=row[3] if row.size()>3 else ("wiki/"+links[which] if i==0 and links.has(which) else "")
        if not to.is_empty():
            var item:=C.button(panel,val,x,y+28.,w-12.,33.,follow.emit.bind(to),"inline","arrow--up-right",mini(px,16))
            item.alignment=HORIZONTAL_ALIGNMENT_LEFT
            item.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            item.tooltip_text="查看独立词条    "+val
        else:C.label(panel,val,x,y+27.,w-7.,32.,px,C.INK,2)
        if (i+1)%cols==0 or i==page[1].size()-1:y+=64.
    if page.size()>2:y=_paragraph(page[2],y+6.,true)
    panel.custom_minimum_size.y=y+10.

func save_reader()->Dictionary:
    return {"tab":current,"mode":mode,"rotation":Vector2(yaw,tilt),"zoom":scale_view,"scroll":scroll.scroll_vertical}

func restore_reader(saved:Dictionary)->void:
    if saved.is_empty():return
    show_section(int(saved.tab))
    _set_view(int(saved.mode))
    yaw=saved.rotation.x
    tilt=saved.rotation.y
    scale_view=saved.zoom
    _position()
    scroll.set_deferred("scroll_vertical",int(saved.scroll))
