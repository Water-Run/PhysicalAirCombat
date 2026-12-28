# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
signal follow(key:String)
signal configure
var scroll:=ScrollContainer.new()
var heights:Array[Label]=[]

func setup(category:String,rows:Array,back:bool)->void:
    name="HandbookKeys"
    var pad:=clampf(size.x*.036,26.,56.)
    var w:=size.x-pad*2.
    C.divider(self,0.,0.,size.x,size.y,BOOK.paper())
    BOOK.header(self,category,BOOK.words("知识    /    操作","知識    /    操作","REFERENCE    /    Controls"),
        BOOK.words("按当前设备和按键设置显示。","按目前裝置及按鍵設定顯示。","Current device bindings."),back,pad,w,210.)
    C.button(self,BOOK.words("外设与按键","周邊與按鍵","Input bindings"),size.x-pad-179.,53.,179.,44.,configure.emit,"secondary","settings--adjust",16)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,pad,130.,size.x-pad-7.,size.y-144.)
    var sheet:=Control.new()
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(sheet)
    var y:=0.
    var split:=roundf(w*.32)
    for row in rows:
        C.divider(sheet,0.,y,w)
        C.label(sheet,row[1],12.,y+4.,split-23.,41.,17,C.INK,1)
        var line:=BOOK.paragraph(sheet,row[2],split,y+10.,w-split-14.,16,C.PALE,heights)
        if not row[3].is_empty():line=BOOK.prose(sheet,row[3],split,line,w-split-14.,heights,17,C.INK)
        y=maxf(y+50.,line+10.)
    sheet.custom_minimum_size=Vector2(w,y+10.)

func save_reader()->Dictionary:
    return {"scroll":scroll.scroll_vertical}

func restore_reader(saved:Dictionary)->void:
    BOOK.restore_scroll(scroll,saved.get("scroll",0))
