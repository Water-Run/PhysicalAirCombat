# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Small pieces shared by the launcher's pages.
const C=preload("res://carbon.gd")
static var outlines:Dictionary={}

# Carbon sets the label at the left edge and the symbol at the right. With
# no width given the button is only as wide as its content.
static func action(parent:Control,text:String,x:float,y:float,w:float,h:float,fn:Callable,kind:String,symbol:String,px:=17)->Button:
    if w<=0.:w=natural(text,px)
    var b:=C.button(parent,text,x,y,w,h,fn,kind,symbol,px)
    b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    return b

static func natural(text:String,px:int)->float:
    return ceilf(C.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+58.

# One device pixel. A design pixel can vanish when the window is small.
static func hair(item:CanvasItem)->float:
    return maxf(1.,1./maxf(.1,item.get_viewport().get_final_transform().get_scale().y)) if item.is_inside_tree() else 1.

# The plan drawing of an aircraft, reduced to about the size it is shown
# at. The stored picture is many times larger and would shimmer.
static func outline(row:Dictionary,widest:int)->Texture2D:
    if row.kind!="aircraft" or row.problem=="unsafe":return null
    var path:String=row.folder+"/"+row.manifest.roles.plan
    var key:="%s %s %d"%[path,row.version,widest]
    if outlines.has(key):return outlines[key]
    if not ResourceLoader.exists(path):return null
    var image:Image=(load(path) as Texture2D).get_image()
    if image.is_compressed():image.decompress()
    image.convert(Image.FORMAT_RGBA8)
    image.clear_mipmaps()
    while image.get_width()>widest:image.resize(image.get_width()/2,maxi(1,image.get_height()/2),Image.INTERPOLATE_BILINEAR)
    image.generate_mipmaps()
    outlines[key]=ImageTexture.create_from_image(image)
    return outlines[key]
