# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Documentary sources, separate from the photo ledger and the simulation tables.
## Only explicit reader actions open these URLs.
const SOURCES:={
    "F-20": [
        ["AFLCMC · F-20", "https://www.aflcmc.af.mil/NEWS/Article/3142483/this-week-in-aflcmc-history-august-29-september-4-2022/"],
        ["SAE · APG-67 (1984)", "https://saemobilus.sae.org/papers/apg-67-multimode-radar-development-program-841453"]],
    "MiG-29A": [
        ["USAF Museum · MiG-29A", "https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/197174/mikoyan-gurevich-mig-29a/"],
        ["Bundeswehr · MiG-29", "https://www.bundeswehr.de/de/meldungen/armee-der-einheit/mig-29-russische-jaeger-gesamtdeutscher-himmel-2961952"]],
    "F-15C": [
        ["USAF · F-15", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104501/f-15-eagle/level/f-15-eagle/"],
        ["USAF · APG-63", "https://www.ang.af.mil/Media/Article-Display/Article/436008/air-guard-rolls-out-new-radar-for-f-15/"]],
    "J-7G": [
        ["歼七系列 · 军械系统", "https://k.sina.com.cn/article_7233345911_1af24197700100i13f.html"],
        ["歼‑7G · 2004 年构型", "https://mil.news.sina.com.cn/2004-10-30/1207238673.html"],
        ["中国军网 · 歼-7E", "https://www.81.cn/kj_208559/9876715.html?big=fan"],
        ["中国航空报 · 歼-7G", "https://news.sohu.com/20041201/n223273267.shtml"]],
    "J-8I": [
        ["中国航空报 · 歼-8I", "https://www.thepaper.cn/newsDetail_forward_26951948"],
        ["人民网 · 歼-8", "https://military.people.com.cn/n/2014/0623/c1011-25184596.html"]],
    "J-10A": [
        ["国防部 · 歼-10", "https://www.mod.gov.cn/gfbw/gfjy_index/4861902.html"],
        ["Коммерсантъ · АЛ-31ФН", "https://www.kommersant.ru/doc/833115"]],
    "J-12": [
        ["南京航空航天大学 · 歼-12", "https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm"],
        ["辽宁省国防动员办公室 · 歼-12", "https://rfb.ln.gov.cn/rfb/rfzs/AC91BF8A429446108B4FB9593A0204CC/index.shtml"]],
    "F-5A": [
        ["USAF Museum · YF-5A", "https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196074/northrop-yf-5a-freedom-fighter/"],
        ["AFLCMC · F-5E", "https://www.aflcmc.af.mil/NEWS/Article-Display/Article/3476495/this-week-in-aflcmc-history-july-31-august-4-2023/"]],
    "F-CK-1A": [
        ["NCSIST · 天劍二型 TC‑2", "https://www.ncsist.org.tw/csistdup/products/product.aspx?catalog=8&product_Id=88"],
        ["東森新聞 · TC‑2C", "https://news.ebc.net.tw/news/living/414045"],
        ["AIDC · IDF", "https://www.aidc.com.tw/tw/news20190529.asp"],
        ["空軍 · IDF", "https://air.mnd.gov.tw/TW/Weapon/Weapon_Detail.aspx?CID=55&ID=89"]],
    "H-6N": [
        ["新华社 · 2019", "https://www.xinhuanet.com/politics/2019-10/01/c_1125063356.htm"],
        ["中国军网 · 轰-6", "https://www.81.cn/zt/2025nzt/fhzjhsshhp/ybfz_251632/kztd_251636/16407668.html"]],
    "B737-800": [
        ["Boeing · 737-800 (1997)", "https://boeing.mediaroom.com/1997-07-31-Longest-Boeing-737-Makes-First-Flight"],
        ["Boeing · 737-800 (1998)", "https://boeing.mediaroom.com/1998-04-23-First-Boeing-Next-Generation-737-800-Goes-To-Hapag-Lloyd"]],
    "B-52H": [
        ["USAF · B-52H", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104465/b-52-stratofortress/b-52h-stratofortress/"],
        ["AFLCMC · B-52", "https://www.aflcmc.af.mil/News/Article-Display/Article/2090666/history-in-two-new-power-for-an-old-soldierre-engining-the-b-52-stratofortress/"]],
    "Lightning-F6": [
        ["RAF Museum · Lightning F.6", "https://www.rafmuseum.org.uk/london/exhibition-items/british-aircraft-corporation-lightning-f6/"],
        ["BAE Systems · Lightning", "https://www.baesystems.com/heritage/page/english-electric-lightning"]],
    "Trident-1E": [
        ["BAE Systems · Trident", "https://heritage.baesystems.com/page/hawker-siddeley-hs121-trident"],
        ["人民网 · 256", "https://dangshi.people.com.cn/n/2014/0225/c85037-24456924.html"]],
    "Tu-154": [
        ["Ростех · Ту-154", "https://www.rostec.ru/media/news/tu-154-sovershil-posledniy-passazhirskiy-polet-v-rossii/"],
        ["ТАСС · RA-85684", "https://tass.ru/info/6766495"]],
    "Su-15TM": [
        ["Союз авиапроизводителей · Су‑15‑98М", "https://www.aviationunion.ru/media/news/21063/"],
        ["16 VA · R‑98MR / R‑98MT", "https://www.16va.be/page_taran_r98.html"],
        ["Kyiv · Су-15ТМ", "https://aviamuseum.com.ua/ua/exposition/exposition/kb-suhogo/152-su-15tm"],
        ["Museum Fund of Ukraine", "https://museum.mincult.gov.ua/en/collections/litak-su-15tm"]],
    "Mirage-2000-5": [
        ["空軍 · M2000-5", "https://air.mnd.gov.tw/TW/Weapon/Weapon_Detail.aspx?CID=55&ID=7"],
        ["Safran · Mirage 2000", "https://www.safran-group.com/fr/actualite/il-45-ans-premier-vol-du-mirage-2000-equipe-du-moteur-m53-2-2023-03-10"]],
    "A340-313": [
        ["EASA · A340-313", "https://www.easa.europa.eu/en/downloads/19823/en#page=26"],
        ["CFM · Lufthansa", "https://www.cfmaeroengines.com/press-articles/lufthansa-cfm56-5c-engine-achieves-100000-flight-hours"]],
    "An-22": [
        ["Antonov · AN-22", "https://www.antonov.com/history/an-22"],
        ["Antonov Airlines · pp. 12–13", "https://www.antonov.com/en/file/V5hQc2hGrJGRs#page=7"]],
    "engine-F404-GE-100": [
        ["GE Aerospace · F404", "https://www.geaerospace.com/military-defense/engines/f404"],
        ["AFLCMC · F-20", "https://www.aflcmc.af.mil/NEWS/Article/3142483/this-week-in-aflcmc-history-august-29-september-4-2022/"]],
    "engine-RD-33": [
        ["VHÚ Praha · RD-33", "https://www.vhu.cz/exhibit/letecky-motor-klimov-rd-33/"]],
    "engine-F100-PW-220": [
        ["USAF Museum · F100-PW-220", "https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196437/USAFmuseum/pratt-whitney-f100-pw-220/"]],
    "engine-CFM56-7B26": [
        ["CFM · CFM56-7", "https://www.cfmaeroengines.com/press-articles/cfm56-7-jointly-certified-by-faa-and-dgac"]],
    "engine-CFM56-5C4": [
        ["EASA · CFM56-5C", "https://www.easa.europa.eu/en/downloads/7797/en#page=11"],
        ["CFM · Lufthansa", "https://www.cfmaeroengines.com/press-articles/lufthansa-cfm56-5c-engine-achieves-100000-flight-hours"]],
    "engine-TF33-P-3": [
        ["Tinker AFB · TF33", "https://www.tinker.af.mil/News/Article-Display/Article/845791/tf33-still-powering-aircraft-after-54-years/"],
        ["Pratt & Whitney · TF33", "https://www.rtx.com/prattwhitney/products/military-engines/tf33"]],
    "engine-Spey511-5": [
        ["BAE Systems · Trident", "https://heritage.baesystems.com/page/hawker-siddeley-hs121-trident"]],
    "engine-D30KU154-II": [
        ["ОДК · Д-30КУ-154", "https://www.uecrus.com/about/structure/ao-odk-aviadvigatel/history/1953-1982/"],
        ["ОДК · 1981–1996", "https://www.uecrus.com/about/structure/pao-odk-saturn/history/1981-1996/"]],
    "engine-D30KP2": [
        ["Пермские моторы · Д-30", "https://perm-motors.ru/production/archive/gas_turbine/d30kp/?video=1"],
        ["ОДК · 1981–1996", "https://www.uecrus.com/about/structure/pao-odk-saturn/history/1981-1996/"]],
    "engine-J85-GE-13": [
        ["GE Aerospace · J85", "https://www.geaerospace.com/news/articles/100-year-anniversary-product-technology/long-live-j85-ges-little-tough-guy"]],
    "engine-Avon301R": [
        ["RAF Museum · Lightning", "https://www.rafmuseum.org.uk/documents/podcasts/transcripts/lightning_transcript.pdf#page=3"]],
    "engine-M53P2": [
        ["Safran · M53", "https://www.safran-group.com/fr/actualite/il-45-ans-premier-vol-du-mirage-2000-equipe-du-moteur-m53-2-2023-03-10"],
        ["3AF · M53", "https://www.3af.fr/global/gene/link.php?doc_link=%2Fdocs%2Fcomaero_06.lasserre_moteurs.pdf&fg=1#page=104"]],
    "engine-NK12MA": [
        ["NK-12MA", "https://uvauga-dvig.narod.ru/nk-12MA.pdf"],
        ["Antonov · AN-22", "https://www.antonov.com/history/an-22"]],
    "engine-R13-300": [
        ["Р-13-300", "https://www.k204.ru/books/vrd/wiki2/PDF/TMKB.pdf#page=8"],
        ["Kyiv · Су-15ТМ", "https://aviamuseum.com.ua/ua/exposition/exposition/kb-suhogo/152-su-15tm"]],
    "engine-WP7B": [
        ["南京航空航天大学 · WP7", "https://njhkhtg.nuaa.edu.cn/2023/0805/c18251a316773/page.htm"],
        ["人民网 · 歼-8", "https://military.people.com.cn/n/2014/0623/c1011-25184596.html"]],
    "engine-WP13F": [
        ["歼-7E / G · WP-13F", "https://news.sohu.com/20041215/n223502035.shtml"]],
    "engine-WP6B": [
        ["南京航空航天大学 · 歼-12", "https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm"],
        ["WP-6", "https://www.mike1927.com/show/20210907/2485.html"]],
    "engine-AL31FN": [
        ["Коммерсантъ · АЛ-31ФН", "https://www.kommersant.ru/doc/833115"]],
    "engine-TFE1042-70": [
        ["AIDC · IDF", "https://www.aidc.com.tw/tw/news20190529.asp"],
        ["AIDC · TFE1042", "https://www.aidc.com.tw/tw/engine/tfe1042"]],
    "sensor-F-20": [
        ["SAE · 841453", "https://saemobilus.sae.org/papers/apg-67-multimode-radar-development-program-841453"],
        ["SAE · 861823", "https://saemobilus.sae.org/papers/testing-instrumentation-used-apg-67-multimode-radar-861823"]],
    "sensor-MiG-29A": [
        ["USAF Museum · MiG-29A", "https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/197174/mikoyan-gurevich-mig-29a/"],
        ["MiG-29 · 9.12", "https://server.3rd-wing.net/public/Spider_/MiG-29_petit_manuel.pdf#page=7"]],
    "sensor-F-15C": [
        ["USAF · APG-63", "https://www.ang.af.mil/Media/Article-Display/Article/436008/air-guard-rolls-out-new-radar-for-f-15/"],
        ["APG-63", "https://www.radartutorial.eu/19.kartei/08.airborne/en/karte030.en.html"]],
    "sensor-J-7G": [
        ["中国航空报 · 歼-7G", "https://news.sohu.com/20041201/n223273267.shtml"],
        ["J-7 / F-7", "https://capssindia.org/wp-content/uploads/2022/09/Vishal-Nigam-2.pdf#page=26"]],
    "sensor-J-8I": [
        ["中国航空报 · 歼-8I", "https://www.thepaper.cn/newsDetail_forward_26951948"]],
    "sensor-J-10A": [
        ["国防部 · 歼-10", "https://www.mod.gov.cn/gfbw/gfjy_index/4861902.html"]],
    "sensor-F-CK-1A": [
        ["AIDC · IDF", "https://www.aidc.com.tw/tw/news20190529.asp"]],
    "sensor-H-6N": [
        ["新华社 · 轰-6N", "https://www.xinhuanet.com/politics/2019-10/01/c_1125063356.htm"],
        ["55334 · 2024", "https://commons.wikimedia.org/wiki/File:PLA_H-6N_55334_2024-11-29.jpg"]],
    "sensor-Mirage-2000-5": [
        ["空軍 · M2000-5", "https://air.mnd.gov.tw/TW/Weapon/Weapon_Detail.aspx?CID=55&ID=7"]],
    "sensor-Su-15TM": [
        ["Museum Fund of Ukraine", "https://museum.mincult.gov.ua/en/collections/litak-su-15tm"]],
    "seat-F-20": [
        ["Stencel S-III-S", "https://ejectionsite.com/siiisseat.htm"],
        ["Dziennik Zbrojny · F-20", "https://dziennikzbrojny.pl/artykuly/art%2C6%2C26%2C7787%2Clotnictwo%2Csamoloty-po-1945-r%2Cnorthrop-f-20-tigershark"]],
    "seat-MiG-29A": [
        ["GAF T.O. 1F-MIG29-1", "https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf#page=111"],
        ["K-36DM", "https://www.ejectionsite.com/k36dmseat.htm"]],
    "seat-F-15C": [
        ["Robins AFB · F-15", "https://www.robins.af.mil/News/Article-Display/Article/378302/f-15-egress-shop-ensures-pilots-land-safely/"],
        ["TAC Attack · 1985", "https://www.acc.af.mil/Portals/92/Docs/ACC%20SAFETY/COMBAT%20EDGE/TAC85_02.pdf#page=7"]],
    "seat-F-CK-1A": [
        ["Martin-Baker · Mk12", "https://martin-baker.com/ejection-seats/mk12/"]],
    "seat-J-7G": [
        ["中国航空报 · 歼-7G", "https://news.sohu.com/20041201/n223273267.shtml"]],
    "seat-J-8I": [
        ["中国航空报 · 歼-8I", "https://www.thepaper.cn/newsDetail_forward_26951948"]],
    "seat-J-10A": [
        ["国防部 · 歼-10", "https://www.mod.gov.cn/gfbw/gfjy_index/4861902.html"]],
    "seat-J-12": [
        ["南京航空航天大学 · 歼-12", "https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm"]],
    "seat-B-52H": [
        ["USAF · B-52H", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104465/b-52-stratofortress/b-52h-stratofortress/"]],
    "seat-H-6N": [
        ["中国新闻网 · 轰-6K", "https://www.chinanews.com/mil/2016/03-03/7782012.shtml"]],
    "seat-Su-15TM": [
        ["Kyiv · Су-15ТМ", "https://aviamuseum.com.ua/ua/exposition/exposition/kb-suhogo/152-su-15tm"]],
    "seat-Mirage-2000-5": [
        ["Martin-Baker · Mk10", "https://martin-baker.com/ejection-seats/mk10/"]],
    "seat-Lightning-F6": [
        ["Martin-Baker · Mk4", "https://martin-baker.com/ejection-seats/mk4/"],
        ["RAF Museum · Lightning F.6", "https://www.rafmuseum.org.uk/london/exhibition-items/british-aircraft-corporation-lightning-f6/"]],
    "store-10": [
        ["Designation Systems · AIM-9", "https://www.designation-systems.net/dusrm/m-9.html"],
        ["USAF · AIM-9", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/"],
        ["Designation Systems · AIM-9", "https://www.designation-systems.net/dusrm/m-9.html"]],
    "store-2": [
        ["Designation Systems · AIM-9", "https://www.designation-systems.net/dusrm/m-9.html"],
        ["USAF · AIM-9", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/"],
        ["Designation Systems · AIM-9", "https://www.designation-systems.net/dusrm/m-9.html"]],
    "store-3": [
        ["USAF · AIM-9", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/"],
        ["Designation Systems · AIM-9", "https://www.designation-systems.net/dusrm/m-9.html"]],
    "store-31": [
        ["USAF · AIM-9", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/"],
        ["Designation Systems · AIM-9", "https://www.designation-systems.net/dusrm/m-9.html"]],
    "store-11": [
        ["Smithsonian · K-13", "https://www.si.edu/object/missile-air-air-atoll-also-designated-k-13-aa-2%3Anasm_A19930363000"],
        ["R-3", "https://weaponsystems.net/system/1536-Vympel%20R-3"]],
    "store-12": [
        ["Smithsonian · K-13", "https://www.si.edu/object/missile-air-air-atoll-also-designated-k-13-aa-2%3Anasm_A19930363000"],
        ["国防部 · 霹雳", "https://www.mod.gov.cn/gfbw/tp_214132/jskj/4829012.html"]],
    "store-13": [
        ["PL-5E", "https://mil.sina.cn/sd/2017-06-22/detail-ifyhmtcf2770881.d.html"],
        ["国防部 · 霹雳", "https://www.mod.gov.cn/gfbw/tp_214132/jskj/4829012.html"]],
    "store-14": [
        ["人民网 · 歼-10B / 霹雳-8", "https://military.people.com.cn/n/2015/1110/c1011-27797928.html"],
        ["国防部 · 霹雳", "https://www.mod.gov.cn/gfbw/tp_214132/jskj/4829012.html"]],
    "store-4": [
        ["Р-60", "https://missilery.info/missile/r60"]],
    "store-5": [
        ["R-73E", "https://www.bulletpicker.com/pdf/Rosoboronexport-Aerospace-Catalogue-2003.pdf#page=118"],
        ["Bundeswehr · MiG-29", "https://www.bundeswehr.de/de/meldungen/armee-der-einheit/mig-29-russische-jaeger-gesamtdeutscher-himmel-2961952"]],
    "store-6": [
        ["USAF · AIM-7", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104575/aim-7-sparrow/"]],
    "store-7": [
        ["Rosoboronexport · R-27", "https://roe.ru/pdfs/pdf_4712.pdf"],
        ["R-27R1 / T1", "https://roe.ru/pdfs/pdf_292.pdf"]],
    "store-15": [
        ["Rosoboronexport · R-27", "https://roe.ru/pdfs/pdf_4712.pdf"],
        ["R-27R1 / T1", "https://roe.ru/pdfs/pdf_292.pdf"]],
    "store-16": [
        ["USAF · AIM-120", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104576/aim-120-amraam/"],
        ["Designation Systems · AIM-120", "https://www.designation-systems.net/dusrm/m-120.html"]],
    "store-42": [
        ["USAF · AIM-7", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104575/aim-7-sparrow/"],
        ["Designation Systems · AIM-7F", "https://www.designation-systems.net/dusrm/m-7.html"],
        ["F-15 · AIM-7F (1975)", "https://commons.wikimedia.org/wiki/File:Sparrow_AIM-7F_being_launched_from_the_Air_Force_F-15.png"]],
    "store-43": [
        ["霹雳二乙 · 型号沿革", "https://mil.sina.cn/sd/2017-10-03/detail-ifymkwwk8107993.d.html"],
        ["PL-2B · 2025", "https://commons.wikimedia.org/wiki/File:PLA_naval_officer_cadets_inspect_PL-2B_missile.jpg"]],
    "store-37": [
        ["Designation Systems · AIM-120B", "https://www.designation-systems.net/dusrm/m-120.html"],
        ["USAF · F-15C", "https://commons.wikimedia.org/wiki/File:F-15C_AIM-9_AIM-120_m02006120700063.jpg"]],
    "store-38": [
        ["Designation Systems · AIM-120C-5", "https://www.designation-systems.net/dusrm/m-120.html"],
        ["104th Fighter Wing · F-15 Eagle", "https://www.104fw.ang.af.mil/About/Fact-Sheets/Article/3409364/f-15-eagle/"],
        ["USAF · 030515-F-7709A-003", "https://commons.wikimedia.org/wiki/File:Aim-120_030515-F-7709A-003.jpg"]],
    "store-39": [
        ["MBDA · MICA RF / IR", "https://www.mbda-systems.com/sites/mbda/files/2024-07/2022%20MICA%20datasheet.pdf"],
        ["MBDA · MICA", "https://www.mbda-systems.com/products/air-dominance/mica-family/mica"]],
    "store-40": [
        ["空軍 · M2000-5", "https://air.mnd.gov.tw/tw/weapon/weapon_detail.aspx?cid=55&id=7"],
        ["Forecast International · R.550", "https://www.forecastinternational.com/archive/disp_pdf.cfm?DACH_RECNO=592"],
        ["ROCAF · 2046", "https://commons.wikimedia.org/wiki/File:Matra_R550_Loaded_on_Pylon_of_Mirage_2000-5EI_2046_20120811.jpg"]],
    "store-41": [
        ["US Navy · AIM-9X", "https://www.navy.mil/Resources/Fact-Files/Display-FactFiles/Article/2168989/aim-9-sidewinder-missile/aim-9x-sidewinder-missile/"],
        ["USAF · F-15C (2002)", "https://commons.wikimedia.org/wiki/File:AIM-9X_F-15C_2002.JPEG"],
        ["Air & Space Forces · AIM-9", "https://www.airandspaceforces.com/weapons/aim-9/"]],
    "store-26": [
        ["国防部 · 霹雳", "https://www.mod.gov.cn/gfbw/tp_214132/jskj/4829012.html"]],
    "store-29": [
        ["航空教育展示館 · 天劍", "https://www.aeeh.com.tw/tw/index.asp?au_id=3&id=73&sub_id=13"],
        ["NCSIST · TC-1", "https://www.ncsist.org.tw/csistdup/products/product.aspx?catalog=29&product_Id=87"]],
    "store-30": [
        ["航空教育展示館 · 天劍", "https://www.aeeh.com.tw/tw/index.asp?au_id=3&id=72&sub_id=13"],
        ["NCSIST · TC-2", "https://www.ncsist.org.tw/csistdup/products/product.aspx?catalog=29&product_id=88"]],
    "store-35": [
        ["MBDA · MICA RF / IR", "https://www.mbda-systems.com/sites/mbda/files/2024-07/2022%20MICA%20datasheet.pdf"],
        ["MBDA · MICA", "https://www.mbda-systems.com/products/air-dominance/mica-family/mica"]],
    "store-36": [
        ["RAF Museum · Red Top", "https://assets.rafmuseum.org.uk/documents/LargePrintGuides/Defend.pdf#page=17"]],
    "store-32": [
        ["中国军网 · HQ-9", "https://eng.chinamil.com.cn/MEDIA/PhotosChina/8015318.html"]],
    "store-33": [
        ["U.S. Army · Patriot", "https://history.redstone.army.mil/miss-patriot.html"],
        ["U.S. Army · PAC-2", "https://www.govinfo.gov/content/pkg/GOVPUB-D101-PURL-gpo51357/pdf/GOVPUB-D101-PURL-gpo51357.pdf#page=106"]],
    "store-34": [
        ["S-300PMU-1", "https://www.redstar.gr/en/greek-aviation/hellenic-aerial-means-af/anti-aircraft-systems/s-300pmu-1-long-range-sam-system.html"]],
    "store-17": [
        ["USAF · F-15", "https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104501/f-15-eagle/source/f-15-eagle/"],
        ["USAF · 493rd FS", "https://nara.getarchive.net/media/us-air-force-f-15c-eagle-493rd-fighter-squadron-48th-fighter-wing-prepares-8905ec"]],
    "store-18": [
        ["MiG-29 · p. 21", "https://www.mosr.sk/data/att/107034.pdf#page=21"]],
    "store-19": [
        ["Air Force Magazine · 1984", "https://www.airandspaceforces.com/app/uploads/2024/09/AFmag_1984_04.pdf#page=114"]],
    "store-20": [
        ["F-5A · J. Baugher", "https://www.aircraftinformation.info/JB_AIF/usaf_fighters/f5_2.html"]],
    "store-21": [
        ["人民网 · 歼-7", "https://military.people.com.cn/n/2014/1021/c1011-25874234-8.html"],
        ["J-7 / F-7", "https://migflug.com/aircraft/chengdu-j-7/"]],
    "store-22": [
        ["人民网 · 歼-7", "https://military.people.com.cn/n/2014/1021/c1011-25874234-8.html"],
        ["J-7 / F-7", "https://migflug.com/aircraft/chengdu-j-7/"]],
    "store-23": [
        ["南京航空航天大学 · 歼-12", "https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm"]],
    "store-24": [
        ["J-10 · MiGFlug", "https://migflug.com/aircraft/j-10-vigorous-dragon/"],
        ["歼-10 · 2018", "https://mil.sina.cn/sd/2018-07-26/detail-ihfvkitw7610333.d.html?wm=3049_0015"]],
    "store-25": [
        ["J-10 · MiGFlug", "https://migflug.com/aircraft/j-10-vigorous-dragon/"],
        ["歼-10 · 2018", "https://mil.sina.cn/sd/2018-07-26/detail-ihfvkitw7610333.d.html?wm=3049_0015"]],
    "store-27": [
        ["Air Force Magazine · 1985", "https://www.airandspaceforces.com/app/uploads/1985/04/April1985.pdf#page=133"]],
    "store-28": [
        ["AIDC · IDF", "https://www.aidc.com.tw/tw/news20190529.asp"]],
}
