# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Data page with a long list of flights, and the aircraft shelf of the plan
## page. Route --records-qa. Copies of one synthetic tape stand in for past
## flights. Only files made here are removed, and the shelf layout is put back.
const TAPE=preload("res://flight_tape.gd")
const DUMP=preload("res://debug_dump.gd")
const COPIES:=230
const SHELF:="user://aircraft-strip.cfg"
var app
var made:Array[String]=[]
var layout:=PackedByteArray()
var had_layout:=false

func run(flow)->void:
    app=flow.app
    had_layout=FileAccess.file_exists(SHELF)
    if had_layout:layout=FileAccess.get_file_as_bytes(SHELF)
    var good:=_flights()
    if good:good=await _data_page(flow)
    if good:good=await _shelf(flow)
    for path in made:DirAccess.remove_absolute(path)
    if had_layout:
        var file:=FileAccess.open(SHELF,FileAccess.WRITE)
        file.store_buffer(layout)
        file.close()
    elif FileAccess.file_exists(SHELF):DirAccess.remove_absolute(ProjectSettings.globalize_path(SHELF))
    if good:
        print("RECORDS COMPLETE ",COPIES," flights, shelf order, hiding and restore")
        app._quit(0 if app.error_count==0 else 1)

func _flights()->bool:
    for id in ["J-7G","F-15C"]:
        var tape:=TAPE.new()
        if not tape.begin({"aircraft":id},"qa",false,"user://dumps","test",480,{}):return false
        for tick in 12:
            var frame:={"tick":tick,"state":{"nz":1.,"integrity":1.,"altitude":900.,"tas":190.,"broken":0},
                "own":{"id":id,"position":[tick,900.,0.],"velocity":[190.,0.,0.],"angles":[0.,0.,0.],"end":0},"events":[]}
            tape.capture(frame,JSON.stringify(frame),null,{"op":"start"} if tick==0 else {"op":"frame","steps":1},"",
                {0:PackedFloat32Array([tick])})
        var path:String=tape.path
        tape.finish()
        made.append_array([path,path.get_basename()+".jsonl"])
        for i in (COPIES-2)/2:
            var copy:=path.get_basename()+"-%s-%03d"%[id,i]
            for tail in [".acr",".jsonl"]:
                if DirAccess.copy_absolute(path.get_basename()+tail,copy+tail)!=OK:return false
                made.append(copy+tail)
    return true

func _data_page(flow)->bool:
    var home=app.home
    home._navigate(3)
    var slow:=0
    var began:=Time.get_ticks_usec()
    home._pick_entry("data")
    slow=Time.get_ticks_usec()-began
    var frames:=0
    var last:=Time.get_ticks_usec()
    var gap:=0
    while home.recent_records.size()<COPIES and frames<900:
        await get_tree().process_frame
        gap=maxi(gap,Time.get_ticks_usec()-last)
        last=Time.get_ticks_usec()
        frames+=1
    if not flow.ensure(home.recent_records.size()>=COPIES,"flight list incomplete %d"%home.recent_records.size()):return false
    print("DATA PAGE open ",snappedf(slow*.001,.1)," ms, longest frame ",snappedf(gap*.001,.1)," ms, frames ",frames)
    if not flow.ensure(slow<150000 and gap<250000,"reading the list held up the interface"):return false
    for i in 3:await get_tree().process_frame
    var page:Control=home.page
    var picker:OptionButton=page.find_child("FlightRecord",true,false)
    var query:LineEdit=page.find_child("FlightFilter",true,false)
    var next:Button=page.find_child("OlderPageNext",true,false)
    if not flow.ensure(picker.item_count==home.RECORD_PAGE and not next.disabled and page.find_child("OlderPageBack",true,false).disabled,"first page"):return false
    var top:=str(picker.get_item_metadata(0))
    next.pressed.emit()
    if not flow.ensure(str(picker.get_item_metadata(0))!=top and not page.find_child("OlderPageBack",true,false).disabled,"second page"):return false
    query.text="j-7g"
    query.text_changed.emit("j-7g")
    for i in picker.item_count:
        if not flow.ensure("J-7G" in picker.get_item_text(i),"search mixed aircraft"):return false
    var wanted:=made[4].get_file().get_basename()
    query.text=wanted
    query.text_changed.emit(wanted)
    if not flow.ensure(picker.item_count==1 and str(picker.get_item_metadata(0))==wanted+".acr","named flight"):return false
    await flow.grab("records-search",4)
    var source:="user://dumps/"+wanted+".acr"
    var before:=FileAccess.get_md5(source)
    var folder:="user://exports"
    var old:=PackedStringArray()
    if DirAccess.dir_exists_absolute(folder):old=DirAccess.get_files_at(folder)
    page.find_child("ExportFlightDump",true,false).pressed.emit()
    for i in 240:
        await get_tree().process_frame
        if DirAccess.dir_exists_absolute(folder) and DirAccess.get_files_at(folder).size()>old.size() and not page.find_child("ExportFlightDump",true,false).disabled:break
    var fresh:=Array(DirAccess.get_files_at(folder)).filter(func(name_):return name_ not in old)
    if not flow.ensure(fresh.size()==1 and FileAccess.get_md5(source)==before,"selected flight export "+str(fresh)):return false
    made.append(ProjectSettings.globalize_path(folder).path_join(fresh[0]))
    var opened:=TAPE.new()
    if not flow.ensure(opened.load_index(made[-1]) and opened.header.config.aircraft=="J-7G","exported another flight"):return false
    opened.finish()
    query.text="nothing-like-this"
    query.text_changed.emit(query.text)
    if not flow.ensure(picker.disabled and page.find_child("ExportFlightDump",true,false).disabled,"empty search still exports"):return false
    # Leave while a fresh scan is running, then come back.
    home._navigate(0)
    home._navigate(3)
    home._pick_entry("data")
    home._navigate(0)
    for i in 90:await get_tree().process_frame
    return flow.ensure(app.error_count==0,"leaving the page early")

func _card()->Control:return app.home.page.get_node("FlightCover")
func _names()->Array:
    return _card().get_node("AircraftStrip").get_child(0).get_children().map(func(item):return str(item.name))

func _act(id:String,action:int)->void:
    _card()._edit_strip(id)
    _card().popup.hide()
    _card()._reorder(action)
    for i in 4:await get_tree().process_frame

func _shelf(flow)->bool:
    var home=app.home
    home._navigate(0)
    home._select_model("MiG-29A")
    for i in 6:await get_tree().process_frame
    _card()._edit_strip("MiG-29A")
    await _act("MiG-29A",5)
    var all:=_names()
    if not flow.ensure(all.size()==home.aircraft_options.size(),"shelf incomplete"):return false
    var last:String=all[-1]
    await _act(last,1)
    if not flow.ensure(_names()[0]==last and _names().size()==all.size(),"move to front"):return false
    await _act(last,3)
    if not flow.ensure(_names()[1]==last,"move right"):return false
    await _act(last,4)
    if not flow.ensure(last not in _names() and home.model=="MiG-29A","hide"):return false
    await flow.grab("shelf-hidden",4)
    # The layout survives leaving the page, and a hidden type that is chosen
    # elsewhere still shows while it is selected.
    home._navigate(3)
    home._navigate(0)
    for i in 4:await get_tree().process_frame
    if not flow.ensure(last not in _names(),"hidden type returned"):return false
    home._select_model(last)
    for i in 6:await get_tree().process_frame
    var strip:ScrollContainer=_card().get_node("AircraftStrip")
    var item:Control=strip.get_child(0).get_node(NodePath(last))
    if not flow.ensure(last in _names() and strip.get_global_rect().grow(2.).encloses(item.get_global_rect()),"selected type out of view"):return false
    home._select_model("MiG-29A")
    for i in 6:await get_tree().process_frame
    await _act("MiG-29A",5)
    if not flow.ensure(_names()==all,"restore"):return false
    # Narrow cards must keep a readable width and scroll instead.
    strip=_card().get_node("AircraftStrip")
    for tile in strip.get_child(0).get_children():
        if not flow.ensure(tile.size.x>=99.,"tile too narrow"):return false
    return true
