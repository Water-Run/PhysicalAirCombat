// SPDX-License-Identifier: GPL-3.0-or-later
// Door and seal stations are derived from the same hinge graph as each
// wheel train. Outer skin limits differ between a low wing and a mid-wing.
import * as T from "three";
import {contourPanel,handed,openWell} from "./bays";
import {group,lerp,line,quad,station,type Station,type V} from "./geometry";
import type {FoldLeg} from "./folding_gear";
import type {LinerMaterials} from "./liner_parts";

function edges(leg:FoldLeg){
  const {door,leaves}=leg;
  const leaf=leaves[0];
  const a=door.hinge[2]-.5*door.length;
  const b=door.hinge[2]+.5*door.length;
  const c=leaf.hinge[2]-.5*leaf.length;
  const d=leaf.hinge[2]+.5*leaf.length;
  return [a-.009,(b+c)*.5,d+.009] as V;
}
export function aperture(sheet:T.Mesh,leg:FoldLeg,y0:number,y1:number){
  const [a,,b]=edges(leg);
  const x=leg.axle[0],w=Math.abs(leg.door.hinge[0]-x)+.012;
  if(x===0)openWell(sheet,[[-w,y0,a],[w,y1,b]]);
  else openWell(sheet,handed(Math.sign(x),[Math.abs(x)-w,y0,a],[Math.abs(x)+w,y1,b]));
}

export function wingBearing(node:T.Group,leg:FoldLeg){
  const [x,,z]=leg.axle;
  node.userData.followsWing=true;
  node.userData.motion={wing_pin:[x,0,z+.5*(leg.wheel.axles-1)*leg.wheel.axle_spacing]};
}

export function closeBay(parts:T.Group[],p:LinerMaterials,profile:Station[],leg:FoldLeg,i:number,
                         bottom:(x:number,z:number)=>number,topNose:number,topMain:number,aftInset=.063){
  const nose=i===0;
  const [a,b,c]=edges(leg),x=leg.axle[0];
  const w=Math.abs(leg.door.hinge[0]-x);
  const ceiling=(u:number,z:number)=>{
    if(nose)return topNose;
    const [,,lo,hi]=station(profile,z);
    return Math.min(topMain,lo+hi-bottom(u,z)-.058);
  };
  const boxFrame=group(parts[13+i],"wheel well");
  const h=group(parts[nose?1:2+i],"door stop");
  if(!nose){
    wingBearing(parts[13+i],leg);
    wingBearing(h,leg);
  }
  const rim=(l:number,r:number,z0:number,z1:number,inset=.063)=>{
    contourPanel(h,p.wall,p.trim,[0,0,0],l,r,z0,z1,(q,z)=>bottom(q,z)+inset,.009,
      Math.max(3,Math.ceil((r-l)*23)),Math.max(3,Math.ceil((z1-z0)*8)));
  };
  for(const edge of [a,c]){
    rim(x-w-.032,x+w+.032,edge-.061,edge+.061,edge===c?aftInset:.063);
    const z=edge+(edge===a?-.016:.016);
    for(let j=0;j<32;j++){
      const q=lerp(x-w,x+w,j/32),r=lerp(x-w,x+w,(j+1)/32);
      quad(boxFrame,p.wall,[[q,ceiling(q,z),z],[r,ceiling(r,z),z],
        [r,bottom(r,z)+.103,z],[q,bottom(q,z)+.103,z]]);
    }
  }
  for(const d of [-1,1]){
    const y=x+d*w;
    rim(y-.022,y+.022,a-.012,c+.012);
    // The transverse seal ends short of the hinge axis to allow both
    // leaves to move separately. Return the fixed stop into that corner.
    const tab=y-d*.073;
    rim(Math.min(tab,y),Math.max(tab,y),b-.032,b+.032,.085);
    for(let j=0;j<42;j++){
      const u=lerp(a,c,j/42),v=lerp(a,c,(j+1)/42);
      quad(boxFrame,p.wall,[[y,ceiling(y,u),u],[y,ceiling(y,v),v],
        [y,bottom(y,v)+.084,v],[y,bottom(y,u)+.084,u]]);
    }
  }
  const top=group(boxFrame,"ceiling");
  contourPanel(top,p.wall,p.wall,[0,0,0],x-w,x+w,a-.016,c+.016,ceiling,.012,36,62);
  for(const t of [.06,.26,.46,.67,.916]){
    const z=lerp(a,c,t);
    line(boxFrame,p.gear,Array.from({length:17},(_,k)=>{
      const u=lerp(x-w+.016,x+w-.016,k/16);return [u,ceiling(u,z)-.016,z] as V;
    }),.011,7,1);
  }
}
