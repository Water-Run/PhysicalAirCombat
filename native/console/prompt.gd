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

    func _init()->void:
        words.compile("\"(?:\\\\.|[^\"\\\\])*\"?|'[^']*'?|-[A-Za-z_][A-Za-z_0-9]*|[+-]?[0-9]+(?:\\.[0-9]*)?|[{}\\[\\],:]|[^\\s{}\\[\\],:]+")
    func _get_line_syntax_highlighting(line:int)->Dictionary:
        var spans:={}
        var source:=get_text_edit().get_line(line)
        for token in words.search_all(source):
            var value:=token.get_string()
            var color:=Color("e3eaf4")
            if spans.is_empty():color=Color("7fb7ff")
            elif value.begins_with('"') or value.begins_with("'"):color=Color("82ddbb")
            elif value.is_valid_float():color=Color("ffc58a")
            elif value.begins_with("-"):color=Color("d4aaff")
            elif value.to_lower() in ["true","false","$true","$false","null"]:color=Color("58d5ec")
            elif value in ["{","}","[","]",":",","]:color=Color("9cb4ca")
            spans[token.get_start()]={"color":color}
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
    scroll_fit_content_height=false
    text_changed.connect(_normalize)

func _normalize()->void:
    if get_line_count()==1 and text.length()<=8192:return
    var position:=get_caret_column()
    var content:=text.replace("\n"," ").replace("\r"," ").left(8192)
    text=content
    set_caret_column(mini(content.length(),position) if position>0 else content.length())
