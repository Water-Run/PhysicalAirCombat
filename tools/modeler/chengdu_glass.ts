// SPDX-License-Identifier: GPL-3.0-or-later
// A common canopy and seal geometry for the outside and the pilot's eye.
import * as T from "three";
import {group,hoop,line,loft,rod,sectionPoint,station,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import fleet from "../../data/fleet.json";

const profile:Station[]=[
  [-4.518,.105,.65,.675],[-4.338,.242,.649,.747],[-4.067,.323,.648,.873],
  [-3.788,.354,.648,1.018],[-3.671,.364,.65,1.076],[-3.474,.375,.655,1.117],
  [-3.23,.382,.663,1.144],[-2.972,.373,.672,1.137],[-2.751,.349,.687,1.106],
  [-2.532,.301,.698,1.048]
];
const glass=smoothLoft(profile.map(([z,w,b,h])=>[z,w,2*b-h,h,0,.90] as Station),5);
const arc:[number,number]=[-Math.PI*.5,Math.PI*.5];
const bow=profile[4][0],end=glass.at(-1)!;
const fore=station(glass,bow-.023),aft=station(glass,bow+.023);
const front=[...glass.filter(r=>r[0]<fore[0]),fore];
const back=[aft,...glass.filter(r=>r[0]>aft[0])];

// Rake the split clear of the forward swing of the lower corners, while
// retaining the crest and the rear pivot. The glass and metal use the
// same map so they cannot move independently under opening or reversal.
function zAt(z:number,y:number){
  const weight=1.-T.MathUtils.smoothstep(Math.abs(z-bow),.067,.57);
  return z+Math.max(0.,end[3]-y)*weight*.402;
}
function rake(sheet:T.Mesh){
  const g=sheet.geometry,p=g.attributes.position;
  for(let i=0;i<p.count;i++)p.setZ(i,zAt(p.getZ(i),p.getY(i)));
  g.computeVertexNormals();
}
export function alongSill(side:number,rows:Station[]=glass):V[]{
  return rows.map(row=>{
    const [x,y,z]=sectionPoint(row,side*Math.PI*.5);
    return [x,y,zAt(z,y)];
  });
}
type Trim={glass:T.Material,frame:T.Material,outer:T.Material,rubber:T.Material,steel:T.Material};

export function j7Glazing(parent:T.Object3D,p:Trim,inside=false){
  const [z,x,y]=fleet["J-7G"].eye_m;
  const base=group(parent,"canopy sill",inside?[-x,-y,-z]:[0,0,0]);
  const screen=group(base,"windscreen");
  const pivot=group(base,inside?"canopy arch":"canopy hinge",[0,end[3],end[0]]);
  const moving=group(pivot,"bubble canopy",[0,-end[3],-end[0]]);
  rake(loft(screen,p.glass,front,48,arc));
  rake(loft(moving,p.glass,back,56,arc));
  rake(hoop(screen,p.outer,fore,.02,...arc,48));
  rake(hoop(screen,p.rubber,station(glass,bow-.011),.013,...arc,48));
  // The moving front hoop seats over the return of the fixed bow.
  // Follow the split in arch coordinates, including at the sloped feet.
  const seat=([dz,recess]:number[]):Station=>{
    const [z,w,b,t]=station(glass,bow+dz);
    return [z,w-recess,b+recess,t-recess,0,.90];
  };
  rake(loft(screen,p.rubber,[[-.036,.012],[-.028,.021],[-.018,.033],
    [.013,.036],[.041,.039]].map(seat),56,arc));
  rake(hoop(moving,p.frame,aft,.015,...arc,48));
  hoop(moving,p.outer,end,.017,...arc,48);
  const seal=group(moving,"rear seal");
  hoop(seal,p.rubber,[end[0]-.017,...end.slice(1)] as Station,.014,...arc,48);
  hoop(seal,p.frame,[end[0]-.036,...end.slice(1)] as Station,.013,...arc,48);
  for(const side of [-1,1]){
    const edge=alongSill(side);
    line(base,p.rubber,edge.map(([x,y,z])=>[x,y-.036,z] as V),.012,8,1);
    line(base,p.steel,edge.map(([x,y,z])=>[x*.981,y-.055,z] as V),.014,8,1);
    line(screen,p.frame,alongSill(side,front),.014,9,1);
    const cap=alongSill(side,back);
    line(moving,p.outer,cap,.014,9,1);
    line(moving,p.frame,cap.map(([x,y,z])=>[x*.974,y+.009,z] as V),.016,9,1);
    rod(base,p.frame,[side*.127,.784,-2.487],[side*.041,1.044,-2.528],.013,.011);
    rod(pivot,p.steel,[side*.022,0,0],[side*.078,0,0],.012,.012,18);
  }
  return {screen,pivot,base};
}
