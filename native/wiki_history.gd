# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Public milestones and source notes. See docs/handbook.md for the links.
const AIR:={
    "Su-15TM":[
        ["红 16 号","机身两侧的进气口向外微倾，黄黑隔板从唇口前伸。单座舱盖向后滑动。向机尾看，两个喷口之间伸出一条细长的整流锥。"],
        ["1960 年代","苏霍伊设计局把进气口移到两侧，前机身有了更大的设备空间。后来的机翼向外延伸，前缘在距中线约 2.63 米处转折。"],
        ["1970 年代","苏-15TM 采用两台 R-13-300。压气机可以向襟翼供气。生产期间逐步换用弧形机鼻，早期出厂的部分飞机后来也做过改装。"],
        ["2011 年","9 月 16 日，Geromat 在基辅朱利亚尼拍下红 16 号。两份机体档案把展机列为 0915346。涂装参考这次展出，座舱和后视装置采用同型资料补绘。"],
        ["资料","乌克兰国家航空博物馆与国家博物馆藏品目录。马尔科夫斯基和普里霍琴科《苏-15 截击机》。《模型设计师》苏-15TM 三视图与仪表图。"]],
    "Mirage-2000-5":[
        ["认出 2046 号机","从左前方看，灰色雷达罩收成尖头，机身两侧各有一条进气道。座舱里是一名驾驶员。转到尾后，能看到单个圆形喷口和一片垂尾。"],
        ["1997 年","台湾的幻影 2000-5 开始交付。单座型采用 EI 后缀，双座型采用 DI 后缀。这里展示的 2046 是单座机。早期 2000C 的仪表和座舱布置有所不同。"],
        ["2015 年 11 月","在新竹拍摄的照片里，2046 号机正滑过湿润的道面。座舱下方有斜体型号字样，垂尾上印有机号。照片中的副油箱未纳入当前训练挂载。"],
        ["升降副翼和座舱","拉杆时，三角翼内侧和外侧的后缘舵面共同上偏。左右压杆则使两侧的偏转量出现差异。座舱内的平视显示器、中央显示器与下方三块屏幕各有独立的显示内容。页面和刻度按模拟器状态设计。"],
        ["资料","空军 M2000-5 机型介绍，国防部英文版 Mirage 2000-5 说明。玄史生，2015 年新竹基地实拍。Master194 法文 2000-5F 座舱走查。"]],
    "An-22":[
        ["从机鼻认出安泰","上方的风挡属于驾驶舱，下面那圈玻璃留给领航员。再看机翼，四组螺旋桨各有前后两排，每排四片，转向相反。"],
        ["1965 年 2 月","2 月 27 日，安-22 在基辅首飞。当年它又飞抵巴黎附近的勒布尔歇航展。直径约六米的宽机身给大型货物留出了空间。"],
        ["1974 年","安东诺夫航空资料把 UR-09307 记作改进型安-22A。这架飞机采用辅助动力装置，为四台 NK-12MA 提供起动气源。"],
        ["2016 年","5 月，摄影师在基辅斯维亚托申拍到换上蓝黄涂装的 UR-09307。9 月，这架飞机恢复商业货运。模拟中的机身编号、对转桨和两侧轮舱都按这一时期制作。"],
        ["资料","安东诺夫公司机型沿革与航空货运手册第 12–15 页。雅库博维奇《安-22 安泰》技术说明。2016 年 Vasiliy Koba 实拍。"]],
    "Lightning-F6":[
        ["从进气锥到双喷口","沿着 XR728 的长空速管望向机鼻。圆形进气口包围着一个锥体。走到尾后，两台发动机的喷口上下排列。下方发动机靠前，喷管也更长。"],
        ["1954 年","英国电气公司 P.1A 原型机首飞。早期原型机使用萨菲尔发动机。改装两台埃文的 P.1B 在 1957 年飞上天空。"],
        ["1965 年","闪电 F.6 首飞。机腹的大油箱与两片斜置腹鳍十分醒目。主轮收起时，支柱朝外、向后折，轮胎转成接近水平，藏进薄翼。"],
        ["1988 年","4 月 30 日，皇家空军结束闪电的前线服役。6 月，XR728 飞抵布伦廷索普。实拍照片摄于 2014 年。模型保留了这架飞机的灰色涂装和垂尾上的 JS 字样。"],
        ["资料","英国皇家空军博物馆《闪电 F.6》与 XS925 单机档案。英国航空航天系统公司机型史。曼斯顿空军基地历史博物馆 XR770 展项。"]],
    "H-6N":[
        ["从机鼻辨认","把 H-6N 的右侧照片与模拟器的侧视图放在一起。受油管的端部突出于雷达罩，安装座靠近风挡正前方。从机身中部还能看到翼根处的进气口。"],
        ["2019 年 10 月","轰-6N 首次在国庆阅兵式上公开亮相。机头的受油装置让它区别于同场出现的轰-6K。模拟器只表现这一装置的外形和位置。"],
        ["2024 年 11 月","日本航空自卫队拍摄到编号 55334 的飞机。照片中主起落架已经收起，整流罩伸至机翼后缘以外。对照接地试验，可以看到轮梁如何随主支柱进入这一空间。"],
        ["模拟构型","主轮架各有两轴四轮，前轮架有一对机轮。两个驾驶席各自有三块显示屏，使用同一架飞机的读数。座舱参考 K 型公开资料，机身尺寸、系统和显示内容仍有拟合。"],
        ["资料","新华社，2019 年 10 月 1 日轰炸机梯队报道。日本防卫省，2024 年 11 月 29 日公开照片。新华网，2016 年 3 月 4 日轰-6K 改进介绍。"]],
    "F-20":[
        ["F-5 的后继方案","诺斯罗普想为已有的轻型战斗机用户提供一种换代选择。F-5G 沿用了 F-5 家族细长的机鼻和两侧进气的布局，后机身却要容纳一台推力更大的 F404，原来两台 J85 的位置由一条发动机通道占据。"],
        ["两次首飞","1982 年 8 月 30 日，第一架原型机在爱德华兹空军基地升空，重点验证新发动机与机体的配合。一年后，配置更完整的 F-20 加入试飞。两架飞机的座舱和航电处在不同的研制阶段。"],
        ["出口市场的变化","随着美国出口政策调整，潜在用户也能选择 F-16 等机型。诺斯罗普最终只造出三架参加飞行的虎鲨，其中两架在事故中损失。整个项目止于原型机试验，没有形成部队服役批次。"],
        ["模拟构型","展台把后期原型机的 APG-67 航电方案与 F404-GE-100 动力表配在一起。将它和 F-5A 都转到斜后方，比较喷口数量、机尾宽度和垂尾根部的过渡。"],
        ["资料","美国空军寿命周期管理中心试飞回顾、SAE 的 APG-67 研制论文。"]],
    "MiG-29A":[
        ["前线歼击机","面对美国新一代 F-15 和 F-16，苏联提出了新一代前线歼击机的需求。米高扬设计局将两台发动机分开布置，座舱两侧的翼根边条向后逐渐加宽。由机头下方看去，两条进气道之间有一段宽阔的机腹。"],
        ["早期单座型","米格-29 于 1982 年开始量产，次年交付苏联前线航空兵。北约用“支点”称呼这个家族。早期单座型常以产品编号 9.12 辨认，供应不同用户的出口批次另有 9.12A、9.12B 等编号。"],
        ["德国的使用经历","1988 年，东德在普雷申接收了 20 架单座机和 4 架双座教练机。德国统一后，这批飞机继续飞行，1994 年转驻拉格。德波两国于 2003 年签订移交协议，次年 8 月向波兰交付 23 架。"],
        ["模拟构型","这里按 9.12 单座机展示 RD-33 双发、N019 雷达和座舱前方偏置的光电窗口。德国的使用经历属于出口机队。展台没有逐项复原德国统一后加装的通信和导航设备。"],
        ["资料","美国空军国家博物馆、德国联邦国防军机队史、米格-29 型号对照表。"]],
    "F-15C":[
        ["为制空而设计","麦道围绕制空任务设计了鹰式战斗机。高置机翼接在宽大的中央机身上，两个矩形进气口各通往一台发动机。将展台转向正面，便能看到驾驶员的视线越过机头和两侧进气道上缘。"],
        ["最初的鹰","1972 年 7 月首飞的是单座 F-15A。1974 年，卢克空军基地开始使用 A 型和双座 B 型训练飞行员。1976 年 1 月，兰利空军基地的作战部队接收了首架鹰式战斗机。"],
        ["从 A 型到 C 型","1979 年，单座 F-15C 与双座 F-15D 开始交付，首批飞机到达嘉手纳基地。新批次增加约 2,000 磅机内燃油，并预留保形油箱安装条件。1991 年，C 型参加了海湾地区的空中行动。"],
        ["模拟构型","本机采用单座座舱、两台 F100-PW-220 和机械扫描 APG-63 系列雷达。服役期间部分飞机更换了雷达。查看手册的天线运动时，应以这里列出的批次为准。"],
        ["资料","美国空军鹰式机型资料、卢克空军基地陈列记录、美国空中国民警卫队雷达改装报道。"]],
    "F-5A":[
        ["轻型机的取舍","诺斯罗普在研制轻型超声速飞机时，让战斗机和 T-38 教练机共享了不少设计思路。两台小直径 J85 紧靠机体中线，后机身依然很窄。采购成本、日常维护和机场条件都是设计的重要约束。"],
        ["原型机与训练","F-5 原型机于 1959 年 7 月首飞。1964 年 2 月，双座 F-5B 升空。同年 4 月，美国空军战术空军司令部开始接收飞机，培训伊朗和韩国等国的学员。"],
        ["出口与改型","F-5 系列广泛出口，挪威、希腊和西班牙等国也采用了这种飞机。后来首飞的 F-5E 获名“虎Ⅱ”，机动性、航程与载荷能力都经过改进。美国空军博物馆的 YF-5A 则属于原型机。"],
        ["模拟构型","这里展示早期单座 F-5A，动力表对应 J85-GE-13，机鼻没有安装火控雷达。沿中线向后观察，能同时看到两个喷口，再与单发的 F-20 对照。"],
        ["资料","美国空军国家博物馆 YF-5A 馆藏、美国空军寿命周期管理中心 F-5E 试飞回顾。"]],
    "J-7G":[
        ["从机翼入手","歼-7 系列早期采用大后掠三角翼。成都的设计人员在研制歼-7E 时保留内翼的大后掠角，减小外翼的后掠角，让机翼在低速时也能提供较好的升力。1993 年，采用这副双三角翼的 E 型开始装备部队。"],
        ["座舱里的变化","歼-7G 沿用了这副机翼，改进重点转向雷达、平视显示器和头盔瞄准具。从座舱前方看，风挡中央少了遮挡视线的框条。机头仍保留环形进气口，雷达天线与进气通道共用有限的机鼻空间。"],
        ["部队接装","2004 年 10 月下旬，试飞人员完成了 16 架 G 型机的转场。11 月 9 日，首批接装部队在新疆完成改装后的飞行。报道中的这次“首飞”记录的是部队换装进度，原型机试飞另有时间线。"],
        ["模拟构型","本页按国内使用的 G 型展示，动力表为涡喷-13F。出口型的雷达和座舱可能另有选装。转到机腹，可见后机身中线上的一片腹鳍，朝喷口方向逐渐收浅。"],
        ["资料","中国军网歼-7E 研制回顾、中国航空报歼-7G 接装报道。"]],
    "J-8I":[
        ["高空高速任务","沈阳研制歼-8 时，需要在高空保持较高的飞行速度。设计人员选用两台发动机，在细长的机身中并列布置。1969 年 7 月 5 日，最初的歼-8 在沈阳首飞。试飞团队随后花了多年时间处理跨声速抖振等问题。"],
        ["从昼间到全天候","早期昼间型于 1979 年定型。为在夜间和复杂天气下执行任务，歼-8I 加入火控雷达并调整座舱和航电。机头中央锥既要容纳天线，又要给外圈的进气通道留下足够空间。"],
        ["两条研制线","歼-8I 于 1981 年 4 月 24 日首飞，1985 年 7 月通过设计定型。在此期间，采用两侧进气的歼-8II 已于 1984 年 6 月升空。新布局把整个机鼻留给雷达，两种构型的试飞阶段有过一段重叠。"],
        ["模拟构型","展台选择保留机头进气的歼-8I。早期公开资料提到涡喷-7甲，模拟动力表使用 WP7B 标识。现有资料还不足以把这组推力数据对应到具体出厂批次。"],
        ["资料","中国航空报歼-8 系列回顾、人民网的早期发动机和进气布局资料。"]],
    "J-10A":[
        ["鸭翼与主翼","成都研制新一代战斗机时，把一对可动前翼放在主翼前上方。前翼偏转既会改变机头的俯仰力矩，也会影响流向主翼的空气。机腹进气为机鼻上的雷达和其他设备留出了空间。"],
        ["原型机试飞","1998 年 3 月 23 日，试飞员雷强驾驶歼-10 原型机完成首次飞行。此后还要通过一系列试飞，逐步验证飞行包线和各系统的配合。2006 年，歼-10 正式列装空军航空兵部队。"],
        ["从部队到航展","2008 年，公众在珠海航展看到歼-10 的飞行表演。随着系列发展，单座、双座和出口构型陆续出现。2022 年 3 月交付巴基斯坦的首批歼-10CE 属于后来的出口型。"],
        ["模拟构型","这里展示单座歼-10A。观察进气口上沿与机身之间的间隔，再切换内构，沿进气道可以找到一台 AL-31FN。展台上的天线按机鼻空间拟合，雷达型号尚未确认到批次。"],
        ["资料","国防部歼-10 研制与列装回顾、国家国防科技工业局首飞纪念、新华网出口型交付记录。"]],
    "F-CK-1A":[
        ["一架飞机，四个分项","在对外采购新战斗机遇到困难后，航发中心启动了经国号研制工作。1983 年成立的“安翔计划”分成机体、发动机、航电和配套武器四个分项。今天所称的 IDF 正是这个自主防御战机项目的英文缩写。"],
        ["单座与双座","1988 年 12 月 10 日，首架单座原型机 A1 出厂，获名“经国号”。1989 年 5 月 28 日，A1 完成首飞。双座原型机 B1 于次年 7 月首飞。1991 年 6 月，四架原型机第一次编队飞行。"],
        ["从试制到改装","1992 年 2 月，首架先导生产型升空。十架先导机在 1993 年 11 月完成生产，随后转入量产。到 1999 年底，第 130 架已经完工。2010 至 2018 年间，服役机队又实施了“翔展”性能提升。"],
        ["模拟构型","展台采用单座 F-CK-1A 的布局和两台 TFE1042-70 发动机。机号 1435 用于外观识别，机号本身无法说明某一天装了哪些航电设备。这里保留早期 A 型的设备范围。"],
        ["资料","汉翔航空工业经国号研制记录及首飞三十周年回顾、空军 IDF 机型资料。"]],
    "J-12":[
        ["“小歼”的设想","20 世纪 60 年代末，南昌飞机制造厂开始研究一种小型歼击机。设计团队希望它能在较短的跑道上起落，便于维护和转场。短机身、单台涡喷发动机和机头进气口都服务于压低重量的目标。"],
        ["原型机的两轮试飞","首批原型机在试飞中暴露出超声速气动问题。设计团队修改图纸，重新制造飞机。改进型于 1975 年 7 月 1 日试飞成功。观察这批原型机时，要留意进气口、座舱盖和机翼的细节。"],
        ["留存的飞机","1978 年 2 月，歼-12 停止研制。南京航空航天大学的馆藏说明列出六架试验机，其中一架做静力试验，五架用于试飞。这也解释了为什么有些资料只统计五架能飞的整机。"],
        ["模拟构型","模型参照 145 号展机的银色涂装，采用改进型原型机的机翼、翼刀和涡喷-6B 动力表。项目没有进入批量服役阶段，手册中的挂载选择属于模拟配置。"],
        ["资料","南京航空航天大学航空航天馆、辽宁省国防动员办公室及中国新闻网的歼-12 研制资料。"]],
    "B737-800":[
        ["更长的 737","波音在 1994 年的范堡罗航展上启动 737-800 项目。作为新一代 737 家族的加长成员，800 型采用面积更大的机翼和新发动机，在保留单通道客舱的同时增加了座位和航程。"],
        ["从伦顿到西雅图","1997 年 7 月 31 日，首架 737-800 从伦顿起飞，向北飞过华盛顿湖，在胡安·德富卡海峡一带试飞。三个多小时后，飞机降落在西雅图的波音机场。"],
        ["首家用户与福州","德国哈帕克-劳埃德航空于 1998 年 4 月接收首架 737-800。手册中的红白相间涂装则属于后来成立的福州航空。这家航空公司于 2014 年 10 月 30 日首航。"],
        ["模拟构型","模型使用两台 CFM56-7B26。转到正面，可以看到发动机进气唇下缘较平。再转到机腹，收轮后仍能看到主轮外侧面。机翼、短舱和起落架的相对位置决定了这里能留出多少离地间隙。"],
        ["资料","波音首飞与首架交付公告、福州市政协的福州航空运营记录。"]],
    "A340-313":[
        ["远程航线的四发方案","空客在同一代宽体机家族中发展了双发 A330 和四发 A340。当时，双发飞机飞越大洋要受备降机场距离等条件限制。四发方案让航空公司在安排远程航线时有了另一种选择。"],
        ["汉莎投入运营","1993 年 2 月，汉莎航空将首架采用 CFM56-5C 动力的 A340 投入商业运营。这里记录的是整个系列的运营起点。欧洲航空安全局的型号资料另列出 A340-313 的批准日期为 1995 年 3 月 16 日。"],
        ["一架飞机的标识","汉莎航空在 2018 年公布新版视觉设计。展台的涂装参照注册号 D-AIGO 的 A340-313，垂尾深蓝，白色圆环中是鹤形标志。注册号指向这架飞机，涂装则会随运营时期改变。"],
        ["模拟构型","项目选择四台 CFM56-5C4。收放起落架时，观察左右主轮架各自的前后两轴。中央支柱另有一对机轮，和双轮前起落架一起，全机共有十二条轮胎。支柱行程及阻尼为模拟拟合值。"],
        ["资料","空客机族资料、CFM 国际运营记录、欧洲航空安全局型号合格证数据表、汉莎航空与 D-AIGO 实机照片。"]],
    "Trident-1E":[
        ["英国的三发客机","德哈维兰根据英国欧洲航空的需求设计了 DH.121。1962 年 1 月 9 日，三叉戟 1C 在哈特菲尔德首飞。三台喷气发动机集中在后机身，平尾抬到垂尾顶端，形成醒目的 T 形尾翼。"],
        ["面向海外的 1E","霍克·西德利随后推出 1E，增加客舱容量和载油能力。该型共制造 15 架，用户包括科威特航空、伊拉克航空和巴基斯坦国际航空。后来的加长型 3B 在尾部另装了一台小型助推发动机。"],
        ["256 号机","公开机籍档案把这架 1E 与巴基斯坦国际航空曾经使用的注册号 AP-ATL 联系在一起。转至中国后，它使用了 256 号标识。1971 年 9 月 13 日，林彪乘坐的这架飞机在蒙古坠毁。"],
        ["模拟构型","从正后方能看到三股排气的位置。中央发动机通过弯曲的进气道获得空气，两侧短舱各自进气。模型采用三台斯贝 511-5 的动力表，保留 1E 的尾部布局。图库展示模拟飞行。"],
        ["资料","BAE Systems 厂史、Planespotters 机籍记录、人民网党史频道史料。"]],
    "Tu-154":[
        ["中程客机换代","1963 年，图波列夫设计局开始为图-104、安-10 和伊尔-18 研究共同的中程后继机。新飞机采用大后掠机翼、三台尾置发动机和高置平尾。1968 年 10 月，图-154 首次升空。"],
        ["定期航班和 M 型","1972 年 2 月 9 日，图-154 执行了从莫斯科前往矿水城的首个定期载客航班。此后有 A 型、B 型和 B-2 型等改进。20 世纪 80 年代发展的 M 型换用 D-30KU-154 系列发动机，以适应新的噪声要求。"],
        ["“伊日马”号","2010 年 9 月 7 日，阿尔罗萨航空 RA-85684 在飞行中失去电力供应，机组在伊日马着陆。飞机经修复后重新飞行，服役至 2018 年。新西伯利亚托尔马切沃机场航空历史博物馆收藏了这架图-154M。"],
        ["模拟构型","机身标识参照 RA-85684，动力表为 D30KU154-II。每侧主起落架有三根轮轴、六条轮胎。观察轮架收放时的转动，再与同为三发客机的三叉戟 1E 比较，能看到两种不同的收纳方式。"],
        ["资料","俄罗斯国家技术集团、联合发动机集团、塔斯社、托尔马切沃机场航空历史博物馆。"]],
    "B-52H":[
        ["观察机翼","从前方数进气口。单侧两个吊舱，每舱两台发动机。调整到下方视角，还可以看见主体起落架分别位于机身前部和后部，外翼另有一对小轮。"],
        ["1961 年 5 月","首架 B-52H 交付。该型采用 TF33 涡扇布局，仍沿用机翼下四个双发吊舱的外形。垂尾比早期长尾构型矮，后机身逐渐收窄。"],
        ["1962 年 10 月","最后一架量产型交付。机队后续经历多轮改装，外部整流罩和天线的位置会随批次和使用时期变化。"],
        ["2019 年 10 月","本页实拍为 60-0024 号机在英国费尔福德起飞。照片中主轮架还在机外，后缘襟翼伸出。模型以这一时期的外形为参考，外翼辅助轮随翼面受载上移或下沉。"],
        ["资料","美国空军 B-52H 资料页。1963 年 2 月公开型式资料。美国空军摄影，2019 年 10 月 14 日。"]]
}

const AIR_TW:={
    "Su-15TM":[
        ["紅 16 號","機身兩側的進氣口向外微傾，黃黑隔板從唇口前伸。單座艙蓋向後滑動。向機尾看，兩個噴口之間伸出一條細長的整流錐。"],
        ["1960 年代","蘇霍伊設計局把進氣口移到兩側，前機身有了更大的設備空間。後來的機翼向外延伸，前緣在距中線約 2.63 公尺處轉折。"],
        ["1970 年代","蘇-15TM 採用兩臺 R-13-300。壓氣機可以向襟翼供氣。生產期間逐步換用弧形機鼻，早期出廠的部分飛機後來也做過改裝。"],
        ["2011 年","9 月 16 日，Geromat 在基輔朱利亞尼拍下紅 16 號。兩份機體檔案把展機列為 0915346。塗裝參考這次展出，座艙和後視裝置採用同型資料補繪。"],
        ["資料","烏克蘭國家航空博物館與國家博物館藏品目錄。馬爾科夫斯基和普里霍琴科《蘇-15 攔截機》。《模型設計師》蘇-15TM 三視圖與儀表圖。"]],
    "Mirage-2000-5":[
        ["認出 2046 號機","從左前方看，灰色雷達罩收成尖頭，機身兩側各有一條進氣道。座艙裡是一名飛行員。轉到機尾，能看到單一圓形噴口和一片垂直尾翼。"],
        ["1997 年","臺灣開始接收幻象 2000-5。單座型以 EI 為後綴，雙座型使用 DI。這裡展示的 2046 是單座機，和較早的 2000C 有不同的儀表及座艙配置。"],
        ["2015 年 11 月","在新竹拍攝的照片裡，2046 號機正滑過濕潤的道面。座艙下方有斜體的型號字樣，垂尾上印有機號。照片中的副油箱未納入目前的訓練掛載。"],
        ["升降副翼和座艙","拉桿時，三角翼內側和外側的後緣舵面一起上偏。左右壓桿會使兩側的偏轉量出現差異。抬頭顯示器、中央顯示器和下方三面螢幕各有獨立的顯示內容。顯示頁面和刻度依模擬器狀態設計。"],
        ["資料","空軍 M2000-5 機型介紹，國防部英文版 Mirage 2000-5 說明。玄史生，2015 年新竹基地實拍。Master194 法文 2000-5F 座艙圖輯。"]],
    "An-22":[
        ["從機鼻認出安泰","上方的風擋屬於駕駛艙，下面那圈玻璃留給領航員。再看機翼，四組螺旋槳各有前後兩排，每排四片，轉向相反。"],
        ["1965 年 2 月","2 月 27 日，安-22 在基輔首飛。當年它又飛抵巴黎附近的勒布爾熱航展。直徑約六公尺的寬機身給大型貨物留出了空間。"],
        ["1974 年","安東諾夫航空資料把 UR-09307 記作改進型安-22A。這架飛機採用輔助動力裝置，為四臺 NK-12MA 提供起動氣源。"],
        ["2016 年","5 月，攝影師在基輔斯維亞托申拍到換上藍黃塗裝的 UR-09307。9 月，這架飛機恢復商業貨運。模擬中的機身編號、對轉槳和兩側輪艙都按這一時期製作。"],
        ["資料","安東諾夫公司機型沿革與航空貨運手冊第 12–15 頁。雅庫博維奇《安-22 安泰》技術說明。2016 年 Vasiliy Koba 實拍。"]],
    "Lightning-F6":[
        ["從進氣錐到雙噴口","沿著 XR728 的空速管望向機鼻。圓形進氣口包著一個錐體。走到機尾，兩具發動機的噴口上下排列。下方發動機裝得較靠前，噴管也較長。"],
        ["1954 年","英國電氣公司 P.1A 原型機首飛。早期原型機使用薩菲爾發動機。改裝兩具埃文的 P.1B 在 1957 年飛上天空。"],
        ["1965 年","閃電 F.6 首飛。機腹的大油箱與兩片斜置腹鰭十分醒目。主輪收起時，支柱往外、向後折，輪胎轉成接近水平，藏進薄翼。"],
        ["1988 年","4 月 30 日，皇家空軍結束閃電的前線服役。6 月，XR728 飛抵布倫廷索普。實拍照片攝於 2014 年。模型保留了這架飛機的灰色塗裝和垂尾上的 JS 字樣。"],
        ["資料","英國皇家空軍博物館《閃電 F.6》與 XS925 單機檔案。英國航太系統公司機型史。曼斯頓空軍基地歷史博物館 XR770 展項。"]],
    "B-52H":[
        ["觀察機翼","從前方數進氣口。單側兩個吊艙，每艙兩臺發動機。調整到下方視角，還可以看見主體起落架分別位於機身前部和後部，外翼另有一對小輪。"],
        ["1961 年 5 月","首架 B-52H 交付。該型採用 TF33 渦扇佈局，仍沿用機翼下四個雙發吊艙的外形。垂尾比早期長尾構型矮，後機身逐漸收窄。"],
        ["1962 年 10 月","最後一架量產型交付。機隊後續經歷多輪改裝，外部整流罩和天線的位置會隨批次和使用時期變化。"],
        ["2019 年 10 月","本頁實拍為 60-0024 號機在英國費爾福德起飛。照片中主輪架還在機外，後緣襟翼伸出。模型以這一時期的外形為參考，外翼輔助輪隨翼面受載上移或下沉。"],
        ["資料","美國空軍 B-52H 資料頁。1963 年 2 月公開型式資料。美國空軍攝影，2019 年 10 月 14 日。"]],
    "H-6N":[
        ["從機鼻辨認","把 H-6N 的右側照片與模擬器的側視圖放在一起。受油管的端部突出於雷達罩，安裝座靠近風擋正前方。從機身中部還能看到翼根處的進氣口。"],
        ["2019 年 10 月","轟-6N 首次在國慶閱兵式上公開亮相。機頭的受油裝置讓它區別於同場出現的轟-6K。模擬器只表現這一裝置的外形和位置。"],
        ["2024 年 11 月","日本航空自衛隊拍攝到編號 55334 的飛機。照片中主起落架已經收起，整流罩伸至機翼後緣以外。對照接地試驗，可以看到輪梁如何隨主支柱進入這一空間。"],
        ["模擬構型","主輪架各有兩軸四輪，前輪架有一對機輪。兩個駕駛席各自有三塊顯示屏，使用同一架飛機的讀數。座艙參考 K 型公開資料，機身尺寸、系統和顯示內容仍有擬合。"],
        ["資料","新華社，2019 年 10 月 1 日轟炸機梯隊報導。日本防衛省，2024 年 11 月 29 日公開照片。新華網，2016 年 3 月 4 日轟-6K 改進介紹。"]],
    "F-20":[
        ["F-5 的後繼方案","諾斯洛普想為已有的輕型戰鬥機用戶提供一種換代選擇。F-5G 沿用了 F-5 家族細長的機鼻和兩側進氣的佈局，後機身卻要容納一臺推力更大的 F404，原來兩臺 J85 的位置由一條發動機通道佔據。"],
        ["兩次首飛","1982 年 8 月 30 日，第一架原型機在愛德華茲空軍基地升空，重點驗證新發動機與機體的配合。一年後，配置更完整的 F-20 加入試飛。兩架飛機的座艙和航電處在不同的研製階段。"],
        ["出口市場的變化","隨著美國出口政策調整，潛在用戶也能選擇 F-16 等機型。諾斯洛普最終只造出三架參加飛行的虎鯊，其中兩架在事故中損失。整個計畫止於原型機試驗，沒有形成部隊服役批次。"],
        ["模擬構型","展臺把後期原型機的 APG-67 航電方案與 F404-GE-100 動力表配在一起。將它和 F-5A 都轉到斜後方，比較噴口數量、機尾寬度和垂尾根部的過渡。"],
        ["資料","美國空軍壽命週期管理中心試飛回顧、SAE 的 APG-67 研製論文。"]],
    "MiG-29A":[
        ["前線殲擊機","面對美國新一代 F-15 和 F-16，蘇聯提出了新一代前線殲擊機的需求。米高揚設計局將兩臺發動機分開佈置，座艙兩側的翼根邊條向後逐漸加寬。由機頭下方看去，兩條進氣道之間有一段寬闊的機腹。"],
        ["早期單座型","米格-29 於 1982 年開始量產，次年交付蘇聯前線航空兵。北約用「支點」稱呼這個家族。早期單座型常以產品編號 9.12 辨認，供應不同用戶的出口批次另有 9.12A、9.12B 等編號。"],
        ["德國的使用經歷","1988 年，東德在普雷申接收了 20 架單座機和 4 架雙座教練機。德國統一後，這批飛機繼續飛行，1994 年轉駐拉格。德波兩國於 2003 年簽訂移交協議，次年 8 月向波蘭交付 23 架。"],
        ["模擬構型","這裡按 9.12 單座機展示 RD-33 雙發、N019 雷達和座艙前方偏置的光電窗口。德國的使用經歷屬於出口機隊。展臺沒有逐項復原德國統一後加裝的通信和導航設備。"],
        ["資料","美國空軍國家博物館、德國聯邦國防軍機隊史、米格-29 型號對照表。"]],
    "F-15C":[
        ["為制空而設計","麥道圍繞制空任務設計了鷹式戰鬥機。高置機翼接在寬大的中央機身上，兩個矩形進氣口各通往一臺發動機。將展臺轉向正面，便能看到駕駛員的視線越過機頭和兩側進氣道上緣。"],
        ["最初的鷹","1972 年 7 月首飛的是單座 F-15A。1974 年，盧克空軍基地開始使用 A 型和雙座 B 型訓練飛行員。1976 年 1 月，蘭利空軍基地的作戰部隊接收了首架鷹式戰鬥機。"],
        ["從 A 型到 C 型","1979 年，單座 F-15C 與雙座 F-15D 開始交付，首批飛機到達嘉手納基地。新批次增加約 2,000 磅機內燃油，並預留保形油箱安裝條件。1991 年，C 型參加了海灣地區的空中行動。"],
        ["模擬構型","本機採用單座座艙、兩臺 F100-PW-220 和機械掃描 APG-63 系列雷達。服役期間部分飛機更換了雷達。查看手冊的天線運動時，應以這裡列出的批次為準。"],
        ["資料","美國空軍鷹式機型資料、盧克空軍基地陳列記錄、美國空中國民警衛隊雷達改裝報導。"]],
    "F-5A":[
        ["輕型機的取捨","諾斯洛普在研製輕型超聲速飛機時，讓戰鬥機和 T-38 教練機共享了不少設計思路。兩臺小直徑 J85 緊靠機體中線，後機身依然很窄。採購成本、日常維護和機場條件都是設計的重要約束。"],
        ["原型機與訓練","F-5 原型機於 1959 年 7 月首飛。1964 年 2 月，雙座 F-5B 升空。同年 4 月，美國空軍戰術空軍司令部開始接收飛機，培訓伊朗和韓國等國的學員。"],
        ["出口與改型","F-5 系列廣泛出口，挪威、希臘和西班牙等國也採用了這種飛機。後來首飛的 F-5E 獲名「虎Ⅱ」，機動性、航程與載荷能力都經過改進。美國空軍博物館的 YF-5A 則屬於原型機。"],
        ["模擬構型","這裡展示早期單座 F-5A，動力表對應 J85-GE-13，機鼻沒有安裝火控雷達。沿中線向後觀察，能同時看到兩個噴口，再與單發的 F-20 對照。"],
        ["資料","美國空軍國家博物館 YF-5A 館藏、美國空軍壽命週期管理中心 F-5E 試飛回顧。"]],
    "J-7G":[
        ["從機翼入手","殲-7 系列早期採用大後掠三角翼。成都的設計人員在研製殲-7E 時保留內翼的大後掠角，減小外翼的後掠角，讓機翼在低速時也能提供較好的升力。1993 年，採用這副雙三角翼的 E 型開始裝備部隊。"],
        ["座艙裡的變化","殲-7G 沿用了這副機翼，改進重點轉向雷達、平視顯示器和頭盔瞄準具。從座艙前方看，風擋中央少了遮擋視線的框條。機頭仍保留環形進氣口，雷達天線與進氣通道共用有限的機鼻空間。"],
        ["部隊接裝","2004 年 10 月下旬，試飛人員完成了 16 架 G 型機的轉場。11 月 9 日，首批接裝部隊在新疆完成改裝後的飛行。報導中的這次「首飛」記錄的是部隊換裝進度，原型機試飛另有時間線。"],
        ["模擬構型","本頁按國內使用的 G 型展示，動力表為渦噴-13F。出口型的雷達和座艙可能另有選裝。轉到機腹，可見後機身中線上的一片腹鰭，朝噴口方向逐漸收淺。"],
        ["資料","中國軍網殲-7E 研製回顧、中國航空報殲-7G 接裝報導。"]],
    "J-8I":[
        ["高空高速任務","瀋陽研製殲-8 時，需要在高空保持較高的飛行速度。設計人員選用兩臺發動機，在細長的機身中並列佈置。1969 年 7 月 5 日，最初的殲-8 在瀋陽首飛。試飛團隊隨後花了多年時間處理跨聲速抖振等問題。"],
        ["從晝間到全天候","早期晝間型於 1979 年定型。為在夜間和復雜天氣下執行任務，殲-8I 加入火控雷達並調整座艙和航電。機頭中央錐既要容納天線，又要給外圈的進氣通道留下足夠空間。"],
        ["兩條研製線","殲-8I 於 1981 年 4 月 24 日首飛，1985 年 7 月通過設計定型。在此期間，採用兩側進氣的殲-8II 已於 1984 年 6 月升空。新佈局把整個機鼻留給雷達，兩種構型的試飛階段有過一段重疊。"],
        ["模擬構型","展臺選擇保留機頭進氣的殲-8I。早期公開資料提到渦噴-7甲，模擬動力表使用 WP7B 標識。現有資料還不足以把這組推力資料對應到具體出廠批次。"],
        ["資料","中國航空報殲-8 系列回顧、人民網的早期發動機和進氣佈局資料。"]],
    "J-10A":[
        ["鴨翼與主翼","成都研製新一代戰鬥機時，把一對可動前翼放在主翼前上方。前翼偏轉既會改變機頭的俯仰力矩，也會影響流向主翼的空氣。機腹進氣為機鼻上的雷達和其他設備留出了空間。"],
        ["原型機試飛","1998 年 3 月 23 日，試飛員雷強駕駛殲-10 原型機完成首次飛行。此後還要通過一系列試飛，逐步驗證飛行包線和各系統的配合。2006 年，殲-10 正式列裝空軍航空兵部隊。"],
        ["從部隊到航展","2008 年，公眾在珠海航展看到殲-10 的飛行表演。隨著系列發展，單座、雙座和出口構型陸續出現。2022 年 3 月交付巴基斯坦的首批殲-10CE 屬於後來的出口型。"],
        ["模擬構型","這裡展示單座殲-10A。觀察進氣口上沿與機身之間的間隔，再切換內構，沿進氣道可以找到一臺 AL-31FN。展臺上的天線按機鼻空間擬合，雷達型號尚未確認到批次。"],
        ["資料","國防部殲-10 研製與列裝回顧、國家國防科技工業局首飛紀念、新華網出口型交付記錄。"]],
    "F-CK-1A":[
        ["一架飛機，四個分項","在對外採購新戰鬥機遇到困難後，航發中心啟動了經國號研製工作。1983 年成立的「安翔計畫」分成機體、發動機、航電和配套武器四個分項。今天所稱的 IDF 正是這個自主防禦戰機計畫的英文縮寫。"],
        ["單座與雙座","1988 年 12 月 10 日，首架單座原型機 A1 出廠，獲名「經國號」。1989 年 5 月 28 日，A1 完成首飛。雙座原型機 B1 於次年 7 月首飛。1991 年 6 月，四架原型機第一次編隊飛行。"],
        ["從試製到改裝","1992 年 2 月，首架先導生產型升空。十架先導機在 1993 年 11 月完成生產，隨後轉入量產。到 1999 年底，第 130 架已經完工。2010 至 2018 年間，服役機隊又實施了「翔展」性能提升。"],
        ["模擬構型","展臺採用單座 F-CK-1A 的佈局和兩臺 TFE1042-70 發動機。機號 1435 用於外觀識別，機號本身無法說明某一天裝了哪些航電設備。這裡保留早期 A 型的設備範圍。"],
        ["資料","漢翔航空工業經國號研製記錄及首飛三十周年回顧、空軍 IDF 機型資料。"]],
    "J-12":[
        ["「小殲」的設想","20 世紀 60 年代末，南昌飛機製造廠開始研究一種小型殲擊機。設計團隊希望它能在較短的跑道上起落，便於維護和轉場。短機身、單臺渦噴發動機和機頭進氣口都服務於壓低重量的目標。"],
        ["原型機的兩輪試飛","首批原型機在試飛中暴露出超聲速氣動問題。設計團隊修改圖紙，重新製造飛機。改進型於 1975 年 7 月 1 日試飛成功。觀察這批原型機時，要留意進氣口、座艙蓋和機翼的細節。"],
        ["留存的飛機","1978 年 2 月，殲-12 停止研製。南京航空航天大學的館藏說明列出六架試驗機，其中一架做靜力試驗，五架用於試飛。這也解釋了為什麼有些資料只統計五架能飛的整機。"],
        ["模擬構型","模型參照 145 號展機的銀色塗裝，採用改進型原型機的機翼、翼刀和渦噴-6B 動力表。計畫沒有進入批量服役階段，手冊中的掛載選擇屬於模擬配置。"],
        ["資料","南京航空航天大學航空航天館、遼寧省國防動員辦公室及中國新聞網的殲-12 研製資料。"]],
    "B737-800":[
        ["更長的 737","波音在 1994 年的范堡羅航展上啟動 737-800 計畫。作為新一代 737 家族的加長成員，800 型採用面積更大的機翼和新發動機，在保留單通道客艙的同時增加了座位和航程。"],
        ["從倫頓到西雅圖","1997 年 7 月 31 日，首架 737-800 從倫頓起飛，向北飛過華盛頓湖，在胡安·德富卡海峽一帶試飛。三個多小時後，飛機降落在西雅圖的波音機場。"],
        ["首家用戶與福州","德國哈帕克-勞埃德航空於 1998 年 4 月接收首架 737-800。手冊中的紅白相間塗裝則屬於後來成立的福州航空。這家航空公司於 2014 年 10 月 30 日首航。"],
        ["模擬構型","模型使用兩臺 CFM56-7B26。轉到正面，可以看到發動機進氣唇下緣較平。再轉到機腹，收輪後仍能看到主輪外側面。機翼、短艙和起落架的相對位置決定了這裡能留出多少離地間隙。"],
        ["資料","波音首飛與首架交付公告、福州市政協的福州航空營運記錄。"]],
    "A340-313":[
        ["遠程航線的四發方案","空中巴士在同一代寬體機家族中發展了雙發 A330 和四發 A340。當時，雙發飛機飛越大洋要受備降機場距離等條件限制。四發方案讓航空公司在安排遠程航線時有了另一種選擇。"],
        ["漢莎投入營運","1993 年 2 月，漢莎航空將首架採用 CFM56-5C 動力的 A340 投入商業營運。這裡記錄的是整個系列的營運起點。歐洲航空安全局的型號資料另列出 A340-313 的批准日期為 1995 年 3 月 16 日。"],
        ["一架飛機的標識","漢莎航空在 2018 年公布新版視覺設計。展臺的塗裝參照註冊號 D-AIGO 的 A340-313，垂尾深藍，白色圓環中是鶴形標誌。註冊號指向這架飛機，塗裝則會隨營運時期改變。"],
        ["模擬構型","計畫選擇四臺 CFM56-5C4。收放起落架時，觀察左右主輪架各自的前後兩軸。中央支柱另有一對機輪，和雙輪前起落架一起，全機共有十二條輪胎。支柱行程及阻尼為模擬擬合值。"],
        ["資料","空中巴士機族資料、CFM 國際營運記錄、歐洲航空安全局型號合格證數據表、漢莎航空與 D-AIGO 實機照片。"]],
    "Trident-1E":[
        ["英國的三發客機","德哈維蘭根據英國歐洲航空的需求設計了 DH.121。1962 年 1 月 9 日，三叉戟 1C 在哈特菲爾德首飛。三臺噴氣發動機集中在後機身，平尾抬到垂尾頂端，形成醒目的 T 形尾翼。"],
        ["面向海外的 1E","霍克·西德利隨後推出 1E，增加客艙容量和載油能力。該型共製造 15 架，用戶包括科威特航空、伊拉克航空和巴基斯坦國際航空。後來的加長型 3B 在尾部另裝了一臺小型助推發動機。"],
        ["256 號機","公開機籍檔案把這架 1E 與巴基斯坦國際航空曾經使用的註冊號 AP-ATL 聯繫在一起。轉至中國後，它使用了 256 號標識。1971 年 9 月 13 日，林彪乘坐的這架飛機在蒙古墜毀。"],
        ["模擬構型","從正後方能看到三股排氣的位置。中央發動機通過彎曲的進氣道獲得空氣，兩側短艙各自進氣。模型採用三臺斯貝 511-5 的動力表，保留 1E 的尾部佈局。圖庫展示模擬飛行。"],
        ["資料","BAE Systems 廠史、Planespotters 機籍記錄、人民網黨史頻道史料。"]],
    "Tu-154":[
        ["中程客機換代","1963 年，圖波列夫設計局開始為圖-104、安-10 和伊爾-18 研究共同的中程後繼機。新飛機採用大後掠機翼、三臺尾置發動機和高置平尾。1968 年 10 月，圖-154 首次升空。"],
        ["定期航班和 M 型","1972 年 2 月 9 日，圖-154 執行了從莫斯科前往礦水城的首個定期載客航班。此後有 A 型、B 型和 B-2 型等改進。20 世紀 80 年代發展的 M 型換用 D-30KU-154 系列發動機，以適應新的噪聲要求。"],
        ["「伊日馬」號","2010 年 9 月 7 日，阿爾羅薩航空 RA-85684 在飛行中失去電力供應，機組在伊日馬著陸。飛機經修復後重新飛行，服役至 2018 年。新西伯利亞托爾馬切沃機場航空歷史博物館收藏了這架圖-154M。"],
        ["模擬構型","機身標識參照 RA-85684，動力表為 D30KU154-II。每側主起落架有三根輪軸、六條輪胎。觀察輪架收放時的轉動，再與同為三發客機的三叉戟 1E 比較，能看到兩種不同的收納方式。"],
        ["資料","俄羅斯國家技術集團、聯合發動機集團、塔斯社、托爾馬切沃機場航空歷史博物館。"]]
}

const AIR_EN:={
    "Su-15TM":[
        ["Red 16","The inlets lean out slightly. Black and yellow splitter plates project ahead of their lips. A single sliding canopy covers the cockpit. A pointed fairing extends aft between the two nozzles."],
        ["1960s","Sukhoi moved the inlets to the sides to make room in the nose. A later wing extended the span, with a change in sweep about 2.63 metres from the centreline."],
        ["1970s","The Su-15TM used two R-13-300 turbojets. Compressor air could be directed over the flaps. A curved radome appeared during production, with some earlier aircraft also receiving the change."],
        ["2011","Geromat photographed Red 16 at Kyiv Zhuliany on 16 September. Two airframe catalogues identify it as 0915346. The model follows its markings and uses other Su-15TM references for the cockpit and rear-view assembly."],
        ["Sources","Ukraine State Aviation Museum and Museum Fund of Ukraine. Markovsky and Prikhodchenko on the Su-15. Modelist-Konstruktor drawings of the Su-15TM and its instrument panel."]],
    "Mirage-2000-5":[
        ["Identify 2046","From the front quarter, look for a pointed grey radome and an intake on either side of the single-seat cockpit. Walk around to the rear to see one round nozzle below a single fin."],
        ["1997","Taiwan began receiving Mirage 2000-5 aircraft. The single-seaters carry the EI suffix and the two-seaters use DI. Aircraft 2046 is an EI with a different display arrangement from the earlier Mirage 2000C."],
        ["November 2015","A photograph at Hsinchu shows 2046 taxiing across damp pavement. Look for the italic type name below the cockpit and the serial on the fin. The centreline tank in this photograph is outside the current training loadout."],
        ["Controls and displays","Pulling the stick raises the inner and outer elevons. Moving it sideways adds differential deflection on the two wings. A head-up display, a central display and three lower screens show separate views of the simulation. Their graphics and scales are illustrative."],
        ["Sources","Air Force M2000-5 aircraft page, Ministry of National Defense Mirage 2000-5 overview, 2015 Hsinchu photograph by 玄史生 and the French Master194 2000-5F cockpit walkaround."]],
    "An-22":[
        ["Two sets of windows","The pilots look out through the upper windscreen. The navigator sits behind the glazing below it. Each of the four engines drives two rows of four blades that turn in opposite directions."],
        ["February 1965","The An-22 first flew in Kyiv on 27 February and appeared at Le Bourget later that year. Its six-metre-wide fuselage made room for oversize freight."],
        ["1974","Antonov Airlines dates UR-09307 to 1974. This later An-22A variant used auxiliary turbines to supply starting air for the four NK-12MA engines."],
        ["2016","Vasiliy Koba photographed UR-09307 at Kyiv Sviatoshyn in its new blue and yellow colours in May. It returned to commercial service in September. The model follows the markings and landing gear visible that year."],
        ["Sources","Antonov Company aircraft history and Antonov Airlines cargo guide, pages 12–15. N. V. Yakubovich on the An-22 Antei. Photographs by Vasiliy Koba, 2016."]],
    "Lightning-F6":[
        ["Follow the airflow","Follow the long pitot boom to the cone at the centre of XR728’s circular intake. Walk around to the tail to see the two exhausts, one above the other. The lower engine sits farther forward and has a longer jet pipe."],
        ["1954","English Electric flew the P.1A prototype with Sapphire engines. A pair of Rolls-Royce Avons powered the P.1B when it flew in 1957."],
        ["1965","The F.6 made its first flight. Look for the large ventral tank and the two canted fins underneath it. The main legs swing out and aft, turning the wheels almost flat inside the thin wings."],
        ["1988","The Lightning left RAF front-line service on 30 April. XR728 flew to Bruntingthorpe in June. The photograph taken there in 2014 shows the grey finish and the letters JS reproduced on the model."],
        ["Sources","RAF Museum, Lightning F.6 and the history of XS925. BAE Systems Heritage, English Electric Lightning. RAF Manston History Museum, XR770."]],
    "B-52H":[
        ["Reading the wing","Count the inlets from the front. Two pods hang below each wing and each pod houses two engines. From below, look for the fore and aft pairs of main trucks under the fuselage and the smaller wheels farther out on the wings."],
        ["May 1961","The first B-52H was delivered with TF33 turbofans in the familiar four twin-engine pods. The shorter fin distinguishes this configuration from earlier tall-tail aircraft."],
        ["October 1962","The last production aircraft was delivered. Subsequent fleet modifications changed fairings and aerials during the service life of the airframes."],
        ["October 2019","The photograph shows 60-0024 leaving RAF Fairford with the flaps extended and the main wheels still visible. The model takes this period as its reference. The outrigger supports follow the deflection of the wings."],
        ["Sources","U.S. Air Force B-52H fact sheet. February 1963 general arrangement. U.S. Air Force photograph, 14 October 2019."]],
    "H-6N":[
        ["Recognising the nose","Compare the starboard photograph with the side view in the model viewer. The probe tip extends ahead of the dark radome. Its mount sits just ahead of the windscreen. Look farther aft for the wing-root inlet."],
        ["October 2019","The H-6N made its public debut during the National Day flypast. Its refuelling probe distinguished it from the H-6Ks in the same formation. The simulator models the fixed probe but does not transfer fuel."],
        ["November 2024","A Japan Air Self-Defense Force photograph shows aircraft 55334 in flight. The landing gear is retracted and the fairings extend beyond the trailing edge. The landing trial shows how each truck rotates into its fairing."],
        ["In the simulator","Four wheels share each main truck and two more sit on the nose leg. The two sets of three displays share data from the simulated airframe. The cockpit arrangement follows public descriptions of the related K model. Dimensions and systems are estimates."],
        ["Sources","Xinhua, 1 October 2019 flypast report. Japan Ministry of Defense, 29 November 2024 photograph. Xinhuanet, 4 March 2016 H-6K overview."]],
    "F-20":[
        ["A successor to the F-5","Northrop saw an opportunity to offer existing light fighter operators a new aircraft. The F-5G retained the slim nose and side intakes of the F-5 family. A single, more powerful F404 took the place of the two J85s, changing the whole rear fuselage."],
        ["Two first flights","On 30 August 1982 the first prototype flew from Edwards Air Force Base, pairing the F404 with an F-5G airframe. A more complete F-20 followed a year later. Cockpit and avionics photographs from the two phases show different stages of development."],
        ["A changing market","Changes in US export policy brought the F-16 into competition for many of the same customers. Northrop built three flying Tigersharks. Two were lost in accidents, and the programme ended without a production order."],
        ["In the simulator","The exhibit pairs the later prototype’s APG-67 avionics concept with F404-GE-100 engine data. Rotate both the F-20 and F-5A to a rear quarter view to compare nozzle count, fuselage width and the base of the fin."],
        ["Sources","US Air Force Life Cycle Management Center flight history and the SAE paper on APG-67 development."]],
    "MiG-29A":[
        ["A front-line fighter","The Soviet requirement for a new tactical fighter emerged as the US developed the F-15 and F-16. Mikoyan placed the engines well apart. Broad extensions run back from the cockpit into the wings, leaving a conspicuous stretch of belly between the two intakes."],
        ["Early single-seaters","Production began in 1982 and deliveries to Soviet front-line units followed in 1983. NATO called the family Fulcrum. The early single-seater carries the product number 9.12. Export configurations included 9.12A and 9.12B, with different equipment for different customers."],
        ["Service in Germany","In 1988 East Germany took 20 single-seaters and four two-seat trainers into service at Preschen. They continued flying after reunification and moved to Laage in 1994. Under a 2003 agreement, Germany transferred 23 aircraft to Poland in August 2004."],
        ["In the simulator","The 9.12 exhibit has two RD-33 engines, an N019 radar and an offset optical sensor ahead of the canopy. The German history concerns export aircraft. This exhibit does not reproduce the later German communications and navigation fit."],
        ["Sources","National Museum of the US Air Force, Bundeswehr fleet history and the MiG-29 variant register."]],
    "F-15C":[
        ["Designed for air superiority","McDonnell Douglas designed the Eagle around the air superiority mission. Its high wing meets a broad central fuselage, and each rectangular inlet feeds a separate engine. A front view shows how the cockpit rises above the nose and the inlet shoulders."],
        ["The first Eagles","The single-seat F-15A first flew in July 1972. Luke Air Force Base began training crews on the A and two-seat B in 1974. The first Eagle destined for an operational squadron went to Langley in January 1976."],
        ["From A to C","The F-15C and its two-seat D counterpart entered service in 1979, with the first deliveries to Kadena. They carried about 2,000 lb more internal fuel and could accept conformal tanks. C models flew in the Gulf campaign in 1991."],
        ["In the simulator","The single-seat C shown here pairs two F100-PW-220 engines with a mechanically scanned APG-63 family radar. Some Eagles received new radar sets in service. The moving antenna in the exhibit illustrates this earlier installation."],
        ["Sources","US Air Force Eagle fact sheet, Luke Air Force Base aircraft records and Air National Guard radar upgrade history."]],
    "F-5A":[
        ["A lightweight design","Northrop’s small supersonic fighter shared its design roots with the T-38 trainer. Two compact J85 engines close to the centreline kept the rear fuselage narrow. Acquisition cost, ease of maintenance and the airfields available to operators shaped the design."],
        ["Prototypes and training","The F-5 prototype flew in July 1959. The two-seat F-5B followed in February 1964. That April, Tactical Air Command began taking aircraft for a training programme whose first students came from Iran and South Korea."],
        ["Export service","Norway, Greece and Spain were among the many countries to adopt the family. The substantially revised F-5E Tiger II first flew in 1972, with changes to range, payload and manoeuvrability. The YF-5A preserved by the US Air Force Museum is a prototype."],
        ["In the simulator","This early single-seat F-5A uses J85-GE-13 engine data and has no fire-control radar in the nose. Look along the centreline from behind to see both exhausts, then compare the single-engine F-20."],
        ["Sources","National Museum of the US Air Force YF-5A exhibit and the US Air Force Life Cycle Management Center’s F-5E test history."]],
    "J-7G":[
        ["A new wing","Early J-7s had a sharply swept delta wing. Chengdu retained that sweep near the fuselage of the J-7E and reduced it outboard to improve lift at low speed. The resulting double delta entered service on the E in 1993."],
        ["Changes in the cockpit","The J-7G kept the new wing and introduced changes to the radar, head-up display and helmet sight. The front windscreen gives the pilot a clearer view. Radar and intake still share the narrow nose, with the antenna inside the centre cone."],
        ["Into service","Test crews ferried 16 aircraft in late October 2004. On 9 November the receiving unit flew the G in Xinjiang. Contemporary coverage calls this a first flight in the context of the unit’s conversion to its new aircraft."],
        ["In the simulator","The exhibit represents a domestic J-7G powered by a WP-13F. Export customers could specify different radar and cockpit equipment. From below, follow the single ventral fin along the rear fuselage towards the exhaust."],
        ["Sources","China Military Online history of the J-7E and China Aviation News coverage of the first J-7G unit."]],
    "J-8I":[
        ["A high-altitude interceptor","Shenyang set out to build an interceptor capable of sustained high speed at altitude. Two engines sat side by side inside a long, slim fuselage. The original J-8 flew at Shenyang on 5 July 1969. Transonic buffet took years of flight testing to resolve."],
        ["From day to all-weather operations","The day fighter received design approval in 1979. For the all-weather J-8I, engineers revised the cockpit and avionics around a fire-control radar. Its antenna had to fit inside the nose cone while leaving enough intake area around it."],
        ["Overlapping programmes","The J-8I flew on 24 April 1981 and received design approval in July 1985. By then the J-8II had already flown, in June 1984. Moving its intakes to the sides freed the entire nose for a radar. The two test programmes overlapped."],
        ["In the simulator","The exhibit is the nose-intake J-8I. Accounts of early aircraft mention the WP-7A. The simulator uses an engine table labelled WP7B, whose thrust values have yet to be tied to a specific production batch."],
        ["Sources","China Aviation News history of the J-8 family and People’s Daily Online coverage of early engines and intake layouts."]],
    "J-10A":[
        ["Canards and delta wing","For its next generation fighter, Chengdu placed movable foreplanes above and ahead of the main wing. Their movement changes both the pitching moment and the air flowing over the wing. The ventral intake frees space for radar and other equipment in the nose."],
        ["Flight testing","Lei Qiang flew the J-10 prototype for the first time on 23 March 1998. Further flights explored the flight envelope and how the onboard systems worked together. The air force formally introduced the J-10 into service in 2006."],
        ["Public displays and exports","The J-10 flew for the public at the 2008 Zhuhai air show. The family evolved to include single-seat, two-seat and export versions. Pakistan received its first J-10CE aircraft in March 2022, well after the early A model."],
        ["In the simulator","Look for the gap above the intake lip of this single-seat J-10A. Switch to the cutaway view and follow the duct aft to one AL-31FN. The antenna is fitted to the available space. The precise radar model for this batch remains uncertain."],
        ["Sources","Ministry of National Defense programme history, SASTIND first-flight anniversary and Xinhua coverage of the J-10CE delivery."]],
    "F-CK-1A":[
        ["Four development teams","Difficulty buying new fighters abroad prompted the Aero Industry Development Center to develop an Indigenous Defense Fighter, or IDF. A programme launched in 1983 divided the work among teams responsible for the airframe, engines, avionics and armament."],
        ["One seat and two","The first single-seat prototype, A1, rolled out on 10 December 1988 and received the name Ching-kuo. Its first flight came on 28 May 1989. Two-seat prototype B1 followed in July 1990. All four prototypes flew together for the first time in June 1991."],
        ["Production and upgrades","The first pre-production aircraft flew in February 1992. Ten were complete by November 1993, clearing the way for series production. The 130th aircraft was finished by the end of 1999. The fleet underwent a further upgrade programme from 2010 to 2018."],
        ["In the simulator","The exhibit pairs a single-seat F-CK-1A layout with two TFE1042-70 engines. The number 1435 identifies the markings. The avionics represent an early A model, as the number alone cannot establish which upgrades were installed on any given date."],
        ["Sources","AIDC development chronology and first-flight anniversary, and the air force IDF reference page."]],
    "J-12":[
        ["A small fighter","In the late 1960s the Nanchang factory began work on a fighter that could use short runways and would be easy to maintain and relocate. Keeping weight down shaped the short fuselage, single turbojet and nose intake."],
        ["Two rounds of flight tests","The first prototypes revealed aerodynamic problems at supersonic speeds. The team revised the drawings and built new airframes. The revised design flew successfully on 1 July 1975. Intake, canopy and wing details matter when comparing photographs from the two phases."],
        ["What survived","Development ended in February 1978. The Nanjing University of Aeronautics and Astronautics museum counts six test airframes, one for static tests and five for flight. Accounts that count only flying prototypes therefore give a total of five."],
        ["In the simulator","The silver markings follow displayed aircraft 145. The wing and fences represent the revised prototype, using WP-6B engine data. The J-12 never entered squadron service. Its selectable loads belong to the simulation."],
        ["Sources","Nanjing University of Aeronautics and Astronautics museum, Liaoning’s civil defence archive and China News Service."]],
    "B737-800":[
        ["A longer 737","Boeing launched the 737-800 at Farnborough in 1994. This longer member of the Next-Generation family combined a single-aisle cabin with a larger wing and new engines, offering more seats and greater range."],
        ["From Renton to Seattle","On 31 July 1997 the first 737-800 took off from Renton and headed north over Lake Washington. After tests near the Strait of Juan de Fuca it landed at Boeing Field in Seattle, just over three hours after departure."],
        ["Two operators","Germany’s Hapag-Lloyd received the first 737-800 in April 1998. The red and white markings seen here belong to a much later operator, Fuzhou Airlines, which flew its inaugural service on 30 October 2014."],
        ["In the simulator","The model uses two CFM56-7B26 engines. Look head-on for the flattened lower intake lips, then underneath for the exposed outer faces of the retracted main wheels. Wing, nacelle and gear positions together determine the available ground clearance."],
        ["Sources","Boeing first-flight and delivery releases, and the Fuzhou municipal account of the airline’s launch."]],
    "A340-313":[
        ["Four engines for long routes","Airbus developed the twin-engine A330 and four-engine A340 as members of one widebody family. At the time, diversion limits shaped the ocean routes available to twins. The four-engine design gave airlines another option when planning long sectors."],
        ["Entering service","Lufthansa put its first CFM56-5C-powered A340 into revenue service in February 1993. That milestone belongs to the family. The EASA type certificate lists a separate approval date of 16 March 1995 for the A340-313."],
        ["An aircraft and its colours","Lufthansa unveiled its new visual identity in 2018. The livery reference for this exhibit is A340-313 D-AIGO, with a white crane and ring on the dark blue tail. The registration identifies one airframe whose markings have changed over its lifetime."],
        ["In the simulator","The exhibit uses four CFM56-5C4 engines. Each main bogie has two axles. One more pair of wheels on the centre leg and another on the nose leg bring the total to twelve. Strut travel and damping are estimates for the simulation."],
        ["Sources","Airbus family data, CFM International service history, EASA type certificate, Lufthansa and a photograph of D-AIGO."]],
    "Trident-1E":[
        ["A British trijet","De Havilland shaped the DH.121 around British European Airways’ requirements. The Trident 1C flew at Hatfield on 9 January 1962. With three jets at the rear, the designers placed the horizontal stabiliser high on the fin, forming a distinctive T-tail."],
        ["The export 1E","Hawker Siddeley increased seating and fuel capacity for the 1E. Fifteen were built, with customers including Kuwait Airways, Iraqi Airways and Pakistan International Airlines. The later stretched 3B carried a small extra booster engine in the tail."],
        ["Aircraft 256","The airframe register traces this 1E to AP-ATL, formerly with Pakistan International Airlines. In China it carried the number 256. On 13 September 1971, with Lin Biao on board, the aircraft crashed in Mongolia."],
        ["In the simulator","From behind, locate the three exhausts. The centre engine draws air through a curved duct, while the two side nacelles have their own intakes. The model uses three Spey 511-5 engine tables and retains the 1E tail arrangement. The illustrated flight is simulated."],
        ["Sources","BAE Systems Heritage, Planespotters airframe register and People’s Daily Online historical archive."]],
    "Tu-154":[
        ["A new medium-range airliner","In 1963 Tupolev began work on a medium-range successor to the Tu-104, An-10 and Il-18. The new design combined a swept wing with three rear engines and a high tailplane. The Tu-154 first flew in October 1968."],
        ["Scheduled flights and the M","The first scheduled passenger service linked Moscow with Mineralnye Vody on 9 February 1972. A, B and B-2 versions followed. The Tu-154M of the 1980s adopted D-30KU-154 engines as part of a redesign that met new noise limits."],
        ["The aircraft named Izhma","On 7 September 2010 Alrosa’s RA-85684 lost electrical power in flight. The crew landed at Izhma. The aircraft flew again after repairs and remained in service until 2018. It is preserved at the aviation museum of Tolmachevo Airport in Novosibirsk."],
        ["In the simulator","The markings follow RA-85684 and the engine table is D30KU154-II. Each main gear unit has three axles and six tyres. Watch the bogies rotate as the gear retracts, then compare how the Trident 1E stows its wheels."],
        ["Sources","Rostec, United Engine Corporation, TASS and the Tolmachevo Airport aviation museum."]]
}

static func aircraft(code:String,locale:String)->Array:
    var archive:=AIR if locale=="zh_CN" else AIR_TW if locale=="zh_TW" else AIR_EN
    return archive.get(code,AIR.get(code,[]))

static func keywords(code:String)->String:
    var words:=PackedStringArray()
    for archive in [AIR,AIR_TW,AIR_EN]:
        for row in archive.get(code,[]):
            words.append(row[0])
            words.append(row[1])
    return "历史 歷史 沿革 history "+" ".join(words)

static func equipment(code:String,lang:String)->Array:
    if lang=="en" and code=="engine-R13-300":return [
        ["Two shafts","The low- and high-pressure compressors turn on separate shafts. Compare their two hands on each engine dial."],
        ["Blown flaps","With the flap down, air from the compressor can flow through slots above its leading edge. The simulated duct uses compressor pressure, valve travel and ambient pressure."],
        ["Sources","Kyiv aviation museum and R13-300 engine data. Valve response and losses are estimates."]]
    if lang=="zh_TW" and code=="engine-R13-300":return [
        ["雙轉子","低壓與高壓壓氣機各有轉軸，可對照座艙轉速表上的兩根指針。"],
        ["襟翼引氣","襟翼放下後，壓氣機引氣可沿襟翼前緣上方的縫口排出。模擬器按壓力、活門開度與外界氣壓計算流量。"],
        ["資料","基輔航空博物館和 R13-300 發動機資料表。活門響應與損失按遊戲擬合。"]]
    if lang=="en" and code=="seat-Su-15TM":return [
        ["Seat and canopy","The canopy slides aft for normal access. In the escape sequence, the removable hood and the seat travel separately."],
        ["Sources","KS-4 family reference. Seat mass, timing and clearances are estimates for this simulation."]]
    if lang=="zh_TW" and code=="seat-Su-15TM":return [
        ["座椅與艙蓋","正常進出時艙蓋向後滑動。緊急離機時，活動艙蓋和座椅分別運動。"],
        ["資料","外觀參考 KS-4 系列。質量、時序和淨空只用於遊戲模擬。"]]
    if lang=="en" and code=="sensor-Su-15TM":return [
        ["Nose compartment","Side intakes leave the nose available for the Taifun-M. The exhibit shows the antenna mount relative to the radome."],
        ["Sources","Museum Fund of Ukraine and Su-15TM photographs. The display uses the simulator’s existing sensor model."]]
    if lang=="zh_TW" and code=="sensor-Su-15TM":return [
        ["機鼻設備艙","進氣口移至兩側後，機鼻留給颱風-M。展臺顯示天線支座和雷達罩的相對位置。"],
        ["資料","烏克蘭國家博物館藏品目錄及蘇-15TM 實拍。顯示沿用模擬器通用感測器。"]]
    if code=="engine-NK12MA":
        if lang=="en":return [
            ["One gearbox", "A single gearbox drives two four-bladed propellers in opposite directions. Both rows work on the same stream of air."],
            ["Pitch and speed", "Turn the exhibit slowly to compare the rows. During flight, the governor alters blade pitch to regulate speed. Thrust affects the airflow over the wing behind each engine."],
            ["Sources", "Antonov aircraft history, Kuznetsov NK-12MA data sheet and N. V. Yakubovich on the An-22. The blade sections and transmission losses are estimates."]]
        if lang=="zh_TW":return [
            ["兩副槳共用一具減速器","前槳和後槳各有四片葉片。減速器讓兩排槳反向轉動，對同一股氣流做功。"],
            ["槳距與轉速","慢轉展品可以觀察兩排葉片的相對位置。飛行中，調速器透過改變槳距調節負載。機翼上位於槳流中的部分會隨推力變化。"],
            ["資料","安東諾夫公司機型沿革、庫茲涅佐夫 NK-12MA 資料表及雅庫博維奇《安-22 安泰》。葉片型面和傳動效率按遊戲擬合。"]]
    return EQUIPMENT.get(code,[])

const EQUIPMENT:={
    "engine-R13-300":[
        ["双转子","低压与高压压气机各有转轴，可对照座舱转速表上的两根指针。"],
        ["襟翼引气","襟翼放下后，压气机引气可沿襟翼前缘上方的缝口排出。模拟器按压力、活门开度与外界气压计算流量。"],
        ["资料","基辅航空博物馆和 R13-300 发动机资料表。活门响应与损失按模拟拟合。"]],
    "seat-Su-15TM":[
        ["座椅与舱盖","正常进出时舱盖向后滑动。紧急离机时，活动舱盖和座椅分别运动。"],
        ["资料","外观参考 KS-4 系列。质量、时序和净空只用于模拟器演示。"]],
    "sensor-Su-15TM":[
        ["机鼻设备舱","进气口移至两侧后，机鼻留给台风-M。展台显示天线支座和雷达罩的相对位置。"],
        ["资料","乌克兰国家博物馆藏品目录及苏-15TM 实拍。显示沿用模拟器通用传感器。"]],
    "engine-M53P2":[
        ["侧进气","从机头向后看，两条进气通道分别从驾驶舱两侧通过，在机身后段与同一台涡扇相接。"],
        ["单发构型","比较加力前后的推力、流量和尾喷口开度。模拟器沿用 M53-P2 家族的拟合动力表，台架叶片数量和内部间距仅作展示。"],
        ["资料","空军 M2000-5 机型说明，赛峰集团 M53 资料。"]],
    "sensor-Mirage-2000-5":[
        ["2000-5EI","打开机鼻设备剖面，可看到装在雷达罩内的扫描机构。驾驶舱的中央显示器读取模拟器的航迹。"],
        ["资料","空军 M2000-5 机型说明。展台外形与扫描动作采用模拟器的通用模型。"]],
    "seat-Mirage-2000-5":[
        ["座椅与舱盖","在侧上方观察舱盖先离开密封边再绕后方轴座打开。应急状态下，座舱盖与座椅分别运动。"],
        ["资料","Martin-Baker Mk10 系列资料。2046 单机的装配批次未核实。"]],
    "engine-NK12MA":[
        ["两副桨共用一台发动机","前桨和后桨各有四片叶片。减速器让它们反向转动，两个桨盘沿同一股气流做功。"],
        ["桨距与转速","慢转展品可以观察两排叶片的相对位置。飞行中，调速器通过改变桨距调节负荷。机翼处于桨流中的部分会随推力变化。"],
        ["资料","安东诺夫公司机型沿革、库兹涅佐夫 NK-12MA 资料表及雅库博维奇《安-22 安泰》。叶片型面和传动效率按模拟拟合。"]],
    "engine-Avon301R":[
        ["上下双发","从机鼻进气锥外侧到机尾，两台埃文共用一个进气口，各有独立的压气机、燃烧室和喷管。下方一台装得更靠前。"],
        ["展台与整机","展台给出单台发动机的剖面示意。上、下两根尾管的长度差要到整机剖面里看。转速、排温和流量由各自的发动机状态驱动。"],
        ["资料","曼斯顿空军基地历史博物馆，闪电 F.6 XR770。发动机台架的尺寸、级数和内部构造均为视觉拟合。"]],
    "engine-D30KP2":[
        ["双转子布局","风扇与核心机使用不同的转轴。把整机展台的翼根进气口和发动机剖面放在一起，可以辨认入口、风扇和尾喷管。"],
        ["模拟构型","两台发动机分别运行，手册台架显示的是其中一台。整机推力和耗油量按两台发动机的实际状态相加。"],
        ["资料","彼尔姆发动机厂 D-30KP 系列资料。D-30KP-2 展台长度和风扇直径按公开资料估算。"]],
    "sensor-H-6N":[["机头外形","黑色雷达罩位于受油管下方。模型内的扫描机构只说明安装、供电与转动关系。"],["资料","日本航空自卫队，2024 年 11 月 29 日公开照片。内部设备批次待核实。"]],
    "seat-J-12":[
        ["窄机身里的单座","歼-12 是单座试飞原型。模拟座舱以内外共用的风挡、活动舱盖和舱沿为边界，驾驶员眼位在机身中线上。"],
        ["资料与局限","南京航空航天大学航空航天馆的馆藏说明介绍了原型机的来历。缺少可核实的座椅型号和完整座舱测绘，座椅、导轨、仪表位置和离机时序按同年代飞机推定。"]],
    "seat-B-52H":[
        ["分层机组","机长与副驾驶在上层左右两侧。两名成员在下层，后部还有一个工作席。通过成员视角切换位置可观察层间高度与视线差异。"],
        ["当前范围","美国空军公开机型资料及博物馆照片用于核对布局。此版只有机长顶盖与座椅可以单独离机，其余四名成员保留受载记录，尚未模拟每个位置的离机过程。"]],
    "seat-H-6N":[["前排左座","机长上方有单独的顶盖。俯视时可观察顶盖脱离和左前席离机，机身其他位置仍保留乘员。"],["资料","中国新闻网，2016 年 3 月 3 日轰-6K 机组布局。N 型座椅采用通用模拟参数。"]],
    "engine-WP7B":[
        ["1967 年 6 月","涡喷-7 基本型生产定型，后来形成多个改型。系列采用双转子轴流压气机，并带有加力段。"],
        ["模拟批次","歼-8I 使用两台发动机。展台按涡喷-7 系列作外形拟合，保留项目内部 WP7B 标识，早期涡喷-7甲批次仍待进一步核实。"],
        ["资料","南京航空航天大学航空航天馆 · WP7 馆藏说明，人民网 · 早期歼-8I"]],
    "engine-AL31FN":[
        ["型号来源","AL-31FN 是为单发歼-10 发展的一支。与用于双发战斗机的早期系列相比，附件传动装置的安装位置发生了变化。"],
        ["外观辨认","将展台转到仰视，观察下部机匣和两侧管线。展示的附件外形和连接线路仅用于识别布局。"],
        ["资料","《生意人报》2007 年航空发动机回顾，航空工业公开资料"]],
    "engine-TFE1042-70":[
        ["1982 年","汉翔的前身与美方成立合资企业 ITEC，共同研制 TFE1042。发动机采用模块化结构和电子控制。"],
        ["1990 年","TFE1042 开始量产。汉翔公布的最大加力推力约为 41.1 kN，手册参数页显示项目仿真表的独立取值。"],
        ["资料","汉翔航空工业 · TFE1042 涡扇发动机，霍尼韦尔 · F125"]],
    "engine-CFM56-5C4":[
        ["A340 系列","CFM56-5C 用于 A340-200 和 A340-300。转到尾部可以辨认混合器与排气锥，风扇与核心机直径差明显。"],
        ["尺寸基准","型号合格证所列 2.622 m 量自风扇机匣前法兰至低压涡轮机匣后法兰。外部附件和尾部构件会超出这段长度。"],
        ["资料","EASA E.003 · CFM56-5C 第 11 页，CFM 国际 · A340 动力资料"]],
    "engine-TF33-P-3":[
        ["20 世纪 50 年代末","普惠在这一时期研制 TF33。低涵道比涡扇既保留细长的核心机，又在前方布置风扇。"],
        ["1961 年","TF33 随 B-52H 投入使用。飞机每个翼下吊舱安装两台，展台拆出其中一台查看。"],
        ["资料","美国空军廷克基地 · TF33 服役回顾，普惠 · TF33 历史记录"]],
    "engine-Spey511-5":[
        ["斯贝家族","罗尔斯·罗伊斯为民航用途发展了早期涡扇发动机斯贝。英国皇家空军博物馆保存有同一系列的 505-5 型。"],
        ["三叉戟 1E","模拟器选用 511-5 型。展台按同系列公开外形拟合，区别于其他三叉戟批次和后来的军用加力型。"],
        ["资料","BAE Systems Heritage · 三叉戟，英国皇家空军博物馆 · RB.163 斯贝馆藏说明"]],
    "engine-F404-GE-100":[
        ["F404 家族","通用电气的 F404 先用于大黄蜂系列，诺斯罗普随后选择了这套动力的单发改型。"],
        ["1982 年","F-5G 原型机换装一台 F404 后首飞，机尾由并列双喷口改为一套大直径喷管。这个项目后来定名为 F-20。"],
        ["资料","通用电气航空、美国空军寿命周期管理中心"]],
    "engine-F100-PW-220":[
        ["1960 年代末","普惠为 F-X 战斗机计划研制 F100。该计划后来发展成 F-15。"],
        ["后续改型","F100-PW-220 用于 F-15 和 F-16 的多个批次，发动机及控制系统在使用中持续改进。"],
        ["资料","美国空军国家博物馆 · F100-PW-220 藏品说明"]],
    "engine-RD-33":[
        ["米格-29","克里莫夫研制的 RD-33 成对装在米格-29 下方。独立的发动机舱与两台发动机之间的通道相互配合。"],
        ["博物馆藏品","布拉格军事历史研究所保存的发动机提供了观察机匣、附件和喷管的机会。展台采用早期系列外观。"],
        ["资料","布拉格军事历史研究所 · Klimov RD-33"]],
    "engine-J85-GE-13":[
        ["1950 年代","通用电气着手研制小型涡喷。诺斯罗普为 T-38 和 F-5 系列选择了 J85。"],
        ["后续用途","这个家族还衍生出民用机型。展台只展示 F-5A 使用的加力型，尾部可以看到加力筒和收敛喷口。"],
        ["资料","通用电气航空 · J85 回顾"]],
    "engine-CFM56-7B26":[
        ["1996 年","CFM56-7 取得美国和法国的联合型号认证，面向波音新一代 737。"],
        ["1998 年","首架 737-800 交付。与小涵道比军用发动机相比，最明显的外形变化是前方的大直径风扇和独立的尾锥。"],
        ["资料","CFM 国际、波音商用飞机交付记录"]],
    "engine-WP13F":[
        ["歼-7E","双三角翼与涡喷-13F 是 E 型改进的一部分。机头中央仍保留环形进气结构。"],
        ["歼-7G","后续 G 型沿用这条动力路线，改进重点转向航电和座舱。机体页可查看进气道在座舱两侧的走向。"],
        ["资料","国防知识报 · 歼-7G 接装报道"]],
    "engine-WP6B":[
        ["涡喷-6 系列","涡喷-6 由苏制 RD-9B 发展而来，后来形成多种改型。"],
        ["歼-12","歼-12 选用这一系列的改型，采用单发方案。公开馆藏资料对不同批次的附件外形记录有限。"],
        ["资料","涡喷-6 馆藏说明、南京航空航天大学航空航天馆"]],
    "sensor-F-20":[
        ["虎鲨计划","APG-67 与 F-20 原型机计划同步发展。轻型战斗机狭窄的前机身限制了天线及机箱的外廓。"],
        ["1984 年","SAE 发表了 APG-67 多模式雷达研制回顾。这里按这一系列绘制，试验机之间的差异保留为近似。"],
        ["资料","SAE Technical Paper 841453"]],
    "sensor-F-15C":[
        ["机械扫描","早期 APG-63 用机械支承带动平面天线转动。转到背面可以看见承力框架。"],
        ["后续升级","该系列后续型号包含有源电子扫描改型。展台保留早期机械形式，只演示本项目通用的扫描动作。"],
        ["资料","美国空军及空中国民警卫队 · F-15 雷达改装记录"]],
    "sensor-MiG-29A":[
        ["早期米格-29","N019 与早期米格-29 的机鼻布局相配套。风挡前偏置的光电装置属于另一条观测通道。"],
        ["在役改装","米格-29 有多种在役升级方案。这里用早期构型说明反射面与支架的关系，未逐批次复原内部构造。"],
        ["资料","米格-29A 公开机型资料和设备说明"]],
    "sensor-J-8I":[
        ["全天候改型","1981 年 4 月，歼-8I 原型机首飞。这一批次使用前机身的环形进气口，火控雷达天线安放在中央锥体内。"],
        ["构型变化","后来的歼-8II 改用两侧进气。两个机型的雷达安装空间和机头轮廓不同。此处显示第一代机头锥内的紧凑安装示意。"],
        ["资料","中国航空报 · 歼-8 系列回顾。设备外廓与运动为模拟拟合，未按具体生产批次复现机构。"]],
    "sensor-J-10A":[
        ["机鼻空间","歼-10 采用机腹进气，机鼻留给雷达和相关设备。展台使用本项目的安装包围盒。"],
        ["构型说明","采用国产脉冲多普勒雷达类别，天线外廓与转动仅用于说明模拟。后续改型的天线和处理设备不在本词条范围内。"],
        ["资料","歼-10 项目首飞回顾、模拟器机内安装表。具体雷达型号待核实。"]],
    "sensor-F-CK-1A":[
        ["早期设备","经国号的进气口在机身两侧，雷达整流罩占据前机身中部。模拟器展示天线在整流罩内的位置与扫描方向。"],
        ["后续改型","后续 C/D 研制阶段更改了航电配置。本展品以量产单座 A 型的早期布局为参照。"],
        ["资料","汉翔 · 经国号与雄鹰号型号沿革"]],
    "seat-J-8I":[
        ["舱盖与座椅","本机使用三块固定风挡和后铰接舱盖。观察救生试验时，可通过舱框和导轨辨认座椅相对机身的位置。"],
        ["试验条件","地面静止与低空倒飞时，座椅离轨后相对地面的运动方向不同。可在试验页单独改变坡度，比较离地净空。"],
        ["资料","模拟器内救生试验。早期全天候型的实际座椅批次和控制程序仍待核实。"]],
    "seat-F-CK-1A":[
        ["座椅来源","Martin-Baker 公开列出的 Mk12 适配机型包括经国号。"],
        ["座舱布局","比较右侧操纵杆、后倾座椅和上方的舱盖。座椅离轨后，模拟器根据速度、高度与姿态继续计算救生过程。"],
        ["资料","Martin-Baker · Mk12 与 Taiwan Air Power 经国号座舱说明"]],
    "seat-J-10A":[
        ["座舱布局","前翼位于座舱两侧的后方。离机时首先需要让开舱盖，座椅才能沿导轨离开座舱。"],
        ["构型说明","按国产零零型类别拟合外形。模拟参数来自本项目救生系统，未指定实机座椅的生产批次。"],
        ["资料","项目座舱与救生装配记录。暂无本机型的独立实测救生包线。"]],
    "sensor-J-7G":[
        ["机头进气","歼-7 家族将设备放在环形进气口的中央锥体内，外形与采用两侧进气的战斗机差别很大。"],
        ["G 型改进","2004 年的接装报道提到了雷达、平显等改装。型号沿用项目配置，天线面与后部机箱按可用空间拟合。"],
        ["资料","中国航空报接装报道、机型发展资料"]],
    "seat-F-15C":[
        ["1970 年代末","ACES II 出现在美国空军飞行安全刊物中。到 1982 年，F-15、F-16 和 A-10 等机型已使用这一系列座椅。"],
        ["服役改进","座椅的开伞顺序会随离机条件改变。试验页可分别观察地面、低速和高速时的时序。"],
        ["资料","美国空军 Flying Safety 1982 年 8 月号、TAC Attack 1985 年 2 月号"]],
    "seat-MiG-29A":[
        ["K-36 系列","K-36DM 用于早期米格-29。头靠两侧的稳定装置与座椅后部导向结构是辨认特征。"],
        ["外销型记录","德国空军的米格-29 飞行手册记录了双稳定伞和主伞展开过程。这里展示早期系列的组合。"],
        ["资料","德国空军米格-29 飞行手册、The Ejection Site"]],
    "seat-F-20":[
        ["Stencel","S-III-S 最初由 Stencel 设计制造，后来的资料中也会见到 UPCo 名称。"],
        ["原型机","本页按 F-20 的一种公开座椅方案展示。各原型机装配记录仍有差异。"],
        ["资料","The Ejection Site、Dziennik Zbrojny 原型机资料"]],
    "seat-J-7G":[
        ["国产火箭座椅","国内座椅发展中，离轨后的火箭助推改善了近地时的救生条件。"],
        ["型号说明","目前仅按国产零零型类别展示。未能确认各批次编号，出口机的座椅资料也不能直接套用。"],
        ["资料","国产火箭弹射座椅公开报道、歼-7 机型资料"]]
}

static func concept(code:String)->String:
    match code:
        "engine-D30KU154-II":
            return "图-154M 采用 D-30KU-154 系列发动机。联合发动机集团分别记录了装机试飞和量产经过。这里的 D30KU154-II 是模拟动力表的名称，展台用通用双转子图解释工作过程。"
        "canard":return "歼-10 首架原型机于 1998 年 3 月完成首飞。手册采用早期单座型介绍鸭式布局，展台可以直接比较前翼和主翼的位置。"
        "lift","drag","aoa","stall":
            return "1901 年，莱特兄弟重新检查滑翔试验使用的气动数据。他们在风洞中换用不同翼型，用两副天平分别比较升力和阻力。"
        "aileron","roll","rudder","sideslip":
            return "莱特兄弟早期用扭转机翼来控制滚转。1902 年的滑翔试验又让可动方向舵与机翼扭转配合，帮助修正转弯时机头偏向另一侧的问题。"
        "trim","mixer","hydraulic","electric","elevator","stabilator","spoileron":
            return "1972 年 5 月，NASA 的 F-8 研究机用数字电传系统完成飞行。飞行员和舵面之间加入计算机后，操纵杆的位移与各片舵面的偏角可以有不同的对应关系。"
        "mach","buffet":
            return "1947 年，贝尔 X-1 完成超声速飞行。跨声速研究需要试飞员记录速度变化时的操纵响应，并与仪器测到的压力和振动对照。"
        "thrust","inlet","burner","spool","turbojet":
            return "早期涡喷试验中，弗兰克·惠特尔团队把压气机、燃烧室和涡轮组合成连续工作的动力装置。与活塞发动机带动螺旋桨的布局相比，气流经过发动机本身就能产生推力。"
        "turbofan":
            return "1990 年代，CFM56-7 系列随新一代 737 进入试验和交付。对照手册中的涡喷-13F 和 CFM56-7B26，前级风扇与核心机的直径差十分明显。"
        "radar","weatherRadar","doppler","track":
            return "美国从 1992 年开始部署新一代地面天气雷达。多普勒观测增加了降水粒子沿视线运动的信息。这里举的是地面气象观测实例，和机鼻内的机载设备用途不同。"
        "weather":
            return "NASA 曾让装备大量仪器的 F-106B 进入雷暴，记录飞机受到雷击时的现象。只观察云的轮廓，很难判断内部的气流和电场。"
        "escape","chute","canopy":
            return "1982 年的美国空军飞行安全刊物已经记录了 ACES II 在多种机型上的应用。随着弹射座椅的发展，抛盖、稳定和人椅分离逐步交给自动装置协调。"
        "airspeed","altitude","heading","pitot":
            return "20 世纪七八十年代，NASA 试验了把多块仪表的信息汇总在电子屏幕上的座舱。空速和高度的呈现方式变了，背后仍需要压力测量。"
        "structure","flex":
            return "早期飞机常用木材和织物。金属结构普及后，铝合金长期是主要材料。后来采用的纤维复合材料，能通过纤维方向改变构件在不同方向上的刚度。"
    return ""
