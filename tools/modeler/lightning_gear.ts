// SPDX-License-Identifier: GPL-3.0-or-later
// Forward-retracting nose leg and two outward/aft main legs. In each
// wing the independent root and outboard leaves meet on the same skin.
import * as T from "three";
import {box,line,rod,type Station,type Rib,type V} from "./geometry";
import {stationBottomY,wingBottomY} from "./bays";
import {cutDoor,doorBrace,fighterLeg,jamb} from "./airframe_gear";
import type {GearSet} from "./fleet/gear";
import type {Animate} from "./mechanics";
import type {LightningFinish} from "./lightning_finish";
import data from "../../data/gear/Lightning-F6.json";

const trucks=data as unknown as GearSet;
type XZ=[number,number];
export function noseGear(parent:T.Group,body:T.Mesh,skin:Station[],part:T.Group,p:LightningFinish,actions:Animate[]){
  const door=data.legs[0].door;
  const w=door.width*.5,a=door.hinge[2]-door.length*.5,b=a+door.length;
  const floor=(x:number,z:number)=>stationBottomY(skin,x,z)!;
  const outline:XZ[]=[[-w,a],[w,a],[w,b],[-w,b]];
  const gate=cutDoor(trucks,0,part,[body],p.barrel,p,outline,door.hinge as V,
    [0,(floor(-w,b)-floor(-w,a))/door.length,1],1,.042,actions);
  for(const z of [a+.081,a+.777,b-.801,b-.16])doorBrace(gate,p,floor,[-w+.022,z],[w-.022,z]);
  for(const x of [-.139,.137])doorBrace(gate,p,floor,[x,a+.045],[x,b-.035],.0061);
  const well=jamb(parent,p,outline,floor,()=>-.006,.018);
  box(well,p.cavity,[0,.004,door.hinge[2]],[2*w,.018,door.length],.004);
  for(const x of [-.161,.161]){
    rod(well,p.gear,[x,-.048,a+.027],[x,-.048,b-.031],.011,.01);
    for(let j=0;j<7;j++)box(well,p.alloy,[x,-.127,a+.125+j*.291],[.017,.221,.012]);
  }
  fighterLeg(trucks,0,part,p,actions);
}

export function wingGear(parent:T.Group,panels:T.Mesh[],ribs:Rib[],part:T.Group,p:LightningFinish,actions:Animate[],index:number){
  const side=index?1:-1,n=index+1;
  const leg=data.legs[n];
  const route=(rows:XZ[])=>rows.map(([x,z])=>[side*x,z] as XZ);
  const floor=(x:number,z:number)=>wingBottomY(ribs,Math.abs(x),z)!;
  const roof=(x:number,z:number)=>{
    const at=Math.abs(x);
    const k=Math.max(1,ribs.findIndex(v=>v[0]>=at));
    const a=ribs[k-1],b=ribs[k];
    const y=a[3]+(b[3]-a[3])*(at-a[0])/(b[0]-a[0]);
    return 2*y-floor(x,z)-.016;
  };
  // A long, narrow oleo recess runs into the wider tyre cut-out.
  const root=route([[1.745,.543],[2.202,.543],[2.667,1.091],[2.667,2.594],[1.745,1.083]]);
  const outer=route([[2.667,1.091],[3.241,1.519],[3.704,1.982],[3.704,2.501],
    [3.456,2.862],[2.861,2.862],[2.667,2.594]]);
  const hinge:V=[1.745*side,-.111,.811];
  const a=cutDoor(trucks,n,part,panels,p.wing[index],p,root,hinge,[0,0,1],-1,.034,actions);
  const b=cutDoor(trucks,n,part,panels,p.wing[index],p,outer,leg.door.hinge as V,[0,0,1],1,.039,actions);
  for(const x of [1.863,2.172,2.544]){
    const from=Math.max(.613,(x-2.202)*1.21+.641);
    const to=1.016+(x-1.745)*1.293;
    doorBrace(a,p,floor,[x*side,from],[x*side,to]);
  }
  for(const z of [1.931,2.368,2.584])doorBrace(b,p,floor,[2.719*side,z],[(z<2?3.528:z>2.54?3.583:3.651)*side,z]);
  doorBrace(b,p,floor,[2.913*side,1.563],[2.913*side,2.746]);
  const outline=[...root.slice(0,2),...outer,...root.slice(4)];
  const well=jamb(parent,p,outline,floor,roof,.009);
  const duct:V[]=[];
  for(let k=0;k<15;k++){
    const x=side*(1.793+k*.054),z=.593+k*.061;
    duct.push([x,roof(x,z)-.021,z]);
  }
  line(well,p.steel,duct,.0075,8);
  fighterLeg(trucks,n,part,p,actions);
}
