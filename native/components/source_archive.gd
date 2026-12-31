# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://components/source.gd"
## One zip, or several complete zips that each hold part of the files. The
## directory of every volume is read first: a declared size that differs
## from the manifest is refused before anything is decompressed.
const MAX_ENTRY:=536870912
const MAX_ENTRIES:=200000
var path:=""
var readers:Array[ZIPReader]=[]
var entries:Dictionary={}

# Central directory only. Returns name -> [expanded bytes, packed bytes].
static func directory(file_path:String)->Dictionary:
    var file:=FileAccess.open(file_path,FileAccess.READ)
    if file==null:return MANIFEST.failure("absent",file_path.get_file())
    var length:=file.get_length()
    var tail:=mini(length,65557)
    if tail<22:return MANIFEST.failure("archive",file_path.get_file())
    file.seek(length-tail)
    var end:=file.get_buffer(tail)
    var at:=tail-22
    while at>=0 and end.decode_u32(at)!=0x06054b50:at-=1
    if at<0:return MANIFEST.failure("archive",file_path.get_file())
    var count:=end.decode_u16(at+10)
    var bytes:=end.decode_u32(at+12)
    var start:=end.decode_u32(at+16)
    # Volumes stay below 2 GiB and 65535 files, so zip64 is never needed.
    if count==0xffff or start==0xffffffff or count>MAX_ENTRIES or start+bytes>length:return MANIFEST.failure("archive",file_path.get_file())
    file.seek(start)
    var table:=file.get_buffer(bytes)
    var found:={}
    var pos:=0
    for i in count:
        if pos+46>table.size() or table.decode_u32(pos)!=0x02014b50:return MANIFEST.failure("archive",file_path.get_file())
        var flags:=table.decode_u16(pos+8)
        var method:=table.decode_u16(pos+10)
        var name_length:=table.decode_u16(pos+28)
        var next:=pos+46+name_length+table.decode_u16(pos+30)+table.decode_u16(pos+32)
        if next>table.size():return MANIFEST.failure("archive",file_path.get_file())
        var name:=table.slice(pos+46,pos+46+name_length).get_string_from_utf8()
        var mode:=table.decode_u32(pos+38)>>16
        if flags&1 or method not in [0,8]:return MANIFEST.failure("archive",name)
        if mode&0xf000==0xa000:return MANIFEST.failure("path",name)
        if not name.ends_with("/"):
            if name!=MANIFEST.FILE and not MANIFEST.good_path(name):return MANIFEST.failure("path",name)
            if found.has(name):return MANIFEST.failure("duplicate",name)
            found[name]=[table.decode_u32(pos+24),table.decode_u32(pos+20)]
        pos=next
    return {"ok":true,"entries":found,"bytes":length}

func _add(file_path:String)->Dictionary:
    var listing:=directory(file_path)
    if not listing.ok:return listing
    var reader:=ZIPReader.new()
    if reader.open(file_path)!=OK:return MANIFEST.failure("archive",file_path.get_file())
    readers.append(reader)
    packed_bytes+=listing.bytes
    for name in listing.entries:
        if name==MANIFEST.FILE:continue
        if entries.has(name):return MANIFEST.failure("duplicate",name)
        entries[name]=[listing.entries[name][0],readers.size()-1]
    return listing

func prepare()->Dictionary:
    close()
    var first:=_add(path)
    if not first.ok:return first
    var head:Array=first.entries.get(MANIFEST.FILE,[])
    if head.is_empty():return MANIFEST.failure("absent",MANIFEST.FILE)
    if head[0]>MANIFEST.MAX_TEXT:return MANIFEST.failure("unreadable",MANIFEST.FILE)
    var result:=MANIFEST.parse(readers[0].read_file(MANIFEST.FILE).get_string_from_utf8(),true)
    if not result.ok:return result
    manifest=result.manifest
    var volumes:Array=manifest.get("volumes",[])
    # The player may pick any volume. The others are expected beside it,
    # under the names the manifest gives.
    if volumes.size()>1:
        if path.get_file() not in volumes:return MANIFEST.failure("volumes",path.get_file())
        for part in volumes:
            if part==path.get_file():continue
            if not FileAccess.file_exists(path.get_base_dir()+"/"+part):return MANIFEST.failure("volume_absent",part)
            var other:=_add(path.get_base_dir()+"/"+part)
            if not other.ok:return other
    var listed:={}
    for row in manifest.files:listed[row.path]=int(row.bytes)
    for name in entries:
        if not listed.has(name):return MANIFEST.failure("unlisted",name)
        if entries[name][0]!=listed[name] or listed[name]>MAX_ENTRY:return MANIFEST.failure("mismatch",name)
    return result

func size(file:String)->int:
    return entries[file][0] if entries.has(file) else -1

func stream(file:String,write:Callable)->Error:
    var content:=readers[entries[file][1]].read_file(file)
    if content.size()!=entries[file][0]:return ERR_FILE_CORRUPT
    return OK if write.call(content) else ERR_SKIP

func close()->void:
    for reader in readers:reader.close()
    readers.clear()
    entries.clear()
    packed_bytes=0
