# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Where a package comes from. The installer only uses these calls, so a
## future online source fetches its volumes in prepare() and then hands
## out bytes exactly like a local folder or archive.
const MANIFEST=preload("res://components/manifest.gd")
var kind:="local"
# Shown to the player and kept with the installed copy. Never a full path.
var label:=""
var manifest:Dictionary={}
var packed_bytes:=0

static func local(path:String)->RefCounted:
    var source:RefCounted
    if DirAccess.dir_exists_absolute(path):source=load("res://components/source_folder.gd").new()
    else:source=load("res://components/source_archive.gd").new()
    source.path=path
    source.label=path.trim_suffix("/").get_file()
    return source

# Makes the manifest readable. A failure returns a code from manifest.gd.
func prepare()->Dictionary:return MANIFEST.failure("unreadable")

# Size of one listed file before any of it is read, or -1 when absent.
func size(_path:String)->int:return -1

# Hands the content to the writer in blocks. The writer returns false to stop.
func stream(_path:String,_write:Callable)->Error:return ERR_UNAVAILABLE

func close()->void:pass
