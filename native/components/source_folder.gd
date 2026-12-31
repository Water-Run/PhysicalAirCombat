# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://components/source.gd"
const BLOCK:=4194304
var path:=""

func prepare()->Dictionary:
    path=path.simplify_path().trim_suffix("/")
    var result:=MANIFEST.read(path+"/"+MANIFEST.FILE,true)
    if not result.ok:return result
    manifest=result.manifest
    packed_bytes=int(manifest.bytes)
    return result

# A link inside the folder could pull in any file of the computer.
func _linked(file:String)->bool:
    var at:=path
    for part in file.split("/"):
        var parent:=DirAccess.open(at)
        if parent==null or parent.is_link(part):return true
        at+="/"+part
    return false

func size(file:String)->int:
    if _linked(file) or not FileAccess.file_exists(path+"/"+file):return -1
    var reader:=FileAccess.open(path+"/"+file,FileAccess.READ)
    return reader.get_length() if reader!=null else -1

func stream(file:String,write:Callable)->Error:
    var reader:=FileAccess.open(path+"/"+file,FileAccess.READ)
    if reader==null:return FileAccess.get_open_error()
    var left:=reader.get_length()
    while left>0:
        var block:=reader.get_buffer(mini(BLOCK,left))
        if block.is_empty():return ERR_FILE_CANT_READ
        left-=block.size()
        if not write.call(block):return ERR_SKIP
    return OK
