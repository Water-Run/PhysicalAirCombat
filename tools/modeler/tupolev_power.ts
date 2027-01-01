// SPDX-License-Identifier: GPL-3.0-or-later
// Three D-30KU-154-II installations. Local right/up/aft coordinates are
// relative to the side nacelles' stems or the centre exhaust station.
import * as T from "three";
import fleet from "../../data/fleet.json";
import shape from "../../data/shells/Tu-154.json";
import {box,disc,foil,group,hoop,line,loft,quad,ring,rod,tau,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import type {TupolevPaint} from "./tupolev_finish";

const jets=fleet["Tu-154"].engines;
function rotor(parent:T.Group,p:TupolevPaint,index:number,r:number,z:number,count:number){
  const root=group(parent,"front fan",[0,0,z]);
  root.userData.engine=index;
  root.userData.side=jets[index].sense;
  const point=(angle:number,radius:number,depth:number):V=>[
    r*radius*Math.cos(angle),r*radius*Math.sin(angle),r*depth];
  const step=tau/count;
  for(let k=0;k<count;k++){
    const a=k*step;
    const blade=k%2?p.trim:p.steel;
    quad(root,blade,[point(a,.276,-.051),point(a+step*.97,.276,.034),
      point(a+1.416*step,.671,.042),point(a+.53*step,.671,-.038)]);
    quad(root,blade,[point(a+.53*step,.671,-.038),point(a+1.416*step,.671,.042),
      point(a+2.098*step,.956,.064),point(a+1.134*step,.956,-.036)]);
  }
  rod(root,p.bare,[0,0,.016],[0,0,-.233*r],r*.315,r*.241,28);
  rod(root,p.alloy,[0,0,-.232*r],[0,0,-.457*r],r*.241,r*.059,28);
  ring(root,p.steel,[0,0,0],r*.949,.011,54);
  disc(parent,p.cavity,[0,0,z+.071],r*1.073,54).rotation.y=Math.PI;
}

function burner(parent:T.Group,p:TupolevPaint,id:number,start:number,finish:number,fan:number){
  const inside=group(parent,"internal frames");
  inside.userData.internals=true;
  const stages=[0.,.137,.289,.394,.545,.673,.772,.909,1.];
  const radius=[.923,.912,.778,.607,.588,.832,.866,.777,.737].map(q=>q*fan);
  const distance=(k:number)=>start+stages[k]*(finish-start);
  for(let i=1;i<stages.length;i++){
    const z0=distance(i-1),z1=distance(i);
    rod(inside,i%2?p.steel:p.wall,[0,0,z0],[0,0,z1],radius[i-1],radius[i],40,true);
    ring(inside,p.alloy,[0,0,z1],radius[i]+.008,.019,40);
    if(i===1||i===2||i===6)rotor(inside,p,id,radius[i]*.86,z1,24);
  }
  for(let j=0;j<13;j++){
    const a=j*tau/13;
    line(inside,j%2?p.brass:p.piston,stages.map((_,k)=>[
      (radius[k]+.026)*Math.cos(a),(radius[k]+.026)*Math.sin(a),distance(k)] as V),.012,6,1);
  }
}
function turbine(parent:T.Group,p:TupolevPaint,z:number,r:number){
  const pipe=group(parent,"jet pipe",[0,0,z]);
  rod(pipe,p.cavity,[0,0,-1.834],[0,0,-.044],1.03*r,.936*r,60,true);
  // The pipe ends just inside the casing lip. Two outlines of unlike steps
  // on one circle weave through each other.
  rod(pipe,p.steel,[0,0,-.044],[0,0,-.002],.936*r,r-.0025,60,true);
  disc(pipe,p.dark,[0,0,-1.831],1.045*r,60);
  for(const q of [-1.263,-.864,-.411])ring(pipe,p.trim,[0,0,q],r*(.91-q*.056),.011,56);
  rod(pipe,p.trim,[0,0,-1.787],[0,0,-.821],r*.413,r*.07,24);
  for(let i=0;i<13;i++){
    const a=tau*i/13;
    rod(pipe,p.steel,[.098*Math.sin(a),.098*Math.cos(a),-1.429],
      [r*Math.sin(a),r*Math.cos(a),-1.528],.014,.012,9);
  }
}
export function tupolevPower(parts:T.Group[],p:TupolevPaint){
  const rear=parts[2];
  for(const [id,side] of [-1,1].entries()){
    const [z,x,y]=jets[id].point;
    const casing=group(parts[7+id],"side nacelle",[x,y,z]);
    const sections=smoothLoft([...shape.fan,...shape.fanTail] as Station[],4);
    const inlet=group(casing,"intake duct");
    loft(casing,p.silver,sections.slice(0,7),64);
    loft(casing,p.engines,sections.slice(6,29),64);
    loft(casing,p.alloy,sections.slice(28,37),64);
    loft(casing,p.steel,sections.slice(36),64);
    for(const k of [5,13,22,29,32,36,41])hoop(casing,p.wall,sections[k],.007,-Math.PI,Math.PI,48);
    loft(inlet,p.wall,[[-2.614,.664,-.664,.664],[-2.976,.691,-.691,.691],
      [-3.183,.702,-.702,.702],sections[0]],64);
    loft(inlet,p.trim,[[-2.291,.647,-.647,.647],[-2.614,.664,-.664,.664]],64);
    rotor(inlet,p,id,.649,-2.304,32);
    burner(casing,p,id,-2.174,1.814,.652);
    turbine(casing,p,shape.fanTail.at(-1)![0],.521);
    for(const s of [-1,1]){
      const mount=group(casing,"reverser fairing",[side*.721,s*.331,.793]);
      box(mount,p.bare,[0,0,.36],[.136,.256,.847],.036).rotation.y=-side*.147;
      rod(mount,p.wall,[0,0,0],[.093*side,0,0],.074,.067,16);
      rod(mount,p.steel,[side*.09,0,0],[side*.102,0,0],.044,.044,12);
    }
    foil(rear,p.midnight,[[1.091,z-2.693,z+2.056,-.167,.448],[1.585,z-2.246,z+1.989,-.145,.433],
      [2.287,z-1.533,z+1.772,-.073,.355],[2.621,z-.949,z+1.469,-.018,.29]],side);
    const pad=group(rear,"stabilizer root light",[side*1.37,.694,14.633]);
    box(pad,p.bare,[0,0,0],[.069,.136,.282],.013);
    box(pad,p.glass,[side*.035,0,0],[.016,.089,.186],.006);
  }
  const spine=group(rear,"centre inlet fairing");
  const throat=group(rear,"intake duct");
  const outside=smoothLoft(shape.dorsalLoft as Station[],5);
  const channel=smoothLoft(shape.sDuct as Station[],5);
  loft(spine,p.silver,outside.slice(0,6),64);
  loft(spine,p.spine,outside.slice(5),64,[-Math.PI,Math.PI],[0,0,0],[outside[0][0],17.811]);
  loft(throat,p.silver,[channel[0],outside[0]],64,[-Math.PI,Math.PI],[0,0,0],[outside[0][0],outside[5][0]]);
  loft(throat,p.wall,channel.slice(0,8).reverse(),64);
  loft(throat,p.dark,channel.slice(7).reverse(),64);
  const [z,x,y]=jets[2].point;
  const engine=group(parts[16],"centre installation",[x,y,z]);
  rotor(engine,p,2,.638,-4.862,32);
  burner(engine,p,2,-4.86,-1.868,.626);
  turbine(engine,p,0,.581);
  // The dark end cone is a sleeve 4 mm outside the tail skin, on the same
  // stations and steps. An outline of its own wove in and out of the skin.
  const skin=smoothLoft(shape.barrel as Station[],4).filter(r=>r[0]>=17.5);
  loft(rear,p.midnight,skin.map(([a,w,lo,hi,c,k],j)=>{
    const d=j?.004:.0005;
    return [a,w+d,lo-d,hi+d,c,k] as Station;
  }),80);
}
