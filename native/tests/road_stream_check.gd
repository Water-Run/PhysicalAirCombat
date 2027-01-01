# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/strait.gd"
## Measure only the scene-thread submission path. Rendering and simulation
## share the real engine in the separate photographic test.
func _sample(mark:String,lat:float,lon:float,alt:float,seconds:float)->bool:
    var source:=[lat,lon,alt]
    var ready:=ground.prepare_position(source)
    var elapsed:=Time.get_ticks_usec()
    while ready==0 and Time.get_ticks_usec()-elapsed<30000000:
        await process_frame
        ready=ground.prepare_position(source)
    if ready!=1:return false
    var open_us:=Time.get_ticks_usec()-elapsed
    var cold:=PackedFloat64Array()
    var fixed:=PackedFloat64Array()
    var moving:=PackedFloat64Array()
    var warm:=0
    var loops:=int(seconds*60.)
    var settled:=0
    var empty_ticks:=0
    for i in 1040+loops:
        if settled>0 and i>=settled+80:
            var step:=i-settled-80
            if step>=loops:break
            var t:=step/60.
            source=[lat+t*140./110790.,lon+t*195./100120.,alt]
        geo.anchor_cell(source)
        var before:=Time.get_ticks_usec()
        city.sync(geo,AIR)
        var cost:=(Time.get_ticks_usec()-before)*.001
        if settled==0:
            cold.append(cost)
            var pending:=0
            var directories:Variant=city.get("index_tasks")
            if directories is Dictionary:
                pending+=directories.size()+city.get("indexes").size()
            pending+=city.arriving()
            for region in city.districts.values():
                if region.visible:pending+=region.need.size()+region.pending_blocks.size()
            var loader=city.get("loader")
            if loader!=null:
                pending+=loader.queue.size()
                if loader.failures!=0:return false
            if pending>0:empty_ticks=0
            else:empty_ticks+=1
            if empty_ticks>=3 and i>=120:
                settled=i+1
                for region in city.districts.values():
                    if not region.visible:continue
                    var current:=Vector2(region.position.x/region.scale.x,region.position.z/region.scale.z)
                    for page in region.pages:
                        var distance:float=(current+Vector2(page.point)).length()
                        var inside:bool=distance<page.range+(1580. if page.network else 1770.)
                        if inside and (page.node==null or not page.node.visible):
                            push_error("Resident set is missing a visible road or facade")
                            return false
                        if not page.network or page.node==null:continue
                        if page.node.mesh.surface_get_array_len(0)!=page.vertices:
                            push_error("Decoded geometry changed vertex count")
                            return false
                        warm+=1
                if loader!=null and loader.submitted!=loader.installed+loader.cancelled:
                    push_error("A finished worker has no recipient")
                    return false
        elif i<settled+80:fixed.append(cost)
        else:moving.append(cost)
        await process_frame
    if settled<1 or moving.size()!=loops or warm==0:return false
    print("REGION ",mark," prepare_ms ",open_us*.001," roads ",warm,
        " districts ",city.districts.size()," frames to resident ",settled," rail ",city.railway.instances)
    for notes in [["cold",cold],["same",fixed],["move",moving]]:
        var values:PackedFloat64Array=notes[1]
        values.sort()
        var total:=0.
        for v in values:total+=v
        print("SCENE ",mark," ",notes[0]," mean ",snappedf(total/values.size(),.001),
            " p95 ",snappedf(values[floori((values.size()-1)*.95)],.001),
            " max ",values[-1])
    return warm>0

func run()->void:
    var compact:=OS.get_cmdline_user_args().has("compact")
    grain=ImageTexture.create_from_image(Image.create_empty(4,4,false,Image.FORMAT_RGBA8))
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    geo.anchor_cell([26.067,119.283,140.])
    var decoded:=ground.prepare(data,geo.origin,compact)
    if not ground.setup(data,geo,fields[0],grain,grain,compact,decoded):
        fail("Could not prepare ground")
        return
    decoded.clear()
    if not city.open(data,grain,compact,ground):
        fail("Could not prepare city")
        return
    var places:=[["fuzhou",26.067,119.283,140.],["taipei",25.047,121.485,360.],
                ["xiamen",24.49711,118.06855,265.],["cruise",26.022,119.297,13000.]]
    if OS.get_cmdline_user_args().has("wide"):
        places.append_array([["heyuan",23.746777,114.695448,340.],
            ["shenzhen",22.53664,114.050355,688.],["hongkong",22.2989,114.1744,341.],
            ["hill",26.046185,119.307068,96.],["kaohsiung",22.6116,120.30016,420.]])
    for key in places:
        if not await _sample(key[0],key[1],key[2],key[3],4.):
            fail("Missing roads around "+str(key[0]))
            return
    quit(0)
