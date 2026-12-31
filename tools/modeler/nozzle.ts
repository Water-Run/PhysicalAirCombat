// SPDX-License-Identifier: GPL-3.0-or-later
// Exposed exhaust of the reheated fighters. The entries are metres read from
// a photograph of the type. The native skin shader hinges every moving petal
// at 18% of the depth, so a longer petal also needs a deeper pipe.
import * as T from "three";
import {color,group,lerp,loft,mesh,quad,ring,rod,surface,tau,type Station,type V} from "./geometry";

export interface Shroud {
  exit:number;    // outer lip radius, share of the pipe radius
  overlap:number; // share of the travel covered by the outer petals
  throat:number;  // narrowest inner radius, share of the pipe radius
  spokes:number;  // radial gutters of the flame holder
  // Fixed metal rings ahead of the petals, as distances from the hinge plane.
  bands?:{from:number;to:number;start:number;end:number;tone:Tone}[];
}
// The sleeve is the fixed ring from inside the tail skin to the petals. Its
// front and rear radii are shares of the pipe radius.
export interface Nozzle {radius:number;depth:number;petals:number;shroud?:Shroud;sleeve?:[number,number]}
export type Tone="burnt"|"straw"|"slate"|"bright";

const hinge=.18;
const plain=(radius:number,depth:number,petals=18):Nozzle=>({radius,depth,petals});
const forms:Record<string,Nozzle>={
  "F-15C":plain(.594,1.067,15),
  // These tails close to within a few millimetres of the pipe, so the sleeve
  // starts smaller and widens only once it is clear of the skin.
  "F-20":{...plain(.446,.709),sleeve:[.915,.985]},"F-5A":{...plain(.287,.618),sleeve:[.955,.985]},
  "F-5E":{...plain(.309,.644),sleeve:[.95,.985]},
  // Polish 105 in side view and N29UB from astern: sixteen broad petals over
  // a longer inner set, one metre from the last ring to the lip.
  "MiG-29A":{radius:.506,depth:1.224,petals:16,
    shroud:{exit:.93,overlap:.885,throat:.665,spokes:12}},
};
export const nozzleOf=(id:string):Nozzle=>forms[id]??plain(.309,.644);

export const sleeveOf=(form:Nozzle,z:number)=>{
  const [front,rear]=form.sleeve??[1.034,1];
  return form.radius*lerp(front,rear,Math.min(1,Math.max(0,(z/form.depth+.22)/.375)));
};
// Turn the last skin ring inwards to just short of the sleeve. Steps must be
// those of the skin, or the two outlines weave through each other.
export function tailLip(parent:T.Object3D,paint:T.Material,end:Station,id:string,pos:V,steps:number){
  const z=end[0]+.018,r=sleeveOf(nozzleOf(id),z-pos[2])+.002;
  loft(parent,paint,[end,[z,r,pos[1]-r,pos[1]+r,pos[0]]],steps);
}

export function tones():Record<Tone,T.MeshStandardMaterial>{
  return {burnt:color("#3e3a37",.53,.58),straw:color("#514a40",.5,.6),
    slate:color("#36393b",.62,.48),bright:color("#7d7a72",.5,.58)};
}

// Bare outer rings are duller and lighter than the sooted petals. In open shade
// the parked aircraft shows them at about 1.7 times the petal luminance.
export function casing():Record<Tone,T.MeshStandardMaterial>{
  return {burnt:color("#5d564f",.7,.2),straw:color("#6d614e",.68,.22),
    slate:color("#54575a",.7,.2),bright:color("#7d7a72",.5,.58)};
}
export function shroud(fixed:T.Object3D,moving:T.Object3D,form:Nozzle,
                       metal:Record<Tone,T.Material>,dark:T.Material,bore:T.Material){
  const {radius:r,depth,petals,shroud:s}=form;
  if(!s)return;
  const seat=hinge*depth;
  const rings=casing();
  for(const b of s.bands??[])
    rod(fixed,rings[b.tone],[0,0,seat-b.from],[0,0,seat-b.to],b.start,b.end,72,true);
  const at=(a:number,rad:number,f:number):V=>[Math.cos(a)*rad,Math.sin(a)*rad,lerp(seat,depth,f)];
  const outer=(f:number)=>r*lerp(.998,s.exit,f)+r*.012*Math.sin(Math.PI*f);
  const step=tau/petals;
  // Broad outer plates. One edge rides over its neighbour, which leaves the
  // shadow line seen on the parked aircraft.
  for(const tone of ["burnt","slate"] as const){
    const pts:number[]=[],uv:number[]=[],idx:number[]=[];
    for(let j=0;j<petals;j++){
      if((j%5===2||j%7===4)!==(tone==="slate"))continue;
      const rows=6,cols=4,first=pts.length/3;
      for(let k=0;k<=rows;k++)for(let c=0;c<=cols;c++){
        const f=k/rows*s.overlap,u=c/cols;
        pts.push(...at((j+lerp(-.03,1.015,u))*step,outer(f)+lerp(.0065,-.001,u),f));
        uv.push(u,k/rows);
        if(k&&c){
          const n=first+k*(cols+1)+c,b=n-cols-1;
          idx.push(b-1,b,n,b-1,n,n-1);
        }
      }
    }
    mesh(moving,surface(pts,uv,idx),metal[tone]);
  }
  for(let j=0;j<petals;j++){
    const a=j*step;
    // Rolled aft edge of the plate and its short stiffener.
    // Follow the plate's own arc. One flat chord leaves a slit above it.
    for(let c=0;c<4;c++){
      const edge=(u:number,drop:number)=>at(a+lerp(-.03,1.015,u)*step,
        outer(s.overlap)+lerp(.0065,-.001,u)-drop,s.overlap);
      quad(moving,dark,[edge(c/4,0),edge((c+1)/4,0),edge((c+1)/4,.018),edge(c/4,.022)]);
    }
    rod(moving,dark,at(a+.5*step,outer(.06)+.003,.06),at(a+.5*step,outer(.31)+.003,.31),.006,.004,6);
  }
  // Inner petals project past the plates with a serrated lip.
  const leaves=petals*2,arc=tau/leaves;
  for(let j=0;j<leaves;j++){
    const a=j*arc,reach=j%2?.985:1.,q=outer(1.)-(j%2?.019:.013);
    const front=outer(.62)-.026;
    const plate:[V,V,V,V]=[at(a-.02*arc,front,.62),at(a+1.04*arc,front,.62),at(a+.97*arc,q,reach),at(a+.05*arc,q,reach)];
    quad(moving,j%2?metal.straw:metal.burnt,plate);
  }
  // Converging and diverging walls, seen from astern.
  const inside=(f:number)=>r*(f<.42?lerp(.842,s.throat,Math.sin(f/.42*Math.PI*.5)):
    lerp(s.throat,s.exit-.052,Math.sin((f-.42)/.58*Math.PI*.5)));
  const wall=[0,.1,.2,.3,.42,.55,.7,.85,.985];
  for(let k=1;k<wall.length;k++)
    rod(moving,k<4?bore:k%2?metal.slate:metal.burnt,[0,0,lerp(seat,depth,wall[k-1])],[0,0,lerp(seat,depth,wall[k])],
      inside(wall[k-1]),inside(wall[k]),72,true);
  for(let j=0;j<leaves;j++){
    const a=j*arc;
    rod(moving,dark,at(a,inside(.46)-.004,.46),at(a,inside(.97)-.003,.97),.005,.0035,5);
  }
  rod(moving,dark,[0,0,lerp(seat,depth,.985)],[0,0,lerp(seat,depth,.982)],inside(.985),outer(1.)-.012,72,true);
  // Flame holder: a hub and radial gutters tied by one ring.
  const holder=group(fixed,"flame holder",[0,0,-depth*.03]);
  rod(holder,dark,[0,0,-.03],[0,0,.03],r*.17,r*.15,32);
  for(let j=0;j<s.spokes;j++){
    const a=j*tau/s.spokes,p=(rad:number,z:number):V=>[Math.cos(a)*rad*r,Math.sin(a)*rad*r,z];
    rod(holder,metal.slate,p(.15,.012),p(.80,-.012),.017,.014,6);
  }
  ring(holder,metal.slate,[0,0,0],r*.5,.012,64);
}
