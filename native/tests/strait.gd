# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Headless archive and streaming checks. Pass a packaged data directory
## after "--" to test the installation without opening an interactive window.
const GEO=preload("res://geo.gd")
const LAND=preload("res://terrain.gd")
const CITY=preload("res://city.gd")
const DISTRICT=preload("res://district.gd")
const AIR={"night":.75,"extinction":.00004,"haze":Vector3(.2,.3,.4)}
var data:=ProjectSettings.globalize_path("res://../data")
var geo:=GEO.new()
var ground:=LAND.new()
var city:=CITY.new()
var grain:ImageTexture

func _initialize()->void:
    if not OS.get_cmdline_user_args().is_empty():data=OS.get_cmdline_user_args()[0]
    root.add_child(ground)
    root.add_child(city)
    call_deferred("run")

func fail(message:String)->void:
    push_error(message)
    quit(1)

func directory_scan()->bool:
    var pages:=0
    var blocks:=0
    var island:=0
    for entry in city.locations:
        var district:=DISTRICT.new()
        district.rail_clearance=city.railway.clearance.get(entry.key,{})
        var ok:=district.open(data,grain,false,entry.key,city.road,ground.provider)
        pages+=district.pages.size()
        blocks+=district.block_pages.size()
        if entry.key.begins_with("tw"):island+=1
        district.free()
        if not ok:
            push_error("Could not open "+str(entry.key))
            return false
    print("Districts ",city.locations.size()," Taiwan grid ",island," roads and facades ",pages,
          " instance batches ",blocks," far decks ",city.decks.total)
    return island==233 and city.locations.size()>=756 and pages>10000 and blocks>10000

func probe(lon:float,lat:float,alt:float)->bool:
    geo.set_origin([lat,lon,alt])
    var frames:=0
    while ground.prepare_position(geo.origin)==0:
        await process_frame
        frames+=1
        if frames>6000:return false
    if ground.origin!=ground._key(geo) or not ground.use_streets:return false
    var anchor:=GEO.new()
    anchor.anchor_cell(geo.origin)
    if ground.street_origin!=Vector2i(floori(anchor.lon*8.)-1,floori(anchor.lat*8.)-1):return false
    # Run long enough to cover both the initial batch and subsequent
    # per-frame budgets, including a rebase between disjoint cities.
    for i in 64:
        city.sync(geo,AIR)
        if i%8==7:await process_frame
    var roads:=0
    var facades:=0
    var buildings:=0
    var sampled:=0
    var offset:=0.
    var curvature:=tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale)
    for zone in city.districts.values():
        for page in zone.pages:
            if page.node==null:continue
            if page.network:roads+=1
            else:facades+=1
            var points:PackedVector3Array=page.node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
            if points.is_empty():return false
            var local:=points[points.size()/2]
            var actual:Vector3=zone.global_transform*local
            actual.x+=actual.x*actual.z*curvature
            var target:=geo.delta(zone.origin[0]-local.z/zone.north,zone.origin[1]+local.x/zone.east,local.y,false)
            offset=maxf(offset,actual.distance_to(target))
            sampled+=1
        for page in zone.block_pages:
            if page.object!=null:buildings+=1
    var glow:=ground.urban_light(geo)
    print("Near ",lat,", ",lon," terrain ",ground.origin," road pages ",roads,
          " facades ",facades," buildings ",buildings," deck segments ",city.decks.count,
          " glow ",glow," districts ",city.districts.size()," projected ",sampled," worst m ",offset)
    return roads>0 and facades>0 and buildings>0 and glow>0. and city.decks.count>0 and city.decks.count<city.decks.total and offset<.15

func offshore(point:Array)->bool:
    geo.set_origin(point)
    # Pages are read by worker threads. Wait until none is on its way.
    for frame in 4000:
        city.islands.sync(geo,AIR)
        if frame>=8 and city.islands.pending.is_empty() and city.islands.reader.jobs.is_empty():break
        OS.delay_msec(1)
    if city.islands.count<=0 or city.islands.count>=city.islands.total:return false
    var hits:=0
    var worst:=0.
    var factor:float=city.islands.material.get_shader_parameter("convergence")
    for batch in city.islands.loaded.values():
        var faces:PackedVector3Array=batch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
        for first in range(0,faces.size(),3):
            var centre:Vector3=(faces[first]+faces[first+1]+faces[first+2])/3.
            var stored:Vector3=centre+batch.position
            var lat:=26.057-stored.z/110788.866478
            var lon:=119.31+stored.x/100069.349705
            var reference:=geo.delta(lat,lon,stored.y,false)
            if reference.length()>300.:continue
            var drawn:Vector3=batch.global_transform*centre
            drawn.x+=drawn.x*drawn.z*factor
            worst=maxf(worst,reference.distance_to(drawn))
            if ground.provider.elevation(lat,lon)+.08<stored.y:return false
            hits+=1
    print("Islets ",point," contact faces ",hits," max projection error ",worst)
    return hits>3 and worst<.15

func railway_archive()->bool:
    var chart:=preload("res://rail_map.gd").new()
    chart.open(data)
    var modes:={}
    for row in chart.cells:
        var family:int=row[3]
        modes[family*4+int(row[1])]=true
    for expected in [0,1,2,4,5,6,7,8,9,10]:
        if not modes.has(expected):return false
    var gauges:={}
    for key in city.railway.meshes:
        if (key&7)>1:continue
        var main:=(int(key)>>8)&4095
        var inner:=int(key)>>20
        var offsets:=[-.0005*main,.0005*main]
        if inner>0:offsets.append(inner*.001-main*.0005)
        var verts:PackedVector3Array=city.railway.meshes[key].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
        for offset in offsets:
            var head:=false
            for corner in verts:
                if absf(corner.y-.192)<.0001 and absf(corner.x-offset-.049)<.0001:
                    head=true
                    break
            if not head:return false
        gauges[Vector2i(main,inner)]=true
    print("Railway chart ",chart.cells.size()," pages ",chart.stops.size()," stations, rail pairs ",gauges.size())
    # Compare the built rail heads to the gauges in the matching
    # archive. The wider map adds 1,372 and 1,432 mm profiles.
    var report:Variant=JSON.parse_string(FileAccess.get_file_as_string(data+"/city/railways.json"))
    if not report is Dictionary or int(report.get("station_labels",-1))!=chart.stops.size():return false
    var expected_pairs:={}
    for key:String in report:
        if not key.begins_with("gauge_") or not key.ends_with("_m") or float(report[key])<=0.:continue
        var widths:=key.trim_prefix("gauge_").trim_suffix("_m").split("_")
        if widths.size()<1 or widths.size()>2:return false
        var first:=int(widths[0])
        var second:=int(widths[1]) if widths.size()==2 else 0
        var pair:=Vector2i(maxi(first,second),mini(first,second))
        if not gauges.has(pair):return false
        expected_pairs[pair]=true
    return gauges.size()>=6 and gauges.size()==expected_pairs.size() and chart.stops.size()>1000

func tunnel_archive()->bool:
    var base:=data+"/city/"
    var gates:FileAccess=FileAccess.open(base+"portals.batches",FileAccess.READ)
    if gates==null or gates.get_buffer(4).get_string_from_ascii()!="TP01":return false
    var raw:=0
    var entries:=gates.get_32()
    for k in entries:
        gates.get_32()
        gates.get_32()
        var size:=int(gates.get_32())
        raw+=size
        gates.seek(gates.get_position()+size*64)
    var table:Variant=JSON.parse_string(FileAccess.get_file_as_string(base+"tunnel-junctions.json"))
    if not table is Dictionary:return false
    var hidden:=0
    for page in table.pages:
        var id:=Vector2i(int(page.cell[0]),int(page.cell[1]))
        var cut:=PackedInt32Array(page.skip)
        if city.mouths.directory.has(id):
            var entry:Array=city.mouths.directory[id]
            if entry.size()!=3 or entry[2]!=cut:return false
        elif cut.size()!=int(page.count):return false
        hidden+=cut.size()
    var blocked:=0
    for name in table.zones:
        if not city.landmarks.replacements.has(name):return false
        var joined:Array=city.landmarks.replacements[name].skip
        for index in table.zones[name].skip:
            var pos:=joined.bsearch(int(index))
            if pos>=joined.size() or int(joined[pos])!=int(index):return false
            blocked+=1
    print("Surface portals ",city.mouths.total," hidden branches ",hidden," physical fittings ",blocked)
    return raw==city.mouths.total+hidden and hidden>0 and blocked==7*hidden

func road_archive()->bool:
    var chart:=preload("res://rail_map.gd").new()
    chart.open(data,"roads-map.rlm")
    var modes:={}
    for row in chart.cells:modes[int(row[3])*4+int(row[1])]=true
    for mode in [0,1,2,4,5,6,8,9,10]:
        if not modes.has(mode):return false
    var transit:=0
    for stop in chart.stops:
        if int(stop[3])&4:transit+=1
    print("Road chart ",chart.cells.size()," pages, ",transit," bus stops")
    return transit>40 and chart.stops.size()>1000

func run()->void:
    grain=ImageTexture.create_from_image(Image.create_empty(4,4,false,Image.FORMAT_RGBA8))
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    geo.set_origin([25.05,121.53,280.])
    var low:=OS.get_cmdline_user_args().has("compact")
    var decoded:=ground.prepare(data,geo.origin,low)
    if decoded.is_empty() or not decoded.get("paged_civil",false):
        fail("No paged civil terrain")
        return
    var water:Image=decoded.tiles.water.get_image()
    var cell:=Vector2(121.5058594-decoded.tiles.origin.x,decoded.tiles.origin.y+3.-25.06)/3.
    var wet:=water.get_pixel(int(cell.x*water.get_width()),int(cell.y*water.get_height())).r
    if wet<.7:
        fail("Water page registration")
        return
    if not ground.setup(data,geo,fields[0],grain,grain,low,decoded):
        fail("Ground setup")
        return
    decoded.clear()
    water=null
    if not city.open(data,grain,low,ground) or not directory_scan():
        fail("City directory")
        return
    if not railway_archive():
        fail("Rail profiles or chart")
        return
    if not tunnel_archive():
        fail("Underground junctions")
        return
    if not road_archive():
        fail("Road and transit chart")
        return
    for rock in [[21.75849331,120.82506384,50.],[25.21839912,119.66889202,40.]]:
        if not offshore(rock):
            fail("Islet registration")
            return
    for point in [[121.53,25.05],[120.30,22.64],[120.66,24.15],[119.565,23.567],
                  [118.06,24.45],[117.642,24.516],[118.672,24.875],[117.634,26.267],
                  [117.012,25.077],[118.075,27.386],[119.31,26.06],[121.53,25.05]]:
        if not await probe(point[0],point[1],280.):
            fail("No civil scenery in "+str(point))
            return
    print("Strait checks passed, compact=",low)
    quit(0)
