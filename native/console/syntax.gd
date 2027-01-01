# SPDX-License-Identifier: GPL-3.0-or-later
extends SyntaxHighlighter
## One lexer for the editable line, completed commands and JSON receipts.
## Keep offsets in Unicode characters. Nothing here runs or rewrites input.
const C=preload("res://carbon.gd")
enum {TEXT,COMMAND,OPTION,NUMBER,STRING,LITERAL,KEY,SYMBOL,ERROR,PREFIX}
enum {SHELL,DATA,CATALOG}
static var words:RegEx
static var palette:=PackedColorArray()
static var light:=false
static var accent:=Color.TRANSPARENT
var problem:=Vector2i(-1,-1)

static func contrast(a:Color,b:Color)->float:
    var x:=a.srgb_to_linear().get_luminance()+.05
    var y:=b.srgb_to_linear().get_luminance()+.05
    return maxf(x,y)/minf(x,y)

static func ink(role:int)->Color:
    if accent!=C.BLUE or light!=C.LIGHT or palette.is_empty():
        accent=C.BLUE
        light=C.LIGHT
        var option:=Color("6635a6") if light else Color("dab6ff")
        var literal:=Color("9c3367") if light else Color("ffa3cb")
        palette=PackedColorArray([C.INK,C.PALE,option,C.TRAJECTORY,C.GOOD,literal,C.TEAL,C.MUTED,C.DANGER,C.TEAL])
        # Account for theme accents on the field and selected/hovered rows.
        for i in palette.size():
            for bg:Color in [C.FIELD,C.PANEL,C.TINT.lerp(C.PALE,.10)]:
                for pass_index in 12:
                    if contrast(palette[i],bg)>=4.5:break
                    palette[i]=palette[i].lerp(C.INK,.16)
    return palette[role]

static func role_for(word:String,first:=false,key:=false)->int:
    if first:return COMMAND
    if word.begins_with('"') or word.begins_with("'"):return KEY if key else STRING
    if word in ["{","}","[","]",":",","]:return SYMBOL
    if word in [";","|","&","<",">"]:return ERROR
    if word.is_valid_float():return NUMBER
    if word.begins_with("-") and word.substr(1).replace("-","").is_valid_ascii_identifier():return OPTION
    if word.to_lower() in ["true","false","$true","$false","null","on","off"]:return LITERAL
    return TEXT

# Packed start/role pairs keep long scrollback inexpensive. Offsets are
# independent of the palette so recolouring does not need to parse the text.
static func spans(source:String,mode:=SHELL,start:=0)->PackedInt32Array:
    if words==null:
        words=RegEx.new()
        words.compile("\"(?:\\\\.|[^\"\\\\])*\"?|'[^']*'?|[{}\\[\\],:;|&<>]|[^\\s{}\\[\\],:;|&<>\"']+")
    var marks:=PackedInt32Array()
    var first:=mode==SHELL
    var help:=false
    var prior:=-1
    for token in words.search_all(source,start):
        var value:=token.get_string()
        var after:=token.get_end()
        while after<source.length() and source[after] in [" ","\t"]:after+=1
        var key:=after<source.length() and source[after]==":"
        var role:=role_for(value,first or help,key)
        if mode==CATALOG:role=SYMBOL if value=="·" else COMMAND
        if role!=prior:
            marks.append(token.get_start())
            marks.append(role)
            prior=role
        help=first and value.to_lower()=="get-help"
        first=false
    return marks

func _get_line_syntax_highlighting(line:int)->Dictionary:
    var colors:={}
    var source:=get_text_edit().get_line(line)
    var marks:=spans(source)
    var resume:=ink(TEXT)
    for i in range(0,marks.size(),2):
        var at:=marks[i]
        var tone:=ink(marks[i+1])
        if problem.x<0 or at<problem.x or at>=problem.y:
            colors[at]={"color":tone}
        if at<problem.y:resume=tone
    if problem.x>=0 and problem.y<=source.length():
        colors[problem.x]={"color":ink(ERROR)}
        if problem.y<source.length() and not colors.has(problem.y):
            colors[problem.y]={"color":resume}
        # CodeEdit consumes the changes in insertion order.
        colors.sort()
    return colors

# Reproduce a row exactly, including spaces and newlines. A search hit can
# cross several token boundaries and must take precedence over every colour.
static func write(label:RichTextLabel,value:String,base:Color,marks:PackedInt32Array,hit:=-1,length:=0)->void:
    var pos:=0
    var index:=0
    var color:=base
    while pos<value.length():
        while index<marks.size() and marks[index]<=pos:
            color=ink(marks[index+1])
            index+=2
        if pos==hit and length>0:
            label.push_bgcolor(C.BLUE)
            label.push_color(Color.WHITE)
            label.add_text(value.substr(pos,length))
            label.pop()
            label.pop()
            pos+=length
            continue
        var end:=marks[index] if index<marks.size() else value.length()
        if hit>pos:end=mini(hit,end)
        label.push_color(color)
        label.add_text(value.substr(pos,end-pos))
        label.pop()
        pos=end
