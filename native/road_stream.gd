# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A bounded CPU-only pipeline shared by the visible districts. Workers
## own their input stream, their packed arrays and the mesh made from them.
## Only the scene thread touches a node.
const BYTE_LIMIT:=24*1024*1024
var queue:Array[Dictionary]=[]
var reserved:=0
var concurrency:=clampi(OS.get_processor_count()/2,2,10)
var submitted:=0
var installed:=0
var cancelled:=0
var peak_bytes:=0
# Estimate the cost of uploading one MiB from recent frames. A single
# large mesh is never starved. The estimate only limits additional pages.
var upload_us_per_mib:=1450.
var failures:=0

class Packet extends RefCounted:
    var path:String
    var spec:Dictionary
    var covers:Array
    var mesh:ArrayMesh

    # Packing the vertices of a large page takes the processor for several
    # milliseconds, so the mesh is complete when it reaches the scene thread.
    func decode()->void:
        var file:=FileAccess.open(path,FileAccess.READ)
        if file!=null:mesh=build(unpack(file,spec,covers))

    static func build(arrays:Array)->ArrayMesh:
        if arrays.is_empty():return null
        var geometry:=ArrayMesh.new()
        if not arrays[Mesh.ARRAY_INDEX].is_empty():
            geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        return geometry

    static func unpack(file:FileAccess,desc:Dictionary,covers:Array)->Array:
        file.seek(desc.offset)
        var payload:=page(file.get_buffer(desc.encoded),desc)
        if payload.size()!=desc.size:
            return []
        var nv:int=desc.vertices
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=_data_block(payload,0,PackedVector3Array(),nv,12)
        arrays[Mesh.ARRAY_NORMAL]=_data_block(payload,nv*12,PackedVector3Array(),nv,12)
        arrays[Mesh.ARRAY_TEX_UV]=_data_block(payload,nv*24,PackedVector2Array(),nv,8)
        arrays[Mesh.ARRAY_TEX_UV2]=_data_block(payload,nv*32,PackedVector2Array(),nv,8)
        arrays[Mesh.ARRAY_INDEX]=payload.slice(nv*40).to_int32_array()
        # A large station shell should leave its rail approaches open. Match
        # measured faces by the per-building seed within the source tile.
        if not covers.is_empty():
            var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
            var flags:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV2]
            for canopy in covers:
                var where_:=Vector2(canopy[3]+.5,canopy[4]+.5)*2000.
                if not where_.is_equal_approx(desc.point):continue
                for i in points.size():
                    if absf(flags[i].y-canopy[1])>.00000003:continue
                    var top:bool=arrays[Mesh.ARRAY_NORMAL][i].y>.5 or arrays[Mesh.ARRAY_TEX_UV][i].y>0.
                    points[i].y=float(canopy[2])-(0. if top else 1.35)
                    flags[i].x=3.
            arrays[Mesh.ARRAY_VERTEX]=points
            arrays[Mesh.ARRAY_TEX_UV2]=flags
        if desc.has("omit"):
            # Mesh triangle ranges are prepared from building seeds at cook
            # time. Keep the original page and all unrelated vertices intact.
            var keep:=PackedInt32Array()
            var begin:=0
            var src:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
            for i in range(0,desc.omit.size(),2):
                keep.append_array(src.slice(begin,int(desc.omit[i])))
                begin=int(desc.omit[i+1])
            keep.append_array(src.slice(begin))
            arrays[Mesh.ARRAY_INDEX]=keep
        return arrays

    # Both archive forms give the same bytes: vertex arrays, then the indices.
    static func page(packed:PackedByteArray,desc:Dictionary)->PackedByteArray:
        if int(desc.get("layout",-1))<0:return packed.decompress(desc.size,FileAccess.COMPRESSION_DEFLATE)
        var body:=packed.decompress(desc.stored,FileAccess.COMPRESSION_ZSTD)
        return FlightAtlas.street_page(body,desc.vertices,desc.indices,desc.layout)

    static func _data_block(buffer:PackedByteArray,offset:int,empty,count_:int,bytes:int):
        var header:=var_to_bytes(empty)
        header.encode_u32(4,count_)
        header.append_array(buffer.slice(offset,offset+count_*bytes))
        return bytes_to_var(header)

func issue(zone:Node,desc:Dictionary,path:String,covers:Array)->bool:
    if queue.size()>=concurrency or (not queue.is_empty() and reserved+desc.size>BYTE_LIMIT):return false
    var packet:=Packet.new()
    packet.path=path
    packet.spec={"offset":desc.offset,"encoded":desc.encoded,"size":desc.size,
        "vertices":desc.vertices,"indices":desc.indices,"layout":desc.layout,"stored":desc.stored,"point":desc.point}
    if desc.has("omit"):packet.spec.omit=desc.omit
    packet.covers=covers
    var id:=WorkerThreadPool.add_task(packet.decode,false,"City mesh page")
    if id<0:
        # An unavailable worker pool must not strand the nearest page.
        packet.decode()
        if packet.mesh==null:
            failures+=1
            push_error("Could not read a city mesh page")
        else:
            zone.install_page(packet.mesh,desc)
        return true
    queue.append({"packet":packet,"zone":weakref(zone),"page":desc,"id":id})
    desc.pending=true
    submitted+=1
    reserved+=desc.size
    peak_bytes=maxi(peak_bytes,reserved)
    return true

func drain(limit:int,allowance_us:=3020)->void:
    var count:=0
    var clock:=Time.get_ticks_usec()
    # Keep request order among finished pages. A dense facade that is
    # still decoding must not stall every street behind it.
    var index:=0
    while index<queue.size() and count<limit:
        var job:Dictionary=queue[index]
        if not WorkerThreadPool.is_task_completed(job.id):
            index+=1
            continue
        if count>0:
            var expected:=float(job.page.size)*(upload_us_per_mib/1048576.)+83.
            if Time.get_ticks_usec()-clock+expected>allowance_us:break
        queue.remove_at(index)
        var error:=WorkerThreadPool.wait_for_task_completion(job.id)
        var desc:Dictionary=job.page
        desc.erase("pending")
        reserved-=desc.size
        var packet:Packet=job.packet
        if error!=OK or packet.mesh==null:
            failures+=1
            push_error("Could not decode a city mesh page")
            continue
        var zone:Node=job.zone.get_ref()
        if not is_instance_valid(zone) or zone.is_queued_for_deletion() or not zone.is_inside_tree():
            cancelled+=1
            continue
        var observer:Vector3=(zone.position-zone.observer)/zone.scale
        desc.distance=(Vector2(observer.x,observer.z)+desc.point).length()
        if desc.distance>desc.range+3350.:
            cancelled+=1
            continue
        var begin:=Time.get_ticks_usec()
        zone.install_page(packet.mesh,desc)
        var finish:=Time.get_ticks_usec()
        if desc.size>131072:
            var rate:=clampf((finish-begin)*1048576./float(desc.size),120.,15000.)
            upload_us_per_mib=lerpf(upload_us_per_mib,rate,.139)
        installed+=1
        count+=1+int(desc.size)/1048576
        if finish-clock>=allowance_us:break

func close()->void:
    for job in queue:
        WorkerThreadPool.wait_for_task_completion(job.id)
        job.page.erase("pending")
    cancelled+=queue.size()
    queue.clear()
    reserved=0
