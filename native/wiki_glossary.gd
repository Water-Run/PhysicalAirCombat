# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Short explanations are independent of figure captions and bibliographic titles.
## A family name belongs to its original programme and period.
const SCRIPT=preload("res://zh_script.gd")
const BOOKS=preload("res://wiki_landmarks.gd").SOURCES
const SOURCES:={
    "ng":[["波音 · 新一代 737","https://www.boeing.cn/productsandservices/737ng/"],
        ["Boeing · Next-Generation 737 (1997)","https://boeing.mediaroom.com/1997-07-31-Longest-Boeing-737-Makes-First-Flight"],
        ["Boeing · 737 MAX (2011)","https://boeing.mediaroom.com/2011-08-30-Boeing-Introduces-737-MAX-With-Launch-of-New-Aircraft-Family"]],
    "cfm":[BOOKS.cfm],
    "naca":[["NASA · NACA","https://www.nasa.gov/history/history-publications-and-resources/oral-histories/naca/"]],
    "nexrad":[["NWS · NEXRAD","https://www.weather.gov/okx/tour_doppler_radar"]],
    "dual":[BOOKS.dual],"aces":[BOOKS.aces],"spool":[BOOKS.spool],"gsuit":[BOOKS.gsuit],
    "comet":[BOOKS.comet],"wave":[BOOKS.wave],
    "amraam":[["USAF · AIM-120","https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104576/aim-120-amraam/"]],
    "mica":[["MBDA · MICA","https://www.mbda-systems.com/products/air-dominance/mica-family/mica"]],
    "k36":[["K-36DM","https://www.ejectionsite.com/k36dmseat.htm"]],
    "mirage":[["M2000-5","https://air.mnd.gov.tw/TW/Weapon/Weapon_Detail.aspx?CID=55&ID=7"]],
    "b52":[["USAF · B-52","https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104465/b-52-stratofortress/"]],
    "glint":[BOOKS.glint],"cid":[BOOKS.cid],"mk":[BOOKS.mk],
    "trident":[["BAE Systems · Trident","https://heritage.baesystems.com/page/hawker-siddeley-hs121-trident"]],
    "easa":[["EASA · A340","https://www.easa.europa.eu/en/downloads/19823/en#page=26"]],
    "aim":[["USAF · AIM-9","https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/"]],
    "sparrow":[["USAF · AIM-7","https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104575/aim-7-sparrow/"]],
    "idf":[["AIDC · IDF","https://www.aidc.com.tw/tw/military/idf"]],
    "first":[["Boeing · 737-800 (1997)","https://boeing.mediaroom.com/1997-07-31-Longest-Boeing-737-Makes-First-Flight"],
        ["Boeing · Hapag-Lloyd (1998)","https://boeing.mediaroom.com/1998-04-23-First-Boeing-Next-Generation-737-800-Goes-To-Hapag-Lloyd"]],
    "bcf":[["Boeing · 737-800BCF (2018)","https://boeing.mediaroom.com/2018-04-19-Boeing-Delivers-First-737-800-Boeing-Converted-Freighter"]],
    "bypass":[["NASA Glenn · Turbofan","https://www.grc.nasa.gov/WWW/k-12/VirtualAero/BottleRocket/airplane/turbfan.html"]],
    "delta":[["中国军网 · 歼-7E","https://www.81.cn/kj_208559/9876715.html"]],
    "controls":[["FAA · Flight controls","https://www.faa.gov/sites/faa.gov/files/08_phak_ch6.pdf"]],
    "aero":[BOOKS.faa],
    "systems":[["FAA · Aircraft systems","https://www.faa.gov/sites/faa.gov/files/09_phak_ch7.pdf"]],
    "burn":[BOOKS.burn],"antei":[["Antonov · AN-22","https://antonov.com/en/history/an-22"]],
    "seat":[BOOKS.seats],"radar":[BOOKS.echo],"ir":[BOOKS.ir],
    "nato":[["Smithsonian · AA-2 / K-13","https://www.si.edu/object/nasm_A19930363000"]],
    "units":[["NIST · Units","https://nvlpubs.nist.gov/nistpubs/hb/2026/NIST.HB.44-2026.pdf#page=547"]],
    "inertia":[["NASA Glenn · Rotation","https://www1.grc.nasa.gov/beginners-guide-to-aeronautics/aircraft-rotations/"]],
    "instruments":[BOOKS.instruments],"brake":[BOOKS.brake],"local":[]}
const GLOSSARY:JSON=preload("res://handbook/glossary.json")
# The first two notes in a paragraph have to fit both word orders. Select
# by note ID, since the fan and bypass ratio share a NASA reference.
const SELECTION:={
    "B737-800":["737-ng","cfm56-7b","first-737-800","737-bcf"],
    "turbofan":["737-ng","bypass-high","bypass-low"],
    "engine-CFM56-7B26":["737-ng","bypass-high","bypass-low"]}

static func terms(code:String,lang:String)->Array[Dictionary]:
    var result:Array[Dictionary]=[]
    var chinese:=lang.begins_with("zh")
    var family:=code.get_slice("-",0)+"-*"
    for row:Dictionary in GLOSSARY.data:
        if row.has("only") and code not in row.only and family not in row.only:continue
        if code in row.get("except",[]):continue
        if SELECTION.has(code) and row.get("id","") not in SELECTION[code]:continue
        var term:String=SCRIPT.convert(row.term[0],lang) if chinese else row.term[1]
        var title:String=SCRIPT.convert(row.title[0],lang) if chinese else row.title[1]
        result.append({"match_text":term,"title":title,"cn":row.body[0],"en":row.body[1],"sources":SOURCES[row.source]})
    return result
