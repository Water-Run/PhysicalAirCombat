# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A page directory covers the entire atlas. Only a 3x3 window around
## the viewer is decoded, including empty ocean pages at the atlas rim.
static func read(path:String,tag:String,start:Vector2i,low:bool)->Image:
    var stream:=FileAccess.open(path,FileAccess.READ)
    if stream==null or stream.get_buffer(4).get_string_from_ascii()!=tag:return null
    var left:=stream.get_16()
    var bottom:=stream.get_16()
    var width:=stream.get_16()
    var height:=stream.get_16()
    var division:=stream.get_16()
    var size:=stream.get_16()
    var channels:=stream.get_32()
    # The original and extended archives use the same 3×3 camera
    # window, regardless of how many whole-degree rows surround it.
    if left not in [113,115] or left+width!=125 or bottom!=21 or height!=8:return null
    if division<1 or division>16 or size<8 or size>3072 or channels not in [1,2,4]:return null
    var columns:=width*division
    var rows:=height*division
    var count:=columns*rows
    var bytes:=stream.get_buffer((count+1)*4)
    if bytes.size()!=(count+1)*4:return null
    var offsets:=bytes.to_int32_array()
    if offsets[0]!=stream.get_position() or offsets[count]!=stream.get_length():return null
    var edge:=size/2 if low else size
    var format:=Image.FORMAT_R8 if channels==1 else Image.FORMAT_RGBA8 if channels==4 else Image.FORMAT_RG8
    var mosaic:=Image.create_empty(3*edge,3*edge,false,format)
    # Transparent white stores 255 in the non-alpha channels. An absent
    # page means no mapped feature in any of R8, RG8 or RGBA8.
    mosaic.fill(Color(0.,0.,0.,0.))
    for j in 3:
        var y:=start.y+j-bottom*division
        if y<0 or y>=rows:continue
        for i in 3:
            var x:=start.x+i-left*division
            if x<0 or x>=columns:continue
            var key:=y*columns+x
            var a:=offsets[key]
            var b:=offsets[key+1]
            if a==b:continue
            if a<offsets[0] or a>b or b>offsets[count]:return null
            stream.seek(a)
            var raw:=stream.get_buffer(b-a).decompress(size*size*channels,FileAccess.COMPRESSION_DEFLATE)
            if raw.size()!=size*size*channels:return null
            var image:=Image.create_from_data(size,size,false,format,raw)
            if low:image.resize(edge,edge,Image.INTERPOLATE_BILINEAR)
            mosaic.blit_rect(image,Rect2i(0,0,edge,edge),Vector2i(i*edge,(2-j)*edge))
    mosaic.generate_mipmaps()
    return mosaic
