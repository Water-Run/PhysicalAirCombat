# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const N=preload("res://designations.gd")
const DIR=preload("res://directory.gd")
var failed:=false

func check(condition:bool,detail:String)->void:
    if not condition:
        failed=true
        push_error(detail)

func _initialize()->void:
    var old:={"language":"zh-CN","localized_names":true,"naming":2}
    var original:=old.duplicate(true)
    N.configure(old)
    check(original==old,"configuration changed while resolving names")
    check(N.language("zh-Hant-HK")=="zh_TW" and N.language("zh_Hans_CN")=="zh_CN","host language tags")
    check(N.title("MiG-29A")=="米格-29 9.12 支点-A","MiG series and NATO code")
    check(N.title("MiG-29M")=="米格-29M 9.15 支点-E","different variant")
    check(N.title("J-10A")=="歼-10A 猛龙","domestic default")
    check(N.title("J-7G")=="歼-7G" and N.title("J-12")=="歼-12","no redundant native alias")
    check(N.full_name("B737-800")=="波音 737-800","airliner prefix")
    check(N.title("F-5A")=="F-5A 自由战士","international nickname")
    check(N.title("MiG-29A",0)=="米格-29 9.12","disabled nickname")
    check(N.STORES[35]=="MICA EM" and N.STORES[39]=="MICA IR" and N.STORES[36]=="Red Top" and N.store_title(36).contains("训练"),"display fits append to old ids")
    check(N.store_title(10)=="AIM-9B 响尾蛇" and N.STORES[10]=="AIM-9B","stable store index")
    check(N.title("UNKNOWN")=="UNKNOWN","missing name")
    check(N.station_list([1,2,3,4,5,6,7,8])=="01–08","eight contiguous rails")
    check(N.station_list([1,2,5,6,7,"中线"])=="01 · 02 · 05–07 · 中线","station gap merged")
    old.domestic_aliases=false
    N.configure(old)
    check(N.title("J-10A")=="歼-10A 火鸟" and N.title("J-7G")=="歼-7G 鱼罐","full NATO")
    check(N.title("J-10A",4)=="歼-10A 猛龙","independent China scheme")
    old.language="zh_TW"
    N.configure(old)
    check(N.title("MiG-29A")=="米格-29 9.12 支點-A" and N.title("J-10A")=="殲-10A 火鳥","traditional Chinese")
    check(N.TRADITIONAL.length()==N.HANT.length() and N.full_name("A340-313")=="空中巴士 A340-313","traditional manufacturer")
    check(N.full_name("J-12").contains("製造廠") and N.full_name("B-52H").ends_with("同溫層堡壘"),"traditional variants")
    old.localized_names=false
    N.configure(old)
    check(N.full_name("F-5A")=="Northrop F-5A Freedom Fighter","original form")
    check(N.full_name("MiG-29A")=="Mikoyan MiG-29A 9.12 Fulcrum-A","batch in original")
    for key in ["MiG-29A","米格29","9.12","支点-A","Fulcrum","МиГ-29А"]:
        check(DIR.score(["air/MiG-29A","机体",N.full_name("MiG-29A"),N.keywords("MiG-29A")],key)>0,"multilingual key "+key)
    for key in ["火鸟","猛龙","Firebird","歼十","殲10A"]:
        check(DIR.score(["air/J-10A","机体",N.full_name("J-10A"),N.keywords("J-10A")],key)>0,"domestic name "+key)
    const STOCK=preload("res://aircraft_inventory.gd")
    var sample:={"engines":[{"id":"test"}],"player":true}
    check(STOCK.visible("example",sample,true,true,true) and STOCK.selectable(sample,true,true,true),"valid dynamic registration")
    for flags in [[false,true,true],[true,false,true],[true,true,false]]:
        check(not STOCK.visible("example",sample,flags[0],flags[1],flags[2]),"incomplete exterior accepted")
        check(not STOCK.selectable(sample,flags[0],flags[1],flags[2]),"pilot unavailable without all inputs")
    check(not STOCK.visible("F-5E",sample,true,true,true),"legacy id allowed")
    sample.player=false
    check(not STOCK.selectable(sample,true,true,true),"AI profile became player")
    var j10:=["air/J-10A","机体",N.full_name("J-10A"),N.keywords("J-10A"),N.keywords("J-10A")]
    var j12:=["air/J-12","机体",N.full_name("J-12"),N.keywords("J-12"),N.keywords("J-12")]
    check(DIR.score(j10,"歼十")>DIR.score(j12,"歼十"),"short alias outranked by prefix")
    for lang in N.LOCALES:
        N.configure({"language":lang,"naming":2})
        for pair in [["MiG-29A","mig29",18],["J-10A","j10",24],["J-8I","j8",27],["F-CK-1A","idf",28]]:
            if pair[2]>=N.STORES.size():continue
            var id:String=pair[0]
            var air:=["air/"+id,"机体",N.full_name(id),N.keywords(id)+" 飞机 历史 内构",N.keywords(id)]
            var tank:=["load/"+str(pair[2]),"挂载",N.store_title(pair[2]),"图鉴 "+id+" 副油箱",N.keywords(N.STORES[pair[2]])]
            check(DIR.score(air,pair[1])>DIR.score(tank,pair[1]),"tank outranked "+id+" in "+lang)
    var translations:={"zh_CN":"猛龙","zh_TW":"猛龍","en":"Firebird","fr":"Oiseau de feu","de":"Feuervogel",
        "ja":"ファイアバード","ko":"파이어버드","ru":"Жар-птица","es":"Pájaro de fuego"}
    for lang in translations:
        N.configure({"language":lang,"naming":2})
        check(N.title("J-10A").ends_with(translations[lang]),"J-10A language "+lang)
    var codes:=["J-8I","F-CK-1A","J-10A","F-20","MiG-29A","F-15C","J-7G","J-12","B737-800","F-5A","A340-313","FA-18A"]
    for lang in N.LOCALES:
        for mode in N.OPTIONS.size():
            N.configure({"language":lang,"naming":mode})
            var titles:=codes.map(N.title)
            for i in codes.size():
                check(not titles[i].is_empty() and titles.count(titles[i])==1,"ambiguous "+lang+" "+codes[i])
                check(N.full_name(codes[i]).contains(titles[i]) or codes[i]=="B737-800","missing title "+lang+" "+codes[i])
    print("Names verified ",N.LOCALES.size()," languages including system, ",N.OPTIONS.size()," alias schemes")
    quit(1 if failed else 0)
