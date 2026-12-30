// SPDX-License-Identifier: GPL-3.0-or-later
// Main gear in the F-20's intake/wing junction. Metres, right/up/aft.
// The tyre is stowed almost horizontally, with the crown inboard of
// the first wing rib. The outer cheek runs down to the upper wing skin.
import * as T from "three";
import {type Rib,group,lerp,mesh,quad,smooth,surface,type Paint,type V} from "./geometry";
import plans from "../../data/planforms.json";
import {openWell,handed,wingBottomY,wheelRoofOffset} from "./bays";

export const wellFront=(x:number)=>Math.max(.163,.117+.51*(Math.abs(x)-1.467));
export const wellBack=1.108;

export function tigerWell(panel:T.Mesh,side:number){
  const roof=(x:number,z:number)=>{
    const lip=smooth((Math.abs(x)-.798)/.118);
    const end=smooth((Math.abs(z-.628)-.185)/.288);
    return -.158-.007*lip-(.050+.045*lip)*end;
  };
  openWell(panel,handed(side,[.326,-.81,.087],[1.89,-.145,1.167]),true,roof);
}

type Height=(x:number,z:number)=>number;

const root=plans["F-20"].ribs as Rib[];

// The exposed ring joins the upper wing skin just outboard of the duct.
// Use the same foil, pocket rise and chord stations as the exterior.
function vault(x:number,z:number){
  const u=Math.max(x,root[0][0]);
  const lower=wingBottomY(root,u,z);
  if(lower===null)throw Error("F-20 wheel frame outside the wing");
  const k=root.findIndex(r=>r[0]>=u);
  const a=root[Math.max(0,k-1)],b=root[k];
  const mid=k>0?lerp(a[3],b[3],(u-a[0])/(b[0]-a[0])):b[3];
  return 2*mid-lower+wheelRoofOffset(u,z,.624,.067)-.0006;
}

// Return the cut fore and aft edges into the well. The outer front
// web follows the swept slat rather than leaving an open rib beside it.
// Its exposed lip and the moving leaf use the same section ordinates.
export function tigerFrames(parent:T.Group,side:number,skin:Height,wall:Paint,finish:Paint){
  const structure=group(parent,"main bay frame");
  const cuts=[...Array.from({length:47},(_,k)=>lerp(.328,1.135,k/46)),
    ...Array.from({length:7},(_,k)=>lerp(1.135,1.157,(k+1)/7)),
    ...Array.from({length:50},(_,k)=>lerp(1.157,1.978,(k+1)/50))];
  for(const fore of [true,false]){
    const flange=(x:number):V=>{
      const leading=lerp(.117,wellFront(x),smooth((x-1.135)/.022));
      const trailing=lerp(1.139,wellBack,smooth((x-1.135)/.022));
      const z=fore?leading-.005:trailing+.005;
      return [side*x,skin(side*x,z),z];
    };
    const support=(x:number):V=>{
      const [u,,z]=flange(x);
      return [u,vault(x,z),z];
    };
    const sill=(x:number):V=>{
      const z=fore?lerp(.085,Math.max(.144,wellFront(x)-.016),smooth((x-1.135)/.022)):1.169;
      return [side*x,skin(side*x,z)+.002,z];
    };
    for(let k=0;k<cuts.length-1;++k){
      const a=cuts[k],b=cuts[k+1];
      const [u,v]=fore===(side>0)?[a,b]:[b,a];
      quad(structure,wall,[flange(u),flange(v),support(v),support(u)]);
      quad(structure,finish,[sill(u),sill(v),flange(v),flange(u)]);
    }
  }
}

// The two returns travel on their own doors. One edge laps over the
// other and the ends taper away from the fore and aft ribs. Neither
// panel obstructs the wheel aperture with the undercarriage extended.
export function tigerSeal(leaf:T.Group,pivot:V,side:number,skin:Height,finish:Paint,edge:"inner"|"outer"){
  const xyz:number[]=[],st:number[]=[],index:number[]=[];
  const inner=edge==="inner";
  for(let i=0;i<=40;++i){
    const z=inner?lerp(.180,1.088,i/40):lerp(.177,1.091,i/40);
    const taper=smooth((z-.18)/.105)*smooth((1.088-z)/.105);
    const profile=inner?
      [[1.114,.013],[1.124+.013*taper,.033+.005*taper],[1.130+.012*taper,.018]]:
      [[1.169,.010],[1.157,.051],[1.097,.069]];
    for(const [j,[d,rise]] of profile.entries()){
      const x=d*side;
      xyz.push(x-pivot[0],skin(x,z)-pivot[1]+rise,z-pivot[2]);
      st.push(d,i/40);
      if(j && i){
        const k=xyz.length/3-1;
        index.push(k-4,k-3,k,k-4,k,k-1);
      }
    }
  }
  mesh(leaf,surface(xyz,st,index),finish);
}
