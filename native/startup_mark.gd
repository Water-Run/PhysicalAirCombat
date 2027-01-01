# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The emblem and the name, and nothing else, while the program or the
## simulator loads. The name fills with completed steps only. A slow glint
## shows that the program is alive between two of them.
const C=preload("res://carbon.gd")
const MOTION=preload("res://motion.gd")
const GLASS=preload("res://glass.gd")
# The lockup in the launcher's header, in design pixels. Every other size
# is this one enlarged, so one can turn into the other.
const EMBLEM:=34.
const GAP:=12.
const TEXT:=23
const NAME_:="PhysicalAirCombat"
const EMPTY:=.36
var progress:=0.
var shown:=0.
# 0 leaves the desktop visible, 1 is the opaque page colour.
var ground:=1.
# Share of the way from the middle of the window to the header.
var docked:=0.
# Shared, so that the next scene carries the movement on without a jump.
static var elapsed:=0.
# With this the page below stays visible around the mark.
var lifted:=false
var filled:=false
var wipe:=ColorRect.new()
var halo:=Control.new()
var emblem:=TextureRect.new()
var word:=Control.new()
var lit:=ShaderMaterial.new()
var sheen:=ShaderMaterial.new()
var backing:=ShaderMaterial.new()
var last:=0

func _init()->void:
    mouse_filter=Control.MOUSE_FILTER_STOP
    var clear:=Shader.new()
    # Replaces what lies below instead of blending with it. Pages can be
    # prepared underneath and stay out of sight.
    clear.code="shader_type canvas_item;\nrender_mode blend_disabled,unshaded;\nuniform vec4 tone:source_color=vec4(0.);\nvoid fragment(){COLOR=vec4(tone.rgb*tone.a,tone.a);}\n"
    backing.shader=clear
    var fill:=Shader.new()
    fill.code="shader_type canvas_item;\nrender_mode unshaded;\nuniform float front=0.;\nuniform float glint=-9.;\nuniform float rest=.36;\nuniform float span=1.;\nvarying float across;\nvoid vertex(){across=VERTEX.x/span;}\nvoid fragment(){\n    float full=1.-smoothstep(front-.05,front+.05,across);\n    float pass=.34*exp(-pow((across-glint)/.09,2.));\n    COLOR.a*=max(full,min(1.,rest+pass));\n}\n"
    lit.shader=fill
    var light:=Shader.new()
    light.code="shader_type canvas_item;\nrender_mode unshaded;\nuniform float phase=-1.;\nvoid fragment(){\n    vec4 ink=texture(TEXTURE,UV);\n    float line=UV.x*.82+(1.-UV.y)*.57-phase;\n    ink.rgb+=vec3(.42,.46,.5)*exp(-pow(line/.13,2.));\n    COLOR=ink*COLOR;\n}\n"
    sheen.shader=light

func _ready()->void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    wipe.material=backing
    C.full(self,wipe)
    for item:Control in [halo,emblem,word]:
        item.mouse_filter=Control.MOUSE_FILTER_IGNORE
        add_child(item)
    emblem.texture=preload("res://aircombat.svg")
    emblem.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    emblem.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    emblem.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    emblem.material=sheen
    word.material=lit
    word.draw.connect(_name)
    halo.draw.connect(_halo)
    last=Time.get_ticks_msec()
    resized.connect(_arrange)
    if MOTION.still():shown=progress
    _back()
    _arrange()

# Real pixels per design pixel. The mark is as large on a small window as
# on a full screen, because one window replaces the other.
func _density()->float:
    return maxf(.1,get_viewport().get_final_transform().get_scale().x) if is_inside_tree() else 1.

func enlarged()->float:
    if not is_inside_tree():return 1.
    var width:=EMBLEM+GAP+C.font(1).get_string_size(NAME_,HORIZONTAL_ALIGNMENT_LEFT,-1,TEXT).x
    var density:=_density()
    if GLASS.mark_width>0.:return GLASS.mark_width/density/width
    return minf(clampf(size.x*density*.26,360.,780.)/density,size.x*.82)/width

# Real pixels from the emblem to the last letter.
func extent()->float:
    return (EMBLEM+GAP+C.font(1).get_string_size(NAME_,HORIZONTAL_ALIGNMENT_LEFT,-1,TEXT).x)*enlarged()*_density()

# The whole mark in real pixels of the window.
func area()->Rect2:
    var density:=_density()
    var lockup:=Rect2(emblem.position,Vector2(word.position.x+word.size.x-emblem.position.x,emblem.size.y))
    return Rect2((lockup.position-Vector2(24.,24.))*density,(lockup.size+Vector2(48.,48.))*density)

func _arrange()->void:
    if not is_inside_tree() or size.x<2.:return
    var large:=enlarged()
    var font:=C.font(1)
    var px:=roundi(TEXT*large)
    var extent:=font.get_string_size(NAME_,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
    var middle:=Vector2((size.x-(EMBLEM+GAP)*large-extent.x)*.5,size.y*.5)
    var scale_:=lerpf(1.,1./large,docked)
    var side:=EMBLEM*large*scale_
    # The header of the launcher: emblem at (24,11), name from x=70.
    var corner:=middle.lerp(Vector2(24.,28.),docked)
    var bank:=(1.-docked)*.045*sin(elapsed*1.9)
    emblem.size=Vector2.ONE*side
    emblem.pivot_offset=emblem.size*.5
    emblem.position=corner-Vector2(0.,side*.5)
    emblem.rotation=bank
    for item:Control in [halo,word]:
        item.size=extent*scale_
        item.position=corner+Vector2((EMBLEM+GAP)*large*scale_,-extent.y*.5*scale_)
        item.set_meta("scale",scale_)
        item.set_meta("px",px)
        item.queue_redraw()
    lit.set_shader_parameter("span",extent.x)

func _name()->void:
    var px:int=word.get_meta("px",TEXT)
    word.draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*float(word.get_meta("scale",1.)))
    word.draw_string(C.font(1),Vector2(0.,C.font(1).get_ascent(px)),NAME_,HORIZONTAL_ALIGNMENT_LEFT,-1,px,C.ON_MEDIA.lerp(C.INK,ground))

# White letters have to stay readable on a white desktop as well.
func _halo()->void:
    if ground>=1.:return
    var px:int=halo.get_meta("px",TEXT)
    halo.draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*float(halo.get_meta("scale",1.)))
    var base:=Vector2(0.,C.font(1).get_ascent(px))
    for ring in [[.42,.045],[.30,.06],[.20,.08],[.12,.12],[.06,.22]]:
        halo.draw_string_outline(C.font(1),base,NAME_,HORIZONTAL_ALIGNMENT_LEFT,-1,px,maxi(1,roundi(px*ring[0])),Color(.02,.04,.08,ring[1]*(1.-ground)))

func _process(_dt:float)->void:
    var now:=Time.get_ticks_msec()
    # A long blocked call does not count as an interval of visible motion.
    var step:=minf(float(now-last)*.001,.05)
    last=now
    elapsed+=step
    shown=lerpf(shown,progress,1.-exp(-step*7.))
    if progress>=1. and shown>.995:shown=1.
    filled=shown>=1.
    lit.set_shader_parameter("front",lerpf(-.06,1.06,shown))
    lit.set_shader_parameter("glint",-.3+1.6*fposmod(elapsed*.62,1.))
    sheen.set_shader_parameter("phase",-.4+2.6*fposmod(elapsed*.42,1.) if docked<=0. else -1.)
    _back()
    _arrange()

func _back()->void:
    wipe.visible=not lifted
    # An opaque ground can fade like any other page. Only a clear one has to
    # erase what lies below.
    if ground>=1.:
        wipe.material=null
        wipe.color=C.BASE
    else:
        wipe.material=backing
        backing.set_shader_parameter("tone",Color(C.BASE,ground))

func fade_ground(to:float,seconds:=MOTION.SHORT)->Signal:
    var from:=ground
    MOTION.run(self,&"ground",func(t:float):
        ground=lerpf(from,to,t)
        _back(),seconds)
    return get_tree().create_timer(0. if MOTION.still() else seconds+.02).timeout

func travel(to:float,seconds:=MOTION.LONG)->Signal:
    var from:=docked
    MOTION.run(self,&"travel",func(t:float):
        docked=lerpf(from,to,t)
        _arrange(),seconds)
    return get_tree().create_timer(0. if MOTION.still() else seconds+.02).timeout
