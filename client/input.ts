// SPDX-License-Identifier: GPL-3.0-or-later
import {screenAttitude} from "../web/motion.mjs";
import {clamp,deg} from "./render/geometry";
import {newCamera} from "./render/view";
import type {Action,Frame,SnapshotInput} from "./simulation";

export const byId=<T extends HTMLElement=HTMLElement>(id:string)=>document.getElementById(id)! as T;
export function icon(id:string){
  return '<i data-icon="'+id+'" aria-hidden="true"><svg><use href="icons.svg#'+id+'"/></svg></i>';
}
export function hydrate(){
  document.querySelectorAll<HTMLElement>("i[data-icon]:empty").forEach(o=>{
    o.innerHTML='<svg aria-hidden="true"><use href="icons.svg#'+o.dataset.icon+'"/></svg>';
  });
  document.querySelectorAll<HTMLButtonElement>("button.icon[title]").forEach(b=>{
    if(!b.hasAttribute("aria-label"))b.setAttribute("aria-label",b.title);
  });
}
export const keyboard:Record<string,string>={
  Escape:"pause", KeyP:"pause", KeyM:"panel",KeyC:"recenter", KeyI:"gyro", KeyV:"camera_next",
  KeyB:"airbrake",KeyG:"gear",KeyF:"flaps",KeyR:"radar",KeyH:"home",KeyQ:"next_weapon",
  KeyE:"start", KeyN:"waypoint", KeyO:"level",KeyT:"next_track",KeyL:"lock",
  KeyK:"arm",KeyX:"flare",KeyZ:"chaff",KeyJ:"jettison", KeyU:"canopy",
  KeyY:"systems",KeyTab:"route",Tab:"route",KeyA:"left",KeyD:"right",
  KeyW:"up",KeyS:"down",Comma:"trimDown",Period:"trimUp",Enter:"start",Space:"fire",
  ShiftLeft:"brake",ShiftRight:"brake", KeyParking:"parking",KeyBackquote:"reset_camera",
  Backquote:"reset_camera", Delete:"parking", Home:"parking",
};

export function pointerAxis(el:HTMLElement,update:(e:PointerEvent)=>void,release:()=>void) {
  let pointer=-1;
  const end=(e:PointerEvent)=>{
    if(e.pointerId===pointer){pointer=-1;release();}
  };
  el.onpointerdown=e=>{
    if(pointer>=0 || e.button!==0)return;
    e.preventDefault();el.setPointerCapture(pointer=e.pointerId);update(e);
  };
  el.onpointermove=e=>{if(e.pointerId===pointer)update(e);};
  el.onlostpointercapture=el.onpointerup=el.onpointercancel=end;
  return ()=>{
    if (pointer>=0 && el.hasPointerCapture(pointer))el.releasePointerCapture(pointer);
    pointer=-1;release();
  };
}

export function orbit(el:HTMLElement,move:(dx:number,dy:number,zoom:number)=>void,reset:()=>void) {
  const pointers=new Map<number,[number,number]>();
  const dist=()=>{
    const [a,b]=[...pointers.values()];
    return a&&b?Math.hypot(a[0]-b[0],a[1]-b[1]):0;
  };
  el.addEventListener("pointerdown",e=>{
    if((e.target as HTMLElement).closest("button,.flight-control,.acrylic,aside,nav"))return;
    el.setPointerCapture(e.pointerId);
    pointers.set(e.pointerId,[e.clientX,e.clientY]);
  });
  el.addEventListener("pointermove",e=>{
    const previous=pointers.get(e.pointerId);
    if(!previous)return;
    const before=dist();
    pointers.set(e.pointerId,[e.clientX,e.clientY]);
    if(before>5)move(0,0,clamp(dist()/before,.7,1.4));
    else if(pointers.size===1)move((e.clientX-previous[0])/innerHeight,(e.clientY-previous[1])/innerHeight,1);
  });
  for(const name of ["pointercancel","pointerup","lostpointercapture"])
    el.addEventListener(name,e=>pointers.delete((e as PointerEvent).pointerId));
  el.addEventListener("wheel",e=>{
    if((e.target as HTMLElement).closest("aside"))return;
    e.preventDefault();move(0,0,Math.exp(-.00165*e.deltaY));
  },{passive:false});
  el.addEventListener("dblclick",e=>{
    if(!(e.target as HTMLElement).closest("button,.acrylic,.flight-control"))reset();
  });
}

export class Pilot {
  private readonly keys=new Set<string>();
  private readonly clearers:(()=>void)[]=[];
  private readonly buttons:Action[]=[];
  private stick?:[number,number];
  private pedal?:number;
  private pose?:[number,number];
  private poseTime=0;
  private nativeStamp=-1;
  private reset=true;
  private fire=false;
  private brake=false;
  throttle=0;
  gyro=false;
  active=false;
  sensitive=1;
  inverted=false;
  camera=newCamera();
  constructor(private action:(cmd:string,value?:number)=>void,private say:(s:string)=>void){
    const lever=byId("power"),stick=byId("stick"),yaw=byId("yaw");
    this.clearers.push(pointerAxis(lever,e=>{
      const r=lever.querySelector("div")!.getBoundingClientRect();
      this.throttle=clamp((r.bottom-e.clientY)/r.height);
    },()=>{}));
    this.clearers.push(pointerAxis(stick,e=>{
      const r=stick.getBoundingClientRect();
      this.stick=[clamp(2.71*((e.clientX-r.x)/r.width-.5),-1),clamp(2.71*((e.clientY-r.y)/r.height-.5),-1)];
    },()=>{this.stick=undefined;}));
    this.clearers.push(pointerAxis(yaw,e=>{
      const r=yaw.querySelector("div")!.getBoundingClientRect();
      this.pedal=clamp((e.clientX-r.x)/r.width*2-1,-1);
    },()=>{this.pedal=undefined;}));
    this.clearers.push(pointerAxis(byId("trigger"),()=>{this.fire=true;},()=>{this.fire=false;}));
    this.clearers.push(pointerAxis(byId("brake"),()=>{this.brake=true;},()=>{this.brake=false;}));
    orbit(byId("flight"),(x,y,z)=>{
      if(!this.active)return;
      const orbit=[1,2,3].includes(this.camera.mode);
      this.camera.yaw=clamp(this.camera.yaw+(orbit?-1:1)*x*2.36/this.camera.zoom,-2.68,2.68);
      this.camera.pitch=clamp(this.camera.pitch+y*1.65/this.camera.zoom,-1.23,1.37);
      this.camera.zoom=clamp(this.camera.zoom*z,.72,2.8);
    },()=>this.camera=newCamera(this.camera.mode));
    window.addEventListener("keydown",e=>{
      if(!this.active || e.metaKey || e.ctrlKey || e.altKey)return;
      const code=e.code;
      if(/^Digit[1-7]$/.test(code)){if(!e.repeat)this.action("mode",+code.at(-1)!);}
      else if(/^F[1-7]$/.test(code)){if(!e.repeat)this.action("view_index",+code.at(-1)!-1);}
      else if(code.startsWith("Arrow") || ["KeyA","KeyD","KeyW","KeyS","Space","ShiftLeft","ShiftRight"].includes(code))
        this.keys.add(code);
      else if(keyboard[code]){if(!e.repeat)this.action(keyboard[code]);}
      else return;
      e.preventDefault();
    });
    window.addEventListener("keyup",e=>{this.keys.delete(e.code);});
    window.addEventListener("blur",()=>this.clear());
    screen.orientation?.addEventListener("change",()=>this.center());
  }
  clear(){
    this.keys.clear();
    for(const fn of this.clearers)fn();
    this.fire=this.brake=false;this.buttons.length=0;
    this.center();
  }
  center(){
    this.pose=undefined;this.reset=true;this.nativeStamp=-1;
  }
  private readPose=(e:DeviceOrientationEvent)=>{
    const a=screenAttitude(e.beta,e.gamma,screen.orientation?.angle??window.orientation??0);
    if(a){this.pose=[a.roll,a.pitch];this.poseTime=performance.now();}
  };
  async setGyro(on:boolean) {
    if(on===this.gyro)return;
    if(!on) {
      window.AirCombatNative?.sensors(false);
      window.removeEventListener("deviceorientation",this.readPose);
      this.gyro=false;this.center();return;
    }
    try {
      const api=window.DeviceOrientationEvent as typeof DeviceOrientationEvent & {requestPermission?:()=>Promise<string>};
      if(window.AirCombatNative){
        if(!window.AirCombatNative.sensors(true))throw Error();
      } else {
        if(!api || (api.requestPermission && (await api.requestPermission())!=="granted"))throw Error();
        window.addEventListener("deviceorientation",this.readPose);
      }
      this.gyro=true;this.poseTime=performance.now();this.center();
      this.say("保持舒适握姿，已启用姿态控制");
    } catch {this.say("无法读取姿态，请使用触控摇杆");}
  }
  enqueue(key:string,value=1){
    if(this.buttons.length<28)this.buttons.push([key,value]);
  }
  sample(dt:number,mode:number):SnapshotInput {
    const key=(neg:string,pos:string)=>Number(this.keys.has(pos))-Number(this.keys.has(neg));
    const roll=key("ArrowLeft","ArrowRight");
    const pitch=key("ArrowUp","ArrowDown");
    const ix=this.stick??(roll||pitch?[roll,pitch]:undefined);
    const direction=this.inverted?-1:1;
    if(this.gyro && window.AirCombatNative) {
      const vals=window.AirCombatNative.pose().split(",").map(Number);
      if(vals.length===3 && vals.every(Number.isFinite) && vals[0]!==this.nativeStamp) {
        this.poseTime=performance.now();this.nativeStamp=vals[0];this.pose=[vals[1],vals[2]];
      }
    }
    if(this.gyro && performance.now()-this.poseTime>2380){
      this.setGyro(false);this.say("姿态信号中断，已切换到摇杆");
    }
    const stick=this.readPad();
    this.throttle=clamp(this.throttle+dt*(key("KeyS","KeyW")*.491+stick.lever*.37));
    const touch=ix??stick.axes;
    const fresh=this.pose && performance.now()-this.poseTime<200;
    const pose=fresh?[this.pose![0],this.pose![1]*direction] as [number,number]:null;
    if(mode===5){
      this.enqueue("look_az",-this.camera.yaw/deg);
      this.enqueue("look_el",this.camera.pitch/deg);
    }
    const output:SnapshotInput={
      axes:{
        throttle:this.throttle,
        roll:touch?clamp(touch[0]*this.sensitive,-1):null,
        pitch:touch?clamp(touch[1]*this.sensitive*direction,-1):null,
        yaw:this.pedal??(key("KeyA","KeyD")||stick.rudder),
        brake:this.brake||this.keys.has("ShiftLeft")||this.keys.has("ShiftRight")||stick.brake?1:0,
        trigger:this.fire||this.keys.has("Space")||stick.fire,center:this.reset,pose,
      },
      buttons:this.buttons.splice(0),
    };
    this.reset=false;this.pose=undefined;
    return output;
  }
  private previous=0;
  private readPad(){
    const pad=navigator.getGamepads?.()?.find(p=>p?.connected);
    const out={axes:undefined as [number,number]|undefined,lever:0,rudder:0,brake:false,fire:false};
    if(!pad){this.previous=0;return out;}
    const response=(x=0)=>Math.sign(x)*clamp((Math.abs(x)-.103)/.897)**1.35;
    const btn=(n:number)=>pad.buttons[n]?.pressed;
    const x=response(pad.axes[0]),y=response(pad.axes[1]);
    if(x||y)out.axes=[x,y];
    out.rudder=response(pad.axes[2]);
    out.lever=-response(pad.axes[3]);
    out.brake=!!btn(6);out.fire=!!btn(7);
    let mask=0;
    for(const [i,action] of [[0,"next_track"],[1,"flare"],[2,"gear"],[3,"next_weapon"],[5,"camera_next"],[9,"pause"]] as const){
      const bit=1<<i;
      if(btn(i)){mask|=bit;if(!(this.previous&bit))this.action(action);}
    }
    this.previous=mask;
    return out;
  }
  display(f:Frame){
    const lever=byId("power"),knob=document.querySelector<HTMLElement>("#stick i")!;
    const amount=Math.round(this.throttle*100);
    lever.style.setProperty("--throttle",amount+"%");
    lever.querySelector("strong")!.textContent=amount+"%";
    lever.setAttribute("aria-valuenow",String(amount));
    lever.classList.toggle("wet",amount>84);
    const [x,y,z]=f.state.axes;
    const unit=Math.max(1,Math.hypot(x,y));
    knob.style.left=50+33*x/unit+"%";knob.style.top=50+33*y/unit+"%";
    byId("yaw").style.setProperty("--pedal",50+50*z+"%");
    byId("yaw").setAttribute("aria-valuenow",String(Math.round(100*z)));
  }
}
