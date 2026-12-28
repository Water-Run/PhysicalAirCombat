// SPDX-License-Identifier: GPL-3.0-or-later
// 9.12, not the deep dorsal tank of the later 9.13.
// Coordinates are right / up / aft. Body, fins, stabilators and ducts share
// the contact profile. The extension between fuselage and wing is a fitted loft.
import profiles from "../../data/aircraft.json";
import drawing from "../../data/shells/MiG-29A.json";
import plan from "../../data/planforms.json";
import {clamp,lerp,station,type Station} from "./geometry";
import {hull,smoothLoft} from "./sections";

const [exitZ,exitX,exitY]=profiles["MiG-29A"].engine_offsets_m;
export const exhaust={x:exitX,y:exitY,z:exitZ,depth:.927,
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
  [3.54,1.782,-.027,.064,.194,-.287],[4.23,1.816,-.126,.073,.052,-.324],
  [4.6,1.77,-.16,.072,-.019,-.369],[5.19,1.698,-.214,.037,-.14,-.33],
  [5.36,1.63,-.22,.004,-.199,-.26]
],5);

export function deck(z:number) {
  const [,w,edge,radius,crown,base]=station(extension,z);
  const inner=z>4.21?lerp(.313,1.535,clamp((z-4.21)/.435)):station(body,z)[1]*.60;
  const u=clamp((z-le)/(te-le));
  const depth=z>=le&&z<=te?t*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012):radius;
  function at(x:number,upper:boolean) {
    const f=clamp((w-x)/(w-inner));
    const hump=.202*clamp((z+.875)/2.15)*clamp((4.436-z)/1.097)*
      Math.exp(-(((x-exitX)/.462)**2))*4*f*(1-f);
    const top=lerp(edge+depth,crown,f**1.31)+hump;
    let y=upper?top:lerp(edge-depth,base,f**.72);
    if(!upper && z<=.85 && z>=-4.36){
      // Clear the canted roof ahead of the auxiliary doors.
      const a=clamp((z+4.36)/.396)*clamp((.85-z)/.72)*clamp((w-x)/.109);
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
      const edge=clamp((z-3.422)/.484)*clamp((.53-Math.abs(d))/.124);
      y=lerp(y,Math.max(y,level),a*a*(3-2*a));
      y=lerp(y,roof-.015,edge*edge*(3-2*edge));
    }
    return y;
  }
  return {inner,w,at};
}

// Sweep the corner beside the slat instead of crossing its hinge.
export const bayForward=(x:number)=>-1.128+.781*(Math.abs(x)-2.036);
export const bayEdge=(z:number)=>2.036+(z+1.128)/.781;

// The wheel lies flat alongside the inlet. The trunnion has a different
// cross-section. Both contours feed the doors and their fixed perimeter.
export function gearSkin(x:number,z:number,wing:number|null) {
  const low=x<x0?deck(z).at(x,false):wing??h;
  if(x<1.21||x>2.685||z< -1.53||z>1.51)return low;
  const f=clamp((z+.67)/1.28);
  const wheel=((x-1.888)/.718)**2+((z+.523)/.96)**2;
  const link=((x-(1.879-.379*f))/.514)**2+((z-.389)/1.021)**2;
  const blend=(a:number,b:number)=>.5*(a+b-Math.hypot(a-b,.045));
  const cover=blend(-.267+.254*wheel,-.192+.198*link);
  const tuck=clamp((2.681-x)/.373)*clamp((z+1.467)/.355)*clamp((1.468-z)/.514)*
    clamp((x-1.21)/.13)*clamp((z-bayForward(x)+.232)/.231);
  return lerp(low,blend(low,cover),tuck*tuck*(3-2*tuck));
}
