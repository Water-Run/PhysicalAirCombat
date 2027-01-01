// SPDX-License-Identifier: GPL-3.0-or-later
// Internal frames, equipment envelopes and moving single-engine exhaust.
import * as T from "three";
import installations from "../../data/installations.json";
import shell from "../../data/shells/J-10A.json";
import {box,bulb,disc,group,hoop,lerp,line,quad,ring,rod,sectionPoint,station,tau,type Rib,type Station,type V} from "./geometry";
import type {DragonFinish} from "./firebird_finish";

function disk(parent:T.Group,p:DragonFinish,z:number,r:number,forward:boolean){
  const s=forward?-1.:1.;
  const rotor=group(parent,"front fan",[0,.086,z]);
  rotor.userData.engine=0;
  rotor.userData.side=s;
  rod(rotor,p.frame,[0,0,0],[0,0,.14*s],r*.317,r*.072,32);
  const point=(angle:number,radius:number,offset:number):V=>
    [Math.sin(angle)*r*radius,Math.cos(angle)*r*radius,s*offset];
  for(let k=0;k<32;k++){
    const a=k*tau/32;
    quad(rotor,k%2?p.steel:p.dark,[point(a,.304,.021),point(a+.164,.304,.044),
      point(a+.254,.952,.024),point(a+.106,.957,.003)]);
    rod(rotor,p.chrome,point(a,.319,.035),point(a+.108,.942,.016),.0028,.002,6);
  }
  ring(rotor,p.steel,[0,0,0],r*.971,.009,56);
  ring(rotor,p.dark,[0,0,s*.038],r*.283,.007,32);
}

export function dragonNozzle(parent:T.Group,p:DragonFinish){
  const neck=shell.nozzle as V,depth=shell.nozzleLength;
  const base=group(parent,"jet pipe",neck);
  const sleeve=group(base,"exhaust collar");
  const radius=.584,hinge=.18*depth;
  // The collar stays 4 mm inside the last skin ring, at z .087 here. The skin
  // turns in to meet it (firebird.ts). Both have 80 sides.
  rod(sleeve,p.dark,[0,0,-.116],[0,0,.042],.606,.590,80,true);
  rod(sleeve,p.casing,[0,0,.042],[0,0,hinge],.590,radius,80,true);
  for(const z of [.117,hinge-.008])ring(sleeve,p.steel,[0,0,z],.591-.042*(z-.042),.006,80);
  // The liner and petals use an identical zero-motion circle. Native
  // outlet deformation starts here, keeping the collar stationary.
  const throat=group(base,"nozzle liner");
  rod(throat,p.cavity,[0,0,-.61],[0,0,hinge],.488,.511,72,true);
  disc(throat,p.core,[0,0,-.609],.489,72);
  const at=(a:number,r:number,z:number):V=>[r*Math.cos(a),r*Math.sin(a),z];
  // The annular support closes the space between the exhaust liner and
  // the fixed sleeve without capping the gas path through the centre.
  for(let j=0;j<80;j++){
    const a=j*tau/80,b=(j+1)*tau/80,z=hinge-.042;
    quad(sleeve,p.dark,[at(a,.507,z),at(a,.584,z),at(b,.584,z),at(b,.507,z)]);
  }
  for(let j=0;j<24;j++){
    const a=j*tau/24;
    quad(throat,p.hot[1],[at(a,.037,-.564),at(a+.202,.052,-.563),
      at(a+.313,.466,-.547),at(a+.134,.466,-.519)]);
  }
  for(const r of [.131,.219,.325,.432])ring(throat,p.dark,[0,0,-.375],r,.009,48);
  ring(throat,p.ring,[0,0,-.329],.414,.011,64);
  for(let j=0;j<10;j++){
    const a=j*tau/10;
    rod(throat,p.steel,at(a,.108,-.364),at(a,.465,-.364),.009,.009,8);
  }
  const outer=group(base,"variable nozzle");
  outer.userData.extension=depth;
  outer.userData.engine=0;
  rod(outer,p.cavity,[0,0,hinge],[0,0,depth-.036],.511,.362,72,true);
  rod(outer,p.dark,[0,0,depth-.036],[0,0,depth],.362,.389,72,true);
  rod(outer,p.steel,[0,0,depth],[0,0,depth-.027],.389,.414,72,true);
  rod(outer,p.dark,[0,0,depth-.027],[0,0,hinge],.401,.553,72,true);
  for(let j=0;j<18;j++){
    const a=j*tau/18,d=tau/18;
    quad(outer,p.hot[j%3],[at(a,.581,hinge),at(a+d*.951,.581,hinge),
      at(a+d*.879,.413,depth-.027),at(a+.071*d,.413,depth-.027)]);
    quad(outer,p.hot[(j+2)%3],[at(a-.085*d,.578,hinge),at(a+.026*d,.578,hinge),
      at(a+.052*d,.406,depth-.037),at(a-.087*d,.406,depth-.037)]);
    rod(outer,p.steel,at(a+.483*d,.581,hinge),at(a+.483*d,.519,depth*.475),.009,.006,8);
    rod(outer,p.dark,at(a+.483*d,.519,depth*.475),at(a+.483*d,.457,depth*.789),.006,.004,8);
  }
  ring(outer,p.dark,[0,0,depth-.019],.406,.008,72);
  const plume=group(base,"plume",[0,0,depth-.004]);
  plume.userData.engine=0;
  plume.userData.extension=.362;
  plume.userData.motion={exit_m:depth};
}

export function dragonInterior(parts:T.Group[],p:DragonFinish,hull:Station[],ribs:Rib[]){
  const ins=new Map<number,T.Group>();
  const inner=(index:number)=>{
    if(ins.has(index))return ins.get(index)!;
    const g=group(parts[index],"internal frames");
    g.userData.internals=true;
    ins.set(index,g);
    return g;
  };
  const [fore,aft]=shell.seams;
  for(const [part,start,end] of [[1,-6.91,fore],[0,fore,aft],[2,aft,5.465]]){
    const carrier=inner(part);
    const shellAt=(z:number):Station=>{
      const [q,w,lo,hi,c,k]=station(hull,z);
      // Route frames behind the depressed brake wells, including the
      // return lip. The original uniform setback crossed their floors.
      const recess=part===2?Math.max(0,Math.min(1,(z-3.56)/.38,(5.45-z)/.21)):0;
      const inset=.062+.066*recess;
      return [q,w*(.91-.084*recess),lo+inset,hi-inset,c,k];
    };
    const count=Math.ceil((end-start)/.415);
    for(let j=0;j<=count;j++){
      const z=lerp(start,end,j/count);
      if(part===1 && z< -3.55 && z> -6.0)continue;
      if(part===0 && z> -1.2 && z<1.1)continue;
      hoop(carrier,p.wall,shellAt(z),.012,-Math.PI,Math.PI,28);
    }
    for(let i=0;i<16;i++){
      const angle=(i+.5)*tau/16;
      if(part===1 && Math.cos(angle)>.16)continue;
      if(part===0 && Math.cos(angle)<-.44)continue;
      const points=Array.from({length:count+1},(_,k)=>sectionPoint(shellAt(lerp(start,end,k/count)),angle));
      line(carrier,i%4?p.wall:p.steel,points,i%4?.008:.013,6,1);
    }
  }
  for(const [k,side] of [-1,1].entries()){
    const point=(r:Rib,u:number):V=>[side*r[0],r[3],lerp(r[1],r[2],u)];
    for(let i=1;i<ribs.length;i++){
      const a=ribs[i-1],b=ribs[i],carrier=inner(i<=4?3+k:5+k);
      for(const d of [.213,.517,.724]){
        const radius=Math.min(.021,a[4]*.067);
        rod(carrier,p.steel,point(a,d),point(b,d),radius,radius*.92,10);
      }
      for(let j=0;j<3;j++){
        const row=a.map((q,index)=>lerp(q,b[index],j/3)) as Rib;
        rod(carrier,p.wall,point(row,.139),point(row,.778),Math.min(.013,row[4]*.078),.008,8);
      }
    }
    // The torque tube begins inside the journal and turns with the leaf.
    // An unparented carrier used to project through the tilted airfoil
    // as soon as its internal structure was exposed.
    const moving=parts[9+k].getObjectByName("stabilator")!;
    const canard=group(moving,"internal frames");
    canard.userData.internals=true;
    const along=(d:number):V=>[side*d,shell.tailSlope*d,0];
    rod(canard,p.dark,along(.039),along(.482),.026,.019,16,true);
    for(const d of [.095,.216,.391]){
      const [x,y,z]=along(d);
      rod(canard,p.steel,[x,y,z-.413],[x,y,z+.262],.01,.008,12);
    }
    const run:V[]=[[side*.622,.300,fore],[side*.632,.348,-2.211],[side*.610,.438,-1.139],
      [side*.614,.352,.446],[side*.652,.242,1.523],[side*.621,.218,aft]];
    for(const shift of [-.052,0,.046]){
      line(inner(0),shift===0?p.brass:p.chrome,run.map(([x,y,z])=>[x,y+shift,z] as V),.011,8);
    }
  }
  const engine=inner(7);
  // Components lie in installation space and remain attached to the engine
  // carrier when it detaches. The intake rotor is visible through the duct.
  disk(parts[7],p,2.091,.481,true);
  for(const [a,b,r0,r1,mat] of [[2.115,2.62,.49,.446,p.dark],[2.62,3.451,.445,.376,p.steel],
    [3.451,4.032,.38,.435,p.hot[2]],[4.032,4.655,.437,.476,p.dark],[4.655,5.44,.478,.515,p.hot[0]]] as const){
    rod(engine,mat,[0,.086,a],[0,.086,b],r0,r1,48,true);
    ring(engine,p.steel,[0,.086,a],r0,.014,48);
    for(let j=0;j<8;j++){
      const t=j*tau/8;
      rod(engine,p.brass,[r0*Math.cos(t),.086+r0*Math.sin(t),a],
        [r1*Math.cos(t),.086+r1*Math.sin(t),b],.0065,.005,8);
    }
  }
  for(const z of [2.738,2.987,3.197,4.211,4.432])disk(engine,p,z,.374,false);
  for(const [name,part,at,half] of installations["J-10A"]){
    const key=String(name),where=at as V,extent=half as V;
    if(key.startsWith("tank"))continue;
    const holder=group(inner(Number(part)),key,where);
    if(key==="radar"){
      const scan=group(holder,"antenna");
      rod(scan,p.dark,[0,0,.044],[0,0,-.069],.208,.262,36);
      disc(scan,p.brass,[0,0,-.073],.26,40).rotation.y=Math.PI;
      for(const radius of [.072,.148,.25])ring(scan,p.frame,[0,0,-.079],radius,.005,36);
      continue;
    }
    box(holder,key.startsWith("hydraulic")?p.brass:p.frame,[0,0,0],
      extent.map(x=>2.*x) as V,Math.min(.025,extent[1]*.4));
    for(const side of [-1,1]){
      box(holder,p.dark,[side*extent[0]*.695,0,0],
        [Math.min(.023,extent[0]*.14),2.*extent[1]+.005,2.*extent[2]+.003]);
    }
    for(let i=0;i<4;i++){
      bulb(holder,p.chrome,[-extent[0]*.7,extent[1]-.003,extent[2]*(.7-i*.4)],[.006,.006,.006],8);
    }
  }
}
