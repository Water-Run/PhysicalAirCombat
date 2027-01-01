# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Read-only view of the active profile and context gestures.
const C=preload("res://carbon.gd")
const ROUTER=preload("res://hardware.gd")
const BINDINGS=preload("res://bindings.gd")
const DETAILS:={
    "flight_layout":"轻按切换，双击复位，长按选择。按住再按数字 0–9 直达布局。",
    "inspection":"轻按轮换，双击恢复标准，长按选模型。回放时也可使用。",
    "eject_hold":"持续按住三秒，松开即取消。仅装有可用弹射座椅时有效。",
    "eject":"连续按三次。离机后可切换观察飞行员和原机身。",
    "time_down":"本地飞行和试验可用，最低 1/32 倍。",
    "time_up":"本地飞行和试验可用，最高 2 倍。",
    "photo":"用 W S / A D / Q E 移动，滚轮调速。",
    "camera1":"尾随当前对象。配合 Shift 可切回原机身。",
    "pan_head":"在座舱内按住并移动视点。也可按住鼠标右键拖动观察。",
    "overrule":"按住时用更大的力操纵，可顶过推杆器或弹性止挡。歼‑10A、经国号和 A340 不提供。",
    "augmentation":"开关机上的阻尼器或增稳，仅部分机型装有。",
    "cannon":"按住时单独操作机炮扳机，松开时结束。与所选挂载的发射键分开。",
    "store":"在实装的机炮、雷达弹、红外弹和其他挂载之间循环。只选类型，不开火。",
    "store_station":"逐个选择仍有可用挂载的挂点。跳过副油箱、已离架和训练展示件。",
    "default_weapon":"恢复开场选择。原挂点已空时先选同型，再选同类，不会补充弹药。",
    "trigger":"按住所选挂载的发射键，松开后结束。使用鼠标操纵时也可用左键。",
    "unlock":"解除当前锁定，不会重新选中目标。",
    "mode_next":"切换到下一个可用主模式，跳过当前机型缺少的设备。",
    "mode_prev":"切换到上一个可用主模式。",
    "flaps_up":"直接选全收。需要逐级收放时，用收起一级或放下一级。",
    "flaps_mid":"直接选择起飞档。",
    "flaps_down":"直接选择着陆档。",
    "reset_mirror":"恢复座舱后视镜。仅装有可用后视镜的机型生效。",
    "afcs_off":"直接解除自动驾驶。再次接通时使用保持平飞。"
}
const EXTRA:=[
    ["视角与观察","转动视角","鼠标右键","拖动观察，轻触锁定自由视角，长按或 Esc 退出。"],
    ["视角与观察","调整视野","滚轮","向前拉近，向后拉远。"],
    ["辅助与系统","本地暂停","Esc","再次按下返回。联机房间的世界时间继续。"],
    ["辅助与系统","飞行智能体","`","暂停单机或回放并提问。可在连接设置中启用附图。"],
    ["辅助与系统","飞行控制台","Alt + `","Tab 补全命令，Esc 按层返回。"],
    ["回放","播放或暂停","Space","暂停时可逐帧查看。"],
    ["回放","逐帧检查","←  /  →","后退或前进一帧。"],
    ["回放","固定机位或跟机","F  /  Shift+F","固定相机位置或锁定机身相对位置。"],
    ["回放","切换控制栏","Tab  /  H","切换面板或隐藏回放界面。"],
    ["回放","退出回放","Esc","返回原画面。"]
]
var rows:Array=[]
var query:=LineEdit.new()
var scroller:=ScrollContainer.new()
var table:=Control.new()
var count:Label
var group_index:=0
var groups:Array=[]
var width:=0.
var matches:=0

static func profile_rows(buttons:Dictionary)->Array:
    var categories:=BINDINGS.GROUPS.duplicate()
    categories.append("回放")
    var entries:=[]
    for action in ROUTER.ACTIONS:
        var bindings:Array=buttons.get(action,[])
        var keys:="   /   ".join(bindings) if not bindings.is_empty() else "未绑定"
        keys=keys.replace("Comma",",").replace("Period",".").replace("Slash","/")
        var detail:String=DETAILS.get(action,"")
        if action.begins_with("camera") and action.substr(6).is_valid_int() and not bindings.is_empty():
            var key:=str(bindings[0])
            detail="Shift+%s 下一对象    Ctrl+%s 上一对象    Ctrl+Shift+%s 列表"%[key,key,key]
        var category:int=BINDINGS._group(action)
        if action in ["inspection","flight_layout","edit_apps","time_down","time_up","time_normal"]:category=5
        entries.append([categories[category],ROUTER.ACTIONS[action],keys,detail,action+" "+" ".join(bindings)])
    for item in EXTRA:entries.append(item+[""])
    entries.sort_custom(func(a,b):return categories.find(a[0])<categories.find(b[0]))
    return entries

static func matches_terms(row:Array,terms:PackedStringArray)->bool:
    if terms.is_empty():return true
    var text:=" ".join(row).to_lower()
    for term in terms:
        if not text.contains(term):return false
    return true

func setup(devices:ROUTER,back:Callable)->void:
    mouse_filter=MOUSE_FILTER_STOP
    groups.assign(BINDINGS.GROUPS)
    groups.append("回放")
    rows=profile_rows(devices.buttons)
    width=minf(size.x-108.,1192.)
    var left:=(size.x-width)*.5
    var top:=clampf(size.y*.062,14.,76.)
    C.divider(self,0.,0.,size.x,size.y,C.BASE)
    C.label(self,"飞行操纵",left,top,340.,57.,32,C.INK,1)
    C.button(self,"返回",left+width-141.,top+3.,141.,48.,back,"secondary","arrow--left")
    query.name="ControlSearch"
    query.clear_button_enabled=true
    query.placeholder_text="搜索动作、按键、设备或操作说明"
    query.add_theme_stylebox_override("normal",C.rect(C.LAYER,12.,1,C.MUTED))
    C.place(self,query,left,top+76.,width-399.,47.)
    C.field(self,groups,0,left+width-387.,top+76.,238.,47.,func(i):group_index=i;refresh())
    count=C.label(self,"",left+width-141.,top+76.,141.,47.,17,C.PALE,2)
    count.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroller,left,top+144.,width,size.y-2.*top-144.)
    scroller.add_child(table)
    query.text_changed.connect(func(_v):refresh())
    refresh()
    query.grab_focus.call_deferred()

func refresh()->void:
    for child in table.get_children():
        table.remove_child(child)
        child.queue_free()
    var w:=width-19.
    var y:=0.
    matches=0
    var current:=""
    var terms:=query.text.to_lower().strip_edges().split(" ",false)
    for row in rows:
        if group_index!=0 and groups[group_index]!=row[0]:continue
        if not matches_terms(row,terms):continue
        if current!=row[0]:
            current=row[0]
            C.divider(table,0.,y,w,33.,C.TINT)
            C.label(table,current,14.,y,w-22.,33.,15,C.PALE,1)
            y+=33.
        var name_label:=C.label(table,row[1],14.,y+4.,w*.34-18.,39.,17)
        var command:=C.label(table,row[2],w*.34,y+4.,w*.66-16.,39.,17,C.PALE,2)
        for field in [name_label,command]:field.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        y+=maxf(45.,maxf(name_label.get_minimum_size().y,command.get_minimum_size().y)+10.)
        if not row[3].is_empty():
            var note:=C.label(table,row[3],w*.34,y-4.,w*.66-16.,27.,15,C.MUTED)
            note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
            y+=maxf(33.,note.get_minimum_size().y+8.)
        C.divider(table,0.,y,w)
        y+=1.
        matches+=1
    if matches==0:C.label(table,"没有匹配的操作，请尝试动作名或按键。",14.,0.,w-28.,64.,18,C.MUTED)
    table.custom_minimum_size=Vector2(w,maxf(76.,y))
    scroller.scroll_vertical=0
    count.text="%d / %d 项"%[matches,rows.size()]
