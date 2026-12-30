# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Search and browse large manuals and preferences without recreating the
## active text field, losing keyboard focus, or changing the active sortie.
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
var book:BOOK
var filters:Array[Button]=[]
var normalized:Dictionary={}
var indexed_language:=""
signal picked(key:String)
signal query_changed(value:String)
var entries:Array=[]
var deep_rows:Array=[]
var active:=""
var query:LineEdit
var scroll:ScrollContainer
var list:VBoxContainer
var count:Label
var first:=""
signal toggle_requested
var hidden_groups:Dictionary={}
var items:Dictionary={}
var compact:=false
var toggle:Button
var restore_y:=-1

static func folded(value:String)->String:
    var out:=""
    for ch in value.to_lower():
        var u:=ch.unicode_at(0)
        if u>=65281 and u<=65374:
            ch=String.chr(u-65248).to_lower()
        if not ch in " -–—－_.,。·/\\+()（）\t":out+=ch
    return out

static func rank(value:String,key:String)->int:
    if key.is_empty():return 0
    if key==value:return 1000
    var pos:=value.find(key)
    if pos>=0:return 800-mini(200,pos)-mini(100,value.length()-key.length())
    # Ordered fragments, followed by a one-character editing allowance
    # for words of at least four characters. Keep short model IDs exact.
    var start:=-1
    var at:=-1
    var matched:=true
    for ch in key:
        at=value.find(ch,at+1)
        if at<0:
            matched=false
            break
        if start<0:start=at
    if matched:return 480-mini(at-start,300)
    if key.length()>=4:
        for i in key.length():
            if key[i].is_valid_int():continue
            if value.contains(key.erase(i,1)):return 120
            if i+1<key.length() and value.contains(key.left(i)+key[i+1]+key[i]+key.substr(i+2)):return 150
    return -1

static func _score(title:String,terms:String,words:PackedStringArray,aliases:PackedStringArray)->int:
    var total:=0
    for key in words:
        if key.is_empty():continue
        var main:=rank(title,key)
        var secondary:=rank(terms,key)
        var points:=maxi(main+1,secondary)
        if points<=0:return -1
        # A direct title or short model match takes precedence over a
        # passing mention in a related device or history paragraph.
        var exact:=key in aliases
        var bonus:=620 if exact else 0
        if not exact and key.length()>=2:
            # A family code is usually entered before its final variant
            # letter. E.g. the airframe MiG-29A must outrank a 1500 L
            # tank with "MiG-29" in its title, in any display language.
            for token in aliases:
                if token.begins_with(key):
                    bonus=maxi(bonus,540-mini(token.length()-key.length(),80))
        # A partial spelling may bridge a space in a model ID. In a
        # multi-word query it must not outweigh a full accessory name
        # merely because some letters also occur in a long article.
        var fuzzy:=words.size()>1 and points<500 and not exact
        total+=points+(300 if main>=500 else 0)+bonus-(430 if fuzzy else 0)
    return total

static func _words(text:String)->PackedStringArray:
    var out:=PackedStringArray()
    for word in text.strip_edges().replace("　"," ").split(" ",false):out.append(folded(word))
    return out

static func _search_fields(row:Array)->Array:
    var aliases:=_words(row[4]) if row.size()>4 else PackedStringArray()
    var title:=folded(row[2])
    var visible_title:=folded(C.UI.text(row[2]))
    var terms:=folded(row[1]+" "+row[3])
    if visible_title!=title:
        # Let either spelling find the row, with a direct match on the
        # displayed caption taking precedence over a mention in the text.
        aliases.append(title)
        terms+=title
        title=visible_title
    var category:=folded(C.UI.text(row[1]))
    if category!=folded(row[1]):terms+=category
    return [title,terms,aliases]

static func score(entry:Array,query_:String)->int:
    var fields:=_search_fields(entry)
    return _score(fields[0],fields[1],_words(query_),fields[2])

func _filter(which:int)->void:
    book.filter=which
    if query.text!="":
        query.text=""
        query_changed.emit("")
    render()

func refresh_preserving_position()->void:
    if compact:return
    var y:=scroll.scroll_vertical
    render()
    scroll.set_deferred("scroll_vertical",y)

func setup(title:String,rows:Array,selection:String,value:String,_day:bool)->void:
    name="Directory"
    entries=rows
    active=selection
    toggle=C.button(self,"",8. if compact else size.x-54.,11.,44.,43.,
        toggle_requested.emit,"ghost","menu" if compact else "arrow--left")
    toggle.name="ToggleDirectory"
    toggle.tooltip_text="展开"+title+"目录" if compact else "收起目录"
    toggle.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    if compact:return
    if book!=null:
        var index:=C.label(self,BOOK.words("目录","目錄","Contents"),18.,6.,size.x-154.,48.,25,C.INK)
        index.add_theme_font_override("font",BOOK.serif(true))
    else:C.label(self,title,19.,8.,size.x-84.,47.,23,C.INK,1)
    if book!=null:
        C.button(self,BOOK.words("卷首","卷首","Home"),size.x-134.,11.,78.,43.,func():
            _filter(BOOK.Filter.ALL)
            picked.emit("start"),"ghost","",15).name="ManualHome"
    query=LineEdit.new()
    query.name="Search"
    query.placeholder_text="搜索名称、缩写或关键词" if book==null else BOOK.words(
        "检索机型、术语或年代","檢索機型、術語或年代","Find an aircraft, term or year")
    query.clear_button_enabled=true
    query.text=value
    C.place(self,query,14.,62.,size.x-28.,42.)
    query.text_changed.connect(func(text_:String):query_changed.emit(text_);render())
    query.text_submitted.connect(func(_s):if not first.is_empty():picked.emit(first))
    var head:=106.
    if book!=null:
        var options:=[BOOK.words("全部","全部","All"),BOOK.words("模型","模型","Models"),
            BOOK.words("知识","知識","Reference"),BOOK.words("收藏","收藏","Saved"),BOOK.words("最近","最近","Recent")]
        for i in options.size():
            var width:=(size.x-26.)/(3. if i<3 else 2.)
            var filter_btn:=C.button(self,options[i],14.+width*(i if i<3 else i-3),112. if i<3 else 151.,
                width-2.,37.,_filter.bind(i),"ghost","" if i<3 else "checkmark" if i==3 else "renew",15)
            filter_btn.name="Filter"+str(i)
            if i==2 and width<96.:filter_btn.add_theme_font_size_override("font_size",13)
            filters.append(filter_btn)
        head=189.
    count=C.label(self,"",18.,head,size.x-34.,31.,14,C.MUTED,2)
    scroll=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,10.,head+33.,size.x-14.,size.y-head-40.)
    list=VBoxContainer.new()
    list.size_flags_horizontal=SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",1)
    scroll.add_child(list)
    render()
    if restore_y>=0:scroll.set_deferred("scroll_vertical",restore_y)

func select(key:String)->void:
    active=key
    for id in items:
        var button:Button=items[id]
        var chosen:bool=id==key
        C.skin(button,"selected" if chosen else "ghost")
        button.icon=C.icon("checkmark") if chosen else null

func _flip(category:String)->void:
    var y:=scroll.scroll_vertical
    hidden_groups[category]=not hidden_groups.get(category,false)
    render()
    scroll.set_deferred("scroll_vertical",y)

func render()->void:
    if compact:return
    items.clear()
    for b in list.get_children():
        list.remove_child(b)
        b.queue_free()
    var filtered:=[]
    var words:=_words(query.text)
    var searching:=not words.is_empty()
    if indexed_language!=C.UI.language:
        normalized.clear()
        indexed_language=C.UI.language
    var source:=entries+deep_rows if searching else entries
    var grouped:=not searching
    if book!=null:
        source=book.filtered(source)
        if not searching:source=source.filter(func(row):return row[0]!="start")
        grouped=grouped and book.filter not in [BOOK.Filter.RECENT,BOOK.Filter.SAVED]
        for i in filters.size():C.skin(filters[i],"selected" if i==book.filter else "ghost")
    var counts:={}
    for row in source:
        var score_:=0
        if searching:
            if not normalized.has(row[0]):normalized[row[0]]=_search_fields(row)
            var match_fields:Array=normalized[row[0]]
            score_=_score(match_fields[0],match_fields[1],words,match_fields[2])
        if score_<0:continue
        filtered.append([score_,row])
        counts[row[1]]=counts.get(row[1],0)+1
    if searching:filtered.sort_custom(func(a,b):return a[0]>b[0])
    first=""
    var category:=""
    for match_ in filtered:
        var row:Array=match_[1]
        if grouped and category!=row[1]:
            category=row[1]
            var collapsed:=bool(hidden_groups.get(category,false))
            var head:=C.button(list,(BOOK.subject(category) if book!=null else category)+"    "+str(counts[category]),0.,0.,size.x-36.,34.,
                _flip.bind(category),"inline","arrow--right" if collapsed else "chevron--down",14)
            head.custom_minimum_size.y=34.
            head.alignment=HORIZONTAL_ALIGNMENT_LEFT
            head.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            head.tooltip_text="展开" if collapsed else "收起"
        if grouped and hidden_groups.get(category,false):continue
        var label_:String=(BOOK.subject(row[1]) if book!=null else row[1])+"  /  "+row[2] if not grouped else row[2]
        if first.is_empty():first=row[0]
        var btn:=C.button(list,label_,0.,0.,size.x-36.,39.,picked.emit.bind(row[0]),"ghost","",16)
        if book!=null or searching:
            var limit:=size.x-90.
            var font_size:=16
            while font_size>13 and C.font(0).get_string_size(label_,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x>limit:font_size-=1
            btn.add_theme_font_size_override("font_size",font_size)
            if C.font(0).get_string_size(label_,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x>limit:
                btn.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
                btn.custom_minimum_size.y=57.
        btn.custom_minimum_size.y=maxf(39.,btn.custom_minimum_size.y)
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        btn.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        btn.tooltip_text=row[2]
        items[row[0]]=btn
    count.text=("%d 项匹配" if searching else "%d 项")%filtered.size() if filtered.size() else "没有匹配项，试试更短的关键词"
    if book!=null and filtered.is_empty() and not searching:
        count.text="尚未收藏词条" if book.filter==BOOK.Filter.SAVED else "暂无阅读记录"
    if book!=null and not filtered.is_empty():
        count.text=BOOK.words("%d 条词目","%d 條詞目","%d entries")%filtered.size()
    select(active)
    scroll.scroll_vertical=0
