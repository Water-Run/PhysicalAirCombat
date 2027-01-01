// SPDX-License-Identifier: GPL-3.0-or-later
// The paired nose wheels retract aft. Each main leg folds inboard and
// occupies both the low wing and the side of the centre barrel.
import * as T from "three";
import {box,group,lerp,line,rod,type V,type Rib,type Station} from "./geometry";
import {bayBearings,noseAxis,contourPanel,handed,openWell,stationBottomY,wingBottomY,wingBayRoof} from "./bays";
import {carrier,cutDoor,doorBrace,fighterLeg,jamb} from "./airframe_gear";
import {gearPose,type GearSet} from "./fleet/gear";
import type {Animate} from "./mechanics";
import type {MirageFinish} from "./mirage_finish";
import data from "../../data/gear/Mirage-2000-5.json";

const trucks=data as unknown as GearSet;
type XZ=[number,number];
export function mirageNose(nose:T.Group,skin:T.Mesh,stations:Station[],part:T.Group,p:MirageFinish,actions:Animate[]){
  const door=data.legs[0].door,leaf=data.legs[0].leaves[0];
  const w=door.width*.5,a=door.hinge[2]-door.length/2,c=a+door.length,b=c+leaf.length;
  const floor=(x:number,z:number)=>stationBottomY(stations,x,z)!;
  const outline:XZ[]=[[-w,a],[w,a],[w,b],[-w,b]];
  // Split the throat and wheel doors at the strut. Once the yoke is
  // clear, the larger pair closes over the empty aft pocket.
  for(const s of [-1,1]){
    for(const pocket of [false,true]){
      const start=pocket?c:a,end=pocket?b:c;
      const bearing=pocket?leaf:door;
      const outline:XZ[]=[[s*.00048,start],[s*w,start],[s*w,end],[s*.00048,end]];
      const axis=noseAxis(s*w,(a+b)/2,b-a,floor);
      const pin={y:axis.y+axis.slope*(bearing.hinge[2]-(a+b)/2),slope:axis.slope};
      const gate=cutDoor(trucks,0,part,[skin],p.body,p,outline,[s*w,pin.y,bearing.hinge[2]],
        [0,pin.slope,1],pocket?s:-s,.013,actions,pocket);
      bayBearings(part,gate,p.belly,p.gear,floor,end-start,-s,pin.slope,pocket?[.13,.48,.86]:[.16,.81],.0035);
      for(const z of [start+.074,start+.326,end-.063])
        doorBrace(gate,p,floor,[s*.022,z],[s*(w-.022),z]);
      for(const x of [.052,.262])doorBrace(gate,p,floor,[s*x,start+.05],[s*x,end-.049]);
    }
  }
  // The two cut surfaces stop just short of one another. Remove the
  // corresponding narrow strip of stationary skin between the leaves too.
  openWell(skin,[[-.00055,-1.3,a],[.00055,-.313,b]],true);
  // The leg lies under the seat and the tyres come to rest behind it. The
  // roof is low below the pilot and steps up ahead of the tyres.
  const step=-3.29,deck=-.184,loft=-.084;
  const support=jamb(nose,p,outline,floor,(_,z)=>z<step+.07?deck:loft,.017);
  box(support,p.wall,[0,deck+.006,(a+step)/2],[2*w,.014,step-a]);
  box(support,p.wall,[0,loft+.006,(step+b)/2],[2*w,.014,b-step]);
  box(support,p.wall,[0,(deck+loft)/2+.006,step],[2*w,loft-deck+.014,.014]);
  for(const s of [-1,1]){
    rod(support,p.light,[s*.269,-.239,a+.041],[s*.269,-.239,b-.05],.011,.011,12);
    for(let j=0;j<5;j++){
      const z=a+.151+j*.345;
      rod(support,p.gear,[s*.277,-.553,z],[s*.277,z<step?-.226:-.152,z],.009,.008,8);
    }
  }
  fighterLeg(trucks,0,part,p,actions);
}

export function mirageMain(parent:T.Group,hull:T.Mesh,stations:Station[],panel:T.Mesh,ribs:Rib[],
                           part:T.Group,p:MirageFinish,actions:Animate[],i:number){
  const s=i?1:-1,n=i+1;
  const leg=data.legs[n],outer=leg.door,inner=leg.leaves[0];
  const out=s*outer.hinge[0],middle=out-outer.width,inside=s*inner.hinge[0];
  const a=outer.hinge[2]-outer.length*.5,b=a+outer.length;
  const arc=(x:number,z:number)=>{
    const body=stationBottomY(stations,x,z),wing=wingBottomY(ribs,Math.abs(x),z);
    return Math.min(body??Infinity,wing??Infinity);
  };
  // The bay crosses the wing root. Trim the overlapping internal portions
  // of both surfaces and fit the inboard leaf to the combined outer skin.
  // The wing carries the leg. In flight it bends up with the panel and
  // takes the folded piston with it, so the barrel is cut back further.
  openWell(hull,handed(s,[inside,-1.36,a],[middle,-.347,b]));
  openWell(panel,handed(s,[inside,-1.36,a],[middle,-.215,b]),true);
  const innerSill=group(parent,"main bay reveal");
  const seal=Array.from({length:29},(_,i):V=>{
    const z=lerp(a,b,i/28),x=s*inside;
    return [x,arc(x,z)+.023,z];
  });
  line(innerSill,p.gear,seal,.009,8,1);
  const close=carrier(part,"inner leaf",n,inner.hinge as V);
  contourPanel(close,p.belly,p.gear,inner.hinge as V,s*(inside+.001),s*(middle-.002),a+.001,b-.001,
    arc,.008,61,21);
  for(const z of [a+.076,b-.069]){
    const path:V[]=[];
    for(let j=0;j<=45;j++){
      const x=s*lerp(inside+.039,middle-.055,j/45);
      path.push([x-inner.hinge[0],arc(x,z)-inner.hinge[1]+.016,z-inner.hinge[2]]);
    }
    line(close,p.light,path,.005,6,1);
  }
  const edge:XZ[]=[[middle*s,a],[out*s,a],[out*s,b],[middle*s,b]];
  // Preserve the pocket clearance stroke against the inboard leaf.
  const leaf=cutDoor(trucks,n,part,[panel],p.wing[i],p,edge,outer.hinge as V,[0,0,1],1,.056,actions);
  bayBearings(part,leaf,p.belly,p.gear,arc,outer.length,-s,0,[.145,.81],.0035);
  for(const z of [a+.046,b-.068])doorBrace(leaf,p,arc,[s*(middle+.039),z],[s*(out-.049),z],.007);
  for(const x of [middle+.036,out-.051])doorBrace(leaf,p,arc,[s*x,a+.044],[s*x,b-.068]);
  const cavity=group(parent,"well lining");
  const ceiling=(x:number,z:number)=>{
    if(Math.abs(x)<.78)return -.29;
    const h=-.499-.054*(Math.abs(x)-.708);
    return Math.min(-.303,2*h-(wingBottomY(ribs,Math.abs(x),z)??-.707)-.021);
  };
  const opening:XZ[]=[[inside*s,a],[out*s,a],[out*s,b],[inside*s,b]];
  const section=jamb(cavity,p,opening,arc,ceiling,.011);
  wingBayRoof(parent,panel,handed(s,[inside,-1.36,a],[out,-.215,b]),p.gear);
  box(section,p.trim,[s*.461,-.278,.811],[.449,.022,b-a],.005);
  for(const z of [a+.037,b-.037]){
    const points:V[]=[];
    for(let k=0;k<=19;k++){
      const x=s*lerp(inside+.064,out-.059,k/19);
      points.push([x,ceiling(x,z)-.016,z]);
    }
    line(section,p.gear,points,.006,7,1);
  }
  fighterLeg(trucks,n,part,p,actions);
  actions.push(state=>{close.rotation.z=-s*gearPose(trucks,n,state.gear).leaves;});
}
