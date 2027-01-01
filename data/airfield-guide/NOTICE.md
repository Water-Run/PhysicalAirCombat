# 机场手册图像与场景来源

## 游戏内模型与卫星合成

香港和深圳另有 `VHHH-apron.jpg`、`ZGSZ-apron.jpg` 两张近景。由 PhysicalAirCombat 在游戏中拍摄，采用下述模型图的来源、许可和署名。站坪客机、地勤人员、车辆和廊桥是为场景制作的静态示意，数量、色带、停放和作业状态均为模拟设定。

- `*-model.jpg` 为 PhysicalAirCombat 游戏内的 1920 × 1080 画面。由 `native/tests/scenery_review.gd` 离线拍摄，模拟时刻、天气种子和相对主跑道的机位保存在 [photos.json](photos.json) 的 `capture` 字段。模拟器代码使用 GPL-3.0-or-later。画面内地景和底层地理资料的署名同时适用。
- `*-satellite.jpg` 取自 [ESA WorldCover 年度合成产品](https://esa-worldcover.org/en/data-access)。© ESA WorldCover project 2020 and 2021 / Contains modified Copernicus Sentinel data (2020, 2021) processed by ESA WorldCover consortium. [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。取同一场址的 Sentinel-2 年度反射率中值，按米制图幅重采样，进行 RGB 显示转换和 JPEG 编码。图像朝北，中心与宽高见 `frame`。各场均采用约 10 米的公开合成网格。
- 主要年度为 2021 年，仅在四波段共同缺测的网格中按原坐标查找 2020 年的有效像元。深圳、翔安、花莲、台州湾和高崎有此类补充，逐张列在 `year` 和 `prior_grid_cells`。其余年份信息逐图标注。合成图不表示单次拍摄，可能早于机场填海、新建和扩建工程。没有用模拟跑道或生成纹理填补影像。
- 机场平面数据包括 [OurAirports](https://ourairports.com/data/) 的公有领域机场表和[开放街图贡献者](https://www.openstreetmap.org/copyright)的公开民用场址轮廓。机场表、`approach.json`、`wind-cones.json`、`signs.json`、`tools/airfield_plans.json` 和派生地景数据库沿用 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)，与程序代码分开。航站楼层高、结构、标线、设施与灯具布置含美术和模拟估计。各场站背景出处见 [places.json](places.json) 的 `sources`。不用于飞行导航。
- `places.json` 中标为「跑道场景」的 19 处只有跑道依据公开资料：位置和方向取自开放街图，长宽优先用 OurAirports 的公布值。滑行道、机坪、建筑和灯光为统一的模拟布置，不来自任何场址图。沿革摘要参考 `sources` 所列维基百科条目（[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)）自行撰写，未摘录原文。
- 高程与地貌署名见[地形](../terrain/NOTICE.txt)、[地表](../surface/NOTICE.txt)和[市区](../city/NOTICE.txt)。所列机构没有为本项目背书。

## 历史实拍

各幅作品独立使用下列许可。图片为 Wikimedia Commons 提供的 1280 像素宽 JPEG 缩略图，离线文件保留缩略图原始内容。界面会根据窗口裁切预览，可以点开查看全图。图像中的机场设施、标记和航空公司不构成对本项目的认可。历史照片与当前设施可能不同。

## YIXU · 仓山区与闽江航拍

[201806 Cangshan District, Fuzhou.jpg](<https://commons.wikimedia.org/wiki/File:201806_Cangshan_District,_Fuzhou.jpg>) · MNXANL · 2018 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)

## ZSAM · 高崎三号航站楼与滑行道

[Xiamen Gaoqi International Airport Terminal 3.jpg](<https://commons.wikimedia.org/wiki/File:Xiamen_Gaoqi_International_Airport_Terminal_3.jpg>) · Arnie97 · 2026 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)

## ZSFZ · 长乐机坪和廊桥

[Fuzhou Changle Airport Terminal 20230825.jpg](<https://commons.wikimedia.org/wiki/File:Fuzhou_Changle_Airport_Terminal_20230825.jpg>) · 颐园居 · 2023 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)

## ZSFZ-04 · 长乐航站楼外的车道

[Fuzhou Changle International Airport (20150811092200).JPG](<https://commons.wikimedia.org/wiki/File:Fuzhou_Changle_International_Airport_(20150811092200).JPG>) · N509FZ · 2015 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)

## ZSQZ · 晋江航站楼国内出发区

[Right side of Zayton Jinjiang International airport.jpg](<https://commons.wikimedia.org/wiki/File:Right_side_of_Zayton_Jinjiang_International_airport.jpg>) · 泉州柒巴士 · 2016 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)

## RCBS · 尚义机场航站楼正面

[Kinmen Airport front view 20090401a.jpg](<https://commons.wikimedia.org/wiki/File:Kinmen_Airport_front_view_20090401a.jpg>) · riNux from Taipei, Taiwan · 2009 · [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0)

## RCQC · 澎湖机场候机区

[Magong Airport DSC01287 (14472345267).jpg](<https://commons.wikimedia.org/wiki/File:Magong_Airport_DSC01287_(14472345267).jpg>) · Bunkichi  Chang · 2014 · [CC BY 2.0](https://creativecommons.org/licenses/by/2.0)

## RCMQ · 台中第二航站楼出发大厅

[Taichung Airport Terminal 2 Departure lobby 2019.jpg](<https://commons.wikimedia.org/wiki/File:Taichung_Airport_Terminal_2_Departure_lobby_2019.jpg>) · Wpcpey · 2019 · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0)

## RCTP · 离场时俯瞰桃园机场

[Taiwan Taoyuan Airport from departing flight May 2025.jpg](<https://commons.wikimedia.org/wiki/File:Taiwan_Taoyuan_Airport_from_departing_flight_May_2025.jpg>) · 4300streetcar · 2025 · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0)

## RCTP-05R · 桃园机坪与滑行道

[Taoyuan International Airport.jpg](<https://commons.wikimedia.org/wiki/File:Taoyuan_International_Airport.jpg>) · 毛貓大少爺 · 2020 · [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0)

[原始发布页](<https://www.flickr.com/photos/92975612@N02/53616879617/>)

## RCSS · 从松山机场看内湖街区

[Neihu Skyline from Songshan Airport.jpg](<https://commons.wikimedia.org/wiki/File:Neihu_Skyline_from_Songshan_Airport.jpg>) · Cheng-en Cheng · 2020 · [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0)

[原始发布页](<https://www.flickr.com/photos/rail02000/50281671243/>)

## RCKH · 小港机场航站楼

[高雄國際機場.JPG](<https://commons.wikimedia.org/wiki/File:%E9%AB%98%E9%9B%84%E5%9C%8B%E9%9A%9B%E6%A9%9F%E5%A0%B4.JPG>) · 龍本 · 2010 · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0)

## RCYU · 向西望花莲航站楼与山地

[Hualien Airport View from Hualien Air Force Base Apron 20160813a.jpg](<https://commons.wikimedia.org/wiki/File:Hualien_Airport_View_from_Hualien_Air_Force_Base_Apron_20160813a.jpg>) · 玄史生 · 2016 · [CC0](https://creativecommons.org/publicdomain/zero/1.0/deed.en)

## RCFN · 从东南方向看台东航站楼

[Taitung Airport Terminal 20120324a.JPG](<https://commons.wikimedia.org/wiki/File:Taitung_Airport_Terminal_20120324a.JPG>) · 玄史生 · 2012 · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0)
