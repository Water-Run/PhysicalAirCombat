# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## One-way display names. Persistent plans, profiles and network messages use
## the original airframe ID or the integer index into STORES, never a label.
const STRAIT_TITLE:="台湾海峡"
const STORES:=["空挂点","机炮","AIM-9L","AIM-9M","R-60M","R-73","AIM-7M","R-27R","训练吊舱","练习弹","AIM-9B","R-3S","PL-2","PL-5E","PL-8","R-27T",
    "AIM-120A","610 US gal 副油箱","1500 L 副油箱","275 US gal 副油箱","150 US gal 副油箱",
    "720 L 副油箱","480 L 副油箱","400 L 副油箱","800 L 副油箱","1600 L 副油箱","PL-12","800 L 副油箱",
    "275 US gal 副油箱","TC-1","TC-2","AIM-9P4","HQ-9 红旗-9","MIM-104C Patriot PAC-2","48N6E S-300PMU-1","MICA EM","Red Top",
    "AIM-120B","AIM-120C-5","MICA IR","Magic 2","AIM-9X","AIM-7F","PL-2B"]
const TANK_TYPES:={17:"F-15C",18:"MiG-29A",19:"F-20",20:"F-5A",21:"J-7G",22:"J-7G",23:"J-12",24:"J-10A",25:"J-10A",27:"J-8I",28:"F-CK-1A"}
# Aircraft that never entered service. Their fits are inferred for the year
# given: "tried" stores were fired in trials as a family, the variant and all
# "inferred" stores follow from the date. tests/armament_checks.cpp compares
# this line with data/traits/armament-era.csv and armament-service.csv.
const TEST_FITS:={"F-20":{"year":1985,"tried":[2,6],"inferred":[3,31]},"J-12":{"year":1975,"tried":[],"inferred":[12]}}
enum Scheme { OFF, ORIGIN, NATO, WARSAW, CHINA }
const OPTIONS:=["无","跟随类别","北约","华约","中国"]
const LOCALES:=["system","zh_CN","zh_TW","en","fr","de","ja","ko","ru","es"]
const LANGUAGES:=["跟随系统","简体中文","繁體中文","English","Français","Deutsch","日本語","한국어","Русский","Español"]
static var localized:=true
static var locale:="zh_CN"
static var current_scheme:=Scheme.NATO
static var domestic_aliases:=true
static var local_place_names:=false

# Keep the language of the designation separate from the alias convention.
# The UI accepts country and script variants reported by the host OS.
static func language(value:String)->String:
    var tag:=(OS.get_locale() if value in ["system",""] else value).replace("-","_").to_lower()
    var base:=tag.get_slice("_",0)
    if base=="zh":
        for subtag in tag.split("_"):
            if subtag in ["hant","tw","hk","mo"]:return "zh_TW"
        return "zh_CN"
    return base if base in LOCALES else "en"

static func configure(options:Dictionary)->void:
    localized=options.get("localized_names",true)
    local_place_names=options.get("local_place_names",false)
    domestic_aliases=options.get("domestic_aliases",true)
    locale=language(str(options.get("language","system")))
    preload("res://ui_language.gd").install(locale)
    current_scheme=clampi(int(options.get("naming",Scheme.NATO)),Scheme.OFF,Scheme.CHINA) as Scheme

# Manufacturer and series use distinct fields so an alias cannot repeat the
# type or displace a batch number. Only listed variants get a code name.
const BUILDERS:={
    "Northrop":["F-20","F-5A","F-5E"],
    "McDonnell Douglas":["F-15C","F-4E","FA-18A"],
    "Boeing":["B707-320B","B737-800","B737-200","B747-400","B-47E","B-52H"],
    "Airbus":["A320-214","A340-313","A380-841"],
    "Lockheed":["C-130H","F-104G","U-2S","SR-71A","F-117A"],
    "North American":["F-100D"],"Republic":["F-105D"],"Grumman":["F-14B"],
    "General Dynamics":["F-111F","F-16C"],"LTV":["A-7E"],"Douglas":["A-4E"],
    "Fairchild":["A-10A"],"Convair":["B-36J"],"Rockwell":["B-1B"],
    "Mikoyan":["MiG-21bis","MiG-23MLD","MiG-25PD","MiG-27K","MiG-29A","MiG-29M","MiG-31B","MiG-35S"],
    "Sukhoi":["Su-15TM","Su-17M4","Su-22M4","Su-27S"],
    "Tupolev":["Tu-144D","Tu-154","Tu-95MS","Tu-22K","Tu-22M3"],"Antonov":["An-22"],
    "Chengdu":["J-7G","J-10A"],"Nanchang":["J-12","Q-5A"],"Shenyang":["J-8I","J-8II-PC"],
    "Xi’an":["JH-7A","H-6K","H-6N"],"Harbin":["H-5","SH-5"],"AIDC":["F-CK-1A"],
    "Dassault":["Mirage-2000C","Mirage-2000-5"],"Mitsubishi":["F-2A"],
    "Hawker Siddeley":["Trident-1E"],"English Electric":["Lightning-F6"]
}
const MAKERS_ZH:={
    "Northrop":"诺斯罗普","McDonnell Douglas":"麦克唐纳-道格拉斯","Boeing":"波音","Airbus":"空中客车",
    "Lockheed":"洛克希德","North American":"北美航空","Republic":"共和","Grumman":"格鲁曼",
    "General Dynamics":"通用动力","LTV":"LTV","Douglas":"道格拉斯","Fairchild":"费尔柴尔德",
    "Convair":"康维尔","Rockwell":"罗克韦尔","Mikoyan":"米高扬","Sukhoi":"苏霍伊","Tupolev":"图波列夫",
    "Antonov":"安东诺夫","Chengdu":"成都飞机工业","Nanchang":"南昌飞机制造厂","Shenyang":"沈阳飞机工业",
    "Xi’an":"西安飞机工业","Harbin":"哈尔滨飞机工业","AIDC":"汉翔","Dassault":"达索",
    "Mitsubishi":"三菱","Hawker Siddeley":"霍克·西德利","English Electric":"英国电气"
}
const SERIES_ZH:={"MiG":"米格","Su":"苏","Tu":"图","An":"安","J":"歼","Q":"强","H":"轰","SH":"水轰","JH":"歼轰"}
const MODELS:={"An-22":"An-22A","Tu-154":"Tu-154M","MiG-29A":"MiG-29A 9.12","MiG-29M":"MiG-29M 9.15","FA-18A":"F/A-18A",
    "Mirage-2000C":"Mirage 2000C","Mirage-2000-5":"Mirage 2000-5","Trident-1E":"Trident 1E","Lightning-F6":"Lightning F.6"}
const MODELS_ZH:={"An-22":"安-22A","MiG-29A":"米格-29 9.12","MiG-29M":"米格-29M 9.15","Mirage-2000C":"幻影 2000C",
    "Mirage-2000-5":"幻影 2000-5","Trident-1E":"三叉戟 1E","Lightning-F6":"闪电 F.6"}
const BATCH:={"Mirage-2000-5":"EI 2046","Trident-1E":"No. 256","J-12":"Revised Prototype","B737-200":"Advanced","F-16C":"Block 50","Mirage-2000C":"RDI"}
const NAMES:={
    Scheme.NATO:{"An-22":"Cock","F-20":"Tigershark","MiG-29A":"Fulcrum-A","MiG-29M":"Fulcrum-E","F-5A":"Freedom Fighter","F-5E":"Tiger II","F-15C":"Eagle",
        "J-7G":"Fishcan","J-8I":"Finback","J-10A":"Firebird","C-130H":"Hercules","F-100D":"Super Sabre","F-104G":"Starfighter","F-105D":"Thunderchief",
        "F-111F":"Aardvark","F-14B":"Tomcat","F-4E":"Phantom II","FA-18A":"Hornet","A-7E":"Corsair II","A-4E":"Skyhawk",
        "A-10A":"Thunderbolt II","B-36J":"Peacemaker","B-47E":"Stratojet","B-52H":"Stratofortress","B-1B":"Lancer","U-2S":"Dragon Lady",
        "SR-71A":"Blackbird","F-117A":"Nighthawk","MiG-21bis":"Fishbed","Su-15TM":"Flagon-F","Su-27S":"Flanker",
        "MiG-23MLD":"Flogger","MiG-25PD":"Foxbat","MiG-31B":"Foxhound","MiG-27K":"Flogger-J","MiG-35S":"Fulcrum-F",
        "Su-17M4":"Fitter-K","Su-22M4":"Fitter-K","Tu-95MS":"Bear","Tu-22K":"Blinder","Tu-22M3":"Backfire",
        "F-CK-1A":"Ching-kuo","J-8II-PC":"Peace Pearl","Q-5A":"Fantan","JH-7A":"Flounder","H-5":"Beagle","H-6K":"Badger","H-6N":"Badger",
        "R-27R":"AA-10 Alamo","R-27T":"AA-10 Alamo","R-73":"AA-11 Archer","R-60M":"AA-8 Aphid",
        "TC-1":"Sky Sword I","TC-2":"Sky Sword II","AIM-9P4":"Sidewinder","AIM-9B":"Sidewinder","R-3S":"Atoll","PL-2":"霹雳-2","PL-2B":"霹雳二乙","PL-5E":"霹雳-5E","PL-8":"霹雳-8","PL-12":"霹雳-12","AIM-9L":"Sidewinder","AIM-9M":"Sidewinder","AIM-9X":"Sidewinder","AIM-7M":"Sparrow","AIM-7F":"Sparrow","AIM-120":"AMRAAM","AIM-120A":"AMRAAM","AIM-120B":"AMRAAM","AIM-120C-5":"AMRAAM"},
    Scheme.WARSAW:{"An-22":"Антей","MiG-29A":"Изделие 9.12","MiG-29M":"Изделие 9.15","R-27R":"Р-27Р","R-27T":"Р-27Т","R-73":"Р-73","R-60M":"Р-60М"},
    Scheme.CHINA:{"TC-1":"天剑一型","TC-2":"天剑二型","PL-2":"霹雳-2","PL-2B":"霹雳二乙","PL-5E":"霹雳-5E","PL-8":"霹雳-8","PL-12":"霹雳-12","J-10A":"猛龙","F-CK-1A":"经国号",
        "JH-7A":"飞豹","J-8II-PC":"和平典范","F-20":"虎鲨","F-5A":"自由战士","F-5E":"虎 II","F-15C":"鹰"}
}
const ZH:={
    "Антей":"安泰","Cock":"雄鸡",
    "Tigershark":"虎鲨","Fulcrum-A":"支点-A","Fulcrum-E":"支点-E","Fulcrum-F":"支点-F","Freedom Fighter":"自由战士","Tiger II":"虎 II",
    "Eagle":"鹰","Fishcan":"鱼罐","Finback":"长须鲸","Firebird":"火鸟","Изделие 9.12":"产品 9.12","Изделие 9.15":"产品 9.15",
    "Hercules":"大力神","Super Sabre":"超级佩刀","Starfighter":"星式战斗机","Thunderchief":"雷公","Aardvark":"土豚",
    "Tomcat":"雄猫","Phantom II":"鬼怪 II","Hornet":"大黄蜂","Corsair II":"海盗 II","Skyhawk":"天鹰","Thunderbolt II":"雷电 II",
    "Peacemaker":"和平缔造者","Stratojet":"同温层喷气机","Stratofortress":"同温层堡垒","Lancer":"枪骑兵","Dragon Lady":"蛟龙夫人",
    "Blackbird":"黑鸟","Nighthawk":"夜鹰","Fishbed":"鱼窝","Flagon":"酒壶","Flagon-F":"酒壶-F","Flanker":"侧卫","Flogger":"鞭挞者",
    "Flogger-J":"鞭挞者-J","Foxbat":"狐蝠","Foxhound":"猎狐犬","Fitter-K":"装配匠-K","Bear":"熊","Blinder":"眼罩","Backfire":"逆火",
    "Ching-kuo":"经国号","Sky Sword I":"天剑一型","Sky Sword II":"天剑二型","Peace Pearl":"和平典范","Fantan":"番摊","Flounder":"比目鱼","Beagle":"小猎犬","Badger":"獾",
    "AA-10 Alamo":"AA-10 阿拉莫","AA-11 Archer":"AA-11 射手","AA-8 Aphid":"AA-8 蚜虫",
    "Sidewinder":"响尾蛇","Atoll":"环礁","Sparrow":"麻雀","Revised Prototype":"改进原型机","Advanced":"先进型","No. 256":"256 号机",
    "Р-27Р":"R-27R","Р-27Т":"R-27T","Р-73":"R-73","Р-60М":"R-60M"
}
const LOCAL:={
    "ja":{"Northrop":"ノースロップ","Boeing":"ボーイング","Airbus":"エアバス","Mikoyan":"ミコヤン","Chengdu":"成都飛機工業",
        "Nanchang":"南昌飛機製造廠","McDonnell Douglas":"マクドネル・ダグラス","Mitsubishi":"三菱","Tupolev":"ツポレフ",
        "Shenyang":"瀋陽飛機工業","Hawker Siddeley":"ホーカー・シドレー","AIDC":"漢翔","No. 256":"256号機",
        "Trident 1E":"トライデント 1E","Finback":"フィンバック","Stratofortress":"ストラトフォートレス","Ching-kuo":"経国号",
        "Tigershark":"タイガーシャーク","Fulcrum-A":"フルクラム-A","Freedom Fighter":"フリーダムファイター","Eagle":"イーグル",
        "Fishcan":"フィッシュキャン","Firebird":"ファイアバード","Revised Prototype":"改良試作機","Sidewinder":"サイドワインダー","Sparrow":"スパロー"},
    "ko":{"Northrop":"노스럽","Boeing":"보잉","Airbus":"에어버스","Mikoyan":"미코얀","Chengdu":"청두","Nanchang":"난창",
        "McDonnell Douglas":"맥도널 더글러스","Tupolev":"투폴레프","Tigershark":"타이거샤크","Fulcrum-A":"펄크럼-A",
        "Shenyang":"선양","Hawker Siddeley":"호커 시들리","No. 256":"256호기","Trident 1E":"트라이던트 1E",
        "Finback":"핀백","Stratofortress":"스트래토포트리스","Ching-kuo":"징궈","Sidewinder":"사이드와인더","Sparrow":"스패로",
        "Freedom Fighter":"프리덤 파이터","Eagle":"이글","Fishcan":"피시캔","Firebird":"파이어버드","Revised Prototype":"개량 시제기"},
    "ru":{"Su-15TM":"Су-15ТМ","Antonov":"Антонов","An-22A":"Ан-22А","Northrop":"Нортроп","Boeing":"Боинг","Airbus":"Эйрбас","Mikoyan":"Микоян","Chengdu":"Чэнду","Nanchang":"Наньчан",
        "McDonnell Douglas":"Макдоннелл Дуглас","Tupolev":"Туполев","Sukhoi":"Сухой","Tigershark":"Тайгершарк","Eagle":"Игл",
        "Shenyang":"Шэньян","Hawker Siddeley":"Хокер Сиддли","No. 256":"борт № 256","Trident 1E":"Трайдент 1E",
        "Stratofortress":"Стратофортресс","Ching-kuo":"Цзинго","Sidewinder":"Сайдвиндер","Sparrow":"Спэрроу",
        "Firebird":"Жар-птица","Freedom Fighter":"Фридом Файтер","Revised Prototype":"Доработанный прототип"},
    "de":{"No. 256":"Nr. 256","Firebird":"Feuervogel","Revised Prototype":"Überarbeiteter Prototyp"},"fr":{"No. 256":"n° 256","Firebird":"Oiseau de feu","Revised Prototype":"Prototype modifié"},"es":{"No. 256":"n.º 256","Firebird":"Pájaro de fuego","Revised Prototype":"Prototipo modificado"}
}
# Only the characters used in this catalogue. Keep Taiwan-specific names intact.
const TRADITIONAL:="诺罗麦纳达苏图扬飞业厂阳滨汉翔东维尔克洛歼强轰电闪进机优号国鹰鲨战点鱼龙鸟经云响环蚜雳罐猫黄盗枪骑侧卫挞猎装摊獾产层喷气垒级舰涡订贝长须鲸车温制费韦鲁动"
const HANT:="諾羅麥納達蘇圖揚飛業廠陽濱漢翔東維爾克洛殲強轟電閃進機優號國鷹鯊戰點魚龍鳥經雲響環蚜靂罐貓黃盜槍騎側衛撻獵裝攤獾產層噴氣壘級艦渦訂貝長鬚鯨車溫製費韋魯動"
const NICKNAMES:={"Su-15TM":"苏15 蘇15 苏-15TM 蘇-15TM 苏霍伊 红16 紅16 酒壶 酒壺 细嘴瓶 Су-15ТМ Т-58ТМ Flagon-F Red 16 Sukhoï",
    "An-22":"安泰 安22 安-22A Ан-22А Антей UR-09307 UR09307 Antonov Airlines Antei AV-90 NK-12MA","MICA EM":"米卡 云母 雲母 RF 雷达 雷達 主动雷达","MICA IR":"米卡 云母 雲母 红外 紅外 成像","Magic 2":"魔术 魔術 魔法 R550 Magic II","Mirage-2000-5":"幻象 2000-5EI 幻影 2046 达索 達梭 2000-5 EI","Lightning-F6":"英国电气 英國電氣 閃電 F6 XR728 布伦廷索普 RAF", "B-52H":"同温层堡垒 同溫層堡壘 B52 60-0024 60 024 Barksdale", "H-6N":"轰六 轰6N 轰-6N 轟六 轟-6N 西安 55334 受油管","J-8I":"歼八 歼8A 殲八 歼8Ⅰ","Trident-1E":"HS121 HS.121 三叉戟 256","J-7G":"歼七 歼七G 殲七","J-12":"歼十二 殲十二","J-10A":"歼十 殲十 J10 J-10 猛龙 猛龍 Firebird 成都 猛龍 Vigorous Dragon","F-15C":"F15 麦道",
    "B737-800":"波音 七三七 738 B738","MiG-29A":"米格29A 米格二十九 МиГ-29А 9-12","MiG-29M":"米格29M МиГ-29М 9-15","F-CK-1A":"IDF 經國號 经国号 汉翔 漢翔 1435","TC-1":"TC-I 天剑一型 天劍一型","TC-2":"TC-II 天剑二型 天劍二型"}
static var builders:Dictionary={}
static var terms:Dictionary={}

static func _builder(id:String)->String:
    if builders.is_empty():
        for key in BUILDERS:
            for model in BUILDERS[key]:builders[model]=key
    return builders.get(id,"")

static func _translate(source:String,lang:String)->String:
    if lang.begins_with("zh"):
        var value:String=MAKERS_ZH.get(source,ZH.get(source,source))
        if lang!="zh_TW":return value
        if value=="空中客车":return "空中巴士"
        if value=="雄鸡":return "雄雞"
        if value=="酒壶-F":return "酒壺-F"
        if value=="沈阳飞机工业":return "瀋陽飛機工業"
        var result:=""
        for ch in value:
            var i:=TRADITIONAL.find(ch)
            result+=HANT[i] if i>=0 else ch
        return result
    return LOCAL.get(lang,{}).get(source,source)

# Marks with a documented public-domain source, see icons/makers/NOTICE.txt.
# Every other builder keeps its written name until a usable file is found.
const MARKS:={"Northrop":"northrop.png","McDonnell Douglas":"mcdonnell-douglas.svg","Boeing":"boeing.svg",
    "Airbus":"airbus.svg","Dassault":"dassault.svg","Sukhoi":"sukhoi.svg","Antonov":"antonov.svg",
    "Grumman":"grumman.svg"}

static func maker_mark(id:String)->Texture2D:
    var file:String=MARKS.get(_builder(id),"")
    return load("res://icons/makers/"+file) if not file.is_empty() else null

static func maker(id:String)->String:
    var source:=_builder(id)
    return _translate(source,locale) if localized else source

static func _designation(id:String,lang:String)->String:
    var raw:String=MODELS.get(id,id)
    var prefix:=raw.get_slice("-",0)
    if lang.begins_with("zh"):
        if id in MODELS_ZH:raw=MODELS_ZH[id]
        elif prefix in SERIES_ZH:raw=SERIES_ZH[prefix]+raw.substr(prefix.length())
        return _translate(raw,lang)
    if LOCAL.get(lang,{}).has(raw):return _translate(raw,lang)
    if lang=="ru":
        var translated:String={"MiG":"МиГ","Tu":"Ту","Su":"Су","An":"Ан"}.get(prefix,prefix)
        if translated!=prefix:return translated+raw.substr(prefix.length()).replace("29A","29А").replace("29M","29М")
    return raw

static func short_name(id:String)->String:
    return _designation(id,locale if localized else "en")

static func _origin(id:String)->int:
    var builder:=_builder(id)
    if builder in ["Chengdu","Shenyang","Nanchang","Xi’an","Harbin","AIDC"] or id.begins_with("PL-"):return Scheme.CHINA
    if builder in ["Mikoyan","Tupolev","Sukhoi","Antonov"] or id.begins_with("R-"):return Scheme.WARSAW
    return Scheme.NATO

static func alias(id:String,scheme:int=current_scheme)->String:
    # Other schemes are explicit overrides. The domestic exception applies
    # only to aircraft, never to stores or an unrelated foreign type.
    if scheme==Scheme.ORIGIN:scheme=_origin(id)
    elif scheme==Scheme.NATO and domestic_aliases and not _builder(id).is_empty():
        if locale.begins_with("zh") and _origin(id)==Scheme.CHINA:scheme=Scheme.CHINA
        elif locale=="ru" and _origin(id)==Scheme.WARSAW:scheme=Scheme.WARSAW
    var source:String=NAMES.get(scheme,{}).get(id,"")
    if source.is_empty():return ""
    var text:=_translate(source,locale) if localized else source
    if text==id or (scheme==Scheme.WARSAW and id in ["MiG-29A","MiG-29M"]):return ""
    return text

static func title(id:String,scheme:int=current_scheme)->String:
    var extra:=alias(id,scheme)
    return short_name(id)+(" "+extra if not extra.is_empty() else "")

static func full_name(id:String,fallback:="")->String:
    var builder:=maker(id)
    if builder.is_empty():return fallback if not fallback.is_empty() else title(id)
    var model:=title(id)
    if id in BATCH:model+=" "+_translate(BATCH[id],locale if localized else "en")
    if builder in ["Boeing","波音","ボーイング","보잉","Боинг"] and id.begins_with("B7"):model=model.trim_prefix("B")
    return builder+" "+model

static func engine_name(id:String)->String:
    if id=="R13-300":
        if localized:return {"zh_CN":"图曼斯基 R-13-300","zh_TW":"圖曼斯基 R-13-300","ru":"Р13-300"}.get(locale,"Tumansky R-13-300")
        return "Tumansky R-13-300"
    if id=="NK12MA":
        if localized:return {"zh_CN":"库兹涅佐夫 NK-12MA","zh_TW":"庫茲涅佐夫 NK-12MA","ru":"Кузнецов НК-12МА"}.get(locale,"Kuznetsov NK-12MA")
        return "Kuznetsov NK-12MA"
    var english:String={"M53P2":"SNECMA M53-P2","Avon301R":"Rolls-Royce Avon 301R","AL31FN":"AL-31FN","Spey511-5":"Rolls-Royce Spey 511-5 (RB.163-25)"}.get(id,id)
    if not localized or not locale.begins_with("zh"):return english
    var chinese:String={"M53P2":"斯奈克玛 M53-P2","Avon301R":"罗尔斯·罗伊斯 埃文 301R","WP13F":"涡喷-13F","WP6B":"涡喷-6B","WP7B":"涡喷-7 系列（WP7B）",
        "Spey511-5":"罗尔斯·罗伊斯 斯贝 511-5（RB.163-25）"}.get(id,english)
    return _translate(chinese,locale)

static func fit_names(_aircraft:String,names:Array)->Array:
    # Keep trial evidence in the handbook, not in preset names (U1249).
    return names.duplicate()

static func store_basis(aircraft:String,code:int)->String:
    var fit:Dictionary=TEST_FITS.get(aircraft,{})
    if code in fit.get("tried",[]):return "试射过同系列弹"
    return "按年代推断" if code in fit.get("inferred",[]) else ""

static func store_title(code:int,compact:=false)->String:
    if code<0 or code>=STORES.size():return "—"
    if code in [35,39,40] and locale in ["zh_CN","zh_TW"]:
        var local:Dictionary={35:"米卡雷达型",39:"米卡红外型",40:"魔术二型"} if locale=="zh_CN" else {35:"雲母雷達型",39:"雲母紅外型",40:"魔法二型"}
        return STORES[code] if compact else STORES[code]+" "+local[code]
    if code==36:
        return "Red Top" if compact else "Red Top "+{"zh_CN":"训练展示件","zh_TW":"訓練展示件"}.get(locale,"(training display)")
    if code in TANK_TYPES:
        var capacity:=str(STORES[code]).trim_suffix(" 副油箱")
        var suffix:String={"zh_CN":"副油箱","zh_TW":"副油箱","ja":"増槽","ko":"보조 연료 탱크","ru":"ПТБ","de":"Zusatztank","fr":"réservoir","es":"depósito"}.get(locale,"tank")
        var tank:=capacity+" "+suffix
        return tank if compact else short_name(TANK_TYPES[code])+" "+tank
    return title(STORES[code])

static func station_label(slot:Variant)->String:
    return str(slot) if slot is String else "%02d"%int(slot)

static func station_list(slots:Array)->String:
    # Compact only contiguous station numbers. A centre adapter or a gap
    # between groups must never look like an available rail.
    var labels:=PackedStringArray()
    var i:=0
    while i<slots.size():
        var last:=i
        if slots[i] is int:
            while last+1<slots.size() and slots[last+1] is int and slots[last+1]==slots[last]+1:last+=1
        if last-i>=2:
            labels.append(station_label(slots[i])+"–"+station_label(slots[last]))
            i=last+1
        else:
            labels.append(station_label(slots[i]))
            i+=1
    return " · ".join(labels)

static func keywords(id:String)->String:
    if terms.has(id):return terms[id]
    var values:=[id,NICKNAMES.get(id,"")]
    for lang in LOCALES.slice(1):
        values.append(_designation(id,lang))
        values.append(_translate(_builder(id),lang))
        for scheme in NAMES:
            if id in NAMES[scheme]:values.append(_translate(NAMES[scheme][id],lang))
    var unique:={}
    for value in values:
        if not value.is_empty():unique[value]=true
    terms[id]=" ".join(unique.keys())
    return terms[id]
