// SPDX-License-Identifier: GPL-3.0-or-later
import {parked, type JetPose} from "./render/mechanics";
import type {AircraftId} from "./render/livery";

export const modes = [
  ["导航","NAV","航路导航"], ["搜索","A/A","对空搜索"], ["垂扫","V/S","垂直扫描"],
  ["轴向","BST","轴向截获"], ["头瞄","HMS","头盔指向"], ["导引","SKR","导引头跟踪"], ["对地","A/G","对地训练"],
] as const;

export interface Engine {
  n1:number;
  n2:number;
  egt:number;       // deg C
  oil:number;       // psi
  thrust:number;    // N
  flow:number;      // kg/hour
  stage:number;
  inhibit:number;
  health:number;
  fire:number;
}

export interface Track {
  id:number;
  bearing:number;    // true, deg
  elevation:number;  // deg
  distance:number;   // m
  friendly:boolean;
  selected:boolean;
  locked:boolean;
}

export interface Instruments {
  id:AircraftId;
  time:number;
  powered:boolean;
  generator:boolean;
  volts:number;
  pressure:[number,number];
  roll:number;
  pitch:number;
  heading:number;
  cas:number;        // m/s
  tas:number;
  altitude:number;   // metres
  agl:number;
  mach:number;
  alpha:number;
  beta:number;
  climb:number;      // m/s
  nz:number;
  fuel:number;       // kg
  brake:number;
  parking:boolean;
  wow:boolean;
  throttle:number;
  trim:number;
  stalls:boolean;
  overload:boolean;
  lowFuel:boolean;
  mode:number;
  bearing:number;     // to waypoint
  range:number;       // to waypoint, m
  radar:boolean;
  scanAngle:number;
  tracks:Track[];
  engines:[Engine,Engine];
  controls:JetPose;
}

export function initialPanel(id:AircraftId):Instruments {
  const off:Engine={n1:0,n2:0,egt:22,oil:0,thrust:0,flow:0,stage:0,inhibit:0,health:1,fire:0};
  return {
    id,time:0,powered:false,generator:false,volts:0,pressure:[0,0],
    roll:0,pitch:0,heading:0,cas:0,tas:0,altitude:0,agl:0,mach:0,alpha:0,beta:0,climb:0,
    nz:1,fuel:0,brake:1,parking:true,wow:true,throttle:0,trim:0,stalls:false,
    overload:false,lowFuel:false,mode:1,bearing:0,range:0,radar:false,scanAngle:0,tracks:[],
    engines:[{...off},{...off}],controls:parked(),
  };
}

export function wrapAngle(x:number) {
  return x-360*Math.floor((x+180)/360);
}
