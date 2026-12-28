# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Build a RichTextLabel with the push/pop API only. Model text, snippets
## and image syntax never become BBCode, local file reads or shell commands.
const CONTEXT=preload("res://dsh/scene_context.gd")
const CARBON=preload("res://carbon.gd")
var output:RichTextLabel
var app:Node
var accent:Color
var soft:Color
var code_bg:Color
var tokens:=RegEx.new()
var separator:=RegEx.new()

func _init(label:RichTextLabel,day:bool,host:Node)->void:
    output=label
    app=host
    accent=CARBON.BLUE.darkened(.15) if day else CARBON.PALE
    soft=Color("525252") if day else Color("c6c6c6")
    code_bg=Color.WHITE.lerp(CARBON.BLUE,.11) if day else CARBON.BASE.lerp(CARBON.PALE,.12)
    tokens.compile(r"(`[^`\n]+`|\*\*[^*\n]+\*\*|\*[^*\n]+\*|\[[^\[\]\n]{1,160}\]\([^()\s]{1,1024}\))")
    separator.compile(r"^:?-{3,}:?$")

func _inline(raw:String)->void:
    var begin:=0
    for match_ in tokens.search_all(raw):
        output.add_text(raw.substr(begin,match_.get_start()-begin))
        var token:String=match_.get_string()
        if token.begins_with("`"):
            output.push_bgcolor(code_bg)
            output.push_font(CARBON.font(2))
            output.add_text(token.substr(1,token.length()-2))
            output.pop()
            output.pop()
        elif token.begins_with("**"):
            output.push_bold()
            output.add_text(token.substr(2,token.length()-4))
            output.pop()
        elif token.begins_with("*"):
            output.push_italics()
            output.add_text(token.substr(1,token.length()-2))
            output.pop()
        else:
            var edge:=token.find("](")
            var uri:=token.substr(edge+2,token.length()-edge-3)
            if CONTEXT.available_link(app,uri):
                output.push_color(accent)
                output.push_meta(uri)
                output.add_text(token.substr(1,edge-1))
                output.pop()
                output.pop()
            else:
                output.add_text(token)
        begin=match_.get_end()
    output.add_text(raw.substr(begin))

func _row(line:String)->PackedStringArray:
    return line.strip_edges().trim_prefix("|").trim_suffix("|").split("|")

func _columns(header:String,line:String)->int:
    if not header.contains("|"):return 0
    var n:=_row(header).size()
    if n<2 or n>8:return 0
    var cells:=_row(line)
    if cells.size()!=n:return 0
    for cell in cells:
        if separator.search(cell.strip_edges())==null:return 0
    return n

func _table(lines:PackedStringArray,first:int,cols:int)->int:
    output.push_table(cols)
    for column in cols:output.set_table_column_expand(column,true,1)
    var i:=first
    while i<lines.size():
        if i==first+1:
            i+=1
            continue
        var cells:=_row(lines[i])
        if cells.size()!=cols:break
        for cell in cells:
            output.push_cell()
            output.set_cell_padding(Rect2(6.,4.,6.,4.))
            if i==first:
                output.set_cell_row_background_color(code_bg,code_bg)
                output.push_bold()
            _inline(cell.strip_edges())
            if i==first:output.pop()
            output.pop()
        i+=1
    output.pop()
    return i

func render(raw:String)->void:
    output.bbcode_enabled=false
    output.clear()
    var lines:=raw.replace("\r","").split("\n")
    var code:=false
    var i:=0
    while i<lines.size():
        var text:=lines[i]
        var stripped:=text.strip_edges()
        var columns:=_columns(text,lines[i+1]) if not code and i+1<lines.size() else 0
        if stripped.begins_with("```"):
            code=not code
            i+=1
            continue
        if i>0 and not (i==1 and code):output.newline()
        if columns>0:
            i=_table(lines,i,columns)
            continue
        if code:
            output.push_font(CARBON.font(2))
            output.push_bgcolor(code_bg)
            output.add_text(text)
            output.pop()
            output.pop()
        elif stripped.begins_with("#") and stripped.find(" ") in [1,2,3,4] and stripped.get_slice(" ",0).strip_edges().replace("#","").is_empty():
            var depth:=stripped.find(" ")
            output.push_bold()
            output.push_font_size(23-depth*2)
            _inline(stripped.substr(depth+1))
            output.pop()
            output.pop()
        elif stripped.begins_with("> "):
            output.push_color(soft)
            _inline("▏ "+stripped.substr(2))
            output.pop()
        elif stripped.begins_with("- ") or stripped.begins_with("* "):
            _inline("  •  "+stripped.substr(2))
        else:_inline(text)
        i+=1
