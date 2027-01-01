# SPDX-License-Identifier: GPL-3.0-or-later
extends CodeEdit
## One editable shell line. Keep IME, clipboard, selection and caret in
## the same text control as its syntax spans.
const C=preload("res://carbon.gd")
const Syntax=preload("res://console/syntax.gd")
const MOTION=preload("res://motion.gd")
var caret_column:int:
    set(v):set_caret_column(v)
    get:return get_caret_column()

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
var accepted:=Vector2i.ZERO
var accept_phase:=1.
var ghost_phase:=1.
var response_phase:=1.
var response_color:=Color.TRANSPARENT

func show_problem(span:Vector2i)->void:
    var syntax:=syntax_highlighter as Syntax
    if syntax.problem==span:return
    syntax.problem=span
    recolor()

func recolor()->void:
    syntax_highlighter.clear_highlighting_cache()
    syntax_highlighter.emit_changed()
    queue_redraw()

func preview(prefix:String,candidate:String)->void:
    var old:=matched+suggestion
    var valid:=candidate.to_lower().begins_with(prefix.to_lower())
    matched=prefix if valid else ""
    suggestion=candidate.substr(prefix.length()) if valid else ""
    if old.nocasecmp_to(candidate)!=0 and is_visible_in_tree():
        MOTION.stop(self,&"ghost")
        ghost_phase=1.
        if not suggestion.is_empty() and not MOTION.still():
            ghost_phase=0.
            MOTION.run(self,&"ghost",func(t:float):
                ghost_phase=t
                queue_redraw(),MOTION.QUICK,MOTION.ENTRANCE)
    MOTION.stop(self,&"accept")
    accept_phase=1.
    queue_redraw()

func acknowledge(first:int,last:int)->void:
    if MOTION.still() or not is_visible_in_tree():return
    accepted=Vector2i(first,last)
    accept_phase=0.
    MOTION.run(self,&"accept",func(t:float):
        accept_phase=t
        queue_redraw(),MOTION.LONG)

func feedback(ink:Color)->void:
    response_color=ink
    MOTION.stop(self,&"receipt")
    response_phase=1.
    if ink.a>0. and is_visible_in_tree() and not MOTION.still():
        response_phase=0.
        MOTION.run(self,&"receipt",func(t:float):
            response_phase=t
            queue_redraw(),MOTION.MEDIUM)
    queue_redraw()

func settle()->void:
    for key in [&"ghost",&"accept",&"receipt"]:MOTION.stop(self,key)
    ghost_phase=1.
    accept_phase=1.
    response_phase=1.
    queue_redraw()

func _draw()->void:
    if response_color.a>0.:
        var bottom:=size.y-3.
        draw_rect(Rect2(0.,bottom,size.x,3.),Color(response_color,.5))
        draw_rect(Rect2(0.,bottom,size.x*response_phase,3.),response_color)
    if not has_focus() or has_selection() or has_ime_text():return
    if get_caret_count()!=1 or get_line_count()!=1:return
    var span:Vector2i=(syntax_highlighter as Syntax).problem
    if span.x>=0 and span.y>span.x and span.y<=text.length():
        # CodeEdit returns the glyph before the requested caret boundary.
        var begin:=get_rect_at_line_column(0,span.x+1)
        var finish:=get_rect_at_line_column(0,span.y)
        if finish.end.x>0 and finish.end.x>begin.position.x:
            var x0:=maxf(begin.position.x,2.)
            draw_rect(Rect2(x0,size.y-8.,finish.end.x-x0,2.),C.DANGER)
    if accept_phase<1. and accepted.y==caret_column:
        # Use the actual glyph bounds, including horizontal scrolling.
        var begin:=get_rect_at_line_column(0,accepted.x+1)
        var left:=maxf(2.,begin.position.x)
        var end:=minf(get_caret_draw_pos().x,size.x-2.)
        if end>left:
            draw_rect(Rect2(left,4.,end-left,size.y-8.),Color(C.PALE,.16*(1.-accept_phase)))
            draw_rect(Rect2(left,size.y-6.,(end-left)*accept_phase,2.),Color(C.PALE,1.-accept_phase))
    if suggestion.is_empty() or caret_column!=text.length():return
    var box:=get_rect_at_line_column(0,caret_column)
    if box.position.x<0 or box.size.y<1:return
    var font:=get_theme_font("font")
    var px:=get_theme_font_size("font_size")
    var x:=get_caret_draw_pos().x+2.
    var available:=size.x-x-12.
    if available<4.:return
    var y:=float(box.position.y)+.5*(box.size.y-font.get_height(px))+font.get_ascent(px)
    draw_string(font,Vector2(x,roundf(y)),suggestion,HORIZONTAL_ALIGNMENT_LEFT,available,px,Color(C.MUTED,lerpf(.5,.78,ghost_phase)))
