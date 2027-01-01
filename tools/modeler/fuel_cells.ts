// SPDX-License-Identifier: GPL-3.0-or-later
// Internal fuel tanks of every type, from the volumes that the flight model,
// the feed system and the drain walls use. The boxes named tank1 to tank3 in
// data/installations.json are only the bays around the pickups.
import * as T from "three";
import {batch,box,color,foil,group,line,lerp,rod,tau,type Rib,type V} from "./geometry";
import table from "../../data/fuel-tanks.json";
import fleet from "../../data/fleet.json";
import installations from "../../data/installations.json";
import {vessels} from "./tank_vessels";
import {wetWing} from "./wet_wing";
import {installHardware} from "./installation_hardware";
import plans from "../../data/tank-plans.json";

type Bay={inner_m:number;outer_m:number;front:number;back:number;depth_fraction:number};
type Entry={wing?:Bay[];root?:Bay[];cells?:[number,V,V][];form?:string};

// Mean depth of the foil() section between two chord fractions.
function fullness(front:number,back:number){
  let sum=0;
  for(let i=0;i<200;i++){
    const u=lerp(front,back,(i+.5)/200);
    sum+=2*(1.49*Math.sqrt(u)-.63*u-1.758*u**2+1.421*u**3-.5075*u**4);
  }
  return sum/200;
}

export function fuelCells(key:string,parts:T.Group[]){
  const entry=(table.aircraft as unknown as Record<string,Entry>)[key];
  if(!entry||!parts.length)return;
  const {ribs,division}=fleet[key as keyof typeof fleet].plan as unknown as {ribs:Rib[];division:number};
  const skin=color("#877953",.91,.1),frame=color("#3c4648",.47,.43),pipe=color("#c4d1d9",.18,.86);
  const seam=ribs[division][0];
  const inside=(part:number,name:string)=>{
    const g=group(parts[part],name);
    g.userData.internals=true;
    return g;
  };
  const wing=(bay:Bay,name:(side:number)=>string)=>{
    const scale=bay.depth_fraction/fullness(bay.front,bay.back);
    const at=(x:number):Rib=>{
      let j=1;while(j+1<ribs.length&&ribs[j][0]<x)j++;
      const a=ribs[j-1],b=ribs[j],t=(x-a[0])/(b[0]-a[0]);
      const row=a.map((v,i)=>lerp(v,b[i],t)) as Rib;
      row[0]=x;
      // foil() adds .012 of the depth to each face.
      row[4]*=scale*.976;
      return row;
    };
    for(const side of [-1,1])for(const outer of [0,1]){
      // The outer cell leaves with its wing panel.
      const start=outer?Math.max(seam,bay.inner_m):bay.inner_m,end=outer?bay.outer_m:Math.min(seam,bay.outer_m);
      if(end-start<.01)continue;
      const cell=inside((outer?5:3)+(side>0?1:0),name(side)+(outer?" outer":""));
      const bounds={front:bay.front,rear:bay.back,pivot:[0,0,0] as V};
      foil(cell,skin,[start,...ribs.map(r=>r[0]).filter(x=>x>start&&x<end),end].map(at),side,bounds);
      const pattern=plans.aircraft[key as keyof typeof plans.aircraft];
      const layout=pattern && "ribs" in pattern ? pattern.ribs : undefined;
      const panels=layout?.reduce((a,b)=>a+b,0)??Math.ceil((bay.outer_m-bay.inner_m)/1.06);
      const count=Math.max(1,Math.round(panels*(end-start)/(bay.outer_m-bay.inner_m)));
      for(let k=1;k<count;k++){
        const x=lerp(start,end,k/count),plates=[at(x-.012),at(x+.012)];
        for(const row of plates)row[4]*=1.02;
        foil(cell,frame,plates,side,bounds);
      }
    }
  };
  if(entry.form)wetWing(key,parts);
  else{
    for(const bay of entry.wing??[])wing(bay,s=>s<0?"tank1 bay":"tank2 bay");
    for(const bay of entry.root??[])wing(bay,()=>"tank3 bay");
  }
  if(key in plans.aircraft && (!entry.form || entry.cells))
    throw Error(key+" requires closed compartments for the installed model");
  if(entry.form)vessels(key,parts);
  const body=new Map<number,T.Group>();
  for(const [part,at,half] of entry.cells??[]){
    if(!body.has(part))body.set(part,inside(part,"tank3 bay"));
    // Old scenes outside the active inventory retain their legacy wall.
    box(body.get(part)!,skin,at,half.map(v=>2*v-.008) as V,Math.min(.02,.3*Math.min(...half)));
  }
  for(const row of (installations as unknown as Record<string,[string,number,V,V][]>)[key]??[]){
    const [name,part,at,[w,h,d]]=row;
    if(!name.startsWith("tank"))continue;
    const unit=group(parts[part],name,at);
    unit.userData.internals=true;
    // Pickup at the low inner corner and its riser, as in Systems::fuel_network().
    const x=name==="tank3"?0:-w*.53*Math.sign(at[0]),r=Math.min(.115,w*.39,d*.51,h*.70);
    const shell=color("#758894",.32,.72),seal=color("#414d48",.73,.1),coupling=color("#be995b",.44,.55);
    const z=.018*d,base=-.94*h;
    rod(unit,seal,[x,-h*.991,z],[x,base+.18*r,z],.91*r,.91*r,24);
    for(let j=0;j<18;j++){
      const u=tau*j/18,dx=.89*r*Math.cos(u),dz=.89*r*Math.sin(u);
      rod(unit,pipe,[x+dx,-h*.991,z+dz],[x+dx,base+.19*r,z+dz],r*.029,r*.029,5);
    }
    rod(unit,shell,[x,base+.18*r,z],[x,base+.89*r,z],.85*r,.72*r,24);
    rod(unit,coupling,[x,base+.88*r,z],[x,base+1.063*r,z],.47*r,.44*r,8);
    if(entry.form){
      // Continue into the standpipe at the measured upper wall. Its
      // flange and the four supports are part of installation_hardware.
      rod(unit,pipe,[x,base+.97*r,z],[x,0,z],r*.253,r*.253,12);
      rod(unit,frame,[x,-.064*h,z],[x,.01*h,z],r*.367,r*.367,8);
    }else{
      line(unit,pipe,[[x,base+.97*r,z],[x,-h*.13,z],[x,0,-d*.3],[x,0,-d*.79]],r*.26,9,4);
      rod(unit,frame,[x,0,-d*.72],[x,0,-d*.84],r*.385,r*.385,12);
    }
    batch(unit,false);
  }
  installHardware(key,parts);
}
