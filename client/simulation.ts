// SPDX-License-Identifier: GPL-3.0-or-later
import {initialPanel,type Instruments} from "./state";
import type {PlayerId} from "./render/livery";
import type {V} from "./render/geometry";

export const scenarios=["自由飞行","冷机启动","跑道起飞","进近着陆","编队训练","空中拦截","对地靶场","损伤返航","空中对抗"];
export const weather=["晴空","疏云","阴天","阵雨"];
export const kits=["对空混合","近距训练","对地练习","无外挂"];
export const weapons=["空挂架","机炮","AIM-9L","AIM-9M","R-60M","R-73","AIM-7","R-27R","火箭巢","练习弹"];
export const stages=["停车","起动机","点火","运行","减速","故障"];
export const inhibits=["","检查电源","油门回慢车","缺少燃油","发动机损伤","启动超时","等待启动器"];
export const seekers=["保险","待命","准备中","搜索","截获中","跟踪","失锁"];
export const endings=["飞行中","机体损毁","落水","已弹射","飞出地图","仿真异常"];

export interface Settings {
  aircraft:PlayerId;
  scenario:number;
  weather:number;
  hour:number;
  fuel:number;
  loadout:number;
  runway:number;
  assist:boolean;
  seed:number;
  opponent:string;
  wingman:string;
}
export const defaultFlight:Settings={
  aircraft:"F-20",scenario:0,weather:1,hour:16.5,runway:0,loadout:0,
  fuel:.75,assist:true,seed:20,opponent:"MiG-29A",wingman:"F-5E"
};

interface Section {
  id:number;
  health:number;
  detached:boolean;
  fire:number;
  center?:V;
  half?:V;
  offsets?:V[];
}
export interface Pose {
  slot:number;
  id:string;
  team:number;
  end:number;
  position:V;    // latitude, longitude, MSL height
  velocity:V;    // local east, up, south
  angles:V;      // bank, pitch, heading (degrees)
  gear:number;
  wheel:V;
  compression:V;
  surfaces:[number,number,number,number,number,number];
  canopy:number;
  sweep:number;
  lamps:boolean;
  motors:V[];
  mounts:V[];
  damage:Section[];
  flex:[V,V];
  tailFlex:number;
}
export type Avionics = Omit<Instruments,"controls" | "engines">&{
  battery:boolean;
  gearDown:boolean;
  gearLock:number;
  flaps:number;
  airbrake:number;
  assist:boolean;
  level:boolean;
  armed:boolean;
  weapon:number;
  rack:number;
  rounds:number;
  flares:number;
  chaff:number;
  seeker:number;
  signal:number;
  quality:number;
  locked:boolean;
  cue:[number,number];
  waypoint:V;
  wp:number;
  mass:number;
  hits:number;
  score:number;
  sink:number;
  blackout:number;
  redout:number;
  gLock:boolean;
  broken:number;
  behavior:string;
  axes:V;
  engines:(Instruments["engines"][0]&{run:boolean})[];
};
export interface FlightEvent {
  key:string; tick:number; actor:number; target:number; part:number; weapon:number;
  value:number; position:V;
}
export interface Frame {
  tick:number;
  slot:number;
  own:Pose;
  state:Avionics;
  peers:Pose[];
  objects:{id:number;owner:number;type:number;position:V;velocity:V;age:number}[];
  debris:{owner:number;part:number;position:V;angles:V;age:number}[];
  decoys:{hot:boolean;position:V;age:number}[];
  events:FlightEvent[];
  objective:number;
  practice:V;
  hit:boolean;
}
export interface Axes {
  throttle:number;
  roll:number|null;
  pitch:number|null;
  yaw:number;
  brake:number;
  pose:[number,number]|null;
  center:boolean;
  trigger:boolean;
}
export type Action=[string,number];
export interface SnapshotInput {axes:Axes;buttons:Action[]}
export function toPose(plane:Pose,time:number) {
  const motors=plane.motors;
  const left=motors[0]??[0,1,0],right=motors[1]??[0,1,0];
  const [steer,roll,pitch,yaw,flap,speedBrake]=plane.surfaces;
  const slots=(i:number)=>{
    const live=(index:number)=>plane.mounts[index][1]<2;
    return (live(i)?1:0)|(live(i+2)?2:0);
  };
  return {
    gear:plane.gear,compression:plane.compression,wheel:plane.wheel,steer,roll,pitch,yaw,flap,speedBrake,
    power:[left[0],right[0]] as [number,number],nozzle:[left[1],right[1]] as [number,number],
    burner:[left[2],right[2]] as [number,number],stores:[slots(0),slots(1)] as [number,number],
    canopy:plane.canopy,lamps:plane.lamps,time,flex:plane.flex,tailFlex:plane.tailFlex,
    mounts:plane.mounts,
  };
}

export function panelOf(frame:Frame):Instruments {
  const view = initialPanel(frame.state.id);
  Object.assign(view,{...frame.state,engines:[frame.state.engines[0],frame.state.engines[1]??view.engines[1]]});
  view.controls=toPose(frame.own,frame.state.time);
  return view;
}

interface WasmModule {
  FS:{ mkdirTree:(path:string)=>void;writeFile:(path:string,b:Uint8Array)=>void };
  cwrap:(fn:string,ret:string|null,types:string[])=> (...args:(string|number)[])=>any;
}
type NativeShell = {
  request:(message:string)=>string;
  sensors:(enabled:boolean)=>boolean;
  pose:()=>string;
};
declare global {interface Window { AirCombatNative?:NativeShell; }}

export class Simulator {
  private constructor(private invoke:(request:string)=>string,readonly backend:string,
                      public dispose:()=>void=()=>{}) {}
  static async open(heights:Uint8Array) {
    const native=window.AirCombatNative;
    if(native)return new Simulator(msg=>native.request(msg),"Android · C++");
    const library=new URL("aircombat.mjs",location.href).href;
    const init=(await import(library)).default;
    const module:WasmModule=await init({print:()=>{}});
    module.FS.mkdirTree("/data/terrain");
    module.FS.writeFile("/data/terrain/strait.acd",heights);
    const handle=module.cwrap("ac_open","number",["string"])("/data");
    if(!handle)throw Error("本地仿真引擎未就绪");
    const send=module.cwrap("ac_request","string",["number","string"]);
    const close=module.cwrap("ac_close",null,["number"]);
    return new Simulator(q=>send(handle,q),"WebAssembly",()=>close(handle));
  }
  request<T>(message:Record<string,unknown>):T {
    const result=JSON.parse(this.invoke(JSON.stringify(message)));
    if(!result.ok)throw Error(result.error);
    return result;
  }
  start(config:Settings) {return this.request<Frame>({op:"start",config});}
  advance(steps:number,input:SnapshotInput) {return this.request<Frame>({op:"frame",steps,...input});}
}
