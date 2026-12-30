# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## TranslationServer supplies the visible text. Node names, saved commands,
## equipment codes and the strings the simulator receives do not change.
const DATA=preload("res://ui_catalog.gd")
const SCRIPT=preload("res://zh_script.gd")
static var language:="zh_CN"
static var resource:Catalogue
static var choice:=-1

class Catalogue extends Translation:
    var lookup:Callable
    func _get_message(message:StringName,context:StringName)->StringName:
        if not context.is_empty():return &""
        var value:=String(message)
        var result:String=lookup.call(value)
        return StringName(result) if result!=value else &""

static func install(tag:String)->void:
    if language==tag and TranslationServer.get_locale()==TranslationServer.standardize_locale(tag) and (tag=="zh_CN" or resource!=null):return
    if resource!=null:
        TranslationServer.remove_translation(resource)
        resource=null
    choice=DATA.LANGUAGES.find(tag)
    language=tag
    if tag!="zh_CN":
        resource=Catalogue.new()
        resource.lookup=text
        resource.locale=tag
        TranslationServer.add_translation(resource)
    TranslationServer.set_locale(tag)

static func _component(s:String)->String:
    if DATA.WORDS.has(s):return DATA.WORDS[s][choice]
    var key:=s.strip_edges()
    if key.is_empty():return s
    if DATA.WORDS.has(key):return s.replace(key,DATA.WORDS[key][choice])
    # Translate labels around numbers, key hints and units once. Only
    # replace complete fields. Free text does not use substring edits.
    var fields:=key.split(" ")
    if fields.size()==1:return s
    for i in fields.size():
        if DATA.WORDS.has(fields[i]):fields[i]=DATA.WORDS[fields[i]][choice]
    return s.replace(key," ".join(fields))

static func _parts(s:String,start:int)->String:
    if DATA.WORDS.has(s):return DATA.WORDS[s][choice]
    const JOINERS:=["    /    ","  /  ","   /   ","    ·    ","  ·  "," · ","    ","  "," / ","\n","…"]
    for j in range(start,JOINERS.size()):
        var separator:String=JOINERS[j]
        if not s.contains(separator):continue
        var parts:=s.split(separator)
        for i in parts.size():
            if not parts[i].is_empty():parts[i]=_parts(parts[i],j+1)
        return separator.join(parts)
    return _component(s)

static func text(original:String)->String:
    if language=="zh_CN" or original.is_empty():return original
    if language=="zh_TW":return SCRIPT.convert(original,language)
    if choice<0 or original.length()>380:return original
    if DATA.WORDS.has(original):return DATA.WORDS[original][choice]
    # Never tokenise a path, command, URI or unrecognised paragraph.
    if original.is_valid_ascii_identifier() or original.contains("://") or original.contains("\\"):return original
    return _parts(original,0)

static func choose(cn:String,tw:String,en:String)->String:
    if language=="zh_CN":return cn
    if language=="zh_TW":return tw
    return text(cn) if choice>=0 and DATA.WORDS.has(cn) else en
