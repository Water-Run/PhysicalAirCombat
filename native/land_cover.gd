# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## LC01 contains normalized coverage, not palette indices. Filtering and
## mipmaps preserve the fraction of a footprint occupied by each surface.
const EDGE:=750
const GEO=preload("res://geo.gd")

static func read(root:String,origin:Vector2i,compact:bool)->Image:
    var path:=root+"/surface/landcover.bin"
    if not FileAccess.file_exists(path):return null
    var data:=FileAccess.open(path,FileAccess.READ)
    if data==null or data.get_buffer(4).get_string_from_ascii()!="LC01":return null
    if data.get_16()!=EDGE:return null
    var west:=data.get_16()
    var south:=data.get_16()
    var cells:=data.get_16()
    # The directory lists whole rows from the south-west cell of the atlas.
    var grid:Rect2i=GEO.atlas_cells(root)
    var columns:=grid.end.x-west
    if south!=grid.position.y or columns<1 or cells!=columns*grid.size.y:return null
    var edge:=375 if compact else EDGE
    var atlas:=Image.create_empty(edge*3,edge*3,false,Image.FORMAT_RGBA8)
    atlas.fill(Color(0.,1.,.376,0.))
    for y in 3:
        for x in 3:
            var tile:=origin+Vector2i(x-west,y-south)
            if tile.x<0 or tile.x>=columns or tile.y<0 or tile.y>=grid.size.y:continue
            data.seek(12+8*(tile.x+tile.y*columns))
            var offset:=data.get_32()
            var n:=data.get_32()
            if offset<12+8*cells or n<1 or n>EDGE*EDGE*5 or offset+n>data.get_length():return null
            data.seek(offset)
            var bytes:=data.get_buffer(n).decompress(EDGE*EDGE*4,FileAccess.COMPRESSION_DEFLATE)
            if bytes.size()!=EDGE*EDGE*4:return null
            var layer:=Image.create_from_data(EDGE,EDGE,false,Image.FORMAT_RGBA8,bytes)
            if compact:layer.shrink_x2()
            atlas.blit_rect(layer,Rect2i(0,0,edge,edge),Vector2i(x,2-y)*edge)
    atlas.generate_mipmaps()
    return atlas
