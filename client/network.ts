// SPDX-License-Identifier: GPL-3.0-or-later
import type {Frame,Settings,SnapshotInput} from "./simulation";
import {defaultFlight} from "./simulation";
interface Update extends Frame {
  controlled:boolean;
  role:string;
  generation:number;
  paused:boolean;
}

export class RemoteRoom {
  frame?:Update;
  config:Settings={...defaultFlight};
  private seq=0;
  private live=true;
  private generation=0;
  private pending:[string,number][]=[];
  private last=0;
  private queuedEvents:Frame["events"]=[];
  private messages=0;
  private constructor(private ws:WebSocket){}
  static connect(endpoint:string,key:string,role:string,slot:number,notify:(s:string)=>void) {
    const url=new URL(endpoint);
    if(!["wss:","ws:"].includes(url.protocol) || url.username || url.password || url.search || url.hash)
      throw Error("使用不含密钥的 ws:// 或 wss:// 地址");
    if(url.protocol==="ws:" && !["127.0.0.1","localhost","[::1]"].includes(url.hostname))
      throw Error("远程房间使用加密的 wss:// 地址");
    return new Promise<RemoteRoom>((resolve,reject)=>{
      const ws=new WebSocket(url);
      const instance=new RemoteRoom(ws);
      let settled=false;
      const fail=(s:string)=>{
        if(!settled){settled=true;clearTimeout(timer);instance.close();reject(Error(s));}
      };
      const timer=window.setTimeout(()=>fail("连接超时，请检查服务器和座席"),11000);
      ws.onopen=()=>{
        ws.send(JSON.stringify({op:"join",role,slot,key,name:"AirCombat",version:1,stream:true}));
        key="";
      };
      ws.onerror=()=>fail("无法连接房间");
      ws.onmessage=msg=>{
        try {
          if(typeof msg.data!=="string" || msg.data.length>2000000)throw Error();
          const data=JSON.parse(msg.data);
          if(data.op==="joined") {
            instance.config={...defaultFlight,...data.config};
            if(settled && data.generation!==instance.generation) {
              instance.close();notify("房间已重置，请重新加入");
            }
            instance.generation=data.generation;
          } else if(data.op==="snapshot"){
            if(!data.state||!data.own||!Array.isArray(data.events))throw Error();
            if(!["F-20","MiG-29A"].includes(data.own.id))throw Error();
            if(data.generation!==instance.generation) {
              instance.close(); notify("房间已重置，请重新加入"); return;
            }
            instance.frame=data;
            instance.messages++;
            instance.queuedEvents.push(...data.events);
            if(instance.queuedEvents.length>96)instance.queuedEvents.splice(0,instance.queuedEvents.length-96);
            if(!settled){settled=true;clearTimeout(timer);resolve(instance);}
          } else if(data.op==="error") notify("房间未接受此指令");
        } catch {fail("房间协议不匹配");}
      };
      ws.onclose=()=>{
        if(!settled)fail("未能加入，请检查凭据或座席是否已占用");
        else if(instance.live){instance.live=false;notify("已与房间断开");}
      };
    });
  }
  read() {
    if(!this.frame || !this.messages)return undefined;
    this.messages=0;
    return {...this.frame,events:this.queuedEvents.splice(0)};
  }
  send(input:SnapshotInput) {
    if(this.ws.readyState!==WebSocket.OPEN || !this.frame?.controlled)return;
    this.pending.push(...input.buttons);
    if(this.pending.length>24)this.pending.splice(0,this.pending.length-24);
    const now=performance.now();
    if(!this.pending.length && (now-this.last<15 || this.ws.bufferedAmount>60000))return;
    this.ws.send(JSON.stringify({op:"input",generation:this.generation,seq:++this.seq,
      axes:input.axes,buttons:this.pending.splice(0)}));
    this.last=now;
  }
  get connected(){return this.live;}
  close(){this.live=false;this.ws.close();}
}
