# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Each exhibit has its own introduction, two dated or thematic sections
## and a source credit. Captions and model-specific limits stay separate.
## Reading sources and photo licences are listed in docs/component-photographs.md.
const SCRIPT=preload("res://zh_script.gd")
const TANKS:JSON=preload("res://handbook/tanks.json")
const EQUIPMENT:={
    "engine-RD-33":[
        ["RD‑33 是克里莫夫为米格‑29 研制的小涵道比加力涡扇。两台发动机分置于宽阔机身下方，机腹中央留下明显的凹槽。发动机外侧的整流罩、机翼根部和进气道一起形成机身的承力与升力结构。","Klimov developed the low-bypass, afterburning RD-33 for the MiG-29. Its two engines sit well apart under a broad lifting body. The conspicuous channel between them is a consequence of the whole aircraft layout, from the intakes to the tail."],
        ["一架新飞机的动力","Power for a new fighter"],
        ["米格‑29 原型机在 1977 年首飞。研制团队要把两台发动机装进一架前线战斗机，既要有足够的推力，又要限制直径和重量。两套转子可在不同转速下运转，分别适应低压和高压压气机的工作条件。","The MiG-29 prototype flew in 1977. Fitting two engines into a front-line fighter put a premium on low mass and a compact diameter. Two independent spools let the low- and high-pressure compressors run at different speeds."],
        ["从机队到馆藏","From service to preservation"],
        ["随着米格‑29 在多国服役，RD‑33 也进入各地的维修厂和训练机构。布拉格军事历史研究所于 2022 年购入一台实物。离开机身的发动机让人能看清外部管路、附件和机匣之间的空间。","MiG-29 operators built up overhaul and training facilities for the engine. The Military History Institute in Prague acquired an example in 2022. An engine out of the aircraft shows how pipes and accessories fit around its casing."],
        "VHÚ Praha · Klimov RD-33"],
    "engine-F404-GE-100":[
        ["F404‑GE‑100 是虎鲨原型机的单发动力。F‑20 把原来容纳两台小型涡喷的后机身重新布置，给一台带加力的涡扇留出空间。这样既保留了 F‑5 家族的轻巧外形，也改变了飞机的进气需求和维护方式。","The F404-GE-100 powered the single-engine Tigershark. Replacing two small turbojets with one afterburning turbofan required a new rear fuselage. The aircraft retained its compact outline, but airflow requirements and servicing arrangements changed."],
        ["从舰载机到轻型战斗机","From the Hornet to a light fighter"],
        ["通用电气为 F/A‑18 发展了 F404 家族。诺斯罗普随后把这一代发动机用于 F‑5G，飞机后来改名 F‑20。双发飞机采用的动力家族就这样又有了单发用途。","General Electric developed the F404 family for the F/A-18. Northrop then chose it for the F-5G, later named F-20. A family designed for a twin-engine aircraft acquired a single-engine application."],
        ["原型机留下的分支","A prototype branch"],
        ["1982 年，虎鲨原型机开始试飞。飞机最终没有批量生产，‑100 这条分支因而与少数几架原型机紧密相连。F404 的其他型号则继续在作战飞机和高级教练机上使用。","Flight trials of the Tigershark began in 1982. The aircraft never entered production, so the -100 remained closely associated with a handful of prototypes. Other members of the F404 family found long careers in fighters and advanced trainers."],
        "GE Aerospace · F404"],
    "engine-F100-PW-220":[
        ["F100 是普惠为美国空军战斗机研制的加力涡扇家族。F‑15 把两台发动机并列装在后机身，F‑16 则采用单发。‑220 型引入数字电子控制，协调油门改变时的供油量和喷口面积。","Pratt & Whitney’s F100 afterburning turbofan powered the twin-engine F-15 and the single-engine F-16. The -220 introduced digital electronic control, changing how the engine responded to a pilot’s movement of the throttle."],
        ["机体与发动机并行研制","Developing the Eagle and its engine"],
        ["早期 F‑15 采用 F100‑PW‑100。在试飞和服役中，发动机需要经历从低功率到高推力的反复变化。如何让不同转速的压气机平稳过渡，与最大推力同样影响实际使用。","Early Eagles used the F100-PW-100. Repeated changes between low and high power in trials and service highlighted the importance of smooth transitions between operating points as well as peak thrust."],
        ["电子控制进入机队","Digital control enters service"],
        ["在 F‑15 上的数字控制试验为后来的生产型积累了经验。‑220 型把供油和可调机构的管理联系起来。较早的飞机也可以在翻修期间换装改进发动机，所以机体批次和发动机批次需要分别辨认。","Digital-control trials on the F-15 informed later production engines. The -220 coordinated fuel flow and variable geometry. Older aircraft could receive upgraded engines during overhaul, so the production histories of an airframe and its engines can differ."],
        "National Museum of the USAF · F100-PW-220"],
    "engine-J85-GE-13":[
        ["J85 是一台直径很小的涡喷。两台加力型 J85 并排装进 F‑5A 的尾部，机翼下方因此无需发动机吊舱。机身看起来纤细，内部却要安排两套进气道、发动机和尾喷管。","The J85 is an unusually compact turbojet. Two afterburning examples fit side by side in the tail of the F-5A, leaving the wings free of engine nacelles. Its slim fuselage still has to accommodate two complete intake and exhaust paths."],
        ["小发动机的新用途","A new use for a compact engine"],
        ["通用电气最初为一种空射诱饵研制 J85。小尺寸和较高的推重比吸引了诺斯罗普，设计人员把同一动力家族用到了 T‑38 教练机和 F‑5 轻型战斗机上。","GE originally developed the J85 for an air-launched decoy. Its compact size and high thrust for its weight attracted Northrop, which used variants in the T-38 trainer and F-5 light fighter."],
        ["长期使用","A long service life"],
        ["教练机每天有大量起落和功率变化。随着 T‑38 的使用年限延长，J85 持续接受维修和翻修。早期 F‑5A 的 ‑13 型和后期 F‑5E 的动力来自同一家族，但对应不同的飞机改型。","Training brings frequent takeoffs, landings and changes in power. The long life of the T-38 sustained overhaul work on the J85. The -13 on the early F-5A and the later engines on the F-5E represent different stages of the same family."],
        "GE Aerospace · J85"],
    "engine-CFM56-7B26":[
        ["CFM56‑7B26 是波音在 20 世纪 90 年代推出的“新一代 737”（NG）系列所用的高涵道比涡扇之一。它的大风扇需要足够的离地间隙，发动机附件因此更多地布置在侧面。短舱下缘略平，是 737 机翼高度和发动机直径共同留下的特征。","The CFM56-7B26 is a high-bypass turbofan for the family Boeing marketed in the 1990s as the Next-Generation 737 (NG). Limited ground clearance led to accessories being positioned towards the sides. The slightly flattened underside reflects the relationship between wing height and fan diameter."],
        ["保留低机身","Keeping a low fuselage"],
        ["早期 737 的机身接近地面，有利于在地面设施简单的机场装卸行李。换装直径更大的 CFM56 后，设计人员把发动机向机翼前方移动，并重新安排短舱内部空间。","The original 737 sat low to ease ground handling at airports with limited equipment. The larger CFM56 family brought a more forward engine position and a rearrangement of equipment within the nacelle."],
        ["737 NG 的动力","Power for the 737 NG"],
        ["1997 年，737‑800 开始试飞，随后在 1998 年交付首家用户。‑7B 系列配合新机翼进入航线，航空公司按飞机的重量和使用需求选用不同推力等级。‑7B26 就是其中一种。","The 737-800 began flight tests in 1997 and reached its first operator in 1998. The -7B family entered service with the new wing. Airlines chose between thrust ratings according to aircraft weight and route needs, including the -7B26."],
        "CFM International · 737NG"],
    "engine-CFM56-5C4":[
        ["A340‑300 的四台 CFM56‑5C 分成两对挂在翼下。它们和许多窄体客机的发动机同属 CFM56 家族，却有更大的风扇和不同的短舱。‑5C4 是 A340‑313 对应的动力型号。","The A340-300 carries four CFM56-5Cs, two beneath each wing. They share a family name with engines on many narrow-body aircraft but use a larger fan and different nacelle. The -5C4 is the version associated with the A340-313."],
        ["进入远程航线","Entering long-haul service"],
        ["1993 年 2 月，汉莎航空把采用 CFM56‑5C 的 A340 投入商业运营。在当时的远洋航线上，四发构型给航路选择带来便利。发动机从短程客机常见的频繁起落转向长时间巡航。","Lufthansa began commercial A340 service with the CFM56-5C in February 1993. A four-engine layout offered flexibility on oceanic routes. Engines could now spend much of their working lives at cruise rather than cycling between short sectors."],
        ["小时与循环","Hours and cycles"],
        ["一段长途航班可能累计十多个飞行小时，却只有一次起飞和着陆。CFM 曾记录汉莎一台 ‑5C 累计运行十万小时。评价这样的发动机时，运行小时和飞行循环能讲述两段不同的使用经历。","A long flight may add more than ten hours but only a single takeoff and landing. CFM recorded a Lufthansa -5C reaching 100,000 flight hours. Hours and cycles describe different aspects of an engine’s working life."],
        "CFM International · EASA E.003"],
    "engine-TF33-P-3":[
        ["TF33 是普惠早期的量产涡扇之一，与民用 JT3D 有共同的技术来源。B‑52H 采用八台 TF33，每两台共用一个翼下吊舱。四组吊舱保留了早期 B‑52 的布局，风扇却改变了产生推力的方式。","The TF33 was one of Pratt & Whitney’s early production turbofans and is closely related to the civil JT3D. The B-52H carries eight engines in four twin pods. Its layout resembles earlier B-52s, but the fan changes how thrust is produced."],
        ["从涡喷到涡扇","From turbojet to turbofan"],
        ["早期 B‑52 使用 J57 涡喷。TF33 的风扇让一部分空气绕过燃烧室。对于长时间巡航的飞机，推动更多空气、减小排气速度差有助于节省燃油。","Early B-52s used J57 turbojets. The TF33 fan sends part of the air around the combustion chambers. Moving a greater mass of air with a smaller change in velocity improves economy during a long cruise."],
        ["1961 年起的机队","The fleet from 1961"],
        ["B‑52H 从 1961 年开始交付，此后服役跨越数十年。发动机要经过多次拆换和大修。TF33 还用于其他大型飞机，不同用途的附件和安装方式随之变化。","B-52H deliveries began in 1961. Decades of service involved repeated engine changes and overhauls. Other large aircraft also used TF33 variants, with accessories and installations adapted to their needs."],
        "Pratt & Whitney · TF33"],
    "engine-Spey511-5":[
        ["斯贝 511‑5 是三叉戟 1E 使用的低涵道比涡扇。客舱后方两侧各有一台，第三台藏在后机身内。中央发动机的空气从垂尾根部进入，经弯曲的进气道流到机身中线。","The Spey 511-5 is a low-bypass turbofan used on the Trident 1E. Two sit beside the rear cabin and a third is buried in the fuselage. Its intake duct curves down from the base of the fin to the aircraft centreline."],
        ["为短中程喷气客机而生","A short-haul jet engine"],
        ["20 世纪 60 年代初，英国的短中程客机开始换装喷气动力。三叉戟和双发的 BAC 1‑11 都选用了斯贝家族。分散在不同机型上的订单支持了这一系列的发展。","British short- and medium-haul airliners moved towards jet propulsion in the early 1960s. Both the Trident and the twin-engine BAC One-Eleven used members of the Spey family."],
        ["三台还是四台","Three engines or four"],
        ["1E 是面向海外客户发展的三发型。后来的加长型三叉戟 3B 在尾部增加了一台小型助推涡喷，起飞时提供额外推力。同为三叉戟，机尾内部的动力布置并不完全相同。","The three-engine 1E was developed for overseas customers. The later, stretched Trident 3B added a small booster turbojet in the tail for takeoff. Aircraft bearing the Trident name therefore had more than one engine arrangement."],
        "BAE Systems Heritage · Trident"],
    "engine-D30KU154-II":[
        ["D‑30KU‑154‑II 是图‑154M 的动力。三台发动机都位于机尾，中央一台经垂尾根部的进气口吸气。图‑154M 沿用了三发布局，却通过换发和气动改进减少了航线运营中的油耗。","The D-30KU-154-II powered the Tu-154M. Its three engines sit at the tail, the middle one drawing air from the base of the fin. The M preserved the trijet layout while reducing fuel consumption through new engines and aerodynamic changes."],
        ["从图‑154B 到 M","From the Tu-154B to the M"],
        ["早期量产图‑154 使用 NK‑8 家族。到 20 世纪 80 年代，图波列夫把 D‑30KU 的衍生型装入改进后的尾段。更换动力还牵涉进气道、吊架和飞机系统的连接。","Earlier production Tu-154s used the NK-8 family. During the 1980s Tupolev fitted a derivative of the D-30KU to a revised tail. The change also affected intake ducts, mounts and aircraft systems."],
        ["同一家族的多种用途","A family with several applications"],
        ["D‑30 系列还发展出用于伊尔‑62M 的 KU 型和用于伊尔‑76 的 KP 型。‑154 后缀标明了三发客机的装机分支，尾部的 II 继续区分该分支内的批次。","The D-30 family includes the KU for the Il-62M and the KP for the Il-76. The -154 suffix identifies the trijet branch, while II distinguishes a later series within it."],
        "ОДК · Д-30КУ-154"],
    "engine-Avon301R":[
        ["罗尔斯·罗伊斯的埃文是英国较早投入批量使用的轴流涡喷。闪电 F.6 把两台带加力的埃文一上一下、前后错开放置，机头的环形进气口为它们共同供气。这种布置造就了窄而深的机身。","Rolls-Royce’s Avon was an early British production axial-flow turbojet. In the Lightning F.6 two reheated Avons were staggered one above the other behind a common nose intake. The arrangement gave the aircraft a narrow, deep fuselage."],
        ["一代英国喷气飞机","A generation of British jets"],
        ["埃文早期用于堪培拉等军用飞机，民用型号也为彗星式客机提供动力。轴流压气机把许多级叶片排在同一条轴线上，利于把发动机装进直径有限的机身。","The Avon family powered military types including the Canberra and civil aircraft including the Comet. Its axial compressor arranged successive stages along a common axis, a useful feature in a slender fuselage."],
        ["闪电的动力更替","The Lightning changes engines"],
        ["英国电气的 P.1A 用萨菲尔发动机探索高速飞行，P.1B 开始使用埃文。后来的闪电改型继续提高动力，F.6 还扩大了机腹油箱，以缓解高速飞行带来的耗油压力。","English Electric used Sapphire engines in the P.1A research aircraft and moved to Avons for the P.1B. Later Lightnings received more powerful engines, and the F.6 gained a larger ventral tank to help meet fuel demands."],
        "RAF Museum · English Electric Lightning"],
    "engine-M53P2":[
        ["M53‑P2 是幻影 2000 后期型号采用的单轴加力涡扇。压气机和涡轮共用一条主轴，低压和高压部分之间没有两套独立的转速。机身两侧的进气道在发动机前汇合，整架飞机依靠这一台发动机提供推力。","The M53-P2 is the single-spool afterburning turbofan used in later Mirage 2000s. Compressor and turbine stages share a main shaft, so there are no independent low- and high-pressure spool speeds. Both side intakes feed this one engine."],
        ["从阿塔到 M53","After the Atar"],
        ["早期幻影战斗机以阿塔涡喷为主。斯奈克玛为幻影 2000 研制 M53 时增加了外涵气流，仍保留单轴构造。幻影 2000 的研制为这台发动机提供了长期的装机平台。","Earlier Mirages largely used Atar turbojets. With the M53, Snecma introduced a bypass stream while retaining a relatively simple single-spool design. The Mirage 2000 became its long-term home."],
        ["改型与装机","Variants in service"],
        ["早期生产的幻影 2000 曾使用 M53‑5，之后发展的 P2 型广泛用于后续批次。幻影 2000‑5 的主要变化集中在座舱和航电，发动机也延续了这条发展路线。","Early production Mirage 2000s used the M53-5. The P2 became widespread on later batches. When the 2000-5 brought extensive cockpit and avionics changes it retained this established engine family."],
        "Safran · M53 / Mirage 2000-5"],
    "engine-NK12MA":[
        ["NK‑12MA 把燃气涡轮的轴功率经减速器送给两排反向旋转的四叶螺旋桨。两排桨前后共用一条轴线，后排可以利用前排桨留下的旋转气流。安‑22 的四套动力因此一共有八个桨盘。","The NK-12MA delivers turbine power through a gearbox to two four-bladed propellers turning in opposite directions. The rear row can recover part of the swirling flow from the front. Four powerplants give the An-22 eight propeller discs."],
        ["功率怎样传给空气","Transferring power to the air"],
        ["在直径有限的情况下，一副螺旋桨很难有效吸收这样大的轴功率。库兹涅佐夫团队采用同轴对转桨，让前后两排共同负担。相应的代价是减速器、轴系和桨距控制都更加复杂。","It is hard for one propeller of practical diameter to absorb such high shaft power. Kuznetsov’s solution divided the work between two rows, at the cost of greater complexity in gearing, shafts and pitch control."],
        ["1965 年 · 安‑22 首飞","1965 · An-22 first flight"],
        ["NK‑12 家族此前已用于大型远程飞机。安东诺夫在安‑22 上需要推动一副宽大的货舱，还要兼顾低速起降。大直径螺旋桨产生的气流会扫过机翼，动力变化因而也影响机翼受力。","The NK-12 family had already powered large long-range aircraft. Antonov needed to move a bulky cargo hold while retaining good low-speed performance. The large propeller slipstreams cross the wing, linking power changes to wing loading."],
        "Antonov · AN-22 / Kuznetsov NK-12MA"],
    "engine-R13-300":[
        ["图曼斯基设计局的 R‑13‑300 是双转子加力涡喷，苏‑15TM 使用两台。它在这架截击机上还承担供气任务。放下襟翼后，压气机抽出的空气可送往机翼，改变襟翼附近的气流。","The Tumansky R-13-300 is a two-spool afterburning turbojet. The Su-15TM carries two, which also supply compressed air. With the flaps down, air can be led from the compressors to change the airflow over the flaps."],
        ["R‑11 的后继型号","Following the R-11"],
        ["R‑13 延续了 R‑11 家族的双转子思路。低压和高压部分由各自的涡轮带动，油门变化后两者有各自的加速过程。这一代动力曾用于米格‑21 和苏‑15 的部分改型。","The R-13 continued the two-spool arrangement of the R-11 family. Each compressor has its own turbine and responds to throttle changes at its own pace. Versions of this engine powered variants of both the MiG-21 and Su-15."],
        ["发动机与襟翼的联系","An engine linked to its wing"],
        ["吹气襟翼让动力系统和增升系统发生联系。引出的空气具有压力和能量，也会改变发动机本身的流量。苏‑15TM 的两套发动机和左右机翼各自有相应的供气路径。","Blown flaps link propulsion and lift augmentation. Bleed air carries pressure and energy away from the compressor, changing flow through the engine itself. In the Su-15TM the two engines supply the corresponding sides of the wing."],
        "Kyiv State Aviation Museum · Su-15TM"],
    "engine-WP7B":[
        ["涡喷‑7 系列是中国早期双转子加力涡喷的重要一支。歼‑8I 后机身并列安装两台涡喷‑7 乙，机头中央锥周围的进气道沿座舱两侧向后延伸。共用一个机头进气口的两台发动机各有自己的转子和供油系统。","The WP-7 family marked an important step in Chinese two-spool turbojets. The J-8I carries two WP-7Bs side by side. Air flows around the central nose cone and past the cockpit to engines with separate rotors and fuel systems."],
        ["1960 年代 · 涡喷‑7","1960s · The WP-7"],
        ["据南京航空航天大学馆藏记录，黎明厂在 1963 年开始仿制 R‑11F‑300，涡喷‑7 于 1967 年生产定型。此后黎阳厂承担批量生产，整个系列又经历多次改进。","Nanjing University of Aeronautics and Astronautics traces the WP-7 to work on the R-11F-300 at Liming in 1963. Production approval came in 1967. Liyang subsequently took up series production and the family continued to evolve."],
        ["两台并列","Twin installation"],
        ["从歼‑7 系列的单发应用到歼‑8 的双发布局，后机身和维护通道都要重新安排。歼‑8I 延续了细长的机头进气机身，后来的歼‑8II 则把进气口移到两侧。","Moving from a single engine in the J-7 family to two in the J-8 required a new rear fuselage and maintenance access. The J-8I retained the long nose-intake fuselage. The later J-8II adopted side intakes."],
        "南京航空航天大学航空航天馆 · WP7"],
    "engine-WP13F":[
        ["涡喷‑13F 是歼‑7G 的单发动力。机头进气道绕过座舱，在发动机前重新汇合。机身后半部的大部分空间由发动机、加力燃烧室和喷口占据，留给内部燃油与设备的空间相当有限。","The WP-13F is the single engine of the J-7G. The nose intake duct divides around the cockpit and joins again ahead of the engine. The engine, afterburner and nozzle occupy much of the rear fuselage, leaving limited space for fuel and equipment."],
        ["狭窄机身里的换代","An upgrade in a narrow fuselage"],
        ["歼‑7 家族在长期生产中采用过多种动力。研制后续型号时，既有机身直径、进气道和安装位置都限制了选择。涡喷‑13 家族延续双转子路线，逐渐用于部分后期机型。","Several engines appeared over the J-7’s long production life. Existing fuselage diameter, ducting and mounts constrained later choices. Variants of the two-spool WP-13 family powered several later versions."],
        ["与双三角翼配合","The double-delta generation"],
        ["歼‑7E 和后来的歼‑7G 将改进机翼与涡喷动力结合。外翼后掠角减小有助于低速飞行，发动机则影响能量恢复。两方面的变化共同决定飞机爬升、转弯和平飞时的表现。","The J-7E and later J-7G paired a revised wing with turbojet propulsion. Less sweep on the outer wing benefited low-speed flight, while engine power affected energy recovery. The two changes shaped climb, turning and cruise behaviour together."],
        "中国航空报 · 歼-7 / 国防知识报 · 歼-7G"],
    "engine-WP6B":[
        ["歼‑12 的设计目标之一是把飞机做得尽可能轻小。研制团队选择单台涡喷‑6 乙，把进气道、发动机和喷管沿机身中线排列。发动机的尺寸直接影响机身直径，也影响飞机还能装下多少燃油。","A key aim of the J-12 project was a small, light fighter. A single WP-6B was installed on the centreline. Its size helped determine both fuselage diameter and the room remaining for fuel."],
        ["早期国产涡喷","An early Chinese turbojet"],
        ["涡喷‑6 家族与歼‑6 的发展密切相关。歼‑6 的两台发动机并列安装，歼‑12 则在更小的机体中采用一台这一家族的改型，两者对后机身的要求不同。","The WP-6 family is closely associated with the J-6. That design mounted two engines side by side. The smaller J-12 carried one derivative and needed a very different rear fuselage."],
        ["原型机阶段","Prototype trials"],
        ["歼‑12 在 1970 年代经历了两轮原型机试验。研制人员在后续飞机上修改了进气口等部位，动力系统与机身需要一起接受验证。随着项目停止，装机方案也停留在原型机阶段。","Two rounds of J-12 prototypes flew in the 1970s. Later aircraft had revised inlets among other changes, requiring joint engine and airframe tests. The programme ended without series production."],
        "南京航空航天大学航空航天馆 · 歼-12"],
    "engine-AL31FN":[
        ["AL‑31FN 是 AL‑31 系列发展出的单发装机型号，歼‑10A 采用这一动力。机腹进气口向机身中线的发动机供气。附件传动系统的位置随装机条件调整，机身下方需要为附件和检修留出空间。","The AL-31FN adapted the AL-31 family for a single-engine installation on the J-10A. A ventral intake feeds an engine on the centreline. Relocating the accessory drive affected the space needed for equipment and servicing beneath the engine."],
        ["从双发机到单发机","From two engines to one"],
        ["AL‑31F 家族最初与苏‑27 的双发机身布局相配合。用于新的单发飞机时，进气道、附件位置、管路走向和检修开口都要重新协调。FN 后缀区分了这个装机分支。","The AL-31F family was originally associated with the twin-engine Su-27. A new single-engine airframe required coordination of ducting, accessories, pipe runs and access panels. The FN suffix identifies this installation branch."],
        ["歼‑10 的早期生产型","Early production J-10s"],
        ["歼‑10 原型机完成首飞后经历多轮飞行试验，随后发展出单、双座和改进型号。动力配置也随批次更迭，早期歼‑10A 的发动机不能代表整个歼‑10 家族。","After its first flight the J-10 progressed through extensive testing, then appeared in single-seat, two-seat and revised forms. Powerplants varied over time, and the early J-10A represents one part of that history."],
        "Коммерсантъ · АЛ-31ФН / 中国航空工业"],
    "engine-TFE1042-70":[
        ["经国号使用两台 TFE1042‑70 加力涡扇。发动机直径较小，两台机匣能在后机身内并列安装。两侧进气口和两个尾喷口之间的距离，反映了轻型双发飞机对内部空间的安排。","The Ching-kuo uses two compact TFE1042-70 afterburning turbofans. Their modest diameter lets both engines fit side by side in the rear fuselage, with separate side intakes and exhaust nozzles."],
        ["安翔计划中的动力项目","The IDF engine programme"],
        ["经国号的机体、动力和航电分别组织研制。动力项目由台湾的航发中心与美国盖瑞特公司共同推进。研制发动机的同时，双方还要确定制造、装配和维修的分工。","The IDF programme divided work on the airframe, engines and avionics. Taiwan’s development centre worked with Garrett in the United States on propulsion, including the division of manufacturing, assembly and maintenance work."],
        ["F124 与 F125","The F124 and F125 family"],
        ["这个动力家族后来沿着带加力和不带加力两条路线发展。与经国号有关的 F125 分支保留加力装置，F124 则在多种高级教练机上找到了用途。","The family developed into reheated and non-reheated branches. The F125 associated with the IDF retained an afterburner. The F124 found applications in several advanced trainers."],
        "AIDC · TFE1042 / Honeywell · F124–F125"],
    "engine-D30KP2":[
        ["D‑30KP‑2 是双转子涡扇，轰‑6 后期改型采用这一动力家族。两台发动机位于翼根附近，进气口的尺寸和机翼与机身相接处的外形都受到发动机直径影响。","The D-30KP-2 is a two-spool turbofan from the family used on later H-6 variants. The engines lie close to the wing roots, where engine diameter influences the size of each intake and the wing-to-fuselage junction."],
        ["运输机上的起点","Transport origins"],
        ["D‑30 系列有多个民航和运输用途的分支。伊尔‑76 运输机把四台 KP 型发动机分别装在翼下吊舱内。它与三发图‑154M 使用的 KU‑154 分支有共同的家族渊源。","The D-30 family has several airline and transport branches. The KP became familiar in four underwing pods on the Il-76 transport. It shares its ancestry with the KU-154 branch installed on the Tu-154M."],
        ["翼根内的涡扇","Turbofans in the wing roots"],
        ["早期轰‑6 使用涡喷，后期型号的换发涉及进气口、发动机舱和机体系统。公开资料能支持动力家族和外部布局的判断，具体批次的控制规律和附件配置仍有不确定性。","Early H-6s used turbojets. The later change affected inlets, engine bays and airframe systems. Public evidence identifies the engine family and general arrangement more clearly than the controls and accessories fitted to any one production batch."],
        "ОДК · Д-30КП / 航空工业公开资料"],
    "store-10":[
        ["AIM‑9B 是早期量产的“响尾蛇”。它把红外探测装置装在小直径弹体前端，成为许多国家最先接触的空对空导弹之一。此后几十年，不同改型继续沿用 AIM‑9 的家族编号。","The AIM-9B was an early production Sidewinder. Its compact infrared seeker made it one of the first air-to-air missiles encountered by many air forces. The AIM-9 designation survived through decades of subsequent variants."],
        ["来自海军试验场","Origins in naval research"],
        ["响尾蛇项目起源于美国海军在加州中国湖开展的研究。早期型号在 20 世纪 50 年代进入使用，之后美国空军也采用了这一系列。美军统一装备编号后，这个系列采用 AIM‑9 编号。","The Sidewinder originated in US Navy research at China Lake, California. Early versions entered service in the 1950s and were also adopted by the US Air Force. A unified designation system gave the family its familiar AIM-9 name."],
        ["1958 年的台海","The Taiwan Strait in 1958"],
        ["早期响尾蛇在 1958 年的台海空战中受到关注。史密森学会对苏联 K‑13 的馆藏说明也追溯到这一时期，这段交集把两种不同编号的展品联系起来。","Early Sidewinders drew attention in the Taiwan Strait in 1958. The Smithsonian traces the history of the Soviet K-13 to the same events, linking two museum exhibits with very different designations."],
        "National Museum of the USAF · AIM-9 / Smithsonian NASM A19930363000"],
    "store-11":[
        ["R‑3S 是苏联 K‑13 家族的早期红外型号，常见于米格‑21 的服役史料。它在北约资料中也被称为 AA‑2 Atoll。K‑13、R‑3S 和“环礁”分别来自研制项目、具体型号和外部识别体系。","The R-3S was an early infrared member of the Soviet K-13 family, often associated with the MiG-21. Western sources used the reporting name AA-2 Atoll. K-13, R-3S and Atoll refer to the programme, a particular version and an external reporting system."],
        ["1958 年 · 两条历史相遇","1958 · A shared beginning"],
        ["史密森学会记录，台海空战中一枚响尾蛇击中飞机后没有爆炸。弹体被带回，后来交给苏联研究。该馆把这次事件列为 K‑13 项目的起点，它也解释了早期两种型号之间的亲缘关系。","The Smithsonian records that a Sidewinder struck an aircraft over the Taiwan Strait without exploding. The recovered missile was later passed to the Soviet Union for study. The museum links this event to the origins of the K-13 programme."],
        ["米格‑21 时代","The MiG-21 era"],
        ["随着米格‑21 向海外交付，K‑13 系列也进入多个国家的机队。同一系列后来还出现采用雷达的型号。博物馆常将这些展品陈列在一起，辨认时要同时核对型号后缀和馆藏说明。","As the MiG-21 reached overseas operators, the K-13 family travelled with it. The family later included radar versions. Museum displays often group them together, making the suffix and accession record important to identification."],
        "Smithsonian · National Air and Space Museum A19930363000"],
    "store-12":[
        ["霹雳‑2 是中国早期批量装备的红外空对空导弹，发展源头可追溯到苏联 K‑13。它与歼‑7 等飞机同时出现在早期国产喷气战斗机的装备记录里。","The PL-2 was among China’s first infrared air-to-air missiles to enter widespread service. Its ancestry leads back to the Soviet K-13. It appears alongside aircraft such as the J-7 in accounts of early Chinese jet fighters."],
        ["早期型号的引进与生产","Introduction and production"],
        ["20 世纪 60 年代，中国开始建立配套的设计、生产和试验体系。霹雳‑2 见证了从引进型号到组织国内批量生产的过程，也成为后来若干改型的起点。","During the 1960s China built up a domestic system for design, production and trials. The PL-2 illustrates the transition from an imported type to domestic series production and later variants."],
        ["一个名称，多种批次","One name, several versions"],
        ["霹雳‑2 这个名称有时泛指整个系列，馆藏记录则可能只对应某一批次。后来的霹雳‑5 等型号在后续机型上逐渐接替了早期产品的角色。","The PL-2 name can refer to the whole family, while a museum record may describe one particular production version. Later types such as the PL-5 gradually took over the role on newer aircraft."],
        "北京航空航天博物馆 · 霹雳-2"],
    "store-13":[
        ["霹雳‑5E 是霹雳‑5 家族的后期红外改型。这个家族经历了较长的研制和改进过程，相关资料跨越了从早期歼击机到后期出口型飞机的多个年代。","The PL-5E is a later infrared variant of the PL-5 family. Its long development history spans several generations of Chinese fighters and aircraft developed for export."],
        ["系列的形成","A family takes shape"],
        ["早期霹雳‑5 计划包含不同探测方式的尝试，后来红外分支持续发展。各型沿用共同的家族编号，但分属不同年代，不能仅凭“霹雳‑5”三个字确定具体批次。","Early PL-5 work explored more than one form of detection. Development continued along the infrared branch. The shared family designation covers several periods, with suffixes distinguishing individual versions."],
        ["航展与出口型","Air shows and export versions"],
        ["E 型及其后续改型常出现在航展与出口飞机的资料中。展览中的练习件、挂飞展示件与正式装备有不同用途，外部涂装也会因展出批次而异。","The E and subsequent variants often appear in air-show and export aircraft records. Practice rounds, captive displays and service examples have different roles, with markings that can change from one exhibition to another."],
        "中国航展 · PL-5E"],
    "store-14":[
        ["霹雳‑8 是中国装备的一种近距红外空对空导弹，与以色列的怪蛇 3 型有技术渊源。它和霹雳‑5 在一段时期内并存，两者拥有各自独立的发展脉络。","The PL-8 is a short-range infrared air-to-air missile of Israeli Python 3 ancestry. It served alongside the PL-5 for a time, even though the two families had separate origins."],
        ["多条研制路线","Parallel projects"],
        ["20 世纪 80 年代，中国在继续研制既有型号的同时引进了新的近距导弹技术。由这次合作发展出的霹雳‑8 系列，在之后的国产战斗机发展中占有一席之地。","In the 1980s China acquired new short-range missile technology while continuing work on its existing families. The resulting PL-8 series became associated with later Chinese fighter development."],
        ["从歼‑7 到歼‑10","From the J-7 to the J-10"],
        ["不同时期的航展记录中，可以找到后期歼‑7 和歼‑10 携带这一家族展示件的画面。它跨越了机头进气与机腹进气、常规尾翼与鸭式布局两代飞机。","Air-show records associate members of the family with both later J-7s and the J-10. Its history thus spans conventional tail and canard aircraft, with nose and ventral intakes respectively."],
        "中国航展 · PL-8"],
    "store-2":[
        ["AIM‑9L 是响尾蛇系列的一次重要换代。L 型被称为该家族首个投入使用的全向红外型号，反映了 20 世纪 70 年代红外传感器的进步。","The AIM-9L marked a major change in the Sidewinder family. It was the first operational all-aspect infrared Sidewinder, reflecting advances in infrared sensors during the 1970s."],
        ["统一的改进项目","A joint development programme"],
        ["在 L 型之前，美国海军与空军分别发展过数种响尾蛇。L 型把两军的使用经验汇集到一个共同型号。美国空军资料将首批交付时间记为 1976 年。","Before the L, the US Navy and Air Force had pursued several distinct Sidewinder variants. The L brought experience from both services into one model. The US Air Force dates the first deliveries to 1976."],
        ["国际生产","Production overseas"],
        ["L 型随后在欧洲等地获得许可生产，成为多个国家航空装备体系中的常见型号。它也成为 M 型继续改进的基础，因而两者在许多时期的资料中同时出现。","Licensed production followed in Europe. The L became familiar to many air forces and provided the basis for the M, which is why both designations appear together in records of the period."],
        "USAF · AIM-9 Sidewinder"],
    "store-3":[
        ["AIM‑9M 是继 L 型之后投入使用的响尾蛇。它保留了前代大部分外部布局，主要变化集中在机内电子设备和动力部分。仅凭远距离照片往往难以可靠地区分这两代型号。","The AIM-9M followed the L into service. Much of the external layout stayed the same, with changes concentrated in electronics and propulsion. The two generations can be hard to distinguish in distant photographs."],
        ["1983 年 · 开始交付","1983 · Deliveries begin"],
        ["美国空军资料把 M 型的开始交付时间列在 1983 年。它与 F‑15、F‑16 以及多种海军飞机的服役期重叠，成为冷战后期常见的近距空对空装备。","US Air Force records date the start of M deliveries to 1983. Its service overlapped with that of the F-15, F-16 and several naval aircraft, making it a familiar part of late Cold War aviation."],
        ["延续与换代","Continuity and change"],
        ["M 型服役期间又出现了多个批次。进入 21 世纪后，X 型代表了新的技术路线。旧型号仍在部分机队中保留，交接时间因用户而异。","Several production blocks appeared during the M’s career. The X represented a new generation in the 21st century, with earlier models remaining in some fleets during the transition."],
        "USAF · AIM-9 Sidewinder"],
    "store-4":[
        ["R‑60M 是苏联 R‑60 家族的改进型。R‑60 以小巧轻便著称，西方资料常用 AA‑8 Aphid 称呼这一系列。较小的尺寸使它出现在多种大小不同的飞机上。","The R-60M is an improved member of the compact Soviet R-60 family, known in Western records as the AA-8 Aphid. Its small size made it a familiar sight on many different aircraft."],
        ["轻型化的发展","A move towards lighter equipment"],
        ["在 K‑13 之后，苏联又研制了更轻的近距红外型号。R‑60 在 20 世纪 70 年代出现，后来发展出带 M 后缀的改进型。两代产品在机队中长期交叠。","After the K-13, Soviet designers developed lighter short-range infrared types. The R-60 appeared in the 1970s and was followed by the M. Both generations remained in service for overlapping periods."],
        ["多种飞机上的身影","Across aircraft types"],
        ["从米格‑21 后期型到米格‑29 的早期服役资料中，都能找到这一家族。后来 R‑73 逐步普及，R‑60M 仍在部分机队和博物馆的馆藏中保留下来。","The family appears in records ranging from late MiG-21s to early MiG-29 service. As the R-73 became more common, the R-60M remained in some fleets and in museum collections."],
        "VHÚ Praha · 航空馆藏 / R-60"],
    "store-5":[
        ["R‑73 是苏联在 20 世纪 80 年代投入使用的近距红外导弹，常与米格‑29、苏‑27 一同出现。北约识别代号为 AA‑11 Archer，中文资料也常译作“弓箭手”。","The R-73 was a new Soviet short-range infrared missile of the 1980s, often associated with the MiG-29 and Su-27. NATO assigned it the reporting name AA-11 Archer."],
        ["与米格‑29、苏‑27 同期研制","A new fighter generation"],
        ["R‑73 的发展时期与米格‑29 和苏‑27 的研制相近。这两型战斗机开始更紧密地整合座舱显示、飞行员视线和机载传感器。它也因此经常出现在这一时期的座舱技术回顾中。","The R-73 was developed during the same broad period as the MiG-29 and Su-27. Cockpit displays, pilot sight lines and aircraft sensors were becoming more closely integrated, a change often discussed in histories of this generation."],
        ["德国统一后的机队","After German reunification"],
        ["德国统一后，原东德空军的米格‑29 与配套装备转入联邦德国空军。两套航空装备体系在同一支空军中并存，留下了较为特殊的飞行与训练记录。","German reunification transferred East German MiG-29s and their associated equipment to the Luftwaffe. The coexistence of two aviation traditions in one air force left a distinctive record of flying and training."],
        "MiG-29 · R-73 / Luftwaffenmuseum"],
    "store-6":[
        ["AIM‑7M 是美国“麻雀”系列后期的雷达型空对空导弹。麻雀从美国海军的舰载航空需求发展而来，后来也成为多种陆基战斗机的装备，服役史横跨数十年。","The AIM-7M was a late radar member of the US Sparrow family. Originally developed for naval aviation, Sparrow went on to serve with land-based fighters over several decades."],
        ["从舰载机到 F‑15","From carrier aircraft to the F-15"],
        ["20 世纪 50 年代的早期麻雀经历了多次改型。此后，F‑4 等飞机把麻雀带入多个国家的机队。F‑15 采用机腹半埋式挂位，形成了与翼下挂架截然不同的安装外形。","Several early Sparrow versions appeared in the 1950s. The F-4 then brought the family to many air forces. Its later installation on the F-15 used recessed fuselage stations, distinct from underwing pylons."],
        ["1982 年 · M 型","1982 · The M enters service"],
        ["美国空军资料记载 M 型于 1982 年投入使用。到 1990 年代，AIM‑120 开始接替其部分角色，两种型号经历了较长的并用期。","The US Air Force dates the M’s service entry to 1982. The AIM-120 began assuming some of its roles in the 1990s, and the two types remained in use together for years."],
        "USAF · AIM-7 Sparrow"],
    "store-7":[
        ["R‑27R 是苏联 R‑27 家族的雷达型成员，西方资料把这一系列归到 AA‑10 Alamo 名下。米格‑29 与苏‑27 的出现为这类中距空对空装备提供了两种不同的装机平台。","The R-27R is a radar member of the Soviet R-27 family, known collectively in Western sources as the AA-10 Alamo. The appearance of the MiG-29 and Su-27 gave the family two distinct aircraft platforms."],
        ["一个系列的不同分支","Variants of one family"],
        ["R‑27 在发展过程中形成雷达和红外等分支，R 型与 T 型是其中两个常见编号。机身中部醒目的翼面让它们看起来很相似，型号后缀则保留了不同设备的线索。","The R-27 programme produced radar and infrared branches, including the familiar R and T. Their prominent mid-body fins give them a family resemblance while the suffix distinguishes their equipment."],
        ["机队与馆藏","Service and preservation"],
        ["随着米格‑29、苏‑27 等苏制战斗机进入各国空军，R‑27 也出现在海外航空展览和博物馆。展出的训练件往往另有标记，展签所列的批次比涂装更能说明身份。","As the new Soviet fighters entered service abroad, the R-27 also appeared at exhibitions and museums. Training examples often carry different markings, making accession records more useful than paint alone for identification."],
        "R-27R · 航空馆藏与型号资料"],
    "store-15":[
        ["R‑27T 与 R‑27R 属于同一个家族，T 型采用红外探测。它与近距的 R‑60 和 R‑73 出自不同项目，虽然经常在同一架飞机的挂载资料中出现，机体尺寸和研制背景却有明显差别。","The R-27T is the infrared branch of the family that includes the R-27R. It came from a different programme from the R-60 and R-73, despite often appearing in equipment records for the same aircraft."],
        ["同代的两条路线","Two branches in parallel"],
        ["R‑27 系列在研制时沿用一套共同的弹体布局，再按用途区分探测装置。同一家族的不同成员由此共享很多外部特征，展览目录也常把它们并列。","The R-27 programme retained a common airframe arrangement across variants with different sensors. Members of the family share many external features and are frequently catalogued together."],
        ["如何读懂后缀","Reading the suffix"],
        ["后续资料中还会出现带附加字母的型号。手册在列出适用机型时依据当前模拟器的装配记录，保留同系列展品间的区别。","Later records include additional letter combinations. The handbook distinguishes the family members and lists aircraft according to the fit records in this simulator."],
        "R-27T · 航空馆藏与型号资料"],
    "store-16":[
        ["AIM‑120，常用缩写为 AMRAAM，是接替“麻雀”部分任务的中距空对空导弹。它在冷战末期完成研制，随后成为多种战斗机的共同装备。","The AIM-120, commonly called AMRAAM, is a medium-range air-to-air missile introduced to succeed the Sparrow in several roles. Its development spanned the closing years of the Cold War."],
        ["1991 年 · 进入机队","1991 · Entry into service"],
        ["美国空军把首次部署时间列为 1991 年 9 月。最初的用户中包括 F‑15 机队。从麻雀过渡到 AMRAAM 也需要飞机上的电子设备和维护体系随之更新。","The US Air Force records initial deployment in September 1991. The F-15 fleet was among the early users. The move from Sparrow to AMRAAM also required changes to aircraft electronics and servicing arrangements."],
        ["从早期批次到型号家族","From early batches to a family"],
        ["A 型与 B 型的中翼和尾翼都保持原有展长，区别主要在电子设备。C 型从两组翼面削去了翼尖。对照同一比例的机尾，可以看到这个家族怎样适应更狭窄的内部弹舱。","The original wing and tail spans continued on the B. Its main changes were electronic. Look at the rear of a C model to see how clipping both sets of fins made room in a tighter internal bay."],
        "USAF · AIM-120 AMRAAM / Andreas Parsch · AIM-120"],
    "store-42":[
        ["AIM‑7F 是麻雀家族的半主动雷达型。白色弹身上的中翼比尾翼更宽，在早期 F‑15 的发射照片中很显眼。","The AIM-7F is a semi-active radar member of the Sparrow family. Its wider mid-body wings and smaller tail fins stand out against the white body in an early F-15 launch photograph."],
        ["1975 年 · 空中试验","1975 · Flight trial"],
        ["美国海军资料中的一架 F‑15 正在发射 F 型。照片上的飞机早于 F‑15C 服役，可以用来观察弹体轮廓。","A US Navy record shows an F-15 launching an F model. The image predates the F-15C in service and documents the outline of the missile."],
        ["1976 年 · 进入机队","1976 · Entry into service"],
        ["F 型在 1976 年进入美国空军装备序列。后续 M 型换用不同的电子设备和战斗部。手册分别列出两型，早期飞行计划中的编号 6 仍指 M 型。","The F entered the US Air Force inventory in 1976. Its M successor had different electronics and a different warhead. The handbook lists both versions. Identifier 6 in older flight plans still means the M model."],
        "USAF · AIM-7 Sparrow / Andreas Parsch · AIM-7F"],
    "store-43":[
        ["霹雳二乙是早期霹雳二型的改进型。青岛的展品保留了中文型号标记，可和较早的红外型对照。","PL-2B was a later development of the early PL-2. The Qingdao exhibit retains a Chinese designation for comparison with the earlier infrared model."],
        ["1981 年 · 乙型定型","1981 · Type approval"],
        ["1981 年 12 月，改进型通过设计定型，定名霹雳二乙。公开资料中的 PL‑2B 和馆藏标记中的“乙”对应同一改型。","In December 1981 the revised design was approved as the second variant. PL-2B in English-language references corresponds to the Chinese suffix on the museum article."],
        ["歼‑8I 的挂架","J-8I stations"],
        ["歼‑8I 的代表构型采用四枚乙型。歼‑12 的试飞年代更早，手册保留的是早期型的推定装配，尚无该机试射的确证。","The representative J-8I carries four PL-2B stores. The J-12 trials took place earlier. Its inferred fit retains the early model, with no confirmed firing from the aircraft."],
        "PLA Naval Museum · Qingdao / PL-2B · 1981"],
    "store-37":[
        ["AIM‑120B 在 A 型弹体里换入了新一代数字处理设备。照片中宽大的尾翼可以把它与后来的 C 型区分开，却不足以区分 A、B 两型。","The AIM-120B put a new generation of digital electronics inside the original airframe. Its large fins distinguish it from a C model, although the silhouette alone cannot distinguish A from B."],
        ["1994 年 · 首批交付","1994 · First deliveries"],
        ["B 型在 1994 年末开始交付。可重新编程的存储器让软件升级更方便。机体外面的发动机段与控制面仍保留早期轮廓。","Deliveries began in late 1994. Reprogrammable memory simplified software updates. The motor section and control surfaces retained the earlier external outline."],
        ["在鹰式机腹下辨认挂位","Looking under an Eagle"],
        ["照片中靠近两条进气道的是四枚 B 型。机翼下面成对排列的是响尾蛇。这里记录了当时的一种搭配，模拟器的标准制空则采用稍后的 C‑5。","Four B models sit beside the air intakes in this photograph. The paired stores under the wings are Sidewinders. The simulator’s standard patrol represents a later fit with the C-5."],
        "U.S. Air Force · F‑15C / Andreas Parsch · AIM‑120B"],
    "store-38":[
        ["AIM‑120C‑5 属于 AMRAAM 的截尖翼系列。与 A、B 型并排看，弹长没有变化，尾翼外缘却明显收窄。","The AIM-120C-5 belongs to the clipped-fin AMRAAM series. The body retains the length of the A and B while the span across the tail is noticeably smaller."],
        ["1996 年 · 截尖翼","1996 · Clipped fins"],
        ["设计团队为适应新战斗机的内埋弹舱，缩短了中翼和尾翼。C 型也继续挂在 F‑15C 等飞机的外部挂架上。","Fitting a new generation of internal weapon bays called for shorter wings and fins. The C series also flew on external racks on the F-15C and other aircraft."],
        ["2000 年 · C‑5 开始交付","2000 · C-5 deliveries begin"],
        ["C‑5 缩短了控制舱，给动力段留出更多空间。图中的美国空军 F‑15C 在 2003 年演习中发射 C 型。照片没有记录更细的批次，游戏选用 C‑5 代表这一时期。","A shorter control section left room for a larger motor. The 2003 exercise photograph shows a US Air Force F-15C firing a C model. Its exact lot is unknown. The simulation represents this period with a C-5."],
        "U.S. Air Force · 030515-F-7709A-003 / Andreas Parsch · AIM‑120C‑5"],
    "store-26":[
        ["霹雳‑12 是中国研制的中距雷达型空对空导弹。它的公开亮相与歼‑10 等战斗机进入公众视野的时间相近，后来也出现在多种飞机的静态展示中。","The PL-12 is a Chinese medium-range radar air-to-air missile. Its public appearance coincided with growing interest in a new generation of fighters including the J-10. It has since appeared on several display aircraft."],
        ["航电系统的转变","A changing avionics suite"],
        ["早期国产战斗机的机鼻空间受到进气道约束。后来飞机改用机腹或两侧进气，更大的机鼻容纳了新的雷达和设备。这一变化与中距雷达型装备的发展处于同一时期。","In many early Chinese fighters the nose intake limited space for equipment. Side or ventral inlets freed the nose for new radar and electronics during the development of medium-range radar weapons."],
        ["2018 年 · 珠海","Zhuhai in 2018"],
        ["中国航展的公开报道记录了歼‑10B 与霹雳‑12 同场展出。手册中的歼‑10A 属于较早批次，飞机的具体配置和展出时的组合分开记录。","Reports from the China International Aviation and Aerospace Exhibition document a J-10B displayed with PL-12s. The J-10A in this handbook represents an earlier production version."],
        "中国航展 · 2018 / 解放军报《长空“霹雳”》"],
    "store-29":[
        ["天剑一型与经国号战斗机在同一时期发展，是该机配套的近距红外型号。它和天剑二型共享系列名称，两者分别对应不同的探测方式和机载设备。","Sky Sword I was developed alongside the Ching-kuo fighter as a short-range infrared type. It shares a family name with Sky Sword II, but the two use different sensors and aircraft equipment."],
        ["经国号的配套研制","Developed with the IDF"],
        ["经国号的研制计划除了机体、动力和航电，还包括配套装备。天剑系列在这段时期发展，飞机和挂载的试验记录因此经常放在一起。","The IDF programme covered equipment as well as the airframe, engines and avionics. The Sky Sword family evolved during this work, so aircraft trials and equipment records often overlap."],
        ["翼尖与机翼","Wingtip and underwing installations"],
        ["早期经国号展示过翼尖的天剑一型和翼下副油箱。两者的重量沿翼展分布在不同位置，在模拟器中也会产生不同的惯量和翼根受力。","Early IDF displays combined wingtip Sky Sword I rounds with underwing tanks. Their masses act at different positions along the wing, which also matters for inertia and wing-root loads in the simulation."],
        "中山科学研究院 · 天剑一型"],
    "store-30":[
        ["天剑二型是和经国号配套发展的中距雷达型空对空导弹。它与天剑一型沿用同一系列名称。经国号把两件较大的挂载安排在机腹中线，一前一后，翼下仍有空间容纳油箱。","Sky Sword II is a medium-range radar air-to-air missile developed for the Ching-kuo fighter. Its two fuselage stations lie one behind the other on the centreline, leaving room beneath the wings for fuel tanks."],
        ["飞机与航电并行发展","Airframe and avionics"],
        ["经国号的研制把雷达、座舱显示和配套装备列为相互关联的项目。天剑二型的历史因此与战机的试制、定型和机队形成紧密相连。","The IDF programme treated radar, cockpit displays and associated equipment as related projects. The early history of Sky Sword II follows the prototypes, production and introduction of the fighter itself."],
        ["最初的空射型号","The original air-launched version"],
        ["后来，天剑二型的名称也出现在地面和舰载衍生型号的资料中。本条目对应早期经国号的空射型号，其他平台沿用名称的情况另作区分。","Later members of the family also appeared in records of land and ship systems. This entry covers the original air-launched type associated with the early IDF."],
        "中山科学研究院 · 天剑二型 / Air International 1996"],
    "store-31":[
        ["AIM‑9P4 是响尾蛇 P 系列的后期改型。P 系列与 L、M 等型号长期并存，主要见于海外用户的航空装备记录。在经国号的装备资料中，它也和天剑一型同时出现。","The AIM-9P4 is a later member of the Sidewinder P series. The P branch overlapped with the L and M and appears widely in records of overseas operators, including the Ching-kuo fleet."],
        ["P 系列的来历","Origins of the P series"],
        ["美国空军早期的响尾蛇改进路线先后出现 J、N 和 P 等编号。后来的 P 系列通过多轮改进形成不同批次，编号中的数字用于区分具体改型。","The US Air Force line of Sidewinder development included the J, N and P. Further revisions of the P branch produced numbered subvariants."],
        ["不同名称的并存","More than one designation"],
        ["有些公开资料写作 AIM‑9P‑4，有些连写为 AIM‑9P4。检索时，两种写法指向同一件展品。具体飞机能选择的装备仍以该机型的装配表为准。","Records use both AIM-9P-4 and AIM-9P4. The two spellings identify the same exhibit. Aircraft in the simulator use their individual equipment lists."],
        "USAF · AIM-9 / IDF"],
    "store-35":[
        ["法国的 MICA 空对空导弹用于幻影 2000‑5 等战斗机，包括雷达和红外两个主要分支。幻影 2000‑5 的机腹布置了前后两对挂位，这成为该型机与早期幻影 2000 的区别之一。","MICA is a French air-to-air missile family with radar and infrared branches. Two pairs of fuselage stations are a distinctive feature of the Mirage 2000-5 compared with earlier versions of the Mirage 2000."],
        ["幻影 2000 的改进","Modernising the Mirage 2000"],
        ["法国在发展幻影 2000‑5 时更新了机载雷达、显示设备和挂载组合。MICA 与这批飞机同期进入机队，后来又扩展到阵风等飞机。","Development of the Mirage 2000-5 brought changes to radar, displays and aircraft stores. MICA entered service with this generation and was subsequently adopted on aircraft including the Rafale."],
        ["1997 年 · 幻影 2000‑5EI","1997 · Mirage 2000-5EI"],
        ["交付台湾的幻影在机腹前后布置了四个挂位。雷达型有白色整流罩，接近目标时用弹上雷达接收回波。法国资料常写 EM，厂商英文资料写 RF。","Taiwan’s Mirage has two pairs of fuselage stations. The white radome houses a radar for the final part of flight. This variant is called EM in French and RF in the manufacturer’s English material."],
        "MBDA · MICA 2022 / 空军 · M2000‑5"],
    "store-39":[
        ["米卡 IR 与雷达型共用弹体，前端改装成像红外探测器。翼尖照片上的 MICA/IR 标识给出了明确的分型。","MICA IR shares the radar version’s airframe but carries an imaging infrared seeker. The MICA/IR marking identifies the wingtip exhibit in the photograph."],
        ["从光点到图像","From a spot to an image"],
        ["早期红外弹通过旋转盘改变光线的通断。成像探测器同时接收视野内许多方向的辐射，图像里可以分辨多处热源。厂商说明列出两个红外波段，展台只演示单幅亮度分布。","Early detectors used a spinning mask to modulate light. An array can see heat arriving from many directions at once. MBDA describes two infrared bands. The exhibit illustrates a single brightness field."],
        ["照片中的阵风 M","The Rafale M in the photograph"],
        ["这两张照片拍的是法国海军阵风的翼尖展品。现有资料不足以确认台湾幻影装备这一型。可在展台和独立来弹试验中查看。","The photographs show a display round on a French naval Rafale. Carriage on Taiwan’s Mirage remains unconfirmed, so the simulator offers this variant in the gallery and independent trials."],
        "MBDA · MICA 2022 / David Monniaux · MICA P1220881, P1220883"],
    "store-41":[
        ["AIM‑9X 沿用响尾蛇的名称和部分组件，却把外形和光学头都改了。对照 M 型，后翼小了许多，尾端也没有同样的滚转稳定装置。","The AIM-9X kept the Sidewinder name and some components but introduced a different airframe and optical head. Compared with an M model, it has smaller fins and lacks the same rollerons."],
        ["2002 年 · 在鹰式上试验","2002 · Flight evaluation"],
        ["照片中，早期 X 型装在 F‑15C 左翼的内侧导轨上。机身下方还能看见一座空的发射架，两处安装方式不同。","The early X in this photograph sits on the inboard rail of the left wing pylon of an F-15C. The empty launcher under the fuselage shows a different mounting arrangement."],
        ["2003 年 · 进入机队","2003 · Entry into service"],
        ["首批 X 型在 2003 年 11 月形成初始作战能力。手册收录这一代，后来的 Block II 单列在装备清单中。成像原理可在演示页观察。","The original X entered operational service in November 2003. This exhibit represents that generation. Block II is listed separately in the service register. The demonstration illustrates imaging."],
        "U.S. Navy · AIM-9X / Air & Space Forces · AIM-9"],
    "store-40":[
        ["魔术二型是法国马特拉研制的近距红外空空导弹。头部后方有两排距离很近的小翼，尾部是四片较大的后掠翼。","Magic II is a short-range infrared missile developed by Matra in France. Two closely spaced rows of foreplanes sit behind the nose, with four larger swept fins at the rear."],
        ["从幻影 F1 到幻影 2000","From the Mirage F1 to the Mirage 2000"],
        ["马特拉在 1968 年开始研制 R550。第二代在 1980 年代投入使用，采用更新的红外探测器。保留下来的双排前翼是辨认这个家族的线索。","Matra began work on the R550 in 1968. A second generation with a revised infrared detector entered service in the 1980s. The distinctive paired foreplanes remained."],
        ["2046 号的左翼","The port wing of aircraft 2046"],
        ["2012 年的近照里，惰性展示弹沿着左翼发射架安装。它与机腹下的米卡分占不同的位置。对照另一张空中照片，可以辨认光学头罩和前后翼。","A 2012 close-up shows an inert round beneath the port wing of aircraft 2046. The MICA occupies separate fuselage stations. The second photograph gives an airborne view of the optical nose and fins."],
        "Forecast International · R.550 Magic / 空军 · M2000‑5"],
    "store-36":[
        ["“红顶”是英国在“火光”基础上发展的红外空对空导弹。它与英国电气闪电的关系尤为密切。闪电把左右各一件大型挂载安置在座舱后下方的机身两侧，机翼下方留给起落架机构。","Red Top was a British infrared air-to-air missile developed from Firestreak. It was closely associated with the English Electric Lightning, which carried one on either side of the forward fuselage below and behind the cockpit."],
        ["1966 年 · 与闪电 F.3 一同服役","1966 · Into service on the F.3"],
        ["英国皇家空军博物馆把红顶随闪电 F.3 进入部队的时间记为 1966 年。后来的 F.6 也沿用了机身侧挂的方式，机腹油箱和机身两侧的挂架共同构成这一时期闪电的外形。","The RAF Museum dates Red Top’s introduction on the Lightning F.3 to 1966. The F.6 retained the side mounts, with the large ventral fuel tank completing its familiar outline."],
        ["模拟器里的展示件","The display round"],
        ["本机队的红顶作为训练展示挂载出现。左右支架连接在机身上，展示件的重量和阻力计入飞行状态。博物馆里的停放机可能拆去挂载，或以颜色不同的训练件代替。","This fleet uses a display round. Its side mounts attach to the fuselage and the model accounts for weight and drag. Preserved Lightnings may carry no stores or differently marked training rounds."],
        "RAF Museum · Defend / Lightning"],
    "store-32":[
        ["红旗‑9 是中国研制的地面防空系统名称。公开展览中常见成组的发射筒和轮式车辆，完整系统还包括探测、指挥与保障设备。本条目展示其中的单件试验模型。","HQ-9 identifies a Chinese ground-based air defence system. Public displays often show groups of canisters on wheeled vehicles. The broader system includes sensors, command and support equipment. This entry represents a single simulated test object."],
        ["公开展示","Public appearances"],
        ["不同年份的阅兵和航展使用过红旗‑9 系列的不同名称。车辆、发射筒和筒内的单件装备属于不同层级，展览照片往往只能辨认其中一部分。","Parades and exhibitions have used several designations from the HQ-9 family. A vehicle, a canister and the object within it represent different parts of the system, only some of which appear in a photograph."],
        ["试验模型","Simulation scope"],
        ["模拟器只在损伤试验中使用这一外形。它没有飞机挂点，也没有对应的地面部队或雷达网络。试验数据来自通用的模拟物体。","The model is used in the damage laboratory. It has no aircraft mounting station or associated ground unit or radar network. Its numerical properties are generic simulation values."],
        "中国军网 · 公开展示资料"],
    "store-33":[
        ["爱国者是美国研制的地面防空系统。PAC‑2 是这一系统发展过程中的一个阶段，MIM‑104C 则是相应的一种拦截弹编号。资料中常把整个系统的名称和具体展品的名称放在一起。","Patriot is a US ground-based air defence system. PAC-2 marks a stage in its development and MIM-104C identifies one corresponding interceptor. Historical accounts often use the system name alongside individual equipment designations."],
        ["海湾战争时期","The Gulf War period"],
        ["爱国者在冷战后期进入部队，1991 年海湾战争期间曾投入使用。此后的改进计划既涉及地面设备，也涉及不同的拦截弹型号。","Patriot entered service late in the Cold War. The Gulf War of 1991 brought the name to a wider public. Subsequent changes involved ground equipment as well as several interceptor types."],
        ["型号与范围","Identification and scope"],
        ["后来的 PAC‑3 采用另一代拦截弹。本页保留 PAC‑2 时期的外形，模拟器把它作为损伤试验对象，没有重现整套地面系统。","The later PAC-3 uses a different interceptor family. This exhibit retains a PAC-2-era shape for simulator damage tests without modelling the complete ground system."],
        "US Army Redstone Arsenal · Patriot"],
    "store-34":[
        ["48N6E 是与 S‑300PMU‑1 有关的拦截弹型号。S‑300 一名涵盖多个时期、多个分支的地面防空系统。具体弹体、运输发射筒和车辆在资料中有各自的名称。","The 48N6E is an interceptor associated with the S-300PMU-1. The S-300 name covers several branches and periods of ground-based air defence. Individual rounds, canisters and vehicles have their own designations."],
        ["一个长期发展的系列","A long-running family"],
        ["S‑300 家族经历了多次更新。PMU‑1 的名称出现在出口型系统的资料中，厂商目录和航空展览常用整套系统名称作标题，再分列所属设备。","The S-300 family evolved through several generations. PMU-1 appears in records of export systems, where manufacturers and exhibitions often place individual components under a system heading."],
        ["展品范围","Scope of the exhibit"],
        ["在游戏中，它是来弹试验的一种单件外形。试验读取飞机受载和碰撞后的状态，未模拟实际地面系统的运作过程，参数也只用于游戏。","The simulator uses a single object in its damage tests. It records aircraft loads and contact effects without modelling the working ground system. Numerical values are specific to the game."],
        "S-300PMU-1 · 公开型录"],
    "store-8":[
        ["训练吊舱是可拆卸的机外设备。现实中的训练吊舱可以记录飞行状态或演习过程，让不同飞机在同一时间轴上复盘。本展品采用通用外形，便于观察固定载荷怎样随机翼运动。","Training pods are removable external equipment. Real examples can record aircraft motion or exercise events for a synchronised debrief. This generic model illustrates how a fixed load moves with the wing."],
        ["训练记录","Recording a flight"],
        ["机上记录和地面复盘逐渐取代了只凭口述重建航迹的做法。把多架飞机的记录按时间排列，可以从不同视角了解同一段飞行。","Airborne recording and ground replay made it possible to reconstruct tracks beyond what crews could recall. Time-aligned records show one flight from several perspectives."],
        ["固定载荷","A fixed load"],
        ["吊舱留在挂点上时，它的质量和位置随飞机姿态一起变化。飞行记录由模拟器独立生成，其他机型即使没有挂训练吊舱也能回放。","While the pod remains attached, its mass moves with its mounting point. The simulator records flights independently, so every aircraft can be replayed without carrying a pod."],
        "PhysicalAirCombat · 机队装配表"],
    "store-9":[
        ["练习弹是供训练和试验使用的无动力载荷。这个通用展品保留了重量和外形，可以用来区分飞机携带载荷时的运动和载荷离开挂点以后的运动。","This generic unpowered practice store has a defined shape and mass. It illustrates the difference between an object moving with an aircraft and the same object travelling independently after separation."],
        ["挂载与独立物体","Attached and separate objects"],
        ["固定时，载荷通过挂架把力传给机身或机翼。飞机的总质量和惯量都包含这件物体，挂点越远离重心，位置对转动惯量的影响越明显。","While attached, the store transfers forces through its rack to the airframe. Its mass and distance from the centre of gravity contribute to the aircraft’s moment of inertia."],
        ["回放里的变化","What changes in the replay"],
        ["分离以后，物体保留分离瞬间的运动状态。飞机和练习弹从此各自受到重力与空气作用。模型没有指定实机厂商、批次或服役年代。","After separation, the object retains its motion at release. Gravity and airflow then act independently on the two bodies. The model represents no specific manufacturer, production batch or service period."],
        "PhysicalAirCombat · 训练载荷"]}

static var ITEMS:Dictionary=EQUIPMENT.merged(TANKS.data)

static func _text(pair:Array,language:String)->String:
    if language=="zh_CN":return pair[0]
    if language=="zh_TW":return SCRIPT.convert(pair[0],language)
    const CATALOG=preload("res://ui_catalog.gd")
    var column:=CATALOG.LANGUAGES.find(language)
    if column>0 and CATALOG.WORDS.has(pair[0]):return CATALOG.WORDS[pair[0]][column]
    return pair[1]

static func intro(key:String,language:String,fallback:String)->String:
    return _text(ITEMS[key][0],language) if ITEMS.has(key) else fallback

static func history(key:String,language:String)->Array:
    if not ITEMS.has(key):return []
    var notes:Array=ITEMS[key]
    return [[_text(notes[1],language),_text(notes[2],language)],
        [_text(notes[3],language),_text(notes[4],language)],
        [_text(["资料","Sources"],language),SCRIPT.convert(notes[5],language)]]

static func keywords(key:String)->String:
    var terms:=PackedStringArray()
    terms.append("资料 reference")
    terms.append(SCRIPT.convert("资料","zh_TW"))
    terms.append(preload("res://wiki_studies.gd").keywords(key))
    if ITEMS.has(key):
        for i in 5:
            for text in ITEMS[key][i]:terms.append(text)
    return " ".join(terms)

# The airframe and its corresponding equipment entry describe the same fit.
# Keep the original catalogue text available for search in every language.
const SENSORS_EN:={
    "F-20":"The nose houses a compact radar. The exhibit represents the later prototype configuration.",
    "F-15C":"The APG-63 family changed during service. The exhibit uses a mechanically scanned antenna and shows its sweep in the cockpit.",
    "MiG-29A":"The radar sits inside the nose. A separate optical unit occupies the small rounded window ahead of the cockpit.",
    "J-7G":"The centre cone limits the space available to the antenna. The cockpit displays radar information on the right.",
    "J-8I":"The antenna sits inside the green centre cone between the intake passages. Later versions with side intakes had a different nose.",
    "J-10A":"The underside intake leaves the nose free for avionics. The mount follows the available space in the model. The exact radar variant is unconfirmed.",
    "F-CK-1A":"The nose radar sits between the two side intakes. This exhibit represents the early A model.",
    "J-12":"The round nose opening feeds the engine. The probe ahead of it measures airflow. This prototype has no radar display.",
    "H-6N":"The antenna inside the nose is illustrative. The specific equipment fit is unconfirmed. The cockpit represents a navigation configuration.",
    "B-52H":"The nose equipment changed over the service life of the aircraft. This exhibit illustrates its location on a TF33-powered airframe.",
    "Mirage-2000-5":"The upper display shows tracks. The lower displays show attitude, heading and engine data. The simulation uses a shared radar model.",
    "Lightning-F6":"The annular intake surrounds the nose cone. The optical hood and the nose shape are modelled. The precise electronics fit remains unconfirmed.",
    "Su-15TM":"The circular display sits above the instrument panel. The reflector glass carries the optical reticle.",
    "An-22":"The navigation fit of UR-09307 remains unconfirmed. This simulator does not fit a fire-control radar to the transport.",
    "F-5A":"The early F-5A did not carry the fire-control radar introduced on later members of the family.",
    "B737-800":"Weather radar in the nose shows precipitation. The exact equipment fit varies by airline.",
    "A340-313":"The nose houses weather radar. The model shows the radome externally and has no separate cockpit display.",
    "Tu-154":"A radome covers the weather radar in the nose. This AI model has no separate weather display.",
    "Trident-1E":"The weather radar sits behind the nose radome. The exact fit of this airframe is unconfirmed."
}
const SEATS_EN:={
    "F-20":"The Stencel seat represents one fit used during development. Individual Tigershark prototypes carried different equipment.",
    "F-15C":"The simulated ACES II changes its sequence with speed and altitude. At higher speeds the drogue slows the seat before the main canopy opens.",
    "MiG-29A":"The K-36DM combines a twin catapult and a booster. Two stabilising drogues help control the seat after it leaves the cockpit.",
    "J-7G":"The simulator uses a zero-zero seat profile. The particular production batch is unconfirmed.",
    "J-8I":"The windscreen stays fixed while the movable canopy separates. The simulated seat then travels up its guide rails.",
    "J-10A":"The seat represents a domestic zero-zero design. Its individual timing and mass values are simulation estimates.",
    "F-CK-1A":"The A model has a reclined seat with the control stick on the right. The canopy clears the space above the pilot first.",
    "J-12":"The seat fits the narrow space between the fixed windscreen and the rear-hinged canopy. A ballistic catapult provides the initial impulse.",
    "H-6N":"The captain sits at the front left of a four-person crew. Only this seat and its overhead hatch can separate in the simulator.",
    "B-52H":"Five crew positions are spread over two decks. The simulation models independent escape for the captain only.",
    "Mirage-2000-5":"The single-seat canopy hinges behind the pilot. Its normal opening motion differs from the separate canopy release during escape.",
    "Lightning-F6":"The parachute pack, headrest and shoulder harness occupy the upper part of the narrow seat. The rails run up the rear cockpit wall.",
    "Su-15TM":"The canopy slides aft for normal access. During escape, the movable hood separates before the seat leaves the rails."
}

static func fit_text(key:String,language:String,fallback:String)->String:
    if language=="zh_CN":return fallback
    if language=="zh_TW":return SCRIPT.convert(fallback,language)
    if key.begins_with("sensor-"):return SENSORS_EN.get(key.trim_prefix("sensor-"),fallback)
    if key.begins_with("seat-"):return SEATS_EN.get(key.trim_prefix("seat-"),fallback)
    return intro(key,language,fallback)
