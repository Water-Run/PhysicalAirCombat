# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## What the launcher plays. Every aircraft that has a theme and whose files
## are here can be drawn by lot, or the player names one. The choice is
## kept apart from the simulator's options, which rewrite their whole file.
const SOUND=preload("res://menu_sound.gd")
const REG=preload("res://components/registry.gd")
const OPTIONS:="user://display.ini"
# Tests keep their choice elsewhere.
static var path:="user://launcher.cfg"
var on:=true
var aircraft:=""
var last:=""
var playing:=""
var volume:=.25
var bag:PackedStringArray=[]

func _init()->void:
    var store:=ConfigFile.new()
    if store.load(path)==OK:
        on=store.get_value("music","on",true)==true
        aircraft=str(store.get_value("music","aircraft",""))
        last=str(store.get_value("music","last",""))
    var options:=ConfigFile.new()
    if options.load(OPTIONS)==OK:
        var level:Variant=options.get_value("flight","bgm",.25)
        if level is float or level is int:volume=clampf(level,0.,1.)

func save()->void:
    var store:=ConfigFile.new()
    store.set_value("music","on",on)
    store.set_value("music","aircraft",aircraft)
    store.set_value("music","last",last)
    if store.save(path)!=OK:push_warning("The choice of music could not be saved")

# The same level as in the simulator. Its other options stay as they are.
func save_volume()->void:
    var options:=ConfigFile.new()
    options.load(OPTIONS)
    options.set_value("flight","bgm",volume)
    if options.save(OPTIONS)!=OK:push_warning("The volume could not be saved")

static func offered()->PackedStringArray:
    var ids:=PackedStringArray()
    for row in REG.entries(REG.AIRCRAFT):
        if row.state!=REG.State.MISSING and SOUND.TITLES.has(row.id):ids.append(row.id)
    return ids

func random()->bool:
    return aircraft.is_empty() or aircraft not in offered()

# Every theme comes up once before any is repeated, and a new start never
# opens with the one heard last.
func next(rng:RandomNumberGenerator)->String:
    var ids:=offered()
    if ids.is_empty():
        playing=""
        return ""
    if not random():playing=aircraft
    else:
        bag=PackedStringArray(Array(bag).filter(func(id):return id in ids and id!=playing))
        if bag.is_empty():bag=PackedStringArray(Array(ids).filter(func(id):return ids.size()==1 or id not in [playing,last]))
        if bag.is_empty():bag=ids
        var at:=rng.randi_range(0,bag.size()-1)
        playing=bag[at]
        bag.remove_at(at)
    last=playing
    save()
    return playing
