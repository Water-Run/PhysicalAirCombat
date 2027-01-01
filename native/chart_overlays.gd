# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## OSM layers are shared by the planning, pause and in-flight charts. The
## chart's base map and camera remain local to the current view.
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const LABELS=preload("res://designations.gd")
const SCRIPT=preload("res://zh_script.gd")
const JOBS=preload("res://chart_jobs.gd")
# Map annotations, not authoritative boundaries. Their anchor is chosen
# inside the visible extent even when a province's centroid lies outside.
const AREAS:=[
    [27.57,118.13,"闽北"],[27.01,119.59,"闽东"],[26.08,117.99,"闽中"],
    [25.32,116.68,"闽西"],[24.84,118.06,"闽南"],
    [22.82,114.29,"珠三角东岸"],[24.22,114.48,"九连山"],[27.75,114.15,"湘东"],
    [24.74,115.86,"粤东北"],[23.42,116.29,"粤东"],[23.32,116.78,"潮汕"],
    [25.92,115.43,"赣南"],[27.97,117.04,"赣东"],
    [28.26,119.31,"浙南"],[28.74,121.18,"浙东南"],
    [24.88,121.25,"北臺灣"],[23.98,120.80,"中臺灣"],[23.07,120.43,"南臺灣"],
    [23.64,121.39,"花東"],[23.58,119.54,"澎湖群島"],[24.48,118.37,"金門群島"],
    [26.22,119.99,"馬祖列島"],[24.36,123.92,"八重山諸島"]]
const REGIONS:=[[26.31,118.19,"福建省"],[27.16,115.85,"江西省"],[28.62,120.08,"浙江省"],
    [23.65,115.70,"广东省"],[23.75,120.95,"臺灣"]]
const SYMBOLS:=["简明","北约风格","轮廓"]
static var style:=0
const SPEC:={"aircraft":"其他飞机","missiles":"导弹","tracks":"传感器航迹","places":"地名","stations":"站名","grid":"距离网格","airports":"机场",
    "roads":"普通公路","arterials":"快速路与干线","motorways":"高速公路","rail":"普通铁路",
    "hsr":"高速铁路","metro":"地铁与轻轨","bus":"公交","brt":"快速公交 BRT","ferry":"轮渡与索道"}
const THEMATIC:=["roads","arterials","motorways","rail","hsr","metro","bus","brt","ferry"]
static var flags:={"aircraft":true,"missiles":true,"tracks":true,"places":false,"stations":false,"grid":true,"airports":true,
    "roads":true,"arterials":true,"motorways":true,"rail":true,"hsr":true,"metro":true,"bus":true,"brt":true,"ferry":true}
static var revision:=0
static var catalogue:={}
static var loaded_from:=""
static var indices:Dictionary={}
class PlaceIndex:
    var cells:Dictionary={}
    var points:Array=[]
    var names:Dictionary={}
    var extra:Dictionary={}
    var pending:=2

    # Called on the main thread after each independent reader joins.
    # Append supplementary spellings after OSM entries, including homonyms.
    func complete(forms:Array=[])->void:
        if not forms.is_empty():names=forms[0]
        pending-=1
        if pending:return
        for label:String in extra:
            if not names.has(label):names[label]=[]
            names[label].append_array(extra[label])
        extra.clear()

const COLORS:=[Color("92adc5a0"),Color("d3decad0"),Color("f3b65c"),Color("78ccec"),Color("ff7793"),Color("c6a0f9"),Color("79c6b4d2"),Color("44edbe"),Color("8ab9ff")]
const TAGS:=["公路","干线","高速","铁路","高铁","轨道","公交","BRT","轮渡"]
const GROUPS:=THEMATIC
# The original place list gives counties and provincial capitals the
# same OSM city tag. Keep that file intact, and classify administrative
# levels before doing any cell traversal or text collision tests.
const SIZES:=[19,20,17,15,14,13,12,13,13,12]
const LIMITS:=[1.e12,1.e12,1.e12,330000.,103000.,41500.,11500.,260000.,360000.,16000.]
const INKS:=[Color("afc8e7"),Color("fff4ce"),Color("f5fbff"),Color("b4dcff"),Color("a7dfd4"),
    Color("d0dce1"),Color("bbcbd2"),Color("64d5e1"),Color("c1a3ff"),Color("64d5e1")]
var visible_labels:=0
var drawn:Dictionary={}
static var top_points:Array=[]
var recent_offsets:Dictionary={}
var previous_scale:=.0

const GEOGRAPHY:={
    "珠三角东岸":["E Pearl River Delta"],"九连山":["Jiulian Mountains"],"湘东":["E Hunan"],
    "福建省":["Fujian","福建省","푸젠성","Фуцзянь"],"浙江省":["Zhejiang","浙江省","저장성","Чжэцзян"],
    "江西省":["Jiangxi","江西省","장시성","Цзянси"],"广东省":["Guangdong","広東省","광둥성","Гуандун"],
    "臺灣":["Taiwan","台湾","대만","Тайвань"],"闽北":["Minbei"],"闽东":["Mindong"],"闽中":["Minzhong"],
    "闽西":["Minxi"],"闽南":["Minnan"],"粤东":["Yuedong"],"粤东北":["NE Guangdong"],"潮汕":["Chaoshan"],
    "赣南":["Gannan"],"赣东":["Gandong"],"浙南":["S Zhejiang"],"浙东南":["SE Zhejiang"],
    "北臺灣":["N Taiwan"],"中臺灣":["Central Taiwan"],"南臺灣":["S Taiwan"],"花東":["Huatung"],
    "澎湖群島":["Penghu"],"金門群島":["Kinmen"],"馬祖列島":["Matsu"],"八重山諸島":["Yaeyama"]}
# Seed the language setting from the same OSM rows used by the full
# atlas. This avoids a synchronous map load just to preview three names.
const PREVIEW:={"厦门市":[[24.480107,118.085348,{"de":"Xiamen","en":"Xiamen","es":"Xiamen","fr":"Xiamen","ja":"廈門市","ko":"샤먼시","ru":"Сямынь","zh-Hant":"廈門市"}]],"臺北市":[[25.03752,121.56368,{"de":"Taipeh","en":"Taipei","es":"Taipéi","fr":"Taipei","ja":"台北市","ko":"타이베이시","ru":"Тайбэй","zh-Hans":"台北市"}]],"桃園市":[[24.992999,121.301,{"de":"Taoyuan","en":"Taoyuan","es":"Taoyuan","fr":"Taoyuan","ko":"타오위안시","ru":"Таоюань","zh-Hans":"桃园市"}]]}
static var translations:={}

static func display_name(label:String,lat:=0.,lon:=0.)->String:
    var names:Array=translations.get(label,PREVIEW.get(label,[]))
    var local:=LABELS.local_place_names
    var language:=LABELS.locale
    if GEOGRAPHY.has(label):
        if local:return label
        var forms:Array=GEOGRAPHY[label]
        if language=="zh_CN" and label=="八重山諸島":return "八重山群岛"
        if language not in ["zh_CN","zh_TW"]:
            var index:=int({"ja":1,"ko":2,"ru":3}.get(language,0))
            return forms[index] if forms.size()>index else forms[0]
    # Homonyms are resolved against their own node location. Never borrow
    # a spelling from another city or a nearby station with the same name.
    for entry:Array in names:
        if lat!=0.:
            if absf(lat-entry[0])>.00002 or absf(lon-entry[1])>.00002:continue
        elif names.size()>1:break
        var variants:Dictionary=entry[2]
        if local:return variants.get("local",label)
        if language=="zh_CN":return SCRIPT.convert(variants.get("zh-Hans",label),language)
        if language=="zh_TW":return str(variants.get("zh-Hant",SCRIPT.convert(label,language)))
        return str(variants.get(language,variants.get("en",label)))
    return label if local else SCRIPT.convert(label,language)

static func configure(request:Dictionary)->Dictionary:
    for key in request:
        if not SPEC.has(key) or not request[key] is bool:return {"ok":false,"error":"图层名称或开关值无效"}
    for key in request:flags[key]=request[key]
    if not request.is_empty():revision+=1
    return {"ok":true,"layers":flags.duplicate()}

# Route numbers, OSM placeholder references and platform codes should
# never take the place of named settlements or stations on the map.
static func is_short_code(label:String)->bool:
    var token:=label.strip_edges()
    for prefix in ["无名岛","無名島","無名島嶼"]:
        if token.begins_with(prefix):token=token.trim_prefix(prefix).strip_edges()
    # A route description alone (e.g. "Bus 52") is a code, but the
    # digit in a proper name such as "D2 Place ONE" is significant.
    if token.contains(" "):
        var words:=token.to_lower().split(" ",false)
        if words.size()>1:
            if words[0] in ["bus","route","gmb","minibus"]:token=words[1]
            elif words[-1] in ["minibus","bus"]:token=words[0]
            elif Array(words).any(func(word):return word.length()>1 and word.is_valid_ascii_identifier() and word.to_upper()!=word):return false
    var has_digit:=false
    for c in token:
        var v:=c.unicode_at(0)
        if v>=48 and v<=57:has_digit=true
        elif v>=65 and v<=90 or v>=97 and v<=122 or c in [" ","/","-","_","·"]:continue
        else:return false
    return has_digit

static func _insert(cells:Dictionary,rank:int,row:Array)->void:
    var step:float=LIMITS[rank]/230000.
    var key:=Vector3i(rank,floori(row[2]/step),floori(row[1]/step))
    if not cells.has(key):cells[key]=[]
    cells[key].append(row)

static func _area_centres(root:String,cells:Dictionary,names:Dictionary)->void:
    var source:=FileAccess.open(root+"/city/place-supplement.json",FileAccess.READ)
    if source==null:return
    var data:Variant=JSON.parse_string(source.get_as_text())
    if not data is Dictionary or data.get("format")!=1 or not data.get("entries") is Array:return
    for row:Array in data.entries:
        if row.size()!=7 or not row[4] is Dictionary or int(row[0]) not in [3,4,5,6]:continue
        var label:String=row[3]
        if label.is_empty() or is_short_code(label):continue
        if not row[4].is_empty():
            if not names.has(label):names[label]=[]
            names[label].append([row[1],row[2],row[4]])
        _insert(cells,int(row[0]),row)

static func prepare(root:String)->bool:
    if root.is_empty() or root==loaded_from:return true
    var index:PlaceIndex=indices.get(root)
    if index==null:
        index=PlaceIndex.new()
        indices[root]=index
        var forms:Array=[]
        JOBS.request(root+"/city/place-names.json",_read_names.bind(root,index.cells,index.points,index.extra),index.complete)
        JOBS.request(root+"/city/chart-names.json",_read_forms.bind(root,forms),index.complete.bind(forms))
    if index.pending:return false
    catalogue=index.cells
    top_points=index.points
    translations=index.names
    loaded_from=root
    return true

# Build in private storage. The preview, the language menu and any open
# maps must never read a dictionary while a worker is filling it.
static func _read_forms(root:String,forms:Array)->void:
    var names_file:=FileAccess.open(root+"/city/chart-names.json",FileAccess.READ)
    if not names_file:return
    var by_label:Variant=JSON.parse_string(names_file.get_as_text())
    if by_label is Dictionary:forms.append(by_label)

static func _read_names(root:String,cells:Dictionary,points:Array,supplementary:Dictionary)->void:
    var file:=FileAccess.open(root+"/city/place-names.json",FileAccess.READ)
    if not file:return
    var rows:Variant=JSON.parse_string(file.get_as_text())
    if not rows is Array:return
    var levels:={}
    var supplement:=FileAccess.open(root+"/city/chart-hierarchy.json",FileAccess.READ)
    if supplement!=null:
        var extra:Variant=JSON.parse_string(supplement.get_as_text())
        if extra is Dictionary and extra.get("cities") is Dictionary:
            levels=extra.cities
    _area_centres(root,cells,supplementary)
    for region in REGIONS:
        points.append([0,region[0],region[1],region[2],-1])
    for row in rows:
        var kind:=int(row[0])
        if kind<0 or kind>7:continue
        var label:String=row[3]
        if (kind>=5 or label.begins_with("无名岛") or label.begins_with("無名島")) and is_short_code(label):continue
        var rank:=kind+2
        if kind==0:
            var meta:Array=levels.get(label,[])
            rank=int(meta[0]) if not meta.is_empty() else (2 if label.ends_with("市") else 3)
            if label=="香港":rank=1
            if rank<3:
                points.append([rank,row[1],row[2],label,int(meta[1]) if not meta.is_empty() else 0])
                continue
        elif kind==1:
            rank=3 if label.right(1) in ["市","县","縣","区","區"] else 4
        elif kind==2:rank=4
        # Each tier has a local cell size so a minimum-zoom view never
        # has to walk all villages and bus stops.
        _insert(cells,rank,row)
    points.sort_custom(func(a,b):
        var band_a:int=3 if a[0]==0 else int(a[0])
        var band_b:int=3 if b[0]==0 else int(b[0])
        return a[4]>b[4] if band_a==band_b else band_a<band_b)

# Rebuild the screen-space index in drawing order. A candidate can only
# overlap earlier rectangles in the same horizontal bands. Keep Rect2's
# original edge test, including for long airport and waypoint labels.
class LabelBoxes:
    const BAND:=48.
    var bands:Dictionary={}
    var count:=0

    func append(box:Rect2)->void:
        count+=1
        for y in range(floori(box.position.y/BAND),1+floori(box.end.y/BAND)):
            if not bands.has(y):bands[y]=[]
            bands[y].append(box)

    func occupied(box:Rect2)->bool:
        for y in range(floori(box.position.y/BAND),1+floori(box.end.y/BAND)):
            if not bands.has(y):continue
            for prior:Rect2 in bands[y]:
                if prior.intersects(box):return true
        return false

    func position(at:Vector2,extent:Vector2,room:Rect2,reach:float)->Rect2:
        var half:=extent*.5
        var offsets:=[Vector2(reach,-half.y),Vector2(-extent.x-reach,-half.y),
            Vector2(-half.x,-extent.y-reach),Vector2(-half.x,reach),
            Vector2(reach,-extent.y-reach),Vector2(-extent.x-reach,reach),
            Vector2(-extent.x-reach,-extent.y-reach),Vector2(reach,reach)]
        for dir:Vector2 in offsets:
            var box:=Rect2(at+dir,extent)
            if room.encloses(box) and not occupied(box):return box
        return Rect2()

# Mission editor callers supply a small fixed list of reserved rectangles.
static func position_label(at:Vector2,extent:Vector2,room:Rect2,avoid:Array[Rect2],reach:=7.)->Rect2:
    var boxes:=LabelBoxes.new()
    for rect in avoid:boxes.append(rect)
    return boxes.position(at,extent,room,reach)

func _place(canvas:Control,geo:GEO,center:Vector2,unit:float,avoid:LabelBoxes,room:Rect2,place:Array,rank:int)->void:
    var at:=center+Vector2((place[2]-geo.lon)*geo.east_scale,(geo.lat-place[1])*geo.north_scale)*unit
    if not room.has_point(at):return
    if rank>=3 and avoid.occupied(Rect2(at-Vector2(3.,3.),Vector2(6.,6.))):return
    var font:=C.font(1 if rank<3 else 0)
    var name_:=display_name(place[3],place[1],place[2])
    # Nearby aliases (often station entrances or an island/county pair)
    # share a label. Truly distinct places with the same name still show.
    if drawn.has(name_) and at.distance_to(drawn[name_].get_center())<87.:return
    if rank>=7 and is_short_code(name_):return
    var fs:int=SIZES[rank]
    if unit<.0009:fs-=2
    if rank<=2 and unit>.01:fs+=2
    var dims:=font.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).ceil()+Vector2(8.,3.)
    var key:=Vector2(place[2],place[1])
    # Retain the previous label side while sliding the chart past an
    # edge. New candidates still respect already placed higher tiers.
    var box:=Rect2()
    if recent_offsets.has(key):
        box=Rect2(at+Vector2(recent_offsets[key]),dims)
        if not room.encloses(box) or avoid.occupied(box):box=Rect2()
    if not box.has_area():box=avoid.position(at,dims,room,7. if rank<3 else 4.)
    # A longer leader may reach at most sixty kilometres over the ground. On a
    # small sheet the full length would set a name down across the strait.
    for reach:float in [24.,39.]:
        if not box.has_area() and rank<3 and reach<=60000.*unit:box=avoid.position(at,dims,room,reach)
    if not box.has_area():return
    if recent_offsets.size()>3000:recent_offsets.clear()
    recent_offsets[key]=box.position-at
    var q:=(box.position+Vector2(4.,1.+font.get_ascent(fs))).round()
    avoid.append(box)
    var ink:Color=INKS[rank]
    var edge:=Color("081420")
    var edge_point:=at.clamp(box.position,box.end)
    if rank<3 and at.distance_to(edge_point)>14.:
        canvas.draw_line(at,edge_point,Color(ink,.58),1.,true)
    if rank==1 or rank==2:
        canvas.draw_circle(at,5.,edge)
        canvas.draw_arc(at,3.6,0.,TAU,18,ink,1.35,true)
        if rank==1:canvas.draw_circle(at,1.72,ink)
    elif rank==3:
        canvas.draw_rect(Rect2(at-Vector2(3.,3.),Vector2(6.,6.)),edge)
        canvas.draw_rect(Rect2(at-Vector2(2.,2.),Vector2(4.,4.)),ink)
    elif rank>=4:canvas.draw_circle(at,2.35 if rank==4 else 1.63,ink)
    canvas.draw_string_outline(font,q,name_,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,4,edge)
    canvas.draw_string(font,q,name_,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,ink)
    visible_labels+=1
    drawn[name_]=box

func _area(canvas:Control,geo:GEO,center:Vector2,unit:float,room:Rect2,avoid:LabelBoxes,place:Array)->void:
    var at:=center+Vector2((place[1]-geo.lon)*geo.east_scale,(geo.lat-place[0])*geo.north_scale)*unit
    if not room.has_point(at):return
    var label:=display_name(place[2])
    var face:=C.font(1)
    var pixels:=15 if unit>.003 else 13
    var dims:=face.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).ceil()+Vector2(10.,6.)
    var box:=avoid.position(at,dims,room,5.)
    if not box.has_area():box=avoid.position(at,dims,room,18.)
    if not box.has_area():return
    var pos:=(box.position+Vector2(5.,3.+face.get_ascent(pixels))).round()
    canvas.draw_string_outline(face,pos,label,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,4,Color("091522"))
    canvas.draw_string(face,pos,label,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,Color("aac3dd"))
    avoid.append(box)
    drawn[label]=box
    visible_labels+=1

func paint_names(canvas:Control,geo:GEO,center:Vector2,unit:float,avoid:LabelBoxes,room:=Rect2())->void:
    visible_labels=0
    drawn.clear()
    if not (flags.places or flags.stations):return
    if not room.has_area():room=Rect2(8.,54.,canvas.size.x-16.,canvas.size.y-117.)
    var span:=canvas.size.y/unit
    if absf(unit-previous_scale)>.002*unit:
        recent_offsets.clear()
        previous_scale=unit
    if flags.places:
        for place:Array in top_points:
            var rank:=int(place[0])
            if rank==0 and span<485000.:continue
            _place(canvas,geo,center,unit,avoid,room,place,rank)
        # Use a second scale band for regional names, with no political
        # outline. Do not promote one OSM place=region tag over its peers.
        if span>=95000. and span<=780000.:
            for area in AREAS:
                _area(canvas,geo,center,unit,room,avoid,area)
    var ll:=Vector2((room.position.x-center.x)/unit/geo.east_scale,(center.y-room.position.y)/unit/geo.north_scale)
    var rb:=Vector2((room.end.x-center.x)/unit/geo.east_scale,(center.y-room.end.y)/unit/geo.north_scale)
    for rank in range(3,SIZES.size()):
        if span>LIMITS[rank] or not (flags.places if rank<7 else flags.stations):continue
        var step:float=LIMITS[rank]/230000.
        for x in range(floori((geo.lon+ll.x)/step),1+floori((geo.lon+rb.x)/step)):
            for y in range(floori((geo.lat+rb.y)/step),1+floori((geo.lat+ll.y)/step)):
                for place:Array in catalogue.get(Vector3i(rank,x,y),[]):
                    _place(canvas,geo,center,unit,avoid,room,place,rank)
                    if visible_labels>=130:return

static func key(canvas:Control,footer:=0.)->Rect2:
    var items:=[]
    var x:=13.
    var y:=0.
    var right:=x
    var font:=C.font(0)
    for i in TAGS.size():
        if not flags[GROUPS[i]]:continue
        var w:=40.+ceilf(font.get_string_size(canvas.tr(TAGS[i]),HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)
        if x+w>canvas.size.x-9.:
            x=13.
            y+=26.
        items.append([i,x,y,w])
        x+=w
        right=maxf(right,x)
    if items.is_empty():return Rect2()
    var top:=canvas.size.y-46.-y-footer
    var bounds:=Rect2(13.,top,right-13.,26.+y)
    canvas.draw_rect(bounds,Color("101b29e8"))
    for item in items:
        var p:=Vector2(item[1],top+item[2])
        canvas.draw_line(p+Vector2(7.,13.),p+Vector2(23.,13.),COLORS[item[0]],2.4)
        canvas.draw_string(font,p+Vector2(29.,18.),canvas.tr(TAGS[item[0]]),HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.ON_MEDIA)
    return bounds
