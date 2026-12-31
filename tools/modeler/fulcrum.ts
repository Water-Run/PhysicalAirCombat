// SPDX-License-Identifier: GPL-3.0-or-later
// 9.12, not the deep dorsal tank of the later 9.13.
// Coordinates are right / up / aft. Body, fins, stabilators and ducts share
// the contact profile. The extension between fuselage and wing is a fitted loft.
import profiles from "../../data/fleet.json";
import drawing from "../../data/shells/MiG-29A.json";
import plan from "../../data/planforms.json";
import {clamp,lerp,station,type Station} from "./geometry";
import {hull,smoothLoft} from "./sections";
import {nozzleOf} from "./nozzle";

const [exitZ,exitX,exitY]=profiles["MiG-29A"].engine_offsets_m;
export const exhaust={x:exitX,y:exitY,z:exitZ,depth:nozzleOf("MiG-29A").depth,
  pitch:profiles["MiG-29A"].engine_pitch_deg*Math.PI/180};
export function intakeRows(side:number):Station[]{
  return drawing.fan.map(([z,w,lower,upper,x,k])=>
    [z+exitZ,w,lower+exitY,upper+exitY,side*(x+exitX),k]);
}

const [x0,le,te,h,t]=plan["MiG-29A"].ribs[0];
const body=smoothLoft(hull["MiG-29A"]);
const tailSkin=smoothLoft(intakeRows(1));
// z, breadth, edge elevation, nose radius, crown, lower deck
export const extension=smoothLoft([
  [-6.592,.495,.178,.003,.431,.047],[-6.168,.603,.154,.009,.489,.026],
  [-5.492,.785,.13,.014,.552,-.018],[-4.979,.953,.113,.017,.596,-.024],
  [-4.302,1.166,.096,.021,.659,-.035],[-3.901,1.29,.095,.024,.688,-.045],
  [-3.473,1.411,.107,.023,.69,-.054],[-2.985,1.517,.119,.019,.676,-.064],
  [-2.474,1.619,.138,.012,.655,-.075],[le,x0,h,.003,.631,-.093],
  [-1.57,x0,h,.003,.599,-.112],[-.469,x0,h,.003,.583,-.14],
  [.426,x0,h,.003,.543,-.179],[1.54,x0,h,.003,.442,-.225],
  [te,x0,h,.003,.354,-.269],[2.77,1.712,.091,.042,.299,-.281],
  // The shelf below the fin is a thin, flat-bottomed blade cut off at the
  // trailing edge of the fin. It has no pod behind the tailplane bearing.
  [3.54,1.782,-.027,.064,.194,-.276],[4.23,1.822,-.106,.052,.052,-.238],
  [4.6,1.824,-.121,.040,-.022,-.226],[4.98,1.812,-.135,.024,-.082,-.191],
  [5.098,1.80,-.14,.010,-.117,-.163]
],5);

// Inboard face of the tail blade, clear of the largest nozzle radius.
export const shelf=exitX+.573;
export function deck(z:number) {
  const [,w,edge,radius,crown,base]=station(extension,z);
  const inner=z>4.21?lerp(.313,shelf,clamp((z-4.21)/.435)):station(body,z)[1]*.60;
  const u=clamp((z-le)/(te-le));
  const depth=z>=le&&z<=te?t*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012):radius;
  function at(x:number,upper:boolean) {
    const f=clamp((w-x)/(w-inner));
    const hump=.202*clamp((z+.875)/2.15)*clamp((4.436-z)/1.097)*
      Math.exp(-(((x-exitX)/.462)**2))*4*f*(1-f);
    // The well is in the thick extension over the duct. A shallow
    // crown joins the roof to the fuselage, leaving the outer wing clean.
    const arch=.043*clamp((z+1.672)/.52)*clamp((.517-z)/.672)*4*f*(1-f);
    const crest=.378-.086*((x-1.164)/.49)**2;
    const upperY=lerp(edge+depth,crown,f**1.31)+hump+arch;
    const top=lerp(upperY,Math.max(upperY,crest),
      clamp((z+1.464)/.346)*clamp((.157-z)/.344)*clamp((w-x)/.097));
    let y=upper?top:lerp(edge-depth,base,f**.72);
    if(!upper && z<=.85 && z>=-4.36){
      // Clear the canted roof ahead of the auxiliary doors.
      const a=clamp((z+4.36)/.396)*clamp((-1.163-z)/.396)*clamp((w-x)/.109);
      const roof=Math.min(top-.016,.136+.116*(x-.85));
      y=lerp(y,Math.max(y,roof),a);
    }
    // Return the two skins onto the fixed exhaust sleeve. Neither may
    // penetrate the clear bore or the moving petals.
    const d=x-exitX;
    if(z>2.1&&z<4.75&&Math.abs(d)<.567){
      const [,r,lo,hi]=station(tailSkin,z);
      const roof=(lo+hi)/2+(hi-lo)*.5*Math.sqrt(Math.max(0,1-(d/r)**2));
      const a=clamp((z-2.1)/.81);
      const level=roof+(upper?.042:.013);
      const edge=clamp((z-2.95)/.58)*clamp((.53-Math.abs(d))/.124);
      // Keep the lap clear of the round case along its normal. A constant
      // height would let the flat facets sink into the steep flanks.
      const lap=.016/Math.max(.42,Math.sqrt(Math.max(0,1-(d/r)**2)));
      y=lerp(y,Math.max(y,level),a*a*(3-2*a));
      y=lerp(y,roof+(upper?lap:-.02),edge*edge*(3-2*edge));
    }
    return y;
  }
  return {inner,w,at};
}

// Sweep the corner beside the slat instead of crossing its hinge.
export const bayForward=(x:number)=>-1.237+.811*(Math.abs(x)-1.888);
// Return lip inside the closed door. Leave room for the sampled corner
// between the diagonal and the transverse front frame.
export const bayEdge=(z:number)=>1.888+(z+1.226)/.811;

// A swept return from the lower wing into the duct flank. It has no
// wheel-shaped pocket; the tyre now stows above the air passage.
export function gearSkin(x:number,z:number,wing:number|null) {
  const low=wing??deck(z).at(x,false);
  if(x<.89||x>2.48||z< -1.578||z>1.55)return low;
  const f=clamp((x-1.254)/.93);
  const wingY=deck(z).at(x0,false);
  // All butt lines from the duct to the undisturbed outer foil are
  // monotone. The root carries the trunnion, without an outboard blister.
  const fillet=low-(.305+.048*clamp((z+.35)/.72))*(1-f)**2-.093*(1-f);
  const skin=x<x0?fillet+wingY-low:fillet;
  const fade=clamp((z+1.578)/.422)*clamp((1.55-z)/.635)*clamp((x-.89)/.259)*
    clamp((z-bayForward(x)+.125)/.225);
  return lerp(low,skin,fade*fade*(3-2*fade));
}
