# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Each study has a bilingual heading, body, and optional supporting photograph.
## The key names the subject of the image, never a replacement for the main exhibit.
const SCRIPT=preload("res://zh_script.gd")
const STUDIES:={
    "store-17": [
        ["越远的质量越难转动", "Distance matters twice"],
        ["同样一小部分燃油，离滚转轴的距离加倍，对滚转惯量的贡献就变为四倍。左右成对挂装可以抵消静态偏重，两侧对惯量的贡献却会相加。副油箱用尽之后，空箱本身仍有这项影响。",
         "For a given parcel of fuel, doubling its distance from the roll axis quadruples its contribution to roll inertia. Symmetric mounting cancels static imbalance but the two contributions to inertia add. Even empty shells retain part of that effect."], "F-15C"],
    "store-18": [
        ["机舱之间的净空", "Clearance between nacelles"],
        ["把油箱置于机腹中线，可以少占翼下位置。代价是箱体必须同时避开两侧发动机舱，并在飞机由三点支承转到抬头姿态时保持离地净空。俯视图常会把这只油箱完全遮住。",
         "A belly tank leaves the wing stations clear. Its shell has to fit between the nacelles and keep ground clearance as the aircraft rotates off its nose wheel. The body can hide the entire tank in plan view."], "MiG-29A"],
    "store-19": [
        ["一只与三只的账", "Accounting for three tanks"],
        ["按相同充填比例，三只同规格油箱带来的外油和空箱质量都是一只的三倍。航程却不能照此相乘。飞机既要多托住两只箱体，又要克服它们留在气流中的阻力。",
         "At a common fill level three identical tanks bring three times the external fuel and three times the shell mass. Range cannot be scaled the same way. The aircraft must support the extra weight and overcome the drag of the two additional shells."], "F-20"],
    "store-20": [
        ["相同机翼上的不同位置", "Moving a tank along the span"],
        ["机翼支承油箱的位置决定了载荷到翼根的力臂。停机时油箱靠机翼托住，飞行时沿翼展分布的升力又参与平衡。只看一张停机照片，推断不出飞行中翼根所受的合力矩。",
         "The attachment point sets the moment arm to the wing root. When parked the wing supports the tank. In flight distributed lift also enters the balance. A parked photograph cannot establish the net bending moment in flight."], "F-5A"],
    "store-21": [
        ["中线箱的纵向位置", "Where the fuel acts"],
        ["把油箱安在机腹中线能缩短横向力臂，沿机身方向的力臂仍然存在。外油消耗时，重心前移还是后移，取决于箱内燃油相对全机重心的位置，也取决于同期消耗的机内油来自哪里。",
         "A centre tank has little lateral arm, yet retains a longitudinal one. The direction of centre-of-gravity travel depends on where its fuel lies relative to the aircraft balance point and which internal tanks feed at the same time."], "J-7G"],
    "store-22": [
        ["相同总量，不同分布", "The same total in different places"],
        ["把一对翼箱都加到一半，合计名义油量与一只满箱一样。两侧空箱结构仍各有一份，左右载荷也更均衡。比较总重、左右力矩和滚转惯量时，这三个量需要分别计算。",
         "Two half-filled wing tanks hold the nominal fuel volume of one full tank. They still have two shells and a more balanced lateral load. Total weight, lateral moment and roll inertia therefore call for separate calculations."], "J-7G"],
    "store-23": [
        ["轻量化与增程", "Range on a light aircraft"],
        ["机内油箱要服从狭小的机身截面，外挂油箱则会增加迎风面积。原型机选择一对小型翼箱后，机身不必为了全部增程燃油而扩容。究竟能多飞多远，还需要相同高度与速度下的油耗记录。",
         "A narrow body limits internal volume. A pair of small wing tanks adds capacity without enlarging the fuselage, at the cost of more exposed area. A range comparison would also need consumption records at matched speed and height."], "J-12"],
    "store-24": [
        ["为什么容积不能只量长度", "Length alone is insufficient"],
        ["头尾收尖的箱体沿长度方向不断改变截面，挂耳、隔板和管路还要占用内部空间。即使从侧面取得了准确总长，也不能把油箱当作等直径的圆柱来计算可用油量。",
         "A tapered shell changes cross-section along its length. Fittings, baffles and plumbing also occupy space. Even an accurate overall length cannot turn a constant-diameter cylinder into a reliable estimate of usable fuel."], "J-10A"],
    "store-25": [
        ["一对翼箱的名义容积", "The volume of a pair"],
        ["按展台拟合，每侧 1600 L，两侧合计 3200 L。这个数字还没有计入中线箱，也不能直接填进以千克为单位的重量表。对照同一挂载的满油与空箱读数，差值才是模拟可用燃油质量。",
         "A modelled pair holds a nominal 3,200 litres before adding a centre tank. Litres cannot go straight into a mass table. Subtracting dry mass from full mass for the same fit gives the simulated usable fuel mass."], "J-10A"],
    "store-27": [
        ["看清支柱与箱体的层次", "Separating the gear and tank"],
        ["正侧面上轮胎与机腹箱的轮廓可能重叠。换到前方看，两侧支柱和中线箱在横向上分开。要判断是否干涉还要检查收放过程，单个视角只能给出投影关系。",
         "A tyre and the tank may overlap in a side view. From ahead, the legs and centre tank are separated laterally. A full retraction sequence is needed to check clearance beyond the projected outlines."], "J-8I"],
    "store-28": [
        ["把加仑换算成升", "Converting the stated capacity"],
        ["按美制液体加仑换算，单只 275 加仑约合 1041 L，两只约合 2082 L。资料中如果只写 gal，还要先确认使用的是美制还是英制单位。换算得到的仍然是名义容积。",
         "At 275 US gallons each, the nominal volume is about 1,041 litres per tank or 2,082 litres for a pair. A record using only gal needs its US or imperial convention established before conversion."], "F-CK-1A"],
    "F-20": [
        ["两个进气口，一台发动机", "Two intakes, one engine"],
        ["把虎鲨和 F‑5A 从侧面看，两者的进气口都紧挨着座舱。绕到尾部，F‑5A 上并列的两个小喷口变成了一个大喷口。两侧气流要汇到同一台 F404 前，后机身还要给加力筒和可调喷口让出空间。这也是从 F‑5G 方案走到 F‑20 时，机身后半段改动尤其大的原因。",
         "The side inlets beside the cockpit recall the F-5A. A walk around the tail reveals the bigger change. Two small exhausts gave way to a single large nozzle. Air from both ducts had to reach one F404, and the rear fuselage had to accommodate its afterburner and variable nozzle as the F-5G project became the F-20."], "engine-F404-GE-100"],
    "F-5A": [
        ["两台 J85 怎样挤进窄机身", "A pair of small turbojets"],
        ["从机尾看，两具喷口很靠近。细长的 J85 让两台发动机能够并排放进机身，机翼无需承担发动机吊舱的重量。沿机身向前追溯，侧进气道、主轮舱和机内油箱要分享翼根附近的空间。后来换装推力更大的 J85 时，F‑5E 连进气和机身都随之调整。",
         "The close-set exhausts show how two slender J85s fitted into the fuselage, leaving the wing free of engine nacelles. Farther forward the ducts share space near the wing roots with fuel and wheel wells. More powerful J85s on the later F-5E went hand in hand with changes to the intakes and fuselage."], "engine-J85-GE-13"],
    "MiG-29A": [
        ["把进气口抬离跑道", "Taking air from above the wing root"],
        ["早期 9.12 的主进气口低，滑行时容易卷起碎石。翼根上方一排百叶形小门为发动机另辟了进气通道，使下方主通道可以暂时封闭。两条进气道各接一台 RD‑33。正面看似空出来的机腹中部，实际也是机体产生升力的一部分。",
         "On the early 9.12 the main intakes sit close to loose runway debris. A bank of louvres above each wing root provided another path for air while the lower duct was closed. Each duct feeds its own RD-33. The broad surface between the two nacelles also contributes to lift."], "engine-RD-33"],
    "F-15C": [
        ["雷达罩里面，什么在转动", "What moved inside the nose?"],
        ["打开机鼻，首先露出的是天线。早期 APG‑63 要用支架带动整个平面阵面，天线边缘扫过的空间也得留在罩内。后来部分机队采用电子扫描天线，波束可以在阵面不转动时改变方向。两架鹰即使外形相近，维护人员打开雷达罩后看到的设备也可能不同。",
         "An early APG-63 turned its flat antenna on a mechanical mount. The radome had to clear the path swept by the edges of that array. Electronic scanning on later upgrades can steer a beam with the array stationary. Two Eagles that look alike from the ramp may reveal different equipment when the radome opens."], "sensor-F-15C"],
    "J-7G": [
        ["中央锥和环形进气口共用一个机鼻", "Sharing the nose with an intake"],
        ["从正面看，中央锥里要容纳雷达，锥体与进气唇之间的环形空间又要给发动机供气。进气唇直径一定时，锥体越粗，留给气流的截面越小。歼‑8I 也采用机头进气，却要向两台发动机送气。对照两机可见同一种布置在不同机身尺度上的取舍。",
         "The centrebody houses the radar. Air reaches the engine through the ring between it and the intake lip. With a fixed lip diameter, enlarging the centrebody reduces the flow area. The J-8I carried the same layout to a larger airframe, with one nose intake feeding two engines."], "J-8I"],
    "J-8I": [
        ["怎样给大天线腾出空间", "Finding room for a larger antenna"],
        ["早期歼‑8 把机头来流分成两路，绕过驾驶舱，再送往机尾。改为两侧进气后，前机身中央可以装下直径更大的雷达罩。苏‑15 也走过相似的设计路线。对照苏‑15TM 的侧进气口，可以理解歼‑8II 与歼‑8I 在机鼻处最醒目的区别。",
         "On the first J-8s the air entering the nose split into passages around the cockpit. Moving the intakes to the sides gave a larger radar a clear nose. Sukhoi faced a similar choice. The side intakes of the Su-15TM illustrate the principle behind the conspicuous change between J-8I and J-8II."], "Su-15TM"],
    "J-10A": [
        ["从腹部进气口到尾喷管", "Under the cockpit to the nozzle"],
        ["从前下方看，进气口在驾驶员脚下，机鼻则可以留给雷达。气流沿机腹向后送到一台发动机。进气道上方是座舱和机内设备，附近还有前轮舱。AL‑31FN 把附件传动装置布置在发动机下方，装机时必须同时安排检修空间。",
         "The intake below the cockpit leaves the nose available for radar. Its duct runs aft beneath the cockpit and equipment bays, close to the nose wheel well. The AL-31FN carries its accessory gearbox below the engine, so the installation must also provide access from beneath for servicing."], "engine-AL31FN"],
    "J-12": [
        ["减重也要付出空间代价", "The volume cost of a small airframe"],
        ["歼‑12 的进气道、驾驶舱和油箱都要在细小的机身截面里找到位置。缩小飞机能减轻结构重量，却也减少了可用的燃油容积。改进型机头有中央锥，外形容易让人联想到歼‑7。两者的动力、机翼和研制目标各异，馆藏机上的锥体也不足以证明里面装过火控雷达。",
         "The intake, cockpit and tanks all compete for the small cross-section of the J-12. Reducing structural weight also reduced the volume available for fuel. The cone of the revised prototype recalls the J-7 family, despite different engines, wings and design aims. Its presence alone cannot establish a radar fit."], "J-7G"],
    "F-CK-1A": [
        ["两台发动机之间的一条线", "The space between the engines"],
        ["两侧进气道分别通向一台 TFE1042，机腹中间保留了一条纵向空间。天剑二型沿机身前后排列，两件外挂在俯视图上很容易被机体遮住。侧视能看清前后错开的关系，仰视则能分清机腹挂点与翼下挂点。",
         "Separate side ducts feed the two TFE1042s, leaving a longitudinal strip along the belly. Two Sky Sword II stores fit in tandem there. From above they disappear behind the fuselage. A side view shows the fore-and-aft spacing, while a view from below distinguishes the fuselage stations from the wing pylons."], "idf-sword"],
    "H-6N": [
        ["翼根进气与吊舱进气", "An engine buried at the wing root"],
        ["轰‑6 的进气口就在机身两旁，发动机深埋在翼根。要换用风扇直径更大的动力，进气口、内部通道和翼根外形都得一起考虑。公开照片能辨认受油探管与进气口轮廓。仅凭这些特征还无法确定某架飞机使用的发动机生产批次。",
         "The engines sit close against the fuselage, buried in the wing roots. Accommodating a larger fan involves the inlet lip, the internal duct and the wing fairing together. Public views show the refuelling probe and intake outlines, but they cannot identify the engine production lot on a particular aircraft."], "engine-D30KP2"],
    "B737-800": [
        ["主轮为什么还能从机腹看见", "Why the main wheels remain visible"],
        ["主起落架向内收，支柱上的整流门随支柱一起贴近机腹，外侧轮胎的侧面仍露在圆形轮口。舱内，液压管路和设备沿着结构件排布，给轮子与支柱的运动留出净空。于是从地面望去，收好起落架的 737 机腹上仍有两个清楚的圆形。",
         "The main legs fold inwards. Fairing doors cover the legs while the outboard tyre sidewalls remain visible in round openings. Inside, equipment and hydraulic lines follow the structure around the space swept by each leg and wheel pair. That geometry accounts for the two circles visible under a 737 with its gear fully retracted."], "ng-bay"],
    "A340-313": [
        ["四个吊舱和第三组主轮", "Four nacelles and a centre gear"],
        ["沿机翼由内向外数，每侧两个发动机吊舱。再看机腹，在左右主起落架之间还有一组双轮支柱，帮助把重型飞机的载荷分散到更多轮胎上。加长的 A340‑500 和 ‑600 把中间这一组改成四轮小车，辨认 ‑300 系列时要留意这个差别。",
         "Each wing has two engine pylons. A third main leg with two wheels beneath the centre fuselage distributes the aircraft’s weight over more tyres. The later A340-500 and -600 carry a four-wheel bogie at that position, a useful distinction when identifying a member of the -300 series."], "engine-CFM56-5C4"],
    "B-52H": [
        ["为什么八台发动机只有四个吊挂点", "Eight engines on four pylons"],
        ["每个翼下吊架托住两台并列的 TF33，所以从远处看只有四组短舱。把视线移到机身下方，四组主轮纵向分布在机体两侧，外翼的小轮在地面支承长翼。加油改变翼内重量，停机时的翼尖高度也随之改变。",
         "Each pylon carries a side-by-side pair of TF33s, producing four distinct pods in a distant view. Four main wheel units sit in two rows under the body. Small outrigger wheels support the long outer wings on the ground. The weight of fuel in each wing affects how high its tip stands when parked."], "engine-TF33-P-3"],
    "Trident-1E": [
        ["第三台发动机的进气口在哪里", "Finding the third intake"],
        ["左右两台斯贝的进气口和喷管都在机身外，中央一台的进气口却高在垂尾根部。空气沿弯曲的管道向下，到达后机身里的发动机。因此在侧视图上，中间的进气口比对应的喷口高得多。三台发动机集中在尾部，也让机翼后缘有了布置增升装置的空间。",
         "The outboard Speys have visible intakes and exhausts. The third inlet sits high at the base of the fin. A curved duct takes air down to the engine inside the rear fuselage, explaining why this intake sits well above its nozzle. Moving all three engines aft freed the wing trailing edge for high-lift devices."], "engine-Spey511-5"],
    "Tu-154": [
        ["同为尾置三发，主轮收向哪里", "Similar tails, different wheel wells"],
        ["图‑154 和三叉戟都在垂尾根部进气。辨认两机时还可以看机翼后缘。图‑154 每侧主起落架有六个轮子，收起时小车转入机翼后方突出的整流舱。这两个细长的舱体很像小吊舱，从尾部看却没有喷口。",
         "Both the Tu-154 and Trident take air in at the base of the fin. Look next at the trailing edge. The six wheels on each main leg of the Tu-154 fold into a fairing that extends aft of the wing. These two slim housings have no exhaust openings, a clue to their purpose."], "Trident-1E"],
    "An-22": [
        ["四台发动机，八副螺旋桨", "Four engines, eight propellers"],
        ["从侧下方可以分清前后两排桨叶。前桨加速空气，也让气流绕轴旋转。后桨沿相反方向转动，利用这股旋流继续产生推力。两排桨分担一台发动机的轴功率，既能吸收很大的功率，又不必把单副桨的直径继续放大。",
         "Seen from below and to one side, each propeller resolves into two rows. The front row accelerates the flow and adds swirl. The rear row turns the other way, recovering some of that rotational energy as thrust. Sharing shaft power between the rows limits the diameter needed to absorb it."], "antei-props"],
    "Lightning-F6": [
        ["两台发动机如何叠在一起", "Stacking two engines"],
        ["从正后方看，两个喷口上下排列。从侧面看，上下两台埃文还沿机身错开，以便安排进气道和尾喷管。狭窄的机身正面有利于高速飞行，代价是储油空间紧张。F.6 腹部鼓出的油箱和独特的翼上油箱都与这项取舍有关。",
         "The exhausts are stacked vertically. Inside, the two Avons are also staggered fore and aft to accommodate the ducts and jet pipes. A narrow frontal profile suited the high-speed requirement but left little volume for fuel. The deep belly tank and unusual overwing tanks of the F.6 reflect that compromise."], "lightning-xr758"],
    "Su-15TM": [
        ["压气机怎样帮助机翼", "How an engine helped a wing"],
        ["进近时襟翼向下偏转，气流要沿着更弯的表面流动，容易提前分离。苏‑15TM 从压气机引出一部分空气，经缝口吹到襟翼上表面，给近壁气流补充动量。这样，同样的襟翼角度在不同供气条件下，也可能产生不同的升力。",
         "Lowering the flaps asks the flow to follow a tighter curve, increasing the risk of separation. The Su-15TM ducted compressor air to slots over the flaps to add momentum near the surface. A given flap angle could consequently produce different lift as the air supply changed."], "engine-R13-300"],
    "Mirage-2000-5": [
        ["没有平尾，怎样抬起机鼻", "Pitch control without a tailplane"],
        ["幻影 2000 的三角翼后缘装有升降副翼。左右一起偏转可以改变俯仰力矩，差动偏转则使飞机滚转。对照同为三角翼的歼‑10A，后者在主翼前还多了一对可动鸭翼。两种布局把调整俯仰的工作分给了不同的翼面。",
         "Elevons run along the delta wing’s trailing edge. Moving both sides together changes pitch, while differential movement produces roll. The J-10A also has a delta wing but adds a pair of moving foreplanes ahead of it. The two layouts assign pitch control to different surfaces."], "J-10A"],
    "engine-F404-GE-100": [
        ["一台动力，两路来流", "Two paths to one fan"],
        ["虎鲨的两条进气道在风扇前会合。飞机侧滑时，两侧入口面对气流的角度不同，即使总流量变化不大，风扇盘面上的压力也可能一边高一边低。单台发动机的台架照片看不到这段随飞机一起设计的通道。",
         "The Tigershark brings air from both sides to one fan. In a sideslip the two lips meet the flow at different angles. Even with similar total flow, pressure can vary across the fan face. A bare engine on a test stand lacks this part of the installation."], "F-20"],
    "engine-RD-33": [
        ["隔着机腹的两套动力", "Two separate flow paths"],
        ["沿米格‑29 的一个进气口向后看，气流只经过同侧发动机。低压转子带动风扇，高压转子负责核心机压缩。推油门时，两套转子各有惯量，转速上升并不同步。仪表上左右发动机的差异和同一台发动机两根轴的差异，是两种读数。",
         "Each MiG-29 intake leads to the engine on its own side. A low-pressure spool drives the fan and a high-pressure spool compresses the core flow. Their different inertias show up during a throttle change. Comparing shafts within one engine answers a different question from comparing left and right engines."], "MiG-29A"],
    "engine-F100-PW-220": [
        ["推油门时，控制器在协调什么", "What a throttle change sets in motion"],
        ["加速时先要增加燃油，转子却需要时间才能带动更多空气流过压气机。供油量、可调几何和喷口面积必须相互配合。‑220 的数字电子控制把这些关系纳入同一套调节过程。机尾两具喷管的开度只是这个过程的一部分。",
         "Fuel flow can increase faster than the compressor can accelerate. Fuel metering, variable geometry and exhaust area therefore have to change together. Digital electronic control on the -220 coordinated those changes. The two nozzles seen on an Eagle show just one part of that process."], "F-15C"],
    "engine-WP13F": [
        ["从机头的圆环到机尾的圆孔", "From a ring to a nozzle"],
        ["歼‑7 的机头进气道必须先绕开中央锥和座舱，再把气流送到压气机。涡喷‑13F 没有民航涡扇那样宽大的外涵道。燃气在涡轮中交出驱动压气机的功，仍保有足够的能量在尾喷管中加速。",
         "Air entering the nose ring passes around the centrebody and cockpit before reaching the compressor. The WP-13F lacks the large bypass duct of an airliner turbofan. Gas gives up work in the turbine to drive the compressor and retains energy for acceleration in the nozzle."], "J-7G"],
    "engine-AL31FN": [
        ["字母后缀与附件位置", "Why the suffix matters"],
        ["燃油泵和发电机等附件要从主轴取得机械功。附件机匣布置在上方还是下方，会改变管路走向和检修口位置。AL‑31FN 针对单发飞机调整了附件布置。对照同系列 AL‑31F 的实物时，不能把机匣方向照搬到歼‑10A。",
         "Pumps and generators draw mechanical power from the engine shaft. Moving the accessory gearbox changes pipe routes and access panels. The FN installation rearranged these accessories for a single-engine aircraft. A family photograph of an AL-31F cannot establish the gearbox orientation in the J-10A."], "J-10A"],
    "engine-WP7B": [
        ["两台发动机共用一个入口", "One inlet for two engines"],
        ["歼‑8I 的机头只有一圈进气唇，后机身却有两具喷管。每台发动机内部还有高、低压转子，二者由各自的涡轮驱动。“双发”说的是两台完整动力装置，“双转子”说的是一台发动机内部可以分别旋转的两组部件。",
         "The J-8I has one intake ring and two exhausts. Each engine in turn has high- and low-pressure spools driven by their own turbines. Engine count describes the powerplants on the airframe. Spool count describes independently rotating groups inside a single powerplant."], "J-8I"],
    "engine-TFE1042-70": [
        ["加力段在涡轮之后", "Heat added downstream"],
        ["经国号两台发动机的尾管各有一段给加力燃烧留出的空间。燃气已经通过涡轮，继续加热主要增加喷流能量。喷管面积要随工作状态改变，外面能看到的是围成一圈的调节片。F124 和带加力的 F125 也因此有不同的尾段。",
         "Each engine has space behind the turbine for reheat. Energy added there goes mainly into the exhaust stream. The nozzle varies its area, visible as a ring of moving petals. The same distinction explains the different tail sections of the F124 and the reheated F125."], "F-CK-1A"],
    "engine-D30KP2": [
        ["从吊舱移到翼根", "From pylon to wing root"],
        ["伊尔‑76 把动力装在翼下吊舱里，轰‑6 后期型则把进气口和短舱并入翼根。相近的发动机到了不同的飞机上，气流到达风扇前经过的弯道、舱内散热和检修通道都会改变。这里的装机名称按模拟动力表记录。",
         "The Il-76 carries engines on pylons. Later H-6 layouts integrate intakes into the wing roots. Even related engines can see different inlet bends, cooling arrangements and access paths in these installations. The designation here follows the simulator’s powerplant table."], "H-6N"],
    "engine-WP6B": [
        ["小飞机里的大部件", "Packaging a turbojet"],
        ["对歼‑12 这样的小飞机，发动机直径很大程度上决定了后机身的粗细。加力筒还要在涡轮之后占据一段长度。更大的推力可以改善加速，增加的重量和耗油却也会影响这架轻型原型机能带多少燃油、在空中停留多久。",
         "In a small aircraft such as the J-12, engine diameter largely sets the width of the rear fuselage. An afterburner also takes up length behind the turbine. More thrust aids acceleration, but extra mass and fuel consumption affect how much fuel the prototype can carry and how long it can stay airborne."], "J-12"],
    "engine-CFM56-7B26": [
        ["圆风扇为什么配了较平的进气唇", "A round fan behind a flatter lip"],
        ["从检修照片看，风扇叶尖仍扫过一个圆。737 的翼下离地空间有限，短舱外形还得容纳管线和附件，进气口下缘便显得较平。照片上看见的外轮廓、进气道内部截面和旋转叶尖的轨迹是三个不同的边界。",
         "The tips of the blades trace a circle. On the low-slung 737 the nacelle must also enclose pipes and accessories within limited ground clearance, giving the lower lip a flatter outline. The outer cowling, the internal duct and the blade-tip circle describe three different boundaries."], "B737-800"],
    "engine-CFM56-5C4": [
        ["长航段里的小时与循环", "Hours versus cycles"],
        ["发动机一次起飞、爬升、巡航和着陆构成一次典型的冷热循环。两台发动机即使累计飞行小时相同，飞短途的一台也可能经历更多次升温和冷却。读汉莎 A340 机队的运营里程碑时，累计小时和循环次数应分开看。",
         "A typical flight takes an engine through heating and cooling during take-off, cruise and landing. At equal running hours an engine used on short sectors may have endured many more such cycles. Lufthansa’s A340 fleet milestones therefore need separate readings for hours and cycles."], "A340-313"],
    "engine-TF33-P-3": [
        ["从一个吊舱数到八台", "Counting powerplants inside a pod"],
        ["B‑52H 的一个双联吊舱内有两套独立的风扇、核心机和排气通道。风扇推动的一部分空气绕过燃烧室，同样参与产生推力。这是从较早喷气型的 J57 涡喷换到 TF33 涡扇后，即使仍有八个喷口，巡航油耗也会变化的原因之一。",
         "Each twin pod contains two fans, two cores and two exhaust paths. Some fan air bypasses the combustor and still contributes thrust. That extra stream helps explain the change in cruise fuel consumption when the H replaced earlier J57 turbojets with TF33 turbofans while retaining eight engines."], "B-52H"],
    "engine-M53P2": [
        ["一根主轴的含义", "One shaft, several stages"],
        ["M53 的压气机和涡轮级围绕同一套主转子工作。多排叶片并不意味着有多根独立转轴。与双转子机型对照，M53 的风扇和核心压气机没有两套可独立改变的转速。展台的通用转速字段只反映模拟数据。",
         "The M53 compressor and turbine stages share a single rotating assembly. Counting rows of blades will not tell you the number of shafts. Unlike a twin-spool design, the fan and core compressor cannot choose separate speeds. The exhibit’s generic speed fields reflect simulator data."], "Mirage-2000-5"],
    "engine-R13-300": [
        ["引气也会消耗压气机的功", "The cost of bleed air"],
        ["压气机已经在空气上做了功。抽出一部分送到苏‑15TM 的吹气襟翼，可以延缓襟翼表面的气流分离，但进入燃烧室和喷管的空气也随之改变。比较吹气效果时，发动机工作状态和襟翼角度要一起记录。",
         "Compressor air carries work already supplied by the engine. Diverting some of it to the Su-15TM’s blown flaps delays flow separation but also changes the flow available to the combustor and nozzle. Engine state belongs alongside flap angle in any comparison of lift."], "Su-15TM"],
    "engine-Avon301R": [
        ["看不见的长尾管", "Following the jet pipes"],
        ["闪电的上下喷口很接近，但两台发动机沿机身前后错开。靠前的发动机需要较长的排气通道。把整架飞机的侧影与展出的单台埃文对照，能看出机体为进气、排气和加力装置预留的长度。馆藏早期型只供辨认系列结构。",
         "The Lightning’s nozzles sit close together while the engines are staggered fore and aft. The forward engine needs a longer exhaust path. Comparing the airframe with an isolated Avon reveals the length devoted to ducting and reheat. The earlier museum variant illustrates the family layout."], "Lightning-F6"],
    "engine-J85-GE-13": [
        ["细长的核心机", "A slender core"],
        ["从进气端观察，压气机前没有一圈宽大的外涵风扇。J85 的小直径让诺斯罗普能够把两台发动机装进轻型飞机。展品来自后期 ‑21 分支，早期 F‑5A 的 ‑13 需要按各自的附件和加力配置识别。",
         "At the intake there is no broad bypass fan surrounding the compressor. The small diameter let Northrop fit two engines in a light fighter. The pictured example belongs to the later -21 branch. Accessories and reheat equipment must be checked separately for the F-5A’s -13."], "F-5A"],
    "engine-Spey511-5": [
        ["中间一台怎样呼吸", "Feeding the centre Spey"],
        ["三叉戟机尾的两台侧发动机有较直的进气通道，中央发动机却从高处吸气。弯道内外侧流速会有差别。即使三台发动机名义推力相同，装到机上后，各自进气口的压力损失仍要单独考虑。",
         "The Trident’s side engines have relatively straight inlets. Air to the centre Spey descends through a bend, where velocities differ across the duct. Even when all three engines share a nominal rating, each installation has its own inlet pressure losses."], "Trident-1E"],
    "engine-D30KU154-II": [
        ["相同尾翼下的两代动力", "Two generations under a T-tail"],
        ["图‑154M 保留了高平尾和尾置三发的轮廓，换发的痕迹更多藏在进气道、吊架和后机身里。对照早期 NK‑8 和后期 D‑30 系列时，还要看发动机的安装接口与短舱。这里的转子图解释共同原理，未按这一批次逐级重建。",
         "The Tu-154M retained the T-tail and three rear engines. Much of the change from the NK-8 lay in the ducts, pylons and aft structure. Mounts and nacelles help distinguish the installations. The rotor diagram illustrates the common principle without reproducing each stage of this series."], "Tu-154"],
    "engine-NK12MA": [
        ["为什么要用减速器", "Matching turbine and propeller speed"],
        ["小直径涡轮适合高速旋转，直径很大的桨叶如果照着这个转速工作，叶尖速度会过高。减速器把高速、小扭矩的输入变成转速较低、扭矩更大的输出，还把动力分给两副反向旋转的桨。读安‑22 的转速仪表时，要先分清测的是哪一端。",
         "A small turbine can turn rapidly. At the same speed the tips of a large propeller would travel too fast. The gearbox trades speed for torque and distributes power to two oppositely turning rows. An An-22 speed reading only makes sense once the measured shaft is identified."], "antei-props"],
    "sensor-F-20": [
        ["机鼻直径之外的限制", "More than a diameter limit"],
        ["天线面能放进机鼻，只解决了静止时的安装问题。机械扫描还需要转动余量，后方要容纳支架、机箱和线束。1984 年发表的研制记录及 1986 年的试验记录把 APG‑67 从设计到验证的过程分开，原型机照片只能说明当时的外形。",
         "A stationary antenna only has to fit the nose. A moving one also needs room to turn, with clearance behind it for supports, electronics and wiring. Papers in 1984 and 1986 document development and testing of the APG-67 separately. An exterior photograph records only the external configuration."], "F-20"],
    "sensor-F-15C": [
        ["天线指向和航迹更新", "Pointing and revisiting"],
        ["早期机械天线扫过某一方向时，接收机取得这一刻的回波。天线继续转动后，屏幕仍可以保留先前建立的航迹。要分清展台上支架的连续运动、天线再次经过同一方向的间隔，以及显示器上一个符号存留的时间。",
         "An early mechanical antenna sampled a direction as it passed through it. A display could retain a track after the antenna had moved on. Mount motion, the time between visits to a direction and the lifetime of a display symbol are three different things."], "F-15C"],
    "sensor-MiG-29A": [
        ["一架飞机上的两条观测通道", "Two sensors, two views"],
        ["机鼻整流罩内的天线接收无线电回波。风挡前偏向一侧的小窗口属于光电设备，需要向外看。两者观察同一片天空时，测量依据和受遮挡的方向仍然不同。早期 9.12 的外形可以帮助定位这两套设备。",
         "The antenna inside the radome receives radio echoes. The offset window ahead of the windscreen belongs to an optical sensor that needs an outward view. The two instruments can observe the same sky through different physical measurements and with different obstructions."], "MiG-29A"],
    "sensor-J-7G": [
        ["中央锥内的安装余量", "Clearance inside the cone"],
        ["雷达必须透过锥体前部工作，进气则沿外面的环形通道流过。天线后方还要留下支座和电缆的空间。G 型接装报道能够确认航电更新，模拟器沿用 KLJ‑6E 名称。出口衍生型的机头照片无法确认国内各批次的天线与机箱尺寸。",
         "The antenna looks through the front of the cone while inlet air passes around it. Mountings and cables need room behind the antenna. Service reports establish an avionics upgrade. The simulator uses the KLJ-6E label, but a related export aircraft cannot establish internal dimensions for domestic batches."], "J-7G"],
    "sensor-J-8I": [
        ["换一种进气方式的后果", "Moving the ducts"],
        ["歼‑8I 要保留机头进气，又要增加全天候设备，天线只能在中央锥内安排。到歼‑8II，进气口让到两侧，机头前端可以整个用作雷达罩。这一代际变化比从展台上量取天线直径更能说明布置的限制。",
         "Retaining the nose intake while adding all-weather equipment confined the J-8I antenna to the centrebody. Side intakes on the J-8II let the whole nose tip serve as a radome. This generational change shows the packaging constraint better than measuring the model antenna."], "J-8I"],
    "sensor-J-10A": [
        ["接收机怎样读出运动", "Where a velocity reading comes from"],
        ["脉冲的往返时间携带距离信息，连续回波的相位变化则反映沿视线的相对运动。目标横穿视野时，方位可能很快变化，径向速度却很小。这里借歼‑10A 解释脉冲多普勒原理，未核实早期批次的处理器和天线细节。",
         "Pulse travel time carries range information. Phase changes between echoes reveal motion along the line of sight. An object moving across the view can change bearing rapidly with little radial speed. This pulse-Doppler example does not identify the processor in an early J-10A."], "J-10A"],
    "sensor-F-CK-1A": [
        ["从天线到座舱显示", "From antenna to cockpit"],
        ["机鼻内的天线和座舱里的显示器分属观测链的两端。中间还要把一次次测量归到同一个对象，才能显示连续航迹。经国号后来有航电升级，单看雷达罩外形很难区分信号处理和显示软件的变化。",
         "An antenna and a cockpit display sit at opposite ends of the observation chain. Successive measurements have to be associated before a continuous track appears. Later IDF upgrades could change the processing or displays with little visible difference to the nose."], "F-CK-1A"],
    "sensor-H-6N": [
        ["公开影像能回答什么", "Reading an exterior photograph"],
        ["机鼻轮廓和受油探管有助于识别轰‑6N。雷达罩包住了内部设备，照片中的罩体边界只给出了安装空间的外部限制。展台用通用天线说明方位变化，天线形式、真实扫描范围和机内显示方式仍缺少可交叉核对的公开记录。",
         "The nose profile and refuelling probe help identify the H-6N. A radome hides its contents and provides only an outer bound on installation space. The generic antenna demonstrates changes of bearing. The precise array, scan limits and displays remain unverified."], "H-6N"],
    "sensor-Mirage-2000-5": [
        ["一副天线和多条航迹", "One antenna, several tracks"],
        ["幻影 2000‑5 的航电改进把多条航迹集中到显示器上。天线在不同时间取得量测，处理系统把它们与已有记录关联，再更新每个目标的位置。屏幕上同时有多个符号，不代表每个方向的回波都在同一时刻取得。",
         "The Mirage 2000-5 brought multiple tracks together on cockpit displays. Measurements made at different times are associated with earlier records to update each position. Simultaneous symbols on a screen can represent echoes collected at different moments."], "Mirage-2000-5"],
    "sensor-Su-15TM": [
        ["雷达罩也会改变外形", "Why the nose changed shape"],
        ["在早期苏霍伊截击机上，进气口占据机头。苏‑15 把进气口移到两侧，为雷达留出完整鼻段。TM 型生产期间雷达罩轮廓仍有变化，部分飞机后来也换过罩体。用馆藏机识别设备，还要核对制造编号和改装记录。",
         "Early Sukhoi interceptors took air through the nose. The Su-15 moved the intakes to the sides. Radome profiles changed during TM production and some aircraft received replacement covers. A museum example needs a serial number and modification record to establish its internal fit."], "Su-15TM"],
    "seat-F-20": [
        ["先认原型机，再认座椅", "Which prototype carried the seat?"],
        ["座椅、导轨与舱盖要在同一座舱截面里安排，头靠的高度还会影响飞行员向后的视野。虎鲨有多架试飞机，照片所见的头靠轮廓只对应拍摄时的构型。S‑III‑S 在这里用来解释装配关系，各架次的具体座椅记录仍不完整。",
         "The seat, rails and canopy share a cockpit cross-section. Headrest height also affects the pilot’s view aft. Several Tigersharks flew, and a photograph records one configuration at one time. The S-III-S illustrates the layout where individual installation records are incomplete."], "F-20"],
    "seat-F-15C": [
        ["检修台上看座椅背面", "A view from behind the seat"],
        ["从驾驶席能看到约束带和头靠，离机检修时才容易看清背面的框架和连接件。座椅沿导轨运动时，框架传递载荷，约束带让乘员随座椅一起运动。随后人椅分离，主伞承担的对象转为乘员。不同阶段的受力路径随之改变。",
         "The cockpit view shows the harness and headrest. Removal exposes the frame and attachments at the rear. The frame carries loads along the rails, and restraints keep the occupant moving with the seat. After separation the main canopy carries the occupant, changing the load path."], "F-15C"],
    "seat-MiG-29A": [
        ["两具小伞和一具主伞", "Two drogues and a main canopy"],
        ["K‑36DM 资料里出现的两具小伞先帮助座椅稳定。它们的作用对象是尚未分离的人椅组合。主伞展开后，乘员单独悬挂在伞绳下。看同一次模拟试验时，离轨、稳定和主伞充气对应的是三个不同事件。",
         "The paired drogues described for the K-36DM first help stabilise the seat and occupant together. The main canopy later supports the occupant separately. Rail departure, stabilisation and main canopy inflation are distinct events in a simulated trial."], "MiG-29A"],
    "seat-J-7G": [
        ["怎样理解“零零”", "Reading the term zero-zero"],
        ["两个“零”分别指试验起点的高度和速度。这个称呼来自特定试验条件，姿态、乘员质量和舱盖净空仍会影响结果。歼‑7 出口分支使用过不同设备，手册以国内型的座舱空间展示火箭助推座椅，具体生产编号待核实。",
         "The two zeros refer to initial height and speed in specified test conditions. Attitude, occupant mass and clearance still matter. Export J-7 branches differ in equipment. The exhibit fits a rocket-assisted seat to the domestic cockpit envelope without assigning a production number."], "J-7G"],
    "seat-J-8I": [
        ["导轨方向与地面方向", "Rails and the local vertical"],
        ["座椅的初始运动沿机身内的导轨，地面高度却沿当地铅垂方向量取。飞机侧倾时，导轨方向也跟着倾斜。由此可见，即使两次模拟试验的离轨速度相同，座椅相对地面的升高量也可能相差很大。",
         "Initial motion follows rails fixed to the airframe. Height above the ground is measured along the local vertical. Banking the aircraft tilts the rails too, so equal rail-exit speeds can lead to very different gains in height in two simulated trials."], "J-8I"],
    "seat-J-10A": [
        ["舱盖和座椅分别走哪条路", "Two paths through one opening"],
        ["地面开启舱盖时，铰链约束着它的转动。救生模拟里，舱盖脱离后有自己的速度和转动，座椅则沿导轨运动。要检查两者是否让开，必须在同一时刻比较位置。只看最后的高度会漏掉早期的相对运动。",
         "Hinges constrain the canopy during normal opening. In an escape simulation a released canopy translates and rotates independently while the seat follows its rails. Comparing simultaneous positions reveals early clearance that a final height reading misses."], "J-10A"],
    "seat-F-CK-1A": [
        ["后倾座椅与侧杆", "A reclined seat and a side stick"],
        ["经国号的操纵杆移到驾驶员右侧，座椅和靠背则按后倾的坐姿布置。座椅后倾改变了从头靠到仪表板、舱盖和舱沿的距离。制造商的 Mk12 资料可核对装机系列，单机的导轨角度与内部时序按模拟座舱估算。",
         "The IDF places the stick to the pilot’s right. A reclined seat changes headrest clearance relative to the canopy, instrument panel and sill. Martin-Baker identifies the Mk12 installation. Individual rail angles and timing in the exhibit come from the simulated cockpit."], "F-CK-1A"],
    "seat-J-12": [
        ["原型机留下的证据", "What survives of the prototype"],
        ["机身很窄，固定风挡、座舱边框和后铰接舱盖共同限定了座椅空间。馆藏资料能说明歼‑12 经历了哪些试制阶段。缺少完整的设备清单和测绘时，模拟座椅只能用来检查空间关系，无法据此确认实机救生性能。",
         "A narrow fuselage, fixed windscreen and rear-hinged canopy define the available space. Museum records document prototype development. Without a complete equipment list and survey the seat can illustrate clearances but cannot establish actual escape performance."], "J-12"],
    "seat-H-6N": [
        ["多人机组与独立顶盖", "Several stations, separate hatches"],
        ["大型飞机上的每个工作席上方都可能有不同的结构。模拟器按同系列公开布局安排四个位置，仅机长席与对应顶盖有独立离机过程。其余座位保留各自的载荷记录。不能把左前席的运动复制给整组乘员。",
         "Each station can have different structure overhead. Four positions in the simulation follow family references. Only the captain and corresponding hatch have an independent escape sequence. The other positions retain their own load histories."], "H-6N"],
    "seat-B-52H": [
        ["隔着一层地板的工作席", "Crew stations on two decks"],
        ["B‑52H 的工作席分布在上下两层。上层前座接近机顶，下层座位与机顶之间还隔着结构和设备。展台选择上层左前座，只有这一席的顶盖与座椅单独运动。其余四席的离机过程尚未逐席接入。",
         "The B-52H has workstations on two decks. The front seats are close to the roof, while structure and equipment lie between the lower deck and roof. The exhibit follows the upper left seat. Only its hatch and seat move independently in this simulation."], "B-52H"],
    "seat-Lightning-F6": [
        ["离开导轨之后", "After leaving the rails"],
        ["闪电的模拟座椅靠弹射筒取得初速度。离轨后没有继续工作的助推段，重力和空气阻力随即改变它的速度。与带火箭助推的座椅比较时，最高点取决于整段运动和飞机初始状态，仅比较离轨速度会遗漏重要差别。",
         "The modelled Lightning seat receives its initial speed from a catapult. After rail exit it coasts under gravity and drag. A comparison with a rocket-assisted seat needs the whole trajectory and the aircraft’s initial state as well as exit speed."], "Lightning-F6"],
    "seat-Mirage-2000-5": [
        ["单座与双座的差别", "One cockpit or two?"],
        ["单座 EI 的活动舱盖后方是后舱壁。双座 DI 增加了第二个工作位置，舱盖轮廓、座椅之间的距离和离机协调随之变化。这里依据单座构型说明座椅与导轨的位置，Mk10 系列的公开资料不能确定 2046 号的全部设备细节。",
         "Behind the EI pilot is a rear cockpit bulkhead. The DI adds a second station, changing glazing, spacing and the coordination required between seats. The exhibit follows the single-seater. Mk10 family records do not establish the full fit of aircraft 2046."], "Mirage-2000-5"],
    "seat-Su-15TM": [
        ["滑动舱盖与分离舱盖", "Sliding versus separating"],
        ["苏‑15TM 平时沿导轨向后滑动舱盖，前风挡固定。救生模拟要分别计算活动罩体与座椅的运动。观察红 16 号展机可辨认固定风挡与活动部分的接缝，照片本身不能提供抛盖时间和座椅质量。",
         "The Su-15TM hood normally slides aft, leaving the windscreen fixed. The escape simulation treats the hood and seat as separate moving bodies. The seam on Red 16 helps identify the movable portion. A photograph cannot supply release timing or seat mass."], "Su-15TM"],
    "store-10": [
        ["从展品认出一段技术交流史", "Two museum collections, one lineage"],
        ["把早期响尾蛇和苏联 R‑3S 放在一起，先看头部外形、前部小翼与尾翼的位置。相似的轮廓背后有 1958 年台海空战后 K‑13 项目的历史联系。馆藏标签中的研制代号、军方编号和北约称呼属于不同的命名体系。",
         "Early Sidewinders and the Soviet R-3S share a striking arrangement of nose, forward fins and tail. The connection leads back to the K-13 programme after the 1958 Taiwan Strait fighting. Development names, service designations and NATO reporting names follow separate systems."], "store-11"],
    "store-11": [
        ["为什么馆签上有三种叫法", "Three names on a museum label"],
        ["K‑13 是研制家族的名称，R‑3S 指其中一种红外型，西方资料还会使用 AA‑2 Atoll。与早期响尾蛇并排观察，有助于辨认设计渊源。即使同属 K‑13，不同分支的导引方式和机头轮廓也有差别。",
         "K-13 names the development family. R-3S identifies an infrared member, while Western records also use AA-2 Atoll. Comparison with an early Sidewinder illustrates the lineage. Within the K-13 family, nose profiles and sensing methods still differ."], "store-10"],
    "store-12": [
        ["引进的起点与国产分支", "A family tree across borders"],
        ["把霹雳‑2 放回 K‑13 系谱，能解释早期产品外形上的相似。中国随后形成多个改型，照片和资料若只写“霹雳‑2”，往往不足以确定具体批次。手册把苏联 R‑3S 单独列出，便于对照两条生产线各自的名称。",
         "The K-13 lineage explains the outline of early PL-2 examples. Subsequent Chinese variants make a family label alone insufficient to establish a batch. The separate Soviet R-3S record provides a reference for the names used in the two production histories."], "store-11"],
    "store-13": [
        ["一张航展说明牌能说明什么", "Reading an exhibition label"],
        ["霹雳‑5 家族经历了多次改进。航展说明牌中的 E、EⅡ 等后缀要和展出年份、展品照片一起读。歼‑7 的出口分支也各有装备变化，某次展览摆出的组合不能直接代表所有国内飞机的服役配置。",
         "The PL-5 family underwent several revisions. Read suffixes such as E and EII together with the display date and exhibit photographs. Export branches of the J-7 also changed over time. One air-show combination cannot establish the service fit of every domestic aircraft."], "J-7G"],
    "store-14": [
        ["从一代机翼换到另一代", "Different wings, different installations"],
        ["歼‑7 和歼‑10 的机翼平面形状、翼下空间和挂架布置有明显差异。即使沿用同一型外挂，挂架和相邻设备仍要分别适配。记录中“机型曾装备”和“某架飞机在某日携带”需要两类证据。",
         "The J-7 and J-10 have different wing plans, clearances and pylon layouts. Even the same store needs an installation appropriate to each. Evidence that a type carried the PL-8 differs from a dated record of a particular aircraft carrying it."], "J-10A"],
    "store-2": [
        ["同一名称下的几代实物", "Generations under a common name"],
        ["早期 B 型与后来的 L 型相隔数十年的试验和生产。外部仍能看出前后两组翼面，探测器和电子设备的变化却大都发生在壳体内。把两个馆藏编号分开记，比单凭“响尾蛇”这个通称更容易理解各国装备记录。",
         "Decades of tests and production separate early B examples from the L. Both retain forward and rear fins, while much of the change to sensing and electronics took place inside. Keeping the museum designations separate helps make sense of different national inventories."], "store-10"],
    "store-3": [
        ["相近的 L 型与 M 型", "Reading the L and M suffixes"],
        ["AIM‑9M 延续了 L 型的基本外形，改进还涉及电子设备和动力装置。远景照片里常只看得清翼面轮廓。要判定具体改型，需要能读出标识的近照或同时期的设备记录。这里用 L 型展品作外形对照。",
         "The AIM-9M retained the broad outline of the L while changing electronics and propulsion. A distant photograph may show little beyond the fin shapes. Identification needs readable markings or contemporary records. The L exhibit supplies a shape comparison."], "store-2"],
    "store-4": [
        ["一架老飞机上的新设备", "An addition to an older aircraft"],
        ["苏‑15 系列的服役期跨越多轮机载设备更新。较小的 R‑60 系列在后期照片中出现，不等于最初投产时就采用这套组合。展台按 R‑60M 登记，不能由此确定每架早期截击机的改装日期。",
         "The Su-15 fleet lived through several equipment changes. The smaller R-60 family appears in later configurations, which cannot be projected back to the first production aircraft. The R-60M exhibit does not establish the modification date of an individual interceptor."], "Su-15TM"],
    "store-5": [
        ["飞机、挂架和展品", "Aircraft, pylon and exhibit"],
        ["米格‑29 在多个国家服役，翼下实拍能把机翼、挂架、导轨和弹体区分开。拍到同一机型的不同用户时，涂装、编号和设备批次也可能不同。图中的匈牙利飞机与机体条目中的波兰飞机各有自己的服役经历。",
         "The MiG-29 served in several countries. A close view separates wing, pylon, rail and store. The Hungarian installation and the Polish aircraft in the airframe record have distinct service histories. Operators, markings and equipment batches need separate identification."], "MiG-29A"],
    "store-6": [
        ["从麻雀到 AMRAAM", "From Sparrow to AMRAAM"],
        ["F‑15 服役期间经历了从麻雀到 AMRAAM 的装备更替。半主动雷达型利用外部照射产生的回波，主动雷达型则有自己的发射和接收设备。这是理解两代产品发展关系的一个区别。模拟器中的共用雷达训练模型未逐项还原实物差异。",
         "The F-15 fleet saw the transition from Sparrow to AMRAAM. A semi-active receiver relies on energy from an external illuminator, whereas an active radar carries a transmitter as well as a receiver. The simulator shares a simplified radar training model across these exhibits."], "F-15C"],
    "store-7": [
        ["R 与 T 从哪里分叉", "Where the R and T branches diverge"],
        ["R‑27 家族保留了相近的中段和翼面，前端却容纳不同的观测设备。R 型接收雷达回波，T 型接收红外辐射。馆藏并排展示多个批次时，先读标牌，再对照头部轮廓，可以避免把整个系列当作一种型号。",
         "Related R-27s share much of their centre section and fin layout but carry different sensors forward. The R receives radar echoes and the T senses infrared radiation. A mixed museum display calls for reading each label alongside the nose profile."], "store-15"],
    "store-15": [
        ["红外窗口与雷达罩", "A window or a radome?"],
        ["光学窗口需要让相应波段的红外辐射通过，雷达罩则围绕无线电波传输设计。材料面对的要求不同，头部外形因而是识别 R‑27 分支的线索。附图是明确标识的 R 型，可与系列展品对照。",
         "An optical window has to transmit the relevant infrared wavelengths. A radome is designed around radio transmission. Different material requirements make the nose a clue to the R-27 branch. The identified R example provides a comparison with the family display."], "store-7"],
    "store-16": [
        ["相近的 A、B 外形", "Similar outlines on A and B"],
        ["早期 AIM‑120A 与 B 的外部布局非常接近，电子设备的更新不容易从远处看出。主图为 A 型馆藏，另一幅为 B 型挂载照。项目沿用 A 型作为展品外形参照，质量、几何与雷达训练行为仍有拟合，不能从字母推断模拟性能。",
         "Early AIM-120A and B layouts are very similar. Electronic revisions are hard to distinguish at a distance. The museum example is an A and the mounted example a B. The exhibit uses the A as an external reference with fitted geometry, mass and simplified radar behaviour."], "amraam-b"],
    "store-8": [
        ["从飞行记录到课后复盘", "Recording a flight for debriefing"],
        ["记录设备把多架飞机在不同地点取得的数据带回同一条时间轴。两条航迹即使在平面图上交叉，也可能相差数秒或位于不同高度。项目的训练吊舱用来观察固定外挂的影响，游戏回放由飞行记录系统独立生成。",
         "Training instrumentation brings observations from different aircraft onto one time axis. Tracks that cross on a map may differ in time or height. The exhibit represents a fixed external load. The game’s replay system records the flight independently."], ""],
    "store-9": [
        ["从共同运动到独立运动", "Two motion histories"],
        ["挂在飞机上时，练习弹随挂点一起平移和转动。分离后，机体和载荷有了各自的运动记录。把回放停在分离前后，可以辨认质量归属改变的时刻。通用练习件没有对应的实物批号或服役年代。",
         "While attached, the practice store shares the motion of its station. Separation gives the aircraft and store distinct motion histories. Adjacent replay frames show the point at which their masses are accounted for separately. This generic training object has no historical production batch."], ""],
    "store-26": [
        ["航展记录与部队记录", "Exhibition and service records"],
        ["在珠海航展等公开展示中，机型、展品和说明牌常出现在不同照片里。霹雳‑12 和外销产品的名称也会分别出现。给一架歼‑10A 核对配套史时，需要把展品型号、飞机批次和拍摄年份放在一起看。",
         "At public displays such as Zhuhai the aircraft, store and placard are often photographed separately. Domestic and export names also occur in different records. Connecting a PL-12 exhibit to a J-10A requires a date, aircraft variant and identified store."], "J-10A"],
    "store-29": [
        ["从翼尖读经国号的配套史", "Reading the IDF wingtip"],
        ["经国号的翼尖导轨与机腹挂点在照片里很容易分开。天剑一型与二型分别承担不同的装备角色，两者都与经国号项目有关。编号的先后容易造成误解，二型出现后，一型仍有独立的装机位置。",
         "The IDF’s wingtip rails and fuselage stations are readily distinguished. Sky Sword I and II filled different roles within the same aircraft programme. The higher number did not make the earlier type’s installation redundant."], "F-CK-1A"],
    "store-30": [
        ["机腹前后两处位置", "Two positions along the belly"],
        ["经国号机腹中线附近有前后错开的安装位置。近照能看清展品与机身下表面的关系，整机照则有助于判断它位于机翼、进气口和主轮的哪一侧。两种尺度的照片一起看，才容易理解照片中看似重叠的轮廓。",
         "The IDF has fore-and-aft positions near the belly centreline. A close view shows the fit against the lower fuselage. A wider view places that fit relative to the wing, intakes and main wheels, resolving outlines that overlap in a side view."], "idf-sword"],
    "store-31": [
        ["P 系列的编号", "Following the P branch"],
        ["响尾蛇各分支并非按字母排成一条换代线。P 系列内部又有多次升级，P4 是其中一个阶段。资料中的 AIM‑9P‑4 和 AIM‑9P4 可指同一写法的变体。旁列的 L 型只供比较家族外形。",
         "Sidewinder development branched rather than progressing in a single alphabetical sequence. P4 was one revision within the P branch. References write it as AIM-9P-4 or AIM-9P4. The L example illustrates the wider family."], "store-2"],
    "store-35": [
        ["一个名称下的两种头部", "Two sensors under one name"],
        ["MICA 家族有雷达和红外分支，法文资料常用 EM 与 IR 区分。幻影 2000‑5 的装备史里，“MICA”有时只表示家族。展台沿用家族名，未确认具体分支的记录也只按这一层级理解。",
         "The MICA family includes radar and infrared versions, often distinguished by EM and IR in French records. In a Mirage 2000-5 equipment list, MICA alone may identify only the family. The exhibit retains that level of identification."], "Mirage-2000-5"],
    "store-36": [
        ["机身侧面的支架", "The Lightning’s side mounts"],
        ["闪电的发动机上下错列，进气口占据机头，外挂支架位于座舱后下方的机身两侧。单件展品能看清红顶的轮廓，整机实拍说明支架与机翼的相对位置。这里的训练展示件只参与质量和阻力计算。",
         "With stacked engines and a nose intake, the Lightning carries its side mounts below and behind the cockpit. The separate Red Top exhibit shows the outline, while the airframe gives installation context. The inert store contributes mass and drag in the simulation."], "lightning-xr758"],
    "store-32": [
        ["一套系统与一件展品", "System and exhibit"],
        ["红旗‑9 是系统名称。公开阅兵影像常能辨认车辆与筒体，筒内物体却被遮住。照片所能支持的尺寸和构型判断止于可见外表。手册里的单件模型服务于地面试验，没有对应的飞机挂点。",
         "HQ-9 identifies a system. Parade imagery often shows vehicles and canisters while concealing their contents. Measurements from those views apply only to visible surfaces. The single exhibit belongs to the ground trial and has no aircraft station."], ""],
    "store-33": [
        ["PAC 与 MIM 两组编号", "Reading PAC and MIM designations"],
        ["PAC‑2 记录“爱国者”系统的改进阶段，MIM‑104C 则指其中的拦截弹型号。系统还包括传感器、车辆和控制设备。查阅海湾战争时期的史料时，应分清资料描述的是整套装备还是其中一件展品。",
         "PAC-2 identifies a stage in the Patriot programme, while MIM-104C identifies an interceptor. Vehicles, sensors and control equipment belong to the wider system. Gulf War accounts can describe either a complete unit or one component."], ""],
    "store-34": [
        ["识别系统名与产品名", "Separating two designations"],
        ["S‑300PMU‑1 与 48N6E 经常在同一份目录中出现。前者指系统，后者对应其中的产品条目。不同年代的 S‑300 家族成员还有各自的后缀。这里保留完整编号，避免把其他分支的照片和参数合在一起。",
         "S-300PMU-1 and 48N6E often appear in the same catalogue. One names the system and the other an individual product. Other branches have their own suffixes. Keeping both full designations prevents photographs and figures from different periods being combined."], ""],
}

static func localized(pair:Array,lang:String)->String:
    return SCRIPT.convert(pair[0],lang) if lang=="zh_TW" else pair[0] if lang=="zh_CN" else pair[1]

static func study(code:String,lang:String)->Array:
    if not STUDIES.has(code):return []
    var entry:Array=STUDIES[code]
    return [localized(entry[0],lang),localized(entry[1],lang),entry[2]]

static func keywords(code:String)->String:
    if not STUDIES.has(code):return ""
    var entry:Array=STUDIES[code]
    return " ".join(entry[0]+entry[1])
