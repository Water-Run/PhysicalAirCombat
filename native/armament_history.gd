# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## CSV-derived service history is evidence for the reader only. An aircraft
## must also offer the item in its current, live station list.
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
const N=preload("res://designations.gd")
const INDEX:JSON=preload("res://handbook/armament.json")

static func keywords(id:String)->String:
    var words:=PackedStringArray()
    for row in INDEX.data.get(id,{}).get("rows",[]):
        words.append(str(row.weapon))
        words.append(str(row.operator))
    return " ".join(words)

# The dates explain an archive entry. They never create a station
# option. A production milestone is not an operator acceptance date.
static func context(fit:Dictionary,entry:Dictionary)->String:
    if fit.operator!="" and fit.operator!=entry.operator:return "其他使用方"
    if entry["from"]=="未服役":return "未服役"
    if fit.year.is_valid_int():
        if entry["from"].is_valid_int() and int(entry["from"])>int(fit.year):return "晚于本构型"
        if entry["to"].is_valid_int() and int(entry["to"])<int(fit.year):return "早于本构型"
    if int(entry.code)==0:return "仅史料"
    return ""

static func item_rows(id:String,code:int,options:Dictionary)->Array:
    var rows:=[]
    for model in INDEX.data:
        if id!="" and model!=id:continue
        var fit:Dictionary=INDEX.data[model]
        for entry in fit.rows:
            var kind:=int(entry.code)
            if code>0 and kind!=code:continue
            var reason:=context(fit,entry)
            var stations:Array=options.get(model if code>0 else kind,[])
            var available:bool=reason.is_empty() and not stations.is_empty()
            var href:=""
            if available:href="air/"+model if code>0 else "load/"+str(kind)
            var name:String=N.title(model) if code>0 else C.UI.text(entry.weapon)
            var dates:=C.UI.text(str(entry["from"]))
            if entry.get("production",false):
                dates+=" · "+C.UI.text("量产年份")
            elif entry["to"]!=entry["from"]:dates+=" – "+C.UI.text(str(entry["to"]))
            if entry.get("upperBound",false):dates+=" *"
            var status:="本构型可选" if available else "挂点不兼容" if reason.is_empty() else reason
            var evidence:String="同系试射" if entry.basis=="试射过" else entry.basis
            var confidence:=C.UI.text("可信度")+ " " + str(entry.confidence)
            if not N.locale.begins_with("zh"):
                confidence=C.UI.text("可信度"+str(entry.confidence))
            var info:=C.UI.text(entry.operator)+"    ·    "+C.UI.text(evidence)+"    ·    "+confidence
            var note:String=C.UI.text(entry.note) if N.locale.begins_with("zh") else info
            rows.append({"model":model,"code":kind,"operator":entry.operator,"name":name,"dates":dates,"href":href,
                "status":C.UI.text(status),"available":available,"info":info,"source":entry.source,"note":note,
                "upper":entry.get("upperBound",false)})
    return rows

static func _line(holder:Control,value:String,x:float,y:float,width:float,px:int,color:Color,bold:=0)->Label:
    var cap:=BOOK.point_size(value,C.font(bold),width-3.,px,12)
    var text:=C.label(holder,value,x,y,width,25.,cap,color,bold)
    text.tooltip_text=value
    text.mouse_filter=Control.MOUSE_FILTER_PASS
    return text

static func table(parent:Control,span:float,y:float,id:String,code:int,options:Dictionary,follow:Callable)->float:
    var rows:=item_rows(id,code,options)
    if rows.is_empty():return y
    var width:=span-56.
    var compact:=width<650.
    var box:=Control.new()
    box.name="StoreHistory"
    C.place(parent,box,20.,y,width,12.)
    var title:=C.UI.text("装机记录")
    var fit:Dictionary=INDEX.data.get(id,{})
    if fit.get("year","").is_valid_int():title+="    /    "+fit.year+"    "+C.UI.text(fit.operator)
    _line(box,title,0.,6.,width,18,C.INK,1).name="ServiceTitle"
    var labels:Array[Label]=[]
    var detail:=C.UI.text("年份和服役状态取自表中资料。点击蓝色条目查看展品，点击来源核对年份与批次。")
    var top:=BOOK.paragraph(box,detail,0.,36.,width,14,C.MUTED,labels)+7.
    var row_height:=80. if compact else 60.
    var source_width:=minf(115.,width*.23)
    var status_width:=minf(166.,width*.34)
    var source_x:=width-source_width
    var status_x:=source_x-status_width-8.
    for j in rows.size():
        var row:Dictionary=rows[j]
        var item:=Control.new()
        item.name="HistoryRow"+str(j)
        item.set_meta("article",row.href)
        item.set_meta("code",row.code)
        C.place(box,item,0.,top,width,row_height)
        C.divider(item,0.,0.,width)
        var name_width:=source_x-5. if compact else status_x*.5
        if row.available:
            var reader:=BOOK.link(item,row.name,0.,1.,name_width,follow.bind(row.href))
            reader.name="ReadStore"
            reader.size.y=32.
            reader.tooltip_text=row.name
        else:
            _line(item,row.name,0.,4.,name_width,16,C.INK,1)
        var date_left:=0. if compact else name_width+2.
        var date_room:=status_x-4. if compact else status_x-date_left-4.
        _line(item,row.dates,date_left,29. if compact else 4.,date_room,15,C.INK)
        _line(item,row.status,status_x,29. if compact else 4.,status_width,14,C.PALE if row.available else C.MUTED)
        var info:=_line(item,row.info,0.,50. if compact else 29.,source_x-3.,14,C.MUTED)
        if row.note!="":info.tooltip_text=row.note
        if row.source.begins_with("https://"):
            var button:=BOOK.link(item,C.UI.text("来源"),source_x,2.,source_width,OS.shell_open.bind(row.source),"arrow--up-right")
            button.name="Source"
            button.tooltip_text=row.source
        top+=row_height
    if rows.any(func(row):return row.upper):
        var note:=C.UI.text("* 末年是该使用方停止使用这型飞机的年份。各项挂载的确切停用时间仍待核对。")
        top=BOOK.paragraph(box,note,0.,top+6.,width,14,C.MUTED,labels)+7.
    box.size.y=top
    return y+top+10.
