# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Full-resolution WT02 contact columns for the same 3 x 3 eighth-degree
## window as the street mask. Read only intersecting rows. A blank strip
## at an atlas edge is dry here; sea level is a separate terrain signal.
const COLUMNS:=61440
const ROWS:=49152
const RATE:=6144
const EDGE:=RATE/8
const WIDTH:=EDGE*3
const HEADER:=36
const TABLE_END:=HEADER+4*(ROWS+1)

static func read(path:String,tile:Vector2i)->Image:
    var stream:=FileAccess.open(path,FileAccess.READ)
    if stream==null or stream.get_buffer(4).get_string_from_ascii()!="WT02":return null
    if stream.get_32()!=COLUMNS or stream.get_32()!=ROWS:return null
    if stream.get_double()!=115. or stream.get_double()!=29. or stream.get_double()!=float(RATE):return null
    var x0:=(tile.x-115*8)*EDGE
    var y0:=(29*8-tile.y-3)*EDGE
    var top:=maxi(0,y0)
    var end:=mini(ROWS,y0+WIDTH)
    var img:=Image.create_empty(WIDTH,WIDTH,false,Image.FORMAT_R8)
    img.fill(Color.BLACK)
    if top>=end or x0>=COLUMNS or x0+WIDTH<=0:return img
    stream.seek(HEADER+4*top)
    var index:=stream.get_buffer((end-top+1)*4).to_int32_array()
    if index.size()!=end-top+1:return null
    var first:=index[0]
    var last:=index[-1]
    if first<0 or first%2 or last<first or TABLE_END+last*2>stream.get_length():return null
    if last-first>COLUMNS*(end-top):return null
    stream.seek(TABLE_END+first*2)
    var spans:=stream.get_buffer((last-first)*2)
    if spans.size()!=(last-first)*2:return null
    for j in end-top:
        var begin_:int=index[j]-first
        var end_:int=index[j+1]-first
        if end_<begin_ or end_%2 or end_>last-first:return null
        # Find the first half-open run ending strictly to the east of x0.
        var left:=begin_/2
        var right:=end_/2
        while left<right:
            var mid:=(left+right)/2
            if spans.decode_u16(mid*4+2)<=x0:left=mid+1
            else:right=mid
        for i in range(left*4,end_*2,4):
            var a:=spans.decode_u16(i)
            if a>=x0+WIDTH:break
            var b:=spans.decode_u16(i+2)
            if a>=b or b>COLUMNS:return null
            var l:=maxi(0,a-x0)
            var r:=mini(WIDTH,b-x0)
            if r>l:img.fill_rect(Rect2i(l,top+j-y0,r-l,1),Color.WHITE)
    return img
