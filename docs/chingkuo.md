[机队与手册](simulation/fleet.md)　/　[文档目录](README.md)

# 经国号 F-CK-1A

![三架经国号飞越云海，近机的翼尖挂载与两侧进气口清晰可见](../native/gallery/chingkuo-formation.webp)

*图 1　花莲上空的编队。从编队正面看，可以辨认翼根两侧的进气口和中央垂尾。*

在「开始」的驾驶机型里选择 **F-CK-1A 经国号**。手册也能按「IDF」「經國號」或「Ching-kuo」查找。这里采用单座 A 型，名称中的 A 与双座 B 型、后续改进构型有别。沿革参见[汉翔的研制记录](https://www.aidc.com.tw/tw/military/idf)。

## 看清机身两侧

从机头看，两个进气口向外倾斜，翼根前缘从座舱两侧向后展开。侧面看似很深的开口，转到正面就能看到内壁绕过前机身的曲线。切换到内构，沿着进气道向后看，可以追到两台 TFE1042-70 的转子。放轮时，从机腹看前轮舱和机身中线挂架的间距。

外形校对使用了[单座机正面](https://commons.wikimedia.org/wiki/File%3AIDF_F-CK-1A_Single_Front_View.jpg)、[风挡、前机身和进气标线](https://commons.wikimedia.org/wiki/File%3AIDF_F-CK-1_Nose_and_Cockpit_20111015a.jpg)、[1407 号机前轮近照](https://commons.wikimedia.org/wiki/File%3AIDF_F-CK-1A_1407_Front_Landing_Gear_Near_View_20120811.jpg)和[机腹飞行照片](https://commons.wikimedia.org/wiki/File%3AAIDC_F-CK-1_Ching-kuo_%2836754649465%29.jpg)。涂装、弧面过渡、内部安装和液压行程按模拟比例拟合。各批次的设备差异仍需单独核实。

## 从驾驶席到回放

| 座舱 | 带副油箱的挂载页 |
| --- | --- |
| ![经国号座舱内的平显、操作键盘和双侧显示器](media/flight/idf-panel.webp)<br>*图 2　按 F1 回到驾驶员视点。中央键盘两侧是显示器，下方向机械仪表过渡。* | ![双翼内侧挂点各有一只副油箱，界面列出外油和外挂总质量](media/flight/idf-external.webp)<br>*图 3　两只翼下油箱各装至 75%。左右联动只管成对的翼下挂点。* |

机翼从内到外分三对挂点，机腹沿中线还有前后两处。试着在「挂载与燃油」页单独清空中线前位，后位应保留。改动翼下油箱时，再对比两侧的外油量。上图这一组装配在出发前的外挂总质量约为 2,037.6 千克，其中约 1,233.6 千克是外油。选择另一套挂载或开始供油后数值都会改变。

飞行中按 Esc，选「部件」，查看平尾和发动机的状态。进入回放，分别停在支座失效之前和之后。机翼上的挂架、分离的箱体和剩余燃油应处在同一个时刻。一次专项试验记录了 416 个物理步和 52 帧归档，在 9 个位置往返跳转，核查支座失效、抛放和外翼脱离前后的 111 组变换。

## 复验入口

在完整的本机构建目录使用 `-- --offline --qa --idf-ui-qa`，依次复验驾驶入口、机库、挂点联动、手册、座舱和回放。几何复验先运行 `native/tests/movement.gd` 与 `native/tests/gear_sweep.gd`，机型参数均为 `F-CK-1A`，随后运行 `python tools/chingkuo_check.py`。这批检查覆盖轮轴、舱盖、进气道、舵面、喷口和分体减速板。几何检验与[气动载荷](simulation/aerodynamics.md)、[接地](simulation/gear.md)和[破损](simulation/damage.md)需要交叉核对。
