// SPDX-License-Identifier: GPL-3.0-or-later
// Internal fuel tanks of every type, from the volumes that the flight model,
// the feed system and the drain walls use. The boxes named tank1 to tank3 in
// data/installations.json are only the bays around the pickups.
import * as T from "three";
import {box,color,foil,group,line,lerp,rod,type Rib,type V} from "./geometry";
import table from "../../data/fuel-tanks.json";
import fleet from "../../data/fleet.json";
import installations from "../../data/installations.json";

type Bay={inner_m:number;outer_m:number;front:number;back:number;depth_fraction:number};
type Entry={wing?:Bay[];root?:Bay[];cells?:[number,V,V][]};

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
      const count=Math.ceil((end-start)/1.06);
      for(let k=1;k<count;k++){
        const x=lerp(start,end,k/count),plates=[at(x-.012),at(x+.012)];
        for(const row of plates)row[4]*=1.02;
        foil(cell,frame,plates,side,bounds);
      }
    }
  };
  for(const bay of entry.wing??[])wing(bay,s=>s<0?"tank1 bay":"tank2 bay");
  for(const bay of entry.root??[])wing(bay,()=>"tank3 bay");
  const body=new Map<number,T.Group>();
  for(const [part,at,half] of entry.cells??[]){
    if(!body.has(part))body.set(part,inside(part,"tank3 bay"));
    // Bladder walls stand a little inside the volume that they fill.
    box(body.get(part)!,skin,at,half.map(v=>2*v-.008) as V,Math.min(.02,.3*Math.min(...half)));
  }
  for(const row of (installations as unknown as Record<string,[string,number,V,V][]>)[key]??[]){
    const [name,part,at,[w,h,d]]=row;
    if(!name.startsWith("tank"))continue;
    const unit=group(parts[part],name,at);
    unit.userData.internals=true;
    // Pickup at the low inner corner and its riser, as in Systems::fuel_network().
    const x=-w*.53*Math.sign(at[0]),r=Math.min(.03,.3*h);
    rod(unit,frame,[x,-h*.97,d*.018],[x,-h*.4,d*.018],r);
    line(unit,pipe,[[x,-h*.4,d*.018],[x,0,-d*.3],[x,0,-d*.8]],r*.4,6,4);
  }
}
