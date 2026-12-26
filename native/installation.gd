# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## FlightGear and the sound mixer need normal seekable files. Desktop builds
## keep the editable data tree alongside the executable. On Android the same
## tree is unpacked from a versioned local archive only on the first launch.

static func valid(root:String)->bool:
    return FileAccess.file_exists(root+"/airfields.json") and FileAccess.file_exists(root+"/terrain/strait.acd") and FileAccess.file_exists(root+"/audio/cold.wav")

static func locate()->String:
    if OS.has_feature("editor"):
        var dev:=ProjectSettings.globalize_path("res://../data").simplify_path()
        if valid(dev):return dev
    var folder:=OS.get_executable_path().get_base_dir()
    for candidate in [folder+"/data",folder+"/../Resources/data",folder+"/../../../data",folder+"/../data"]:
        if valid(candidate):return str(candidate).simplify_path()
    var packed:="res://generated/data.bundle"
    if not FileAccess.file_exists(packed):
        return ""
    var archive:=ZIPReader.new()
    if archive.open(packed)!=OK:
        return ""
    var version:=archive.read_file("version.txt").get_string_from_ascii().strip_edges()
    if version.length()!=16 or not version.is_valid_hex_number(false):
        archive.close()
        return ""
    var out:=ProjectSettings.globalize_path("user://data-"+version)
    if valid(out) and FileAccess.file_exists(out+"/installed"):
        archive.close()
        return out
    for entry in archive.get_files():
        if entry=="version.txt" or entry.ends_with("/"):
            continue
        if entry.begins_with("/") or entry.contains("..") or entry.contains("\\") or entry.contains(":"):
            archive.close()
            return ""
        var dest:=out+"/"+entry
        DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
        var file:=FileAccess.open(dest,FileAccess.WRITE)
        if file==null:
            archive.close()
            return ""
        var content:=archive.read_file(entry)
        file.store_buffer(content)
        if file.get_position()!=content.size():
            archive.close()
            return ""
        file.close()
    archive.close()
    if not valid(out):
        return ""
    var stamp:=FileAccess.open(out+"/installed",FileAccess.WRITE)
    if stamp!=null:
        stamp.store_string(version)
        stamp.close()
    return out
