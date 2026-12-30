# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Native multiplayer client. Presentation sees only authorized snapshots.
signal joined(hello:Dictionary)
signal received(snapshot:Dictionary,raw:String)
signal lost(reason:String)
signal warning(text:String)

var peer:WebSocketPeer
var hello:Dictionary={}
var pending:Dictionary={}
var live:=false
var controlled:=false
var sequence:=0
var sent_at:=0
var timeout:=0.
var submitted_tick:=-1
var acknowledged:=0
var active:=false

func enter(url:String,key:String,role:String,slot:int,call_sign:String,aircraft:="",livery:=0)->Error:
    exit_room()
    var endpoint:=url.strip_edges()
    var domain:=endpoint.get_slice("/",2)
    if domain.contains("@") or domain.contains("\\") or not endpoint.begins_with("wss://") and (
            not endpoint.begins_with("ws://") or domain.get_slice(":",0) not in ["127.0.0.1","localhost"]):
        return ERR_INVALID_PARAMETER
    peer=WebSocketPeer.new()
    peer.inbound_buffer_size=4194304
    peer.outbound_buffer_size=262144
    peer.max_queued_packets=160
    var err:=peer.connect_to_url(endpoint)
    if err!=OK:
        peer=null
        return err
    pending={"op":"join","version":1,"key":key,"name":call_sign,"role":role,"slot":slot,"stream":true}
    if role=="pilot" and not aircraft.is_empty() and livery>0:
        pending.paint_model=aircraft
        pending.livery=livery
    timeout=12.
    active=true
    return OK

func exit_room()->void:
    active=false
    live=false
    controlled=false
    if peer!=null:
        if peer.get_ready_state()==WebSocketPeer.STATE_OPEN:
            peer.close(1000,"Leave")
            peer.poll()
        peer=null
    pending.clear()
    hello.clear()
    submitted_tick=-1
    sequence=0
    acknowledged=0

func _process(dt:float)->void:
    if not active or peer==null:return
    peer.poll()
    timeout-=dt
    var status:=peer.get_ready_state()
    if status==WebSocketPeer.STATE_OPEN:
        if not pending.is_empty():
            peer.send_text(JSON.stringify(pending))
            pending.clear()
        while peer!=null and peer.get_available_packet_count()>0:
            var bytes:=peer.get_packet()
            var raw:=bytes.get_string_from_utf8()
            var msg=JSON.parse_string(raw)
            if not msg is Dictionary or not msg.has("op"):
                warning.emit("服务器返回了无法读取的数据")
                continue
            timeout=15.
            match msg.op:
                "joined":
                    if msg.get("version",0)!=1 or int(msg.get("hz",0)) not in [120,360,480,540,720] or not msg.has("config"):
                        exit_room()
                        lost.emit("服务器协议版本不兼容")
                        return
                    hello=msg
                    live=true
                    controlled=msg.controlled
                    sequence=0
                    joined.emit(msg)
                    if peer!=null:peer.send_text('{"op":"observe"}')
                "snapshot":
                    if live and int(msg.get("generation",-1))==int(hello.generation) and msg.has("own") and msg.has("state"):
                        controlled=msg.controlled
                        acknowledged=int(msg.get("ack",0))
                        received.emit(msg,raw)
                "error":warning.emit(str(msg.get("message","房间拒绝了操作")))
    if status==WebSocketPeer.STATE_CLOSED or timeout<=0:
        var reason:="连接中断" if live else "无法加入房间，请检查地址、角色、座位和密钥"
        exit_room()
        lost.emit(reason)

func transmit(axes:Dictionary,buttons:Array,tick:int)->void:
    if not live or not controlled or peer==null or peer.get_ready_state()!=WebSocketPeer.STATE_OPEN:
        return
    if peer.get_current_outbound_buffered_amount()>65536:
        return
    sequence+=1
    submitted_tick=tick
    sent_at=Time.get_ticks_msec()
    peer.send_text(JSON.stringify({"op":"input","seq":sequence,"generation":int(hello.generation),
        "axes":axes,"buttons":buttons.slice(0,24)}))
