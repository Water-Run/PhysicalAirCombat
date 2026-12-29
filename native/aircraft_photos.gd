# SPDX-License-Identifier: GPL-3.0-or-later
# Each photograph retains its own license. See docs/aircraft-photographs.md.
extends RefCounted

const DATA:={
    "F-20": {
        "path": "res://reference_aircraft/F-20.webp",
        "caption": "俯看飞行中的 F-20，座舱后方的机身向单发尾喷口收拢。",
        "caption_en": "An F-20 in flight. The fuselage tapers behind the cockpit to a single exhaust.",
        "caption_tw": "俯看飛行中的 F-20，座艙後方的機身向單發尾噴口收攏。",
        "credit": "U.S. Air Force",
        "license": "Public domain (US)",
        "source": "https://commons.wikimedia.org/wiki/File:F-20_flying.jpg",
        "license_url": "https://commons.wikimedia.org/wiki/Template:PD-USGov-Military-Air_Force",
        "title": "F-20 flying.jpg",
        "resized": true
    },
    "MiG-29A": {
        "path": "res://reference_aircraft/MiG-29A.webp",
        "caption": "柏林航展上，波兰空军 105 号米格-29A 转弯时露出机背和双发喷口。",
        "caption_en": "Polish Air Force MiG-29A 105 banks at ILA Berlin 2016, revealing the upper fuselage and twin exhausts.",
        "caption_tw": "柏林航展上，波蘭空軍 105 號米格-29A 轉彎時露出機背和雙發噴口。",
        "credit": "Julian Herzog",
        "license": "CC BY 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:105_Polish_Air_Force_MiG-29A_Fulcrum_ILA_Berlin_2016_10.jpg",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "title": "105 Polish Air Force MiG-29A Fulcrum ILA Berlin 2016 10.jpg",
        "resized": true
    },
    "F-15C": {
        "path": "res://reference_aircraft/F-15C.webp",
        "caption": "美军第 44 战斗机中队的 F-15C 从嘉手纳基地起飞训练，双垂尾分列发动机两侧。",
        "caption_en": "An F-15C of the 44th Fighter Squadron on a training flight from Kadena Air Base in April 2019.",
        "caption_tw": "美軍第 44 戰鬥機中隊的 F-15C 從嘉手納基地起飛訓練，雙垂尾分列發動機兩側。",
        "credit": "Matthew Seefeldt / U.S. Air Force",
        "license": "Public domain (US)",
        "source": "https://commons.wikimedia.org/wiki/File:F-15C_Eagle_from_the_44th_Fighter_Squadron_flies_during_a_routine_training_exercise_April_15%2C_2019.jpg",
        "license_url": "https://commons.wikimedia.org/wiki/Template:PD-USGov-Military-Air_Force",
        "title": "F-15C Eagle from the 44th Fighter Squadron flies during a routine training exercise April 15, 2019.jpg",
        "resized": true
    },
    "J-7G": {
        "path": "res://reference_aircraft/J-7G.webp",
        "caption": "歼-7G 近型参考。图为斯里兰卡空军 F-7GS，航电和涂装与歼-7G 不同。",
        "caption_en": "Related variant. This Sri Lanka Air Force F-7GS differs from the J-7G in avionics and markings.",
        "caption_tw": "殲-7G 近型參考。圖為斯里蘭卡空軍 F-7GS，航電與塗裝有別於殲-7G。",
        "credit": "Chamal Pathirana",
        "license": "CC BY-SA 3.0",
        "source": "https://commons.wikimedia.org/wiki/File:Sri_Lanka_Military_0042.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/3.0/",
        "related": true,
        "title": "Sri Lanka Military 0042.jpg",
        "resized": false
    },
    "J-10A": {
        "path": "res://reference_aircraft/J-10A.webp",
        "caption": "2008 年在珠海，歼-10A 50655 号机着陆滑跑，减速伞已张开。",
        "caption_en": "J-10A 50655 rolls out at Zhuhai in 2008, its braking parachute fully deployed.",
        "caption_tw": "2008 年在珠海，殲-10A 50655 號機落地滑跑，減速傘已張開。",
        "credit": "Li Pang",
        "license": "CC BY-SA 3.0",
        "source": "https://commons.wikimedia.org/wiki/File:China_-_Air_Force_Chengdu_J-10A.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/3.0/",
        "title": "China - Air Force Chengdu J-10A.jpg",
        "resized": false
    },
    "J-8I": {
        "path": "res://reference_aircraft/J-8I.webp",
        "caption": "沈飞航空博览园的歼-8I。绿色激波锥位于环形进气口中央。",
        "caption_en": "A J-8I at the SAC Aviation Expo Park in Shenyang. The green cone sits inside the circular nose intake.",
        "caption_tw": "瀋飛航空博覽園的殲-8I。綠色激波錐位於環形進氣口中央。",
        "credit": "TurnOnTheNight",
        "license": "CC BY-SA 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:J-8I_at_SAC_Aviation_Expo_Park_20260401123215.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "title": "J-8I at SAC Aviation Expo Park 20260401123215.jpg",
        "resized": true
    },
    "F-CK-1A": {
        "path": "res://reference_aircraft/F-CK-1A.webp",
        "caption": "1428 号经国号单座机。红色纪念涂装覆盖垂尾。",
        "caption_en": "Single-seat F-CK-1A 1428 carries a commemorative red tail.",
        "caption_tw": "1428 號經國號單座機。紅色紀念塗裝覆蓋垂尾。",
        "credit": "RudolphChen",
        "license": "CC BY-SA 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:1428%E8%99%9FF-CK-1A.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "title": "1428號F-CK-1A.jpg",
        "resized": true
    },
    "F-5A": {
        "path": "res://reference_aircraft/F-5A.webp",
        "caption": "挪威空军退役的 F-5A 130 号机，在索拉机场用作教学机。",
        "caption_en": "Former Royal Norwegian Air Force F-5A 130, preserved as an instructional airframe at Sola, Norway.",
        "caption_tw": "挪威空軍退役的 F-5A 130 號機，在索拉機場用作教學機。",
        "credit": "Alan Wilson",
        "license": "CC BY-SA 2.0",
        "source": "https://commons.wikimedia.org/wiki/File:Northrop_F-5A_Freedom_Fighter_%E2%80%98130%E2%80%99_%2844321288314%29.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/2.0/",
        "title": "Northrop F-5A Freedom Fighter ‘130’ (44321288314).jpg",
        "resized": true
    },
    "J-12": {
        "path": "res://reference_aircraft/J-12.webp",
        "caption": "从下方看中国航空博物馆的歼-12 展机。机翼大幅后掠，后方还有一对平尾。",
        "caption_en": "The museum J-12 in Beijing, seen from below. Its swept wings and separate tailplanes stand out against the sky.",
        "caption_tw": "從下方看中國航空博物館的殲-12 展機。機翼大幅後掠，後方還有一對水平尾翼。",
        "credit": "G B_NZ",
        "license": "CC BY-SA 2.0",
        "source": "https://commons.wikimedia.org/wiki/File:Chinese_Air_Force_Fightere_Jet%2C_Beijing_Aviation_Museum_%2826382557662%29.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/2.0/",
        "title": "Chinese Air Force Fightere Jet, Beijing Aviation Museum (26382557662).jpg",
        "resized": true
    },
    "B737-800": {
        "path": "res://reference_aircraft/B737-800.webp",
        "caption": "福州航空 B-1348 在郑州新郑机场抬起机鼻，翼梢小翼向上弯起。",
        "caption_en": "Fuzhou Airlines 737-800 B-1348, nose up at Zhengzhou Xinzheng Airport. The blended winglet curves upward from the tip.",
        "caption_tw": "福州航空 B-1348 在鄭州新鄭機場抬起機鼻，翼尖小翼向上彎起。",
        "credit": "Windmemories",
        "license": "CC BY-SA 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:20240420_Boeing_737-8AL%28WL%29_of_Fuzhou_Airlines_%28B-1348%29_at_CGO_01.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "title": "20240420 Boeing 737-8AL(WL) of Fuzhou Airlines (B-1348) at CGO 01.jpg",
        "resized": true
    },
    "Trident-1E": {
        "path": "res://reference_aircraft/Trident-1E.webp",
        "caption": "中国民航博物馆的三叉戟 1E。馆藏机原编号 50152，现涂有 B-2207 标记。",
        "caption_en": "Trident 1E at the Civil Aviation Museum of China. The airframe formerly numbered 50152 now wears B-2207 markings.",
        "caption_tw": "中國民航博物館的三叉戟 1E。館藏機原編號 50152，現塗有 B-2207 標記。",
        "credit": "N509FZ",
        "license": "CC BY-SA 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:B-2207_at_the_Civil_Aviation_Museum_of_China_%2820240518142021%29.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "title": "B-2207 at the Civil Aviation Museum of China (20240518142021).jpg",
        "resized": true
    },
    "Tu-154": {
        "path": "res://reference_aircraft/Tu-154.webp",
        "caption": "阿尔罗萨航空的图-154M（RA-85684）在新西伯利亚托尔马切沃机场。",
        "caption_en": "Alrosa Tu-154M RA-85684 at Novosibirsk Tolmachevo Airport.",
        "caption_tw": "阿爾羅薩航空的圖-154M（RA-85684）在新西伯利亞托爾馬切沃機場。",
        "credit": "aeroprints.com",
        "license": "CC BY-SA 3.0",
        "source": "https://commons.wikimedia.org/wiki/File:RA-85684_Tupolev_Tu.154M_Alrosa_%287415656032%29.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/3.0/",
        "title": "RA-85684 Tupolev Tu.154M Alrosa (7415656032).jpg",
        "resized": true
    },
    "A340-313": {
        "path": "res://reference_aircraft/A340-313.webp",
        "caption": "汉莎航空 D-AIGO 号 A340-313 在法兰克福进近，机腹中线起落架已经放下。",
        "caption_en": "Lufthansa A340-313 D-AIGO on approach at Frankfurt with the centreline landing gear extended.",
        "caption_tw": "漢莎航空 D-AIGO 號 A340-313 在法蘭克福進場，機腹中線起落架已經放下。",
        "credit": "Sg1959",
        "license": "CC BY-SA 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:D-AIGO_AIRCRAFT_Airbus_A340-313_-1a.jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
        "title": "D-AIGO AIRCRAFT Airbus A340-313 -1a.jpg",
        "resized": true
    },
    "H-6N": {
        "path": "res://reference_aircraft/H-6N.webp",
        "caption": "2024 年 11 月 29 日，轰-6N 55334 号机飞行中。可见机鼻上方的固定受油管和主轮舱整流罩。",
        "caption_en": "H-6N 55334 in flight, 29 November 2024. The fixed probe extends over the nose and the main gear is enclosed in wing fairings.",
        "caption_tw": "2024 年 11 月 29 日，轟-6N 55334 號機飛行中。可見機鼻上方的固定受油管和主輪艙整流罩。",
        "credit": "Japan Ministry of Defense / Japan Air Self Defense Force",
        "license": "CC BY 4.0",
        "source": "https://commons.wikimedia.org/wiki/File:PLA_H-6N_55334_2024-11-29.jpg",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "title": "PLA H-6N 55334 2024-11-29.jpg",
        "resized": false
    },
    "B-52H": {
        "path": "res://reference_aircraft/B-52H.webp",
        "caption": "2019 年 10 月 14 日，B-52H 60-0024 号机从英国费尔福德起飞。可见双发吊舱、外翼小轮和主轮架。",
        "caption_en": "B-52H 60-0024 departs RAF Fairford, 14 October 2019. The paired engines, outboard wheels and main trucks are visible.",
        "caption_tw": "2019 年 10 月 14 日，B-52H 60-0024 號機從英國費爾福德起飛。可見雙發吊艙、外翼小輪和主輪架。",
        "credit": "Senior Airman Stuart Bright / U.S. Air Force",
        "license": "Public domain (US)",
        "source": "https://commons.wikimedia.org/wiki/File:B-52H_Stratofortress_60-0024_Oct._14,_2019.jpg",
        "license_url": "https://commons.wikimedia.org/wiki/Template:PD-USGov-Military-Air_Force",
        "title": "B-52H Stratofortress 60-0024 Oct. 14, 2019.jpg",
        "resized": true
    },
    "Lightning-F6": {
        "path": "res://reference_aircraft/Lightning-F6.webp",
        "caption": "2014 年 5 月 25 日，XR728 在布伦廷索普。可见圆形进气口、深腹油箱和机尾下方的斜腹鳍。",
        "caption_en": "XR728 at Bruntingthorpe on 25 May 2014. The circular intake, deep belly tank and canted ventral fins are visible.",
        "caption_tw": "2014 年 5 月 25 日，XR728 在布倫廷索普。可見圓形進氣口、機腹油箱和機尾下方的斜腹鰭。",
        "credit": "Simon Boddy",
        "license": "CC BY-SA 2.0",
        "source": "https://commons.wikimedia.org/wiki/File:XR728_at_Bruntingthorpe_(14276213334).jpg",
        "license_url": "https://creativecommons.org/licenses/by-sa/2.0/",
        "title": "XR728 at Bruntingthorpe (14276213334).jpg",
        "resized": true
    }
}
