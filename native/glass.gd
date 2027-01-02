# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The main window while the program loads: no frame and no background, so
## that only what is drawn can be seen on the desktop. Everything else uses
## an ordinary opaque window. Desktop builds start with a clear window, see
## the *.desktop entries in project.godot.
##
## A clear window is never maximised and never lets clicks through in part.
## On Windows either of the two cuts it to a region, a borderless window does
## not really become maximised, and without a task bar it turns into a full
## screen one that stays so when the frame is back. Instead it is as
## large as the page while that fades, and no larger than the mark while
## something loads, so that the rest of the desktop stays usable.
const SIZE:=Vector2i(1440,810)
const LEAST:=Vector2i(720,400)
# Real pixels across the mark on a clear window. 0 lets the window decide.
static var mark_width:=0.

static func available()->bool:
    return not OS.has_feature("mobile") and DisplayServer.get_name()!="headless" and DisplayServer.is_window_transparency_available()

static func _usable(window:Window)->Rect2i:
    return DisplayServer.screen_get_usable_rect(window.current_screen)

# A window without a frame that covers the screen exactly counts as maximised
# or full screen, and then can neither be moved nor made smaller. One row of
# pixels less and it stays an ordinary window.
static func _page(window:Window)->Rect2i:
    var screen:=_usable(window)
    return Rect2i(screen.position,screen.size-Vector2i(0,1))

# Pixels per design pixel that the desktop asks for, 2 at 200 %.
static func desktop_scale(screen:int)->float:
    var scale:=DisplayServer.screen_get_dpi(screen)/96. if OS.get_name()=="Windows" else DisplayServer.screen_get_scale(screen)
    return clampf(scale,1.,4.)

# A middling window for this desktop, 16 by 9: SIZE at the scale of the desktop,
# at least three fifths of a large screen, and never more than nine tenths of
# the space that the task bar leaves.
static func middling(usable:Vector2i,scale:float)->Vector2i:
    var wide:=maxf(SIZE.x*scale,.6*usable.x)
    wide=minf(wide,minf(.9*usable.x,.9*usable.y*SIZE.x/SIZE.y))
    return Vector2i(roundi(wide),roundi(wide*SIZE.y/SIZE.x))

static func _place(window:Window,rect:Rect2i)->void:
    if window.size!=rect.size:window.size=rect.size
    if window.position!=rect.position:window.position=rect.position

static func clear(window:Window)->void:
    if not available() or window.borderless and window.transparent and window.transparent_bg:return
    var whole:=window.mode!=Window.MODE_WINDOWED
    if whole:window.mode=Window.MODE_WINDOWED
    window.min_size=Vector2i.ZERO
    if not window.borderless:window.borderless=true
    window.transparent=true
    window.transparent_bg=true
    if whole:_place(window,_page(window))

static func centre(window:Window)->void:
    var screen:=_usable(window)
    var extent:=middling(screen.size,desktop_scale(window.current_screen))
    _place(window,Rect2i(screen.position+(screen.size-extent)/2,extent))

# As large as the page that is about to appear.
static func spread(window:Window,whole:=true)->void:
    if not window.transparent:return
    var screen:=_page(window)
    var extent:=screen.size if whole else middling(_usable(window).size,desktop_scale(window.current_screen))
    _place(window,Rect2i(screen.position+(screen.size-extent)/2,extent))

# Down to the mark, which stays where it is and as large as it is.
static func gather(window:Window,mark:Rect2,width:float)->void:
    if not window.transparent or not mark.has_area():return
    mark_width=width
    _place(window,Rect2i(window.position+Vector2i(mark.position.round()),Vector2i(mark.size.round())))

# Adds the frame. A window that fills the screen is maximised only now, and
# goes back to a middling size from there, not to one as large as the screen.
static func solid(window:Window,whole:=false)->void:
    if OS.has_feature("mobile") or DisplayServer.get_name()=="headless":return
    # Loading can also end early, with the window still around the mark.
    if mark_width>0.:spread(window,whole)
    window.transparent_bg=false
    window.transparent=false
    window.min_size=LEAST
    mark_width=0.
    if OS.get_name()=="Windows" and not window.has_meta("mended"):
        window.set_meta("mended",true)
        window.focus_entered.connect(mend.bind(window),CONNECT_DEFERRED)
    if window.borderless:
        # The frame goes around the drawing area, which keeps its size.
        var extent:=window.size
        window.borderless=false
        if not whole:window.size=extent
    if not whole:return
    window.mode=Window.MODE_MAXIMIZED
    var screen:=_usable(window)
    var extent:=middling(screen.size,desktop_scale(window.current_screen))
    _frame("set_normal",[Rect2i(screen.position+(screen.size-extent)/2,extent)])

# Full screen and back to what was there before, maximised or not.
static func turn_full(window:Window)->void:
    if window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
        window.mode=window.get_meta("before_full",Window.MODE_WINDOWED)
        mend.call_deferred(window)
        return
    window.set_meta("before_full",Window.MODE_MAXIMIZED if window.mode==Window.MODE_MAXIMIZED else Window.MODE_WINDOWED)
    window.mode=Window.MODE_FULLSCREEN

static func _frame(what:String,more:=[])->Variant:
    if OS.get_name()!="Windows" or not ClassDB.class_exists("WindowFrame"):return -1
    return ClassDB.class_call_static.callv(["WindowFrame",what,DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)]+more)

# Windows 11 once left the framed window of 2027.01.01.1 with the old title
# bar. What led to it has not been found, so the state itself is looked at.
static func mend(window:Window)->void:
    if window.borderless or window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN,Window.MODE_MINIMIZED]:return
    if _frame("drawn")!=0:return
    print("Window frame renewed, drawn ",_frame("renew"))
