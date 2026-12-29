# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Shared gesture and keyboard handling for both display selectors.
const C=preload("res://carbon.gd")
const HOLD_MS:=420
const DOUBLE_MS:=300
signal changed(index:int)
signal customize
var opened:=false
var start:=-1
var last:=-1000
var choice:=0
var pane:Control
var tag:Label
var fade_at:=0
var selected:=0
var buttons:Array[Button]=[]
# Keep persisted renderer IDs unchanged. Only selection and numbering
# follow this presentation order.
const QUICK_MODELS:=[0,6,4,3,5]
const DETAIL_MODELS:=[2,1]
const MODEL_ORDER:=[0,6,4,3,5,2,1]
const MODEL_ICONS:=["color-palette","cube","grid","temperature","windy","layers","pressure"]
var order:Array=[]
var layouts:=false
var heading:=""
var titles:Array
var suffix:=Callable()

func setup(title:String,names:Array,icons:Array,panels:=false)->void:
    layouts=panels
    heading=title
    titles=names
    order=range(names.size()) if layouts or names.size()!=MODEL_ORDER.size() else MODEL_ORDER
    name="PanelSwitcher" if layouts else "InspectMode"
    mouse_filter=MOUSE_FILTER_IGNORE
    tag=C.label(self,"",0.,0.,390.,38.,16,C.PALE,1)
    _color_tag()
    C.palette_events.changed.connect(_color_tag)
    tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    tag.hide()
    pane=Control.new()
    pane.name="DisplayModes"
    var h:=48.
    C.place(self,pane,0.,0.,338.,(161. if layouts else 116.)+titles.size()*h)
    C.divider(pane,0.,0.,pane.size.x,pane.size.y,C.FLOATING)
    C.divider(pane,0.,0.,pane.size.x,3.,C.BLUE)
    C.label(pane,heading,19.,10.,250.,45.,22,C.INK,1)
    for i in titles.size():
        var button:=C.button(pane,"",11.,60.+order.find(i)*h,316.,h-2.,select.bind(i),"dark",icons[i],17)
        button.alignment=HORIZONTAL_ALIGNMENT_LEFT
        button.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT
        button.focus_mode=Control.FOCUS_NONE
        button.mouse_entered.connect(func():
            if opened:_highlight(order.find(i)))
        buttons.append(button)
    if layouts:
        C.button(pane,"编辑小程序与快捷键",11.,pane.size.y-95.,316.,42.,_customize,"primary","settings--adjust",16)
    C.label(pane,"↑ ↓ 选择    松开确认    Esc 取消",21.,pane.size.y-51.,301.,44.,15,C.MUTED)
    pane.hide()
    resized.connect(_position)
    _position()

func _color_tag()->void:
    tag.add_theme_stylebox_override("normal",C.rect(C.FLOATING,14.,2.,C.BLUE))

func _position()->void:
    var ratio:=minf(1.,(size.y-30.)/pane.size.y)
    pane.scale=Vector2.ONE*ratio
    pane.position=Vector2(size.x-pane.size.x*ratio-32.,maxf(15.,(size.y-pane.size.y*ratio)*.5))
    tag.position=Vector2((size.x-tag.size.x)*.5,64.)

func press(now:int)->void:
    # One gesture can produce many repeated key-down events. Selection
    # belongs to hover, explicit navigation and digits until release.
    if not opened and start<0:start=now

func update(now:int,held:bool)->void:
    if start>=0 and not opened:
        if now-start>=HOLD_MS:
            start=-1
            last=-1000
            opened=true
            pane.show()
            _highlight(order.find(choice))
            if not held:select(order[selected])
        elif not held:
            start=-1
            if now-last<=DOUBLE_MS:
                last=-1000
                select(0)
            else:
                var cycle:Array=QUICK_MODELS if not layouts and order==MODEL_ORDER else order
                select(cycle[(cycle.find(choice)+1)%cycle.size()])
                last=now
    elif opened and not held:
        select(order[selected])
    if now>=fade_at:tag.hide()
    elif tag.visible:_caption()

func cancel()->void:
    pane.hide()
    opened=false
    start=-1
    last=-1000
    tag.hide()

func _customize()->void:
    cancel()
    customize.emit()

func _caption()->void:
    tag.text=heading+"    /    "+("%d  "%choice if layouts else "")+titles[choice]+(str(suffix.call(choice)) if suffix.is_valid() else "")

func select(i:int)->void:
    cancel()
    choice=clampi(i,0,titles.size()-1)
    changed.emit(choice)
    _caption()
    fade_at=Time.get_ticks_msec()+1850
    tag.show()

func _highlight(i:int)->void:
    selected=posmod(i,buttons.size())
    for j in buttons.size():
        var idx:int=order[j]
        buttons[idx].text="%d    %s"%[j if layouts else j+1,titles[idx]]
        C.skin(buttons[idx],"selected" if selected==j else "dark")

static func number(e:InputEventKey)->int:
    var key:=e.physical_keycode if e.physical_keycode else e.keycode
    if key>=KEY_0 and key<=KEY_9:return key-KEY_0
    if key>=KEY_KP_0 and key<=KEY_KP_9:return key-KEY_KP_0
    return -1

func receive(e:InputEvent)->bool:
    if not opened and start<0:return false
    if e is InputEventKey:
        if not e.pressed:return false
        # Tab is itself the panel activator. Godot normally also treats
        # it as focus navigation, and Windows auto-repeat was moving the
        # highlight underneath a stationary pointer after the hold delay.
        var key:int=e.physical_keycode if e.physical_keycode else e.keycode
        if key==KEY_TAB and not e.alt_pressed and (layouts or e.echo):return true
        var digit:=number(e)
        if digit>=0:
            if not e.echo:
                if layouts:select(digit)
                elif digit>=1 and digit<=buttons.size():
                    var next:int=order[digit-1]
                    if opened or order!=MODEL_ORDER or next not in DETAIL_MODELS:select(next)
            return true
        if not opened:return false
        if e.keycode in [KEY_ENTER,KEY_KP_ENTER]:select(order[selected])
        elif e.keycode==KEY_ESCAPE:cancel()
        elif e.keycode in [KEY_DOWN,KEY_TAB]:_highlight(selected+(-1 if e.shift_pressed else 1))
        elif e.keycode==KEY_UP:_highlight(selected-1)
        else:return false
        return true
    if opened and e is InputEventMouseButton:
        if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            if e.pressed:_highlight(selected+(-1 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1))
            return true
        if e.button_index==MOUSE_BUTTON_LEFT and not pane.get_global_rect().has_point(e.position):
            if e.pressed:cancel()
            return true
    return false
