# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Every script and shader in the project compiles. The C++ and Python suites
## never open them, so a missing comma would only show in the running game.
##   godot --headless --path native -s res://tests/scripts_load.gd
var failed:=PackedStringArray()
var count:=0

func _initialize()->void:
    _folder("res://")
    print("Scripts ",count,"  failures ",failed.size(),"  ","  ".join(failed))
    quit(1 if not failed.is_empty() or count<200 else 0)

func _folder(path:String)->void:
    for name in DirAccess.get_directories_at(path):
        if not name.begins_with("."):_folder(path.path_join(name))
    for name in DirAccess.get_files_at(path):
        if name.get_extension() not in ["gd","gdshader","tscn"]:continue
        count+=1
        var item:=ResourceLoader.load(path.path_join(name))
        if item==null or (item is GDScript and not item.can_instantiate()):failed.append(path.path_join(name))
