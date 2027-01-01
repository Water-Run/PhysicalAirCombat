# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Each study has a bilingual heading, body, and optional supporting photograph.
## The key names the subject of the image, never a replacement for the main exhibit.
const SCRIPT=preload("res://zh_script.gd")
const ARTICLES:JSON=preload("res://handbook/studies.json")

static func localized(pair:Array,lang:String)->String:
    return SCRIPT.convert(pair[0],lang) if lang=="zh_TW" else pair[0] if lang=="zh_CN" else pair[1]

static func study(code:String,lang:String)->Array:
    var entry:Dictionary=ARTICLES.data.get(code,{})
    if entry.is_empty():return []
    return [localized(entry.heading,lang),localized(entry.body,lang),entry.photo]

static func keywords(code:String)->String:
    var entry:Dictionary=ARTICLES.data.get(code,{})
    if entry.is_empty():return ""
    return " ".join(entry.heading+entry.body)
