# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The article and the inspection bench share one exhibit and its catalogue.
## Reading never drives a control or requests another simulation.
const C=preload("res://carbon.gd")
const B=preload("res://handbook.gd")
const PHOTO=preload("res://handbook_photo.gd")
const N=preload("res://designations.gd")
var scroll:ScrollContainer
var sheet:Control
var heights:Array[Label]=[]
var zoom:Control
var id:=""
var open_section:Callable
var go:Callable
var margin:=0.
var span:=0.

# One introduction for the aircraft on the model bench and in its article.
# Photographs are captioned separately, including other airframes of the type.
const FORM:={
    "Su-15TM":[
        "苏‑15TM 是苏联国土防空部队使用的双发截击机。与苏霍伊早期的机头进气设计相比，侧面进气为机载雷达腾出了完整的机鼻空间。TM 型结合改进雷达、两台 R‑13‑300 发动机和外段后掠角较小的机翼，还能从发动机引气，帮助襟翼在进近时维持升力。",
        "蘇‑15TM 是蘇聯國土防空部隊使用的雙發截擊機。與蘇霍伊早期的機頭進氣設計相比，側面進氣為機載雷達騰出了完整的機鼻空間。TM 型結合改進雷達、兩臺 R‑13‑300 發動機和外段後掠角較小的機翼，還能從發動機引氣，幫助襟翼在進近時維持升力。",
        "The Su-15TM was a twin-engine interceptor for the Soviet air defence forces. Moving the intakes to the sides freed the entire nose for a radar. The TM combined revised radar equipment and R-13-300 engines with a wing of reduced outer sweep. Compressor air blown over the flaps helped maintain lift on approach."],
    "An-22":[
        "安东诺夫安‑22 安泰是为运送大型、重型货物研制的高翼运输机。高置机翼为宽敞货舱让出空间，尾部坡道允许车辆直接驶入。四台 NK‑12 系列涡桨发动机各带动两排反向旋转的螺旋桨，主轮分布在机身两侧。量产后期的安‑22A 改进了机载设备和运行可靠性。",
        "安東諾夫安‑22 安泰是為運送大型、重型貨物研制的高翼運輸機。高置機翼為寬敞貨艙讓出空間，尾部坡道允許車輛直接駛入。四臺 NK‑12 系列渦槳發動機各帶動兩排反向旋轉的螺旋槳，主輪分布在機身兩側。量產後期的安‑22A 改進了機載設備和運行可靠性。",
        "Antonov designed the An-22 Antei for outsized cargo. The high wing leaves a broad hold unobstructed and a rear ramp gives vehicles direct access. Four NK-12 turboprops each turn two rows of propellers in opposite directions. The later An-22A introduced equipment and reliability improvements."],
    "F-20":[
        "诺斯罗普把虎鲨设计成一种能接替 F‑5 的轻型战斗机。用户熟悉的双侧进气布局保留了下来，后机身却为一台 F404 重新设计。发动机的变化使飞机仍能保持小巧，同时有更多推力可供爬升和加速。新雷达和座舱也随试飞逐步完善，最终只有三架原型机进入飞行试验。",
        "諾斯羅普把虎鯊設計成一種能接替 F‑5 的輕型戰斗機。用戶熟悉的雙側進氣布局保留了下來，後機身卻為一臺 F404 重新設計。發動機的變化使飛機仍能保持小巧，同時有更多推力可供爬升和加速。新雷達和座艙也隨試飛逐步完善，最終只有三架原型機進入飛行試驗。",
        "Northrop designed the Tigershark as a light fighter for operators looking beyond the F-5. Its side intakes remained, but the rear fuselage was rebuilt around one F404 in place of two J85s. The new engine offered more thrust for climb and acceleration in an aircraft of similar size. Radar and cockpit equipment evolved across three flying prototypes."],
    "MiG-29A":[
        "米格‑29 是苏联为前线航空兵研制的双发战斗机。设计人员把两台发动机分开，在它们之间保留宽大的升力面，又把翼根前缘一直延伸到座舱两侧。早期单座型 9.12 还在进气道上方留有辅助进气口，地面滑行时可以减少跑道杂物被吸入发动机的机会。",
        "米格‑29 是蘇聯為前線航空兵研制的雙發戰斗機。設計人員把兩臺發動機分開，在它們之間保留寬大的升力面，又把翼根前緣一直延伸到座艙兩側。早期單座型 9.12 還在進氣道上方留有輔助進氣口，地面滑行時可以減少跑道雜物被吸入發動機的機會。",
        "The MiG-29 was designed for Soviet front-line aviation. Its widely spaced engines leave a broad lifting surface between them, and the wing roots extend forward alongside the cockpit. The early single-seat 9.12 also had auxiliary intakes above the main ducts to keep runway debris out of the engines during ground operation."],
    "F-15C":[
        "F‑15C 是鹰式家族的单座制空型。高置机翼与宽大的中央机身共同产生升力，两台发动机分别由可调进气道供气。与早期 A 型相比，C 型增加了内部燃油，起落架也为更大的起飞重量作了调整。这些改动让空军能为同一架飞机安排更长的巡逻任务。",
        "F‑15C 是鷹式家族的單座制空型。高置機翼與寬大的中央機身共同產生升力，兩臺發動機分別由可調進氣道供氣。與早期 A 型相比，C 型增加了內部燃油，起落架也為更大的起飛重量作了調整。這些改動讓空軍能為同一架飛機安排更長的巡邏任務。",
        "The F-15C is the single-seat air-superiority version of the Eagle. A broad centre fuselage contributes lift alongside the high-mounted wings, while each engine has its own variable intake. Compared with the F-15A, the C carried more fuel internally and had stronger landing gear for the higher take-off weight, giving operators more latitude to plan long patrols."],
    "J-7G":[
        "歼‑7G 是歼‑7 系列后期的单座轻型歼击机。早期歼‑7 的三角翼适合高速飞行，在低速转弯和进近时却需要较大的迎角。歼‑7E 改用内外段后掠角不同的双三角翼，G 型继承了这副机翼，并把改进重点放在雷达、平视显示器和驾驶员视野上。",
        "殲‑7G 是殲‑7 系列後期的單座輕型殲擊機。早期殲‑7 的三角翼適合高速飛行，在低速轉彎和進近時卻需要較大的迎角。殲‑7E 改用內外段後掠角不同的雙三角翼，G 型繼承了這副機翼，并把改進重點放在雷達、平視顯示器和駕駛員視野上。",
        "The J-7G was a late single-seat development of the J-7. The original delta favoured high speed but needed a high angle of attack in slow turns and on approach. The J-7E reduced the sweep of the outer wing panels. The G retained this double delta and concentrated on radar, the head-up display and the pilot’s field of view."],
    "B737-800":[
        "20 世纪 90 年代，波音以“新一代 737”（NG）为名推广一批改进型客机。737‑800 是其中的加长型，面向客流量较大的中短程航线。它保留单通道、每排六座的常见布局，采用面积更大的机翼和 CFM56‑7B 发动机。机翼下方离地空间有限，发动机进气口的下缘因而较平。",
        "20 世紀 90 年代，波音以「新一代 737」（NG）為名推廣一批改進型客機。737‑800 是其中的加長型，面向客流量較大的中短程航線。它保留單走道、每排六座的常見配置，採用面積更大的機翼和 CFM56‑7B 發動機。機翼下方離地空間有限，發動機進氣口的下緣因而較平。",
        "In the 1990s Boeing marketed a family of redesigned jets as the Next-Generation 737 (NG). The 737-800 was a stretch for busy short and medium routes. It kept the familiar six-abreast, single-aisle cabin and introduced a revised wing and CFM56-7B engines. A low fuselage eases ground handling but leaves little space under the engines, giving the intake lip its flattened lower edge."],
    "F-5A":[
        "F‑5A 自由战士源于诺斯罗普的轻型飞机研究。两台小型 J85 发动机让设计人员能在紧凑机身中保留双发配置。简单的机载设备和较低的保障需求有利于出口，多个国家后来还建立了本地生产线。F‑5A 是早期单座型，与配有火控雷达、机体也有变化的 F‑5E 分属不同发展阶段。",
        "F‑5A 自由戰士源于諾斯羅普的輕型飛機研究。兩臺小型 J85 發動機讓設計人員能在緊湊機身中保留雙發配置。簡單的機載設備和較低的保障需求有利于出口，多個國家後來還建立了本地生產線。F‑5A 是早期單座型，與配有火控雷達、機體也有變化的 F‑5E 分屬不同發展階段。",
        "Northrop’s early single-seat F-5A Freedom Fighter grew from a study of lightweight aircraft. Two small J85s made twin-engine power possible in a compact airframe. Simple equipment and modest support requirements encouraged exports and local production. The later F-5E had a revised airframe and added a fire-control radar."],
    "J-8I":[
        "歼‑8I 在早期歼‑8 基础上增加了夜间和复杂天气条件下执行截击任务所需的设备。它保留机头进气、细长机身和两台涡喷发动机的布局。新雷达仍要装在进气锥内，这个空间限制也解释了后续歼‑8II 为什么改用机身两侧进气。",
        "殲‑8I 在早期殲‑8 基礎上增加了夜間和複雜天氣條件下執行截擊任務所需的設備。它保留機頭進氣、細長機身和兩臺渦噴發動機的布局。新雷達仍要裝在進氣錐內，這個空間限制也解釋了後續殲‑8II 為什么改用機身兩側進氣。",
        "The J-8I extended the earlier J-8’s interception role into darkness and poor weather. It retained the long fuselage, nose intake and twin turbojets. Its radar still had to fit inside the intake cone. The limited space there helps explain why the later J-8II moved its intakes to the sides of the fuselage."],
    "J-10A":[
        "歼‑10A 是成都研制的单座、单发多用途战斗机。主翼前方的一对全动鸭翼参与俯仰控制，也会改变流过主翼的气流。电传操纵系统协调鸭翼和主翼后缘舵面，让它们在巡航、转弯和进近时分担不同的工作。A 型代表这一系列早期投入使用的单座构型。",
        "殲‑10A 是成都研制的單座、單發多用途戰斗機。主翼前方的一對全動鴨翼參與俯仰控制，也會改變流過主翼的氣流。電傳操縱系統協調鴨翼和主翼後緣舵面，讓它們在巡航、轉彎和進近時分擔不同的工作。A 型代表這一系列早期投入使用的單座構型。",
        "The J-10A was an early operational single-seat version of Chengdu’s single-engine multirole fighter. Its all-moving foreplanes control pitch and alter the flow reaching the delta wing. Fly-by-wire controls coordinate them with the trailing-edge surfaces as the balance between lift and pitch control changes in cruise, turns and approach."],
    "F-CK-1A":[
        "经国号是台湾在 1980 年代启动的轻型战斗机项目，F‑CK‑1A 是单座生产型。研制单位同时推进机体、动力、航电和配套装备，最终采用两台小型加力涡扇、翼根边条和电传操纵。双座 B 型保留了主要布局，增加了后座以承担改装训练。",
        "經國號是臺灣在 1980 年代啟動的輕型戰斗機項目，F‑CK‑1A 是單座生產型。研制單位同時推進機體、動力、航電和配套裝備，最終採用兩臺小型加力渦扇、翼根邊條和電傳操縱。雙座 B 型保留了主要布局，增加了後座以承擔改裝訓練。",
        "The single-seat F-CK-1A was the production version of Taiwan’s Indigenous Defense Fighter project, launched in the 1980s. The airframe, powerplant, avionics and associated equipment were developed in parallel. Its two compact afterburning turbofans, leading-edge extensions and fly-by-wire controls were retained in the two-seat B model used for conversion training."],
    "J-12":[
        "南昌的歼‑12 是一次把战斗机尽量做轻、做小的试验。研制团队希望降低对长跑道和地面保障的依赖，因而选择单台涡喷发动机和简单的机头进气布局。飞行试验暴露出高速气动问题，改进型重新设计了部分外形。它停留在原型机阶段，留存飞机记录了这条不同于歼‑7 的设计路线。",
        "南昌的殲‑12 是一次把戰斗機盡量做輕、做小的試驗。研制團隊希望降低對長跑道和地面保障的依賴，因而選擇單臺渦噴發動機和簡單的機頭進氣布局。飛行試驗暴露出高速氣動問題，改進型重新設計了部分外形。它停留在原型機階段，留存飛機記錄了這條不同于殲‑7 的設計路線。",
        "Nanchang’s J-12 explored how small and light a jet fighter could be. A single turbojet and a simple nose intake suited a brief that emphasised short runways and modest ground support. Flight tests revealed high-speed aerodynamic problems and the later prototypes were reshaped. The programme ended before series production."],
    "Trident-1E":[
        "三叉戟最初为英国欧洲航空的中短程航线研制。三台发动机集中在机尾，机翼下方因此能留给增升装置。1E 是面向出口的改型，调整了座位和燃油容量。英国机场常有浓雾，航空公司希望能在低能见度下维持航班。三叉戟系列因此很早就把自动着陆系统用于定期客运。",
        "三叉戟最初為英國歐洲航空的中短程航線研制。三臺發動機集中在機尾，機翼下方因此能留給增升裝置。1E 是面向出口的改型，調整了座位和燃油容量。英國機場常有濃霧，航空公司希望能在低能見度下維持航班。三叉戟系列因此很早就把自動著陸系統用於定期客運。",
        "The Trident was designed for British European Airways’ short and medium routes. Three rear engines left the wing free for high-lift devices. The export 1E revised cabin and fuel capacity. The family was also an early adopter of automatic landing in scheduled passenger service, an important development for operations in British fog."],
    "Tu-154":[
        "图‑154 是苏联为替换多种中程客机而研制的三发喷气客机。后置发动机使进气口远离地面，多轮主起落架把重量分散到较大的接地面积上。M 型换装 D‑30KU‑154 系列发动机，并调整了机身后段和机翼增升装置，以改善航线运营中的油耗和噪声表现。",
        "圖‑154 是蘇聯為替換多種中程客機而研制的三發噴氣客機。後置發動機使進氣口遠離地面，多輪主起落架把重量分散到較大的接地面積上。M 型換裝 D‑30KU‑154 系列發動機，并調整了機身後段和機翼增升裝置，以改善航線運營中的油耗和噪聲表現。",
        "The Tu-154 was intended to replace several Soviet medium-range airliners. Its three rear-mounted engines kept the intakes clear of the ground and the multi-wheel main gear distributed the load over a large area. The M adopted D-30KU-154 engines and revised the aft fuselage and high-lift devices to improve fuel economy and noise performance."],
    "Lightning-F6":[
        "英国电气闪电是为快速爬升而研制的超声速截击机。两台埃文发动机一上一下、前后错开，机身因此可以做得较窄，但进气道、喷管和油箱必须共享有限的内部空间。F.6 通过扩大的腹部油箱和新的机翼增加续航能力，是英国皇家空军最后使用的单座闪电改型之一。",
        "英國電氣閃電是為快速爬升而研制的超聲速截擊機。兩臺埃文發動機一上一下、前後錯開，機身因此可以做得較窄，但進氣道、噴管和油箱必須共享有限的內部空間。F.6 通過擴大的腹部油箱和新的機翼增加續航能力，是英國皇家空軍最後使用的單座閃電改型之一。",
        "The English Electric Lightning was designed to climb quickly. Staggering two Avon engines vertically kept the fuselage narrow, leaving a difficult packaging problem for the ducts, jet pipes and fuel tanks. The F.6 gained endurance through a larger ventral tank and a revised wing. It was among the last single-seat versions in RAF service."],
    "B-52H":[
        "B‑52H 是波音同系列远程轰炸机最后一个量产改型。它用八台 TF33 涡扇取代较早型号的涡喷，改善长途巡航时的燃油消耗。细长机翼在载荷下会明显弯曲，主起落架集中在机身下方，外翼另设小轮，在地面支撑低垂的翼尖。",
        "B‑52H 是波音同系列遠程轟炸機最後一個量產改型。它用八臺 TF33 渦扇取代較早型號的渦噴，改善長途巡航時的燃油消耗。細長機翼在載荷下會明顯彎曲，主起落架集中在機身下方，外翼另設小輪，在地面支撐低垂的翼尖。",
        "The B-52H was the last production version of Boeing’s long-range bomber. Eight TF33 turbofans replaced the turbojets of earlier models to reduce fuel use on long flights. The long, slender wings flex considerably under load. The main gear sits beneath the fuselage, while small outrigger wheels support the outboard wings on the ground."],
    "Mirage-2000-5":[
        "幻影 2000‑5 是达索在幻影 2000 基础上发展出的航电改进型。它保留单发无尾三角翼布局，通过升降副翼控制俯仰和滚转。主要变化集中在多功能雷达、任务计算机与座舱显示。台湾采用的单座版本称为 2000‑5EI，双座型称为 2000‑5DI。",
        "幻影 2000‑5 是達索在幻影 2000 基礎上發展出的航電改進型。它保留單發無尾三角翼布局，通過升降副翼控制俯仰和滾轉。主要變化集中在多功能雷達、任務計算機與座艙顯示。臺灣採用的單座版本稱為 2000‑5EI，雙座型稱為 2000‑5DI。",
        "Dassault developed the Mirage 2000-5 around a new avionics suite. The single-engine, tailless delta and its combined pitch and roll surfaces remained. The major changes came in the multimode radar, mission computers and cockpit displays. Taiwan’s single-seat aircraft were designated 2000-5EI and its two-seat aircraft 2000-5DI."],
    "H-6N":[
        "轰‑6N 属于轰‑6 家族的后期改型。轰‑6 系列从图‑16 的双发后掠翼布局发展而来，几代改进先后涉及动力、航电和任务设备。N 型在机头上方增加空中受油装置，改变了远距离飞行时补充燃油的方式。它与轰‑6K 都采用并列驾驶席，机组其他成员在后方工作。",
        "轟‑6N 屬于轟‑6 家族的後期改型。轟‑6 系列從圖‑16 的雙發後掠翼布局發展而來，幾代改進先後涉及動力、航電和任務設備。N 型在機頭上方增加空中受油裝置，改變了遠距離飛行時補充燃油的方式。它與轟‑6K 都採用并列駕駛席，機組其他成員在後方工作。",
        "The H-6N is a late version of the H-6, a family descended from the twin-engine, swept-wing Tu-16. Successive versions changed the engines, avionics and mission equipment. The N introduced a refuelling probe above the nose, giving the crew another way to take on fuel during long flights. As in the H-6K, the pilots sit side by side."],
    "A340-313":[
        "A340‑313 属于空客 A340‑300 远程宽体客机系列。它与双发 A330 共享许多机身、机翼和驾驶舱设计，却把推力分配给四台 CFM56‑5C。上世纪九十年代，四发方案让航空公司在远离备降机场的远洋航线上有更大的选线余地。机腹中央另有一组主轮，分摊重载时的地面载荷。",
        "A340‑313 屬于空客 A340‑300 遠程寬體客機系列。它與雙發 A330 共享許多機身、機翼和駕駛艙設計，卻把推力分配給四臺 CFM56‑5C。上世紀九十年代，四發方案讓航空公司在遠離備降機場的遠洋航線上有更大的選線余地。機腹中央另有一組主輪，分攤重載時的地面載荷。",
        "The A340-313 is a long-range member of the A340-300 family. It shared much of its fuselage, wing and cockpit design with the twin-engine A330, but used four CFM56-5Cs. In the 1990s this gave airlines greater freedom to plan oceanic routes far from diversion airports. A centre landing gear shares the weight on the ground."]}

static func recognition(code:String)->String:
    if not FORM.has(code):return ""
    var notes:Array=FORM[code]
    return notes[0] if N.locale=="zh_CN" else notes[1] if N.locale=="zh_TW" else notes[2]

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
    "试听":["試聽","Listen"],"展品说明":["展品說明","Exhibit"],
    "其他挂载":["其他掛載","Other stores"],"演示":["演示","Demo"],"充填":["充填","Fuel"],
    "查看资料":["查看資料","Reference"],"机长":["機長","Length"],"翼展":["翼展","Span"],
    "翼面积":["翼面積","Wing area"],"机内燃油":["機內燃油","Internal fuel"],
    "设计正过载":["設計正過載","Load limit"],"动力":["動力","Powerplant"],
    "装备空重":["裝備空重","Equipped empty mass"],"满内油质量":["滿內油質量","Full-fuel mass"],
    "满油翼载":["滿油翼載","Wing loading, full fuel"],"展弦比":["展弦比","Aspect ratio"],
    "参考弦长":["參考弦長","Reference chord"],"临界迎角":["臨界迎角","Critical incidence"],
    "襟翼最大偏角":["襟翼最大偏角","Full flap angle"],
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
    "内饰":["內飾","Cockpit"],"正侧":["正側","Side"],"正前":["正前","Front"],"俯视":["俯視","Top"],"仰视":["仰視","Below"],
    "左侧":["左側","Left"],"右侧":["右側","Right"],"前方":["前方","Ahead"],"仪表":["儀表","Panel"],
    "标准":["標準","Normal"],"材料应力":["材料應力","Stress"],"气动载荷":["氣動載荷","Aerodynamic loads"],
    "透明结构":["透明結構","X-ray"],"外观":["外觀","Exterior"],"内构":["內構","Cutaway"],
    "构造":["構造","Structure"],"相关":["相關","Related"],"扫描":["掃描","Scan"],"试验":["試驗","Test"],
    "组成":["構造","Structure"],"结构":["結構","Structure"],"工作原理":["工作原理","Operation"]}

static func term(label:String)->String:
    if not TERMS.has(label):return label
    return B.words(label,TERMS[label][0],TERMS[label][1])

const STUDIES=preload("res://wiki_studies.gd")
const REFERENCES=preload("res://wiki_references.gd")
var notes:=preload("res://handbook_notes.gd").new()
var headings:Array=[]
var offsets:Array[int]=[]
var index:OptionButton
var previous_focus:Control

func _mark(title:String,y:float)->void:
    headings.append(title)
    offsets.append(maxi(0,roundi(y-14.)))

func _jump(i:int)->void:
    notes.origin=-1
    scroll.scroll_vertical=offsets[i]
    _locate()

func _locate(_value:=0.)->void:
    if index==null:return
    var top:=scroll.scroll_vertical
    var at_end:=top>0 and top+scroll.size.y>=sheet.size.y-2.
    var i:=offsets.size()-1
    while i>0 and offsets[i]>top+2 and not at_end:i-=1
    if i!=index.selected:index.select(i)

func _actions(titles:Array)->void:
    var primary:=clampf(span*.17,104.,164.)
    var open:=C.button(self,B.words("查看模型","查看模型","View model"),margin,8.,primary,42.,
        open_section.bind(-1),"primary","cube" if primary>146. else "",16)
    open.name="InspectModel"
    var nav:=clampf(span*.19,128.,200.)
    var x:=margin+primary+8.
    index=C.field(self,headings,0,x,8.,nav,42.,_jump)
    index.name="ArticleIndex"
    index.accessibility_name=B.words("页内目录","頁內目錄","Contents")
    index.tooltip_text=index.accessibility_name
    index.add_theme_font_size_override("font_size",15)
    scroll.get_v_scroll_bar().value_changed.connect(_locate)
    x+=nav+8.
    var room:=span+margin-x
    var order:=range(titles.size())
    var inside:=titles.find("内饰")
    if inside>0:
        order.erase(inside)
        order.insert(1,inside)
    var names:=[]
    var needed:=0.
    for i in order:
        var label:=term("参数" if i==0 else titles[i])
        names.append(label)
        needed+=B.text_width(label,C.font(),14)+18.
    # Keep every chapter reachable on narrow screens and in wider translations.
    if needed>room:
        var chapters:=C.field(self,names,0,x,8.,room,42.,func(slot:int):open_section.call(order[slot]))
        chapters.name="ModelChapters"
        chapters.allow_reselect=true
        chapters.add_theme_font_size_override("font_size",15)
        chapters.tooltip_text=B.words("模型分栏","模型分欄","Model sections")
    else:
        var extra:=(room-needed)/maxi(1,order.size())
        for slot in order.size():
            var label:String=names[slot]
            var width:=B.text_width(label,C.font(),14)+18.+extra
            var button:=C.button(self,label,x,8.,width-2.,42.,open_section.bind(order[slot]),"ghost","",14)
            button.name="OpenSection"+str(order[slot])
            button.tooltip_text=label
            for state in ["normal","pressed","hover","disabled"]:
                var box:=button.get_theme_stylebox(state).duplicate()
                box.content_margin_left=3.
                box.content_margin_right=3.
                button.add_theme_stylebox_override(state,box)
            x+=width
    C.divider(self,margin,57.,span,1.,C.RULE)

# Additional plates illustrate a particular passage. Index 0 is the first
# paragraph after the overview. They never shift when another image is absent.
const PLATES:={
    "F-15C":{0:"engine-F100-PW-220",3:"eagle-tail"},
    "B737-800":{0:"engine-CFM56-7B26"},
    "MiG-29A":{1:"seat-MiG-29A",2:"store-7"},
    "An-22":{2:"engine-NK12MA"},
    "Lightning-F6":{2:"store-36"},
    "F-CK-1A":{0:"store-30"}}

# These are reading cues. The photographer's caption and licence stay
# attached to the image even when it is opened from another article.
const DETAILS:={
    "engine-F100-PW-220":["双发中的一台","One of the two engines"],
    "eagle-tail":["双垂尾与检修空间","Twin fins and maintenance access"],
    "seat-MiG-29A":["K‑36DM 的头靠与约束带","K-36DM headrest and restraints"],
    "store-7":["翼下的挂架与导轨","Underwing pylon and rail"]}

func _open_photo(code:="")->void:
    if is_instance_valid(zoom):return
    previous_focus=get_viewport().gui_get_focus_owner()
    for child in get_children():child.hide()
    var subject:=id if code.is_empty() else code
    zoom=PHOTO.viewer(self,subject,close_photo,PHOTO.number(sheet,subject))

func close_photo()->bool:
    if not is_instance_valid(zoom):return false
    remove_child(zoom)
    zoom.queue_free()
    zoom=null
    for child in get_children():child.show()
    if is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree():previous_focus.grab_focus()
    previous_focus=null
    return true

func _photo(code:String,tag:String,x:float,y:float,w:float)->float:
    if code.is_empty() or not PHOTO.available(code):return y
    if tag=="Study" and FORM.has(code):
        var fit:=id.begins_with("seat-") or id.begins_with("sensor-") or id.begins_with("engine-")
        var cue:=B.words("装机参考","裝機參考","Installation") if fit else B.words("机型对照","機型對照","Aircraft comparison")
        y=B.paragraph(sheet,cue+"    /    "+N.title(code),x,y,w,14,C.PALE,heights)+5.
    if tag.begins_with("PeriodPhoto") and DETAILS.has(code):
        y=B.prose(sheet,STUDIES.localized(DETAILS[code],N.locale),x,y,w,heights,18,C.PALE,true,4)+7.
    return PHOTO.draw(sheet,code,x,y,w,minf(316.,w*.68),heights,_open_photo.bind(code),tag)+12.

func _cover(preview:Texture2D,y:float,w:float)->float:
    if FORM.has(id) or PHOTO.available(id):
        return PHOTO.draw(sheet,id,0.,y,w,clampf(size.y*.48,222.,396.),heights,_open_photo)
    if preview==null:return y
    var area:=minf(w*.6,clampf(size.y*.47,185.,340.))
    C.divider(sheet,0.,y,w,area,C.CANVAS)
    var model:=TextureRect.new()
    model.name="ModelPlate"
    model.texture=preview
    model.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    model.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    model.mouse_filter=Control.MOUSE_FILTER_IGNORE
    C.place(sheet,model,0.,y,w,area)
    var subject:=get_parent().get_node_or_null("ArticleTitle") as Label
    var caption:=(subject.text+"    " if subject!=null else "")+B.words("模拟器三维模型 · 暂无对应实拍",
        "模擬器三維模型 · 暫無對應實拍","Simulator model · No matching photograph")
    var bottom:=B.paragraph(sheet,PHOTO.legend(PHOTO.number(sheet,id),caption),0.,y+area+9.,w,15,C.MUTED,heights)
    heights.back().name="ModelCaption"
    return bottom+15.

func _timeline(history:Array,study:Array,y:float,gutter:float)->float:
    var plates:Dictionary=PLATES.get(id,{})
    var paired:=gutter>0. and plates.size()==2
    var illustrated:=study.size()>2 and PHOTO.available(study[2])
    var wide:=gutter>0. and (illustrated or not plates.is_empty())
    var w:=floorf((span-gutter)*.55) if wide else span
    var x:=w+gutter if wide else 0.
    var other:=span-x
    var aux:=y
    var title:=B.words("发展沿革","發展沿革","Development")
    if id.begins_with("seat-") or id.begins_with("sensor-") or id in ["store-8","store-9"] or (id.begins_with("store-") and int(id.trim_prefix("store-")) in N.TANK_TYPES):
        title=B.words("装配与使用","裝配與使用","Installation")
    _mark(title,y)
    y=B.chapter(sheet,title,0.,y,w,heights)
    heights.back().name="Chronology"
    var count:=0
    if illustrated:
        aux=_photo(study[2],"Study",x,aux if wide else y,other)
        if not wide:y=aux
    for row in history:
        if row[0] in ["资料","資料","Sources"] or row[1].is_empty():continue
        var start:=y
        y=B.prose(sheet,row[0],21.,y+3.,w-21.,heights,19,C.PALE,true,3)
        heights.back().name="Period"+str(count)
        y=notes.prose(sheet,row[1],21.,y+5.,w-21.,heights,18,6)+19.
        heights.back().name="Event"+str(count)
        C.divider(sheet,3.,start+14.,1.,y-start-9.,C.RULE)
        C.divider(sheet,0.,start+12.,7.,7.,C.PALE)
        if not paired and plates.has(count):
            aux=_photo(plates[count],"PeriodPhoto"+str(count),x,maxf(aux,start) if wide else y,other)
            if not wide:y=aux
        count+=1
    y=maxf(y,aux)+8.
    if paired:
        var keys:=plates.keys()
        var half:=(span-gutter)*.5
        var a:=_photo(plates[keys[0]],"PeriodPhoto"+str(keys[0]),0.,y,half)
        var b:=_photo(plates[keys[1]],"PeriodPhoto"+str(keys[1]),half+gutter,y,half)
        y=maxf(a,b)
    return y

func _facts(items:Array,x:float,y:float,w:float)->float:
    if items.is_empty():return y
    y=B.chapter(sheet,B.words("模拟参数","模擬參數","Simulation data"),x,y,w,heights)
    for row in items:
        if row.size()<3:continue
        C.divider(sheet,x,y,w)
        var end:=B.paragraph(sheet,term(str(row[1])),x,y+8.,w*.42,15,C.MUTED,heights)
        var right:=B.paragraph(sheet,term(str(row[2])),x+w*.435,y+8.,w*.565,16,C.INK,heights)
        heights.back().horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        y=maxf(end,right)+5.
    return y+14.

func _related(sections:Array,x:float,y:float,w:float)->float:
    var targets:Dictionary={}
    for chapter in sections:
        if chapter.size()<2:continue
        for row in chapter[1]:
            if row.size()<4 or row[3]=="" or targets.has(row[3]):continue
            var key:=str(row[3])
            # The store switcher lists the entire collection. It is not a citation.
            if id.begins_with("store-") and key.begins_with("load/"):continue
            var label:=term(str(row[2]))
            if key.begins_with("wiki/") and term(str(row[1]))!=label:
                label=term(str(row[1]))+"    "+label
            targets[key]=label
            if targets.size()==8:break
        if targets.size()==8:break
    if targets.is_empty():return y
    y=B.chapter(sheet,B.words("参阅","參閱","See also"),x,y,w,heights)
    for key in targets:
        var link:=B.link(sheet,str(targets[key]),x,y,w,go.bind(key))
        y+=link.size.y+2.
    return y+14.

func _sources(history:Array,x:float,y:float,w:float)->float:
    var links:Array=REFERENCES.SOURCES.get(id,[])
    var note:=""
    for row in history:
        if row[0] in ["资料","資料","Sources"]:note=row[1]
    if links.is_empty() and note.is_empty():return y
    y=B.chapter(sheet,B.words("资料来源","資料來源","Sources"),x,y,w,heights)
    y=B.paragraph(sheet,note,x,y,w,15,C.MUTED,heights)+5.
    for source in links:
        y=B.source(sheet,source,x,y,w)
    return y

func setup(code:String,titles:Array,sections:Array,history:Array,preview:Texture2D,inspect:Callable,follow:Callable)->void:
    name="ModelArticle"
    id=code
    open_section=inspect
    go=follow
    margin=clampf(size.x*.036,22.,56.)
    span=size.x-2.*margin
    C.divider(self,0.,0.,size.x,size.y,B.paper())
    scroll=ScrollContainer.new()
    notes.prepare(code,scroll)
    sheet=Control.new()
    scroll.name="Reading"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,margin,58.,size.x-margin-5.,size.y-60.)
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(sheet)
    var wide:=span>=685.
    var gutter:=clampf(span*.04,28.,64.) if wide else 0.
    var left:=floorf((span-gutter)*.46) if wide else span
    var column:=left+gutter if wide else 0.
    var right:=span-column
    var y:=_cover(preview,22.,left)
    var overview:=B.words("简介","簡介","Overview")
    _mark(overview,0.)
    var aux:=B.chapter(sheet,overview,column,22. if wide else y,right,heights)
    aux=notes.prose(sheet,sections[0][0],column,aux,right,heights,19)+18.
    var study:=STUDIES.study(id,N.locale)
    if not study.is_empty():
        aux=B.prose(sheet,study[0],column,aux,right,heights,20,C.PALE,true,4)+4.
        heights.back().name="StudyTitle"
        aux=notes.prose(sheet,study[1],column,aux,right,heights,18,6)+16.
        heights.back().name="StudyText"
    y=maxf(y,aux)+10.
    if not history.is_empty():y=_timeline(history,study,y,gutter)
    else:
        for i in range(1,sections.size()):
            if str(sections[i][0]).is_empty():continue
            y=B.chapter(sheet,term(titles[i]),0.,y,span,heights)
            y=B.prose(sheet,sections[i][0],0.,y,span,heights,18,C.INK)+14.
    _mark(B.words("模拟参数","模擬參數","Simulation data"),y)
    aux=_facts(sections[0][1],0.,y,left)
    y=_related(sections,column,y if wide else aux,right)
    y=maxf(y,aux)+14.
    if not notes.items.is_empty():
        _mark(B.words("注释","註釋","Notes"),y)
        y=notes.draw(sheet,y,span,heights)
    _mark(B.words("资料来源","資料來源","Sources"),y)
    y=_sources(history,0.,y,span)
    sheet.custom_minimum_size.y=y+36.
    _actions(titles)
