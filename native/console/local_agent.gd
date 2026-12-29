# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## One authenticated command per loopback connection. The stdio adapter
## is a separate process. Nothing here accepts network addresses from it.
var session_path:="user://mcp-session.json"
const LIMIT=32768
var socket:=TCPServer.new()
var clients:Array=[]
var token:=""
var mode:=0
var router:RefCounted
var executing:=false

func setup(runtime:Node)->void:
    router=runtime.commands
    runtime.config_changed.connect(_configuration)
    _configuration(runtime.config)

func _configuration(config:Dictionary)->void:
    var next:=int(config.get("mcp_mode",0))
    if mode==next:return
    stop()
    if not next in [1,2]:return
    if socket.listen(0,"127.0.0.1")!=OK:
        push_warning("无法建立本机 MCP 连接")
        return
    token=Crypto.new().generate_random_bytes(32).hex_encode()
    var file:=FileAccess.open(session_path,FileAccess.WRITE)
    if file==null:
        stop()
        push_warning("无法写入 MCP 会话")
        return
    mode=next
    file.store_string(JSON.stringify({"port":socket.get_local_port(),"token":token}))
    file.close()

func stop()->void:
    mode=0
    for req in clients:req.peer.disconnect_from_host()
    clients.clear()
    if socket.is_listening():socket.stop()
    if not token.is_empty() and FileAccess.file_exists(session_path):
        var session=JSON.parse_string(FileAccess.get_file_as_string(session_path))
        if session is Dictionary and session.get("token")==token:
            DirAccess.remove_absolute(ProjectSettings.globalize_path(session_path))
    token=""

func _exit_tree()->void:
    stop()

func _process(_dt:float)->void:
    if not mode:return
    if socket.is_connection_available():
        var stream:=socket.take_connection()
        if clients.size()<8:
            clients.append({"peer":stream,"data":PackedByteArray(),"response":PackedByteArray(),
                "receiving":true,"t":Time.get_ticks_msec()})
        else:stream.disconnect_from_host()
    for i in range(clients.size()-1,-1,-1):
        var job:Dictionary=clients[i]
        var peer:StreamPeerTCP=job.peer
        peer.poll()
        if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec()-job.t>12000:
            peer.disconnect_from_host()
            clients.remove_at(i)
            continue
        if not job.response.is_empty():
            var sent:=peer.put_partial_data(job.response)
            if sent[0]!=OK or sent[1]==job.response.size():
                peer.disconnect_from_host()
                clients.remove_at(i)
            else:job.response=job.response.slice(int(sent[1]))
            continue
        if not job.receiving:continue
        var n:=peer.get_available_bytes()
        if n<=0:continue
        if job.data.size()+n>LIMIT:
            peer.disconnect_from_host()
            continue
        var data:=peer.get_data(n)
        if data[0]!=OK:
            peer.disconnect_from_host()
            continue
        job.data.append_array(data[1])
        var eol:int=job.data.find(10)
        if eol<0:continue
        job.receiving=false
        var msg=JSON.parse_string(job.data.slice(0,eol).get_string_from_utf8())
        if not msg is Dictionary or msg.get("token","")!=token or not msg.get("input") is String:
            peer.disconnect_from_host()
            continue
        _respond(job,msg)

func _respond(job:Dictionary,msg:Dictionary)->void:
    var out:Dictionary
    if executing:
        out={"ok":false,"error":"上一条命令尚未完成"}
    elif msg.get("op")=="complete":
        out={"ok":true,"suggestions":router.complete(msg.input)}
    elif msg.get("op")=="line":
        executing=true
        out=await router.line(msg.input,"mcp",false,mode==1)
        executing=false
        if out.get("needs_confirmation",false):
            out.error+="。此操作需在模拟器控制台确认。"
    else:out={"ok":false,"error":"未知请求"}
    if token!=msg.get("token"):return
    var text:=JSON.stringify(out,"",false,true)
    if text.length()>1000000:text=JSON.stringify({"ok":false,"error":"结果过长，请缩小查询范围"})
    job.response=(text+"\n").to_utf8_buffer()
