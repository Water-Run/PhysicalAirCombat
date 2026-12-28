# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const MODES:=["深色","浅色","跟随系统","跟随日出日落"]
const SCREEN=preload("res://icons/screen.svg")
const SUN=preload("res://icons/sun.svg")
const MOON=preload("res://icons/moon.svg")
signal back
signal apply(key:String,index:int)

func setup(settings:Dictionary)->void:
    mouse_filter=MOUSE_FILTER_IGNORE
    var x:=clampf(size.x*.052,32.,60.)
    var w:=size.x-x*2.
    # Compress vertical gaps before allowing the surrounding settings
    # viewport to scroll. The samples and touch targets retain their size.
    var gap:=clampf((size.y-674.)/108.,0.,1.)
    C.label(self,"外观",x,lerpf(17.,38.,gap),w-235.,58.,34,C.INK,1)
    C.button(self,"返回视角与界面",x+w-222.,lerpf(20.,40.,gap),222.,48.,back.emit,"secondary","arrow--left",17)
    C.label(self,"深浅色策略",x,lerpf(82.,130.,gap),w,39.,22,C.INK,1)
    var width:=(w-3.*14.)*.25
    var order_ids:=[2,3,1,0]
    for order in order_ids.size():
        var i:int=order_ids[order]
        var px:=x+order*(width+14.)
        var selected:bool=settings.palette==i
        var box:=C.button(self,"",px,lerpf(130.,188.,gap),width,176.,apply.emit.bind("palette",i),
            "selected" if selected else "default","",16)
        box.name="Scheme_%d"%i
        box.tooltip_text=MODES[i]
        box.draw.connect(_card.bind(box,i,selected))
        var title:=C.label(box,MODES[i],12.,131.,width-23.,37.,16,C.INK,1)
        title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var captions:=["一直使用深色界面","一直使用浅色界面","与设备的外观设置同步","按电脑当前时间和所选机场的日出日落切换"]
    C.label(self,captions[int(settings.palette)],x,lerpf(311.,376.,gap),w,36.,16,C.MUTED)
    C.divider(self,x,lerpf(357.,436.,gap),w)
    C.label(self,"主题色",x,lerpf(368.,463.,gap),w,39.,22,C.INK,1)
    C.label(self,"应用于选择状态、主要操作和焦点。告警与机体损伤保留独立颜色。",x,lerpf(407.,507.,gap),w,37.,16,C.MUTED)
    for i in C.ACCENTS.size():
        var selected:bool=settings.accent==i
        var b:=C.button(self,C.NAMES[i],x+(i%4)*(width+14.),lerpf(454.,570.,gap)+(i/4)*72.,width,61.,
            apply.emit.bind("accent",i),"selected" if selected else "default","",16)
        b.name="Accent_%d"%i
        b.tooltip_text="#"+C.ACCENTS[i].to_html(false).to_upper()
        b.draw.connect(_swatch.bind(b,i,selected))
    var code:="  #"+C.BLUE.to_html(false).to_upper()
    C.label(self,"当前    "+MODES[int(settings.palette)]+"   /   "+C.NAMES[int(settings.accent)]+code,
        x,lerpf(606.,724.,gap),w-176.,40.,16,C.PALE,2)
    C.button(self,"恢复 IBM 蓝",x+w-165.,lerpf(604.,722.,gap),165.,44.,apply.emit.bind("accent",0),"ghost","renew",16)

func _swatch(b:Button,i:int,selected:bool)->void:
    var pos:=Vector2(26.,b.size.y*.5)
    b.draw_circle(pos,14.,Color("88888880"))
    b.draw_circle(pos,13.,C.ACCENTS[i])
    if selected:
        b.draw_polyline(PackedVector2Array([pos+Vector2(-6,0),pos+Vector2(-2,5),pos+Vector2(7,-6)]),Color.WHITE,2.2,true)

func _card(b:Button,kind:int,active:bool)->void:
    var w:=b.size.x-24.
    var y:=13.
    for half in 2:
        var white:=kind==1 or (kind>1 and half==0)
        var paper:=Color("f4f4f4") if white else Color("121418")
        var panel:=Color("e0e2e6") if white else Color("2b3039")
        var ink:=Color("454c55") if white else Color("dbdfe7")
        var x:=12.+.5*w*half
        b.draw_rect(Rect2(x,y,w*.5,112.),paper)
        b.draw_rect(Rect2(x,y,w*.5,17.),panel)
        b.draw_rect(Rect2(x+8.,y+7.,w*.235,3.),ink)
        if half==0:
            b.draw_rect(Rect2(x+7.,y+25.,w*.43,14.),C.BLUE)
            b.draw_rect(Rect2(x+13.,y+31.,w*.19,2.),Color.WHITE)
            for j in 3:
                b.draw_rect(Rect2(x+7.,y+45.+18.*j,w*.43,14.),panel)
                b.draw_rect(Rect2(x+13.,y+51.+18.*j,w*(.27 if j==0 else .2),3.),ink)
        else:
            b.draw_rect(Rect2(x+8.,y+25.,w*.38,6.),ink)
            b.draw_rect(Rect2(x+8.,y+41.,w*.38,27.),panel)
            var path:=PackedVector2Array()
            for j in 5:path.append(Vector2(x+12.+(w*.38-8.)*j/4.,y+[63.,57.,60.,50.,46.][j]))
            b.draw_polyline(path,C.BLUE if white else C.MEDIA_ACCENT,2.,true)
            b.draw_rect(Rect2(x+8.,y+76.,w*.28,3.),ink)
            if kind==2:b.draw_texture_rect(SCREEN,Rect2(x+w*.5-29.,y+84.,21.,21.),false,ink)
            if kind==3:
                b.draw_texture_rect(SUN,Rect2(x+w*.5-50.,y+84.,20.,20.),false,ink)
                b.draw_texture_rect(MOON,Rect2(x+w*.5-27.,y+84.,20.,20.),false,ink)
    if active:b.draw_rect(Rect2(1.,1.,b.size.x-2.,b.size.y-2.),C.BLUE,false,2.)
