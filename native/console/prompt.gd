# SPDX-License-Identifier: GPL-3.0-or-later
extends CodeEdit
## One editable shell line. Keep IME, clipboard, selection and caret in
## the same text control as its syntax spans.
const C=preload("res://carbon.gd")
var caret_column:int:
    set(v):set_caret_column(v)
    get:return get_caret_column()

class Syntax extends SyntaxHighlighter:
    var words:=RegEx.new()
    var first:=0
    var last:=0

    func _init()->void:
        words.compile("\"(?:\\\\.|[^\"\\\\])*\"?|'[^']*'?|-[A-Za-z_][A-Za-z_0-9]*|[+-]?[0-9]+(?:\\.[0-9]*)?|[{}\\[\\],:]|[^\\s{}\\[\\],:]+")
    func _get_line_syntax_highlighting(line:int)->Dictionary:
        var spans:={}
        var source:=get_text_edit().get_line(line)
        for token in words.search_all(source):
            var value:=token.get_string()
            var color:=C.INK
            if spans.is_empty():color=C.PALE
            elif value.begins_with('"') or value.begins_with("'"):color=C.GOOD
            elif value.is_valid_float():color=C.TRAJECTORY
            elif value.begins_with("-"):color=C.contrast(Color("d4aaff"))
            elif value.to_lower() in ["true","false","$true","$false","null"]:color=C.TEAL
            elif value in ["{","}","[","]",":",","]:color=C.MUTED
            spans[token.get_start()]={"color":color}
        if first>=0 and last>first and last<=source.length():
            spans[first]={"color":C.TEAL}
            if last<source.length() and not spans.has(last):spans[last]={"color":C.INK}
        return spans

func _init()->void:
    syntax_highlighter=Syntax.new()
    auto_brace_completion_enabled=false
    code_completion_enabled=false
    gutters_draw_line_numbers=false
    draw_tabs=false
    wrap_mode=TextEdit.LINE_WRAPPING_NONE
    add_theme_font_override("font",C.font(2))
    add_theme_font_size_override("font_size",18)
    add_theme_color_override("caret_color",C.INK)
    add_theme_color_override("background_color",Color.TRANSPARENT)
    # CodeEdit still reserves a vertical scrollbar when its normal font
    # and highlight style exceed the one-line viewport by a pixel.
    scroll_fit_content_height=false
    get_v_scroll_bar().modulate.a=0.
    get_v_scroll_bar().mouse_filter=Control.MOUSE_FILTER_IGNORE
    mouse_force_pass_scroll_events=false
    text_changed.connect(_normalize)

func _normalize()->void:
    if get_line_count()==1 and text.length()<=8192:return
    var position:=get_caret_column()
    var content:=text.replace("\n"," ").replace("\r"," ").left(8192)
    text=content
    set_caret_column(mini(content.length(),position) if position>0 else content.length())

# Preview belongs to the rendering pass only. It is never part of text,
# clipboard, undo, history or the string sent to the command dispatcher.
var suggestion:=""
var matched:=""

func preview(prefix:String,candidate:String)->void:
    var valid:=candidate.to_lower().begins_with(prefix.to_lower())
    matched=prefix if valid else ""
    suggestion=candidate.substr(prefix.length()) if valid else ""
    var syntax:=syntax_highlighter as Syntax
    syntax.first=caret_column-matched.length()
    syntax.last=caret_column
    syntax.clear_highlighting_cache()
    queue_redraw()

func _draw()->void:
    if suggestion.is_empty() or not has_focus() or has_selection() or has_ime_text():return
    if get_caret_count()!=1 or get_line_count()!=1 or caret_column!=text.length():return
    var box:=get_rect_at_line_column(0,caret_column)
    if box.position.x<0 or box.size.y<1:return
    var font:=get_theme_font("font")
    var px:=get_theme_font_size("font_size")
    var x:=get_caret_draw_pos().x+2.
    var available:=size.x-x-12.
    if available<4.:return
    var y:=float(box.position.y)+.5*(box.size.y-font.get_height(px))+font.get_ascent(px)
    draw_string(font,Vector2(x,roundf(y)),suggestion,HORIZONTAL_ALIGNMENT_LEFT,available,px,Color(C.MUTED,.63))
