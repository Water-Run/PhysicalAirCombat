# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## FlightGear and the sound mixer need normal seekable files. Desktop builds
## keep the editable data tree alongside the executable. On Android the same
## tree is unpacked from a versioned local archive only on the first launch.

# Migrate only the simulator's own small preferences. Never overwrite a
# newer profile. Existing screenshots and replay archives remain usable
# from their original paths without duplicating gigabytes of captures.
static func upgrade_profile(destination:="user://")->void:
    if OS.has_feature("mobile"):return
    var current:=ProjectSettings.globalize_path(destination).simplify_path().trim_suffix("/")
    var legacy:=current.get_base_dir().path_join("AirCombat")
    if current==legacy or not DirAccess.dir_exists_absolute(legacy):return
    for file in ["display.ini","controls.cfg","loadouts.cfg","sorties.ini"]:
        var source:=legacy.path_join(file)
        var target:=current.path_join(file)
        if FileAccess.file_exists(source) and not FileAccess.file_exists(target):
            if DirAccess.copy_absolute(source,target)!=OK:
                push_warning("无法迁移旧版设置  "+file)

static func valid(root:String)->bool:
    return FileAccess.file_exists(root+"/airfields.json") and FileAccess.file_exists(root+"/terrain/strait.acd") and FileAccess.file_exists(root+"/audio/cold.wav") and FileAccess.file_exists(root+"/fleet.json")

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
    var version:=FileAccess.get_file_as_string("res://generated/data.version").strip_edges()
    if version.length()!=16 or not version.is_valid_hex_number(false):
        return ""
    var out:=ProjectSettings.globalize_path("user://data-"+version)
    if valid(out) and FileAccess.file_exists(out+"/installed"):
        return out
    # An APK may deflate the whole ZIP. Random access via Android's asset
    # manager would then decompress tens of MB again for every XML member.
    # Stage it with one strictly sequential pass before seeking.
    var staged:=ProjectSettings.globalize_path("user://stage-"+version+".zip")
    var source:=FileAccess.open(packed,FileAccess.READ)
    var dest_file:=FileAccess.open(staged,FileAccess.WRITE)
    if source==null or dest_file==null:
        return ""
    var remaining:=source.get_length()
    while remaining>0:
        var block:=source.get_buffer(mini(1048576,remaining))
        if block.size()==0 or not dest_file.store_buffer(block):
            return ""
        remaining-=block.size()
    source.close()
    dest_file.close()
    var archive:=ZIPReader.new()
    if archive.open(staged)!=OK:
        return ""
    if archive.read_file("version.txt").get_string_from_ascii().strip_edges()!=version:
        archive.close()
        return ""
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
    DirAccess.remove_absolute(staged)
    if not valid(out):
        return ""
    var stamp:=FileAccess.open(out+"/installed",FileAccess.WRITE)
    if stamp!=null:
        stamp.store_string(version)
        stamp.close()
    return out
