# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The article and the inspection bench share one exhibit and its catalogue.
## Reading never drives a control or requests another simulation.
const C=preload("res://carbon.gd")
const B=preload("res://handbook.gd")
const PHOTO=preload("res://handbook_photo.gd")
const N=preload("res://designations.gd")
var scroll:=ScrollContainer.new()
var sheet:=Control.new()
var heights:Array[Label]=[]
var zoom:Control
var id:=""
var open_section:Callable
var go:Callable
var date:=RegEx.new()
var margin:=0.
var span:=0.

# Short recognition notes accompany the plate. A photograph documents its
# individual airframe; the simulated livery and equipment can differ.
const FORM:={
    "Su-15TM":["两侧的进气口给机鼻让出了空间。红 16 号机有向下收尖的绿色雷达罩、并列的两台涡喷发动机和外段后掠角较小的双三角翼。长前支柱下并排装着两个轮子。",
        "兩側的進氣口為機鼻讓出了空間。紅 16 號機有向下收尖的綠色雷達罩、並列的兩臺渦噴發動機和外段後掠角較小的雙三角翼。長前支柱下並排裝著兩個輪子。",
        "Rectangular side intakes leave the nose free for a large green radome. Red 16 has side-by-side engines, a double-delta wing with less sweep outboard and a long nose leg with twin wheels."],
    "An-22":["从机鼻往后看，四组对转桨各有前后两排。货舱的上方是高置机翼，下方两侧的整流罩各收起三组双轮。涂装参考 2016 年的 UR-09307。",
        "從機鼻往後看，四組對轉槳各有前後兩排。貨艙的上方是高置機翼，下方兩側的整流罩各收起三組雙輪。塗裝參考 2016 年的 UR-09307。",
        "Each of the four engines drives two rows of propellers. The high wing clears the cargo hold. Three pairs of wheels retract into each side fairing. The markings follow UR-09307 in 2016."],
    "F-20":["虎鲨保留了 F-5 家族的细长机鼻和侧进气口。机翼内段前缘向座舱两侧延伸，后机身收束到一个大直径喷口。",
        "虎鯊保留了 F-5 家族的細長機鼻和側進氣口。機翼內段前緣向座艙兩側延伸，後機身收束到一個大直徑噴口。",
        "The Tigershark retains the slim nose and side intakes of the F-5 family. Its wing roots extend forward alongside the cockpit. The rear fuselage tapers to a single large exhaust."],
    "MiG-29A":["翼根边条从座舱两侧延伸到主翼，机背与机翼连成一片。两台 RD-33 分置机身两侧，进气道之间留出宽阔的机腹。",
        "翼根邊條從座艙兩側延伸到主翼，機背與機翼連成一片。兩臺 RD-33 分置機身兩側，進氣道之間留出寬闊的機腹。",
        "Broad leading-edge extensions blend the fuselage into the wings. The two RD-33s lie well apart, leaving a wide channel between their intake ducts."],
    "F-15C":["单座舱高出机身，两侧巨大的矩形进气口分别连通一台发动机。双垂尾分立在发动机舱外侧，全动平尾的后缘越过喷口。",
        "單座艙高出機身，兩側巨大的矩形進氣口分別連通一臺發動機。雙垂尾分立在發動機艙外側，全動平尾的後緣越過噴口。",
        "The single-seat cockpit sits high between two rectangular intakes. The fins stand outboard of the engine bays and the all-moving tailplanes extend beyond the nozzles."],
    "J-7G":["歼-7G 的主翼前缘有一道明显的折角。外翼后掠角较小，机头仍保留环形进气口，后机身下方有一片腹鳍。",
        "殲-7G 的主翼前緣有一道明顯的折角。外翼後掠角較小，機頭仍保留環形進氣口，後機身下方有一片腹鰭。",
        "The leading edge of the J-7G changes sweep at mid-span. The outer panel is less swept. A ring-shaped intake surrounds the nose cone, and a single fin lies under the tail."],
    "B737-800":["机翼下的两台 CFM56 通过短吊架连接机翼。为配合较短的起落架，短舱进气唇下缘较平。模型采用福州航空的红白涂装。",
        "機翼下的兩臺 CFM56 透過短吊架連接機翼。為配合較短的起落架，短艙進氣唇下緣較平。模型採用福州航空的紅白塗裝。",
        "Short pylons carry two CFM56 engines. The flattened lower inlet lips help provide clearance above the runway. The model wears the red and white colours of Fuzhou Airlines."],
    "F-5A":["两台 J85 并列安装，两个小直径喷口紧靠机身中线。短翼与细长的机身相接，侧进气口位于座舱后方。",
        "兩臺 J85 並列安裝，兩個小直徑噴口緊靠機身中線。短翼與細長的機身相接，側進氣口位於座艙後方。",
        "Two J85 engines sit side by side, with small exhaust nozzles close to the centreline. Short wings meet a slender fuselage behind the cockpit and side intakes."],
    "J-8I":["歼-8I 保留环形机头进气口，双发喷口之间有一段整流罩。机尾下方的两片腹鳍向外倾斜。后来的歼-8II 改用机身两侧进气。",
        "殲-8I 保留環形機頭進氣口，雙發噴口之間有一段整流罩。機尾下方的兩片腹鰭向外傾斜。後來的殲-8II 改用機身兩側進氣。",
        "The J-8I retained a circular nose intake. A fairing separates the two exhausts and a pair of ventral fins splay out beneath the tail. Side intakes came with the J-8II."],
    "J-10A":["一对鸭翼装在三角翼前上方。机腹进气口与机身之间保留间隙，机鼻空间用于安装雷达。这里采用早期单座 A 型。",
        "一對鴨翼裝在三角翼前上方。機腹進氣口與機身之間保留間隙，機鼻空間用於安裝雷達。這裡採用早期單座 A 型。",
        "The canards sit ahead of and above the delta wing. A gap separates the intake from the fuselage. The nose houses the radar. The model depicts an early single-seat A."],
    "F-CK-1A":["经国号的两个侧进气口紧靠翼根，一对喷口并列在单垂尾下方。模型采用单座 A 型的 1435 号涂装。",
        "經國號的兩個側進氣口緊靠翼根，一對噴口並列在單垂尾下方。模型採用單座 A 型的 1435 號塗裝。",
        "Two side inlets flank the wing roots and a single fin rises above the paired exhausts. The model represents single-seater 1435."],
    "J-12":["歼-12 机身短，主翼后掠角大。改进型两侧上翼面各有一道短翼刀。模拟机身的银色涂装参照 145 号展机。",
        "殲-12 機身短，主翼後掠角大。改進型兩側上翼面各有一道短翼刀。模擬機身的銀色塗裝參照 145 號展機。",
        "The short fuselage meets sharply swept wings. A short fence runs across each wing of the revised prototype. The silver finish follows preserved aircraft 145."],
    "Trident-1E":["三台斯贝发动机都在机尾。中间一台通过垂尾前方的弯曲进气道吸气。模拟机身参照 256 号机的涂装。",
        "三臺斯貝發動機都在機尾。中間一臺透過垂尾前方的彎曲進氣道吸氣。模擬機身參照 256 號機的塗裝。",
        "All three Spey engines are at the rear. A curved duct ahead of the fin supplies the centre engine. The simulator depicts aircraft 256."],
    "Tu-154":["三台发动机集中在机尾，水平尾翼位于垂尾顶端。左右主轮架各有六条轮胎，分别收入机翼后缘的长整流罩。模型参照 RA-85684。",
        "三臺發動機集中在機尾，水平尾翼位於垂尾頂端。左右主輪架各有六條輪胎，分別收入機翼後緣的長整流罩。模型參照 RA-85684。",
        "Three engines sit below a high tailplane. The six wheels of each main bogie retract into a long fairing behind the wing. The model represents RA-85684."],
    "Lightning-F6":["XR728 的机腹油箱向后收窄。主轮先转平，再藏进大后掠角机翼。两个圆形喷口上下排列。",
        "XR728 的機腹油箱向後收窄。主輪先轉平，再藏進大後掠角機翼。兩個圓形噴口上下排列。",
        "XR728 has a tapered belly tank and two stacked exhausts. Its main wheels turn almost flat to fit inside the swept wings."],
    "B-52H":["B-52H 的长翼下面有四个双发吊舱。机身两侧各有前后两组双轮主架，外翼下的小轮随翼面挠度升降。模型参考编号 60-0024 的飞机。",
        "B-52H 的長翼下面有四個雙發吊艙。機身兩側各有前後兩組雙輪主架，外翼下的小輪隨翼面撓度升降。模型參考編號 60-0024 的飛機。",
        "Four twin-engine pods hang below the long wings. Each side of the fuselage carries a fore and an aft twin-wheel truck. The small outboard wheels follow wing flex. The markings follow 60-0024."],
    "Mirage-2000-5":["这架单座 2000-5EI 的垂尾上写着 2046。三角翼的后缘兼管俯仰和滚转。驾驶席有一块平视显示器和四块独立显示面。",
        "這架單座幻象 2000-5EI 的垂尾上寫著 2046。三角翼後緣的舵面同時控制俯仰和滾轉。駕駛席有一具抬頭顯示器和四面獨立螢幕。",
        "Single-seat Mirage 2000-5EI 2046 has a delta wing with inboard and outboard elevons. The cockpit combines a head-up display with four separate instrument screens."],
    "H-6N":["轰-6N 的受油管固定在机头上方，管端超出黑色雷达罩。两台发动机靠近机身，主轮舱整流罩从机翼后缘向后伸出。模型参照 55334 号机。",
        "轟-6N 的受油管固定在機頭上方，管端超出黑色雷達罩。兩臺發動機靠近機身，主輪艙整流罩從機翼後緣向後伸出。模型參照 55334 號機。",
        "The fixed probe projects past the black nose of H-6N 55334. The two engines sit close to the fuselage. Long fairings behind the wing house the main undercarriage."],
    "A340-313":["四台 CFM56 分列两翼。左右主轮架之间还有一条装有双轮的中央支柱。模型参照汉莎航空 D-AIGO 的新版涂装。",
        "四臺 CFM56 分列兩翼。左右主輪架之間還有一條裝有雙輪的中央支柱。模型參照漢莎航空 D-AIGO 的新版塗裝。",
        "Four CFM56 engines hang beneath the wings. A two-wheel centre leg sits between the main bogies. The model follows Lufthansa’s revised colours on D-AIGO."]}

static func recognition(code:String)->String:
    if not FORM.has(code):return ""
    var notes:Array=FORM[code]
    return B.words(notes[0],notes[1],notes[2])

const TERMS:={
    "仿真基线":["模擬基準","Simulation baseline"],"单台加力推力":["單臺後燃推力","Reheated thrust per engine"],
    "气动布局":["氣動佈局","Wing plan"],
    "双三角翼":["雙三角翼","Double delta"],"内外翼前缘后掠":["內外翼前緣後掠","Leading-edge sweep"],
    "增升装置":["增升裝置","High lift"],"吹气襟翼":["吹氣襟翼","Blown flaps"],
    "控制方式":["控制方式","Controls"],"全动平尾":["全動平尾","Slab tailplanes"],
    "前轮":["前輪","Nose wheels"],"主轮":["主輪","Main wheels"],
    "进气调节":["進氣調節","Inlet control"],"三段斜板":["三段斜板","Three-panel ramps"],
    "机头雷达罩":["機頭雷達罩","Nose radome"],"机载脉冲雷达":["機載脈衝雷達","Pulsed radar"],
    "台风-M":["颱風-M","Taifun-M"],"座椅参考":["座椅參考","Seat type"],
    "座椅质量":["座椅質量","Seat mass"],"离轨速度":["離軌速度","Rail exit speed"],
    "助推时长":["助推時間","Boost duration"],"伞面面积":["傘面積","Canopy area"],
    "伞绳长度":["傘繩長度","Suspension lines"],"KS-4 · 拟合":["KS-4 · 擬合","KS-4 model"],
    "概览":["概覽","Overview"],"参数":["參數","Data"],"机体":["機體","Airframe"],
    "发动机":["發動機","Engines"],"雷达":["雷達","Radar"],"传感器":["感測器","Sensors"],"救生":["救生","Escape"],
    "挂载":["掛載","Stores"],"试算":["試算","Performance"],"接地":["接地","Landing"],
    "原理":["原理","Principle"],"转子":["轉子","Rotors"],"适用机型":["適用機型","Aircraft"],
    "其他挂载":["其他掛載","Other stores"],"演示":["演示","Demo"],"充填":["充填","Fuel"],
    "历史":["歷史","History"],"机长":["機長","Length"],"翼展":["翼展","Span"],
    "翼面积":["翼面積","Wing area"],"机内燃油":["機內燃油","Internal fuel"],
    "设计正过载":["設計正過載","Load limit"],"动力":["動力","Powerplant"],
    "装备空重":["裝備空重","Equipped empty mass"],"满内油质量":["滿內油質量","Full-fuel mass"],
    "满油翼载":["滿油翼載","Wing loading, full fuel"],"展弦比":["展弦比","Aspect ratio"],
    "参考弦长":["參考弦長","Reference chord"],"临界迎角":["臨界迎角","Critical incidence"],
    "襟翼最大偏角":["襟翼最大偏角","Full flap angle"],"起落架行程时间":["起落架行程時間","Gear travel time"],
    "满油静推重比":["滿油靜推重比","Static T/W, full fuel"],"承重支柱":["承重支柱","Gear legs"],
    "发动机型号":["發動機型號","Engine model"],"动力类型":["動力類型","Engine type"],
    "装机数量":["裝機數量","Engines fitted"],"单台额定推力":["單臺額定推力","Rated thrust per engine"],
    "全机静推力":["全機靜推力","Total static thrust"],"双排合计静推力":["雙排合計靜推力","Static thrust, both rows"],
    "单台额定轴功率":["單臺額定軸功率","Rated shaft power"],"额定桨转速":["額定槳轉速","Rated propeller speed"],
    "桨盘直径":["槳盤直徑","Propeller diameter"],"每台前后两排":["每臺前後兩排","Blades, front + rear"],
    "前后每排桨叶":["前後每排槳葉","Blades per row"],"装机参考":["裝機參考","Installed on"],
    "机组控制":["機組控制","Flight control"],"机型类别":["機型類別","Aircraft class"],
    "模拟机组":["模擬機組","Simulated crew"],"座椅":["座椅","Seats"],"固定座椅":["固定座椅","Fixed"],
    "雷达配置":["雷達配置","Equipment"],"运输机导航设备":["運輸機導航設備","Navigation equipment"],
    "类别":["類別","Purpose"],"导航与气象观测":["導航與氣象觀測","Navigation and weather"],
    "天线位置":["天線位置","Antenna position"],"具体布置待核实":["具體佈置待核實","Unconfirmed"],
    "雷达原理":["雷達原理","Principles"],"雷达与回波":["雷達與回波","Radar echoes"],
    "信号处理":["訊號處理","Signal processing"],"接触点与航迹":["接觸點與航跡","Contacts and tracks"],
    "供电":["供電","Electrical supply"],"电源与母线":["電源與匯流排","Power and buses"],
    "推力与油门":["推力與油門","Thrust and throttle"],"进气道与进气畸变":["進氣道與進氣畸變","Inlet distortion"],
    "转子与发动机仪表":["轉子與發動機儀表","Rotors and instruments"],"机体图鉴":["機體圖鑑","Aircraft"],
    "标准":["標準","Normal"],"材料应力":["材料應力","Stress"],"气动载荷":["氣動載荷","Aerodynamic loads"],
    "透明结构":["透明結構","X-ray"],"外观":["外觀","Exterior"],"内构":["內構","Cutaway"],
    "构造":["構造","Structure"],"相关":["相關","Related"],"扫描":["掃描","Scan"],"试验":["試驗","Test"],
    "组成":["構造","Structure"],"结构":["結構","Structure"],"工作原理":["工作原理","Operation"]}

static func term(label:String)->String:
    if not TERMS.has(label):return label
    return B.words(label,TERMS[label][0],TERMS[label][1])

func _action(i:int)->void:
    open_section.call(i)

func _actions(titles:Array)->void:
    var total:=titles.size()
    var primary:=minf(168.,span*.25)
    var open:=C.button(self,B.words("模型","模型","Model"),margin,8.,primary,42.,
        _action.bind(-1),"primary","cube" if primary>146. else "",16)
    open.name="InspectModel"
    var width:=(span-primary-10.)/maxi(total,1)
    for i in total:
        var label:=term("参数" if i==0 else titles[i])
        if N.locale=="en" and width<99. and titles[i]=="试算":label="Calc."
        var button:=C.button(self,label,margin+primary+10.+width*i,8.,width-2.,42.,
            _action.bind(i),"ghost","",16)
        button.name="OpenSection"+str(i)
        button.tooltip_text=label
        button.add_theme_font_size_override("font_size",clampi(floori(16.*(width-12.)/
            maxf(1.,C.font().get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)),12,16))
        for state in ["normal","pressed","hover","disabled"]:
            var box:=button.get_theme_stylebox(state).duplicate()
            box.content_margin_left=3.
            box.content_margin_right=3.
            button.add_theme_stylebox_override(state,box)
    C.divider(self,margin,57.,span,1.,C.RULE)

func _open_photo()->void:
    if is_instance_valid(zoom):return
    zoom=Control.new()
    zoom.name="Photograph"
    C.full(self,zoom)
    C.divider(zoom,0.,0.,size.x,size.y,B.paper())
    C.button(zoom,B.words("返回正文","返回正文","Back to article"),margin,5.,184.,42.,close_photo,
        "secondary","arrow--left",16).name="ClosePhoto"
    var reader:=ScrollContainer.new()
    reader.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(zoom,reader,margin,56.,size.x-margin-4.,size.y-60.)
    var body:=Control.new()
    body.size_flags_horizontal=SIZE_EXPAND_FILL
    reader.add_child(body)
    var captions:Array[Label]=[]
    body.custom_minimum_size.y=PHOTO.draw(body,id,0.,0.,span,maxf(size.y-199.,240.),captions,Callable(),"Full")

func close_photo()->bool:
    if not is_instance_valid(zoom):return false
    remove_child(zoom)
    zoom.queue_free()
    zoom=null
    return true

func _timeline(history:Array,x:float,y:float,w:float)->float:
    y=B.chapter(sheet,B.words("历史沿革","歷史沿革","History"),x,y,w,heights)
    heights.back().name="Chronology"
    var n:=0
    for row in history:
        var source:bool=row[0] in ["资料","資料","Sources"]
        var text:String=row[1]
        if text.is_empty():continue
        if source:
            C.divider(sheet,x,y,w,1.,C.RULE)
            y=B.paragraph(sheet,term(row[0])+"    "+text,x,y+11.,w,14,C.MUTED,heights)+12.
            continue
        var marker:=date.search(str(row[0])+" "+text)
        var year:=marker.get_string() if marker!=null else ""
        var dx:=x+22.
        var top:=y
        var heading:String=row[0]
        if not year.is_empty() and not heading.contains(year):
            heading=year+"    "+heading
        y=B.prose(sheet,heading,dx,y+2.,w-22.,heights,19,C.PALE,true,3)
        heights.back().name="Period"+str(n)
        y=B.prose(sheet,text,dx,y+3.,w-22.,heights,18,C.INK,false,7)+16.
        heights.back().name="Event"+str(n)
        C.divider(sheet,x+3.,top+12.,1.,y-top-6.,C.RULE)
        C.divider(sheet,x,top+10.,7.,7.,C.PALE)
        n+=1
    return y

func _facts(items:Array,x:float,y:float,w:float)->float:
    if items.is_empty():return y
    y=B.chapter(sheet,B.words("模拟参数","模擬參數","Simulation data"),x,y+8.,w,heights)
    for i in mini(items.size(),6):
        var row:Array=items[i]
        if row.size()<3:continue
        C.divider(sheet,x,y,w)
        var title:=term(str(row[1]))
        var end:=B.paragraph(sheet,title,x,y+8.,w*.42,15,C.MUTED,heights)
        var value:=str(row[2])
        var right:=B.paragraph(sheet,value,x+w*.435,y+8.,w*.565,16,C.INK,heights)
        heights.back().horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        y=maxf(end,right)+3.
    return y+14.

func _related(sections:Array,x:float,y:float,w:float)->float:
    var targets:Dictionary={}
    for chapter in sections:
        if chapter.size()<2:continue
        for row in chapter[1]:
            if row.size()<4 or row[3]=="" or targets.has(row[3]):continue
            var key:=str(row[3])
            var title:=str(row[2])
            if key.begins_with("wiki/") and str(row[1])!=title:
                title=term(str(row[1]))+"    "+title
            targets[key]=title
            if targets.size()==8:break
        if targets.size()==8:break
    if targets.is_empty():return y
    y=B.chapter(sheet,B.words("参阅","參閱","See also"),x,y+6.,w,heights)
    for key in targets:
        var link:=B.link(sheet,str(targets[key]),x,y,w,go.bind(key))
        y+=link.size.y+2.
    return y+14.

func setup(code:String,titles:Array,sections:Array,history:Array,preview:Texture2D,inspect:Callable,follow:Callable)->void:
    name="ModelArticle"
    id=code
    open_section=inspect
    go=follow
    date.compile("(?<![0-9])(?:19|20)[0-9]{2}(?![0-9])")
    margin=clampf(size.x*.036,26.,56.)
    span=size.x-2.*margin
    C.divider(self,0.,0.,size.x,size.y,B.paper())
    _actions(titles)
    scroll.name="Reading"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,margin,58.,size.x-margin-5.,size.y-60.)
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(sheet)
    var wide:=span>=625.
    var left:=floorf(span*.49) if wide else span
    var gutter:=clampf(span*.044,29.,64.)
    var right:=span-left-gutter if wide else span
    var column:=left+gutter if wide else 0.
    var y:=24.
    if not code.is_empty():
        y=PHOTO.draw(sheet,code,0.,y,left,clampf(size.y*.54,227.,440.),heights,_open_photo)
    elif preview!=null:
        var area:=minf(left*.58,clampf(size.y*.5,200.,394.))
        C.divider(sheet,0.,y,left,area,C.CANVAS)
        var model:=TextureRect.new()
        model.name="ModelPlate"
        model.texture=preview
        model.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        model.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        model.mouse_filter=Control.MOUSE_FILTER_IGNORE
        C.place(sheet,model,0.,y,left,area)
        y=B.paragraph(sheet,B.words("图 1    模拟器三维模型","圖 1    模擬器三維模型","Fig. 1    Simulator model"),0.,y+area+9.,left,15,C.MUTED,heights)+14.
    var lead:String=recognition(code) if FORM.has(code) else sections[0][0]
    y=B.chapter(sheet,B.words("外形与构造","外形與構造","Design"),0.,y+4.,left,heights)
    y=B.prose(sheet,lead,0.,y,left,heights,18,C.INK)+12.
    var aux:=24. if wide else y+8.
    if not history.is_empty():
        aux=_timeline(history,column,aux,right)
    else:
        aux=B.chapter(sheet,B.words("工作原理","工作原理","Operation"),column,aux,right,heights)
        for i in range(1,sections.size()):
            if not str(sections[i][0]).is_empty():
                aux=B.prose(sheet,sections[i][0],column,aux,right,heights,18,C.INK)+14.
    y=_facts(sections[0][1],0.,y if wide else aux+8.,left)
    aux=_related(sections,column,aux if wide else y,right)
    sheet.custom_minimum_size.y=maxf(y,aux)+36.
