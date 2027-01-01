# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## How far the picture jumps where a scenery layer changes its level of detail
## or is switched off. The camera stands still. One switching distance at a time
## is shortened by six per cent, so the pages in that band change over as they
## do in flight, and the two pictures are compared. A layer that has faded out
## before its limit changes nothing.
##   godot --path native -s res://tests/layer_edges.gd -- 2 <label> [site...]
## Writes build/pictures/<label>.jsonl and the pairs with the largest change.
## Latitude, longitude, height of the camera, course.
const SITES:={
    "fuzhou":[25.985,119.250,900.,55.],
    "xiamen":[24.435,118.020,900.,45.],
    "taipei":[25.090,121.440,1200.,135.],
    "fuzhou-low":[26.020,119.225,220.,75.],
    "taipei-high":[24.930,121.330,4200.,40.],
}
## Share of a switching distance that the band covers.
const BAND:=.06
var log_file:FileAccess

## Every switching distance of a layer, with the pages that begin or end there.
## Layers that a script switches off are listed under "limit", by their pages.
func _groups()->Dictionary:
    var out:={}
    for child in city.get_children():
        var script:Script=child.get_script()
        var label:String=script.resource_path.get_file().get_basename() if script!=null else String(child.name)
        _gather(child,label,out)
    for child in land.get_children():
        var script:Script=child.get_script()
        if script!=null and script.resource_path.ends_with("woodland.gd"):_gather(child,"woodland",out)
    return out

func _gather(node:Node,label:String,out:Dictionary)->void:
    if node is Node3D and not node.visible:return
    if node is GeometryInstance3D:
        var name_:=label
        if label=="district":name_=String(node.name).get_slice("_",0).rstrip("0123456789")
        var from:float=node.visibility_range_begin
        var to:float=node.visibility_range_end
        for limit in [from,to]:
            if limit>0.:out.get_or_add("%s %.1f km"%[name_,limit*.001],[]).append(node)
        if to<=0.:
            var box:AABB=node.global_transform*node.get_aabb()
            if _seen(box):out.get_or_add(name_+" limit",[]).append([box.get_center().length(),node])
    for child in node.get_children():_gather(child,label,out)

## Shortens one switching distance. Returns what puts it back, and the band.
func _shorten(key:String,pages:Array)->Dictionary:
    if key.ends_with(" limit"):
        var far:=0.
        for p in pages:far=maxf(far,p[0])
        var hidden:=pages.filter(func(p):return p[0]>=far*(1.-BAND))
        for p in hidden:p[1].visible=false
        return {"count":hidden.size(),"to":far,"undo":func():
            for p in hidden:p[1].visible=true}
    var limit:=float(key.get_slice(" ",key.get_slice_count(" ")-2))*1000.
    var changed:=[]
    var band:=0
    for node in pages:
        var d:float=(node.global_transform*node.get_aabb()).get_center().length()
        if d>limit*(1.-BAND) and d<limit:band+=1
        for side in ["visibility_range_begin","visibility_range_end"]:
            var value:float=node.get(side)
            if absf(value-limit)<51.:
                changed.append([node,side,value])
                node.set(side,value*(1.-BAND))
    return {"count":band,"to":limit,"undo":func():
        for c in changed:c[0].set(c[1],c[2])}

func _seen(box:AABB)->bool:
    for plane in camera.get_frustum():
        if plane.is_point_over(box.get_support(-plane.normal)):return false
    return true

func _settle(at:Array)->bool:
    for i in 900:
        geo.set_origin(at)
        air.sync(geo,15.)
        land.sync(geo,0.,air.parameters)
        city.sync(geo,air.parameters)
        port.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        if i>40 and land.worker==null and land.street_worker==null and city.landmarks.settled and city.index_tasks.is_empty() and \
                city.indexes.is_empty() and city.loader.queue.is_empty() and city.arriving()==0:return true
    return false

func _picture()->Image:
    for i in 3:await RenderingServer.frame_post_draw
    var shot:=scene.get_texture().get_image()
    shot.convert(Image.FORMAT_RGBF)
    return shot

## Cells of 4 x 4 pixels: share that changed by more than two steps of 255,
## mean and largest change of brightness in them, and the mean colour change.
func _compare(a:Image,b:Image)->Dictionary:
    var p:=a.duplicate() as Image
    var q:=b.duplicate() as Image
    for i in 2:
        p.shrink_x2()
        q.shrink_x2()
    var u:=p.get_data().to_float32_array()
    var v:=q.get_data().to_float32_array()
    var n:=0
    var sum:=0.
    var signed:=0.
    var top:=0.
    var tint:=Vector3.ZERO
    var first:=u.size()
    var last:=0
    for i in range(0,u.size(),3):
        var c:=Vector3(v[i]-u[i],v[i+1]-u[i+1],v[i+2]-u[i+2])
        var d:=c.dot(Vector3(.2126,.7152,.0722))
        if absf(d)<=.0079:continue
        n+=1
        sum+=absf(d)
        signed+=d
        tint+=c
        top=maxf(top,absf(d))
        first=mini(first,i)
        last=maxi(last,i)
    var width:=p.get_width()*3
    return {"share":snappedf(3.*n/u.size(),.00001),"mean":snappedf(sum/maxi(1,n),.0001),"bias":snappedf(signed/maxi(1,n),.0001),
        "max":snappedf(top,.0001),"tint":[snappedf(tint.x/maxi(1,n),.0001),snappedf(tint.y/maxi(1,n),.0001),snappedf(tint.z/maxi(1,n),.0001)],
        "rows":[first/width*4,last/width*4]}

func _save(shot:Image,name_:String)->void:
    var out:=shot.duplicate() as Image
    out.convert(Image.FORMAT_RGB8)
    out.save_jpg(base+name_+".jpg",.94)

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var label:String="edges" if cli.size()<2 else cli[1]
    var chosen:=cli.slice(2) if cli.size()>2 else PackedStringArray(SITES.keys())
    scene.use_taa=false
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    log_file=FileAccess.open(base+label+".jsonl",FileAccess.WRITE)
    camera.position=Vector3.ZERO
    camera.fov=46.
    for hour in [14.3,21.]:
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":hour,"wind_east":0.,"wind_north":0.})
        for key in chosen:
            var s:Array=SITES[key]
            var at:=[s[0],s[1],s[2]]
            camera.rotation_degrees=Vector3(-9.,-s[3],0.)
            if not await _settle(at):push_error("Scenery never settled at "+key)
            var whole:=await _picture()
            var again:=await _picture()
            var stem:="%s-%s-%s"%[label,key,"day" if hour<18. else "night"]
            _save(whole,stem)
            var still:=_compare(whole,again)
            log_file.store_line(JSON.stringify({"site":key,"hour":hour,"layer":"(nothing hidden)","change":still}))
            var groups:=_groups()
            for name_ in groups:
                var pages:Array=groups[name_]
                var step:=_shorten(name_,pages)
                var part:=await _picture()
                step.undo.call()
                var change:=_compare(whole,part)
                log_file.store_line(JSON.stringify({"site":key,"hour":hour,"layer":name_,"pages":pages.size(),"ring":step.count,
                    "from":snappedf(step.to*(1.-BAND),1.),"to":snappedf(step.to,1.),"change":change}))
                if change.share*change.mean>.00001:_save(part,stem+"-without-"+name_.replace(" ","").replace(".","_"))
            var restored:=_compare(whole,await _picture())
            if restored.share>still.share+.0001:push_error("A layer was not put back at "+key)
            print("%s %s hour %.1f: %d layers"%[label,key,hour,groups.size()])
    log_file.close()
    quit()
