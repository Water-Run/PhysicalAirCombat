# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Full-resolution WT02/WT03 contact columns for the same 3 x 3 eighth-degree
## window as the street mask. Read only intersecting rows. A blank strip
## at an atlas edge is dry here; sea level is a separate terrain signal.
const RATE:=6144
const EDGE:=RATE/8
const WIDTH:=EDGE*3
const HEADER:=36

static func read(path:String,tile:Vector2i)->Image:
    var stream:=FileAccess.open(path,FileAccess.READ)
    if stream==null:return null
    var tag:=stream.get_buffer(4).get_string_from_ascii()
    if tag not in ["WT02","WT03"]:return null
    var wide:=tag=="WT03"
    var stride:=4 if wide else 2
    var columns:=stream.get_32()
    var rows:=stream.get_32()
    var west:=roundi(stream.get_double())
    var north:=roundi(stream.get_double())
    if stream.get_double()!=float(RATE) or columns<RATE or columns%RATE or rows<RATE or rows%RATE:return null
    if columns>24*RATE or rows>16*RATE:return null
    var table_end:=HEADER+4*(rows+1)
    var x0:=(tile.x-west*8)*EDGE
    var y0:=(north*8-tile.y-3)*EDGE
    var top:=maxi(0,y0)
    var end:=mini(rows,y0+WIDTH)
    var img:=Image.create_empty(WIDTH,WIDTH,false,Image.FORMAT_R8)
    img.fill(Color.BLACK)
    if top>=end or x0>=columns or x0+WIDTH<=0:return img
    stream.seek(HEADER+4*top)
    var index:=stream.get_buffer((end-top+1)*4).to_int32_array()
    if index.size()!=end-top+1:return null
    var first:=index[0]
    var last:=index[-1]
    if first<0 or first%2 or last<first or table_end+last*stride>stream.get_length():return null
    if last-first>columns*(end-top):return null
    stream.seek(table_end+first*stride)
    var spans:=stream.get_buffer((last-first)*stride)
    if spans.size()!=(last-first)*stride:return null
    for j in end-top:
        var begin_:int=index[j]-first
        var end_:int=index[j+1]-first
        if end_<begin_ or end_%2 or end_>last-first:return null
        # Find the first half-open run ending strictly to the east of x0.
        var left:=begin_/2
        var right:=end_/2
        while left<right:
            var mid:=(left+right)/2
            var at:=(mid*2+1)*stride
            var limit:=spans.decode_u32(at) if wide else spans.decode_u16(at)
            if limit<=x0:left=mid+1
            else:right=mid
        for i in range(left*2*stride,end_*stride,2*stride):
            var a:=spans.decode_u32(i) if wide else spans.decode_u16(i)
            if a>=x0+WIDTH:break
            var b:=spans.decode_u32(i+4) if wide else spans.decode_u16(i+2)
            if a>=b or b>columns:return null
            var l:=maxi(0,a-x0)
            var r:=mini(WIDTH,b-x0)
            if r>l:img.fill_rect(Rect2i(l,top+j-y0,r-l,1),Color.WHITE)
    return img
