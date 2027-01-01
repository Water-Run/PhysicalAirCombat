// SPDX-License-Identifier: GPL-3.0-or-later
// HS.121 1E-103. Three separate rear-mounted Speys. Inlet 2 curves down
// into the fuselage and terminates at its own compressor face.
import * as T from "three";
import {box,clamp,disc,foil,group,hoop,line,loft,quad,ring,rod,tau,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import type {TridentPaint} from "./trident_finish";
import shape from "../../data/shells/Trident-1E.json";
import fleet from "../../data/fleet.json";

const units=fleet["Trident-1E"].engines;

function compressor(parent:T.Group,p:TridentPaint,index:number,r:number,z:number){
  const mount=group(parent,"intake duct",[0,0,z]);
  const rotor=group(mount,"front fan");
  rotor.userData.engine=index;
  rotor.userData.side=units[index].sense;
  const at=(a:number,scale:number,q:number):V=>[r*scale*Math.cos(a),r*scale*Math.sin(a),q];
  for(let i=0;i<30;i++){
    const a=i*tau/30;
    quad(rotor,i%2?p.steel:p.trim,[at(a,.264,-.027),at(a+.208,.264,.015),
      at(a+.435,.985,.016),at(a+.251,.99,-.031)]);
    rod(rotor,p.alloy,at(a,.26,-.027),at(a+.251,.99,-.031),.0018,.0022,5);
  }
  rod(rotor,p.silver,[0,0,0],[0,0,-r*.341],r*.297,r*.118,32);
  rod(rotor,p.steel,[0,0,-r*.339],[0,0,-r*.397],r*.118,r*.021,24);
  ring(rotor,p.bare,[0,0,-.002],r*.975,.009,56);
  disc(mount,p.cavity,[0,0,.021],r*1.053,56).rotation.y=Math.PI;
}
function exhaust(parent:T.Group,p:TridentPaint,z:number,r:number){
  const pipe=group(parent,"jet pipe",[0,0,z]);
  rod(pipe,p.cavity,[0,0,-1.181],[0,0,-.031],r*1.12,r*.89,48,true);
  // The pipe ends just inside the casing lip, not on the same circle.
  rod(pipe,p.alloy,[0,0,-.031],[0,0,-.002],r*.89,r-.0025,48,true);
  disc(pipe,p.dark,[0,0,-1.176],r*1.129,48);
  for(const t of [-.828,-.616,-.485])ring(pipe,p.trim,[0,0,t],r*(.855-t*.215),.013,56);
  rod(pipe,p.steel,[0,0,-1.172],[0,0,-.562],r*.383,r*.062,22);
  for(let i=0;i<9;i++){
    const a=i*tau/9;
    rod(pipe,p.alloy,[.103*Math.cos(a),.103*Math.sin(a),-.98],[r*Math.cos(a),r*Math.sin(a),-.98],.011,.011,7);
  }
}

function core(parent:T.Group,p:TridentPaint,start:number,stop:number,index:number){
  const motor=group(parent,"internal frames");
  motor.userData.internals=true;
  const depth=stop-start;
  const stations=[[.01,.405],[.21,.42],[.33,.381],[.52,.309],[.626,.329],[.711,.408],[.889,.354],[1.,.32]];
  for(let k=1;k<stations.length;k++){
    const x=stations[k-1],y=stations[k];
    const a=start+x[0]*depth,b=start+y[0]*depth;
    rod(motor,k%2?p.wall:p.steel,[0,0,a],[0,0,b],x[1],y[1],36,true);
    ring(motor,p.silver,[0,0,a],x[1]+.011,.012,36);
  }
  for(let j=0;j<9;j++){
    const a=tau*j/9;
    line(motor,j%2?p.brass:p.alloy,stations.slice(1,-1).map(([t,r])=>[
      (r+.021)*Math.cos(a),(r+.021)*Math.sin(a),start+t*depth] as V),.008,6,1);
  }
  for(const station of [.19,.33,.76])compressor(motor,p,index,.324,start+station*depth);
}

export function speys(parts:T.Group[],p:TridentPaint){
  for(const [i,side] of [-1,1].entries()){
    const [z,x,y]=units[i].point;
    const nacelle=group(parts[7+i],"Spey nacelle",[x,y,z]);
    const rows=smoothLoft([...shape.fan,...shape.fanTail] as Station[],4);
    loft(nacelle,p.silver,rows.slice(0,9),64);
    loft(nacelle,p.bare,rows.slice(8,29),64);
    loft(nacelle,p.steel,rows.slice(28),64);
    for(const k of [4,12,16,22,28,32,36])hoop(nacelle,p.trim,rows[k],.006,-Math.PI,Math.PI,48);
    const intake=group(nacelle,"intake collar");
    loft(intake,p.alloy,[[-1.96,.458,-.458,.458],[-2.115,.483,-.483,.483],
      [-2.228,.527,-.527,.527],rows[0]],64);
    loft(intake,p.trim,[[-1.622,.426,-.426,.426],[-1.96,.458,-.458,.458]],64);
    compressor(nacelle,p,i,.426,-1.624);
    core(nacelle,p,-1.619,.778,i);
    exhaust(nacelle,p,1.977,.369);
    // The oblique support runs into the rear shell, independently of the wing.
    const support=group(parts[2],"pod support");
    foil(support,p.bare,[[.863,z-2.07,z+1.342,y+.211,.29],
      [1.48,z-1.628,z+1.29,y+.141,.25],[2.078,z-1.192,z+1.104,y+.026,.219],
      [2.401,z-1.02,z+.886,y,.177]],side);
    box(nacelle,p.bare,[side*.32,-.531,-.703],[.113,.067,.602],.02).rotation.z=side*.432;
    for(const k of [-1,1]){
      const hinge=group(nacelle,"reverser hinge",[side*.59,k*.132,.776]);
      box(hinge,p.steel,[0,0,.033],[.039,.115,.271],.02);
      rod(hinge,p.alloy,[0,0,0],[side*.014,0,0],.043,.041,12);
    }
  }
  const outer=shape.dorsalLoft as Station[];
  const rear=parts[2];
  const saddle=group(rear,"centre inlet fairing");
  const outerRows=smoothLoft(outer,5);
  loft(saddle,p.spine,outerRows,60,[-Math.PI,Math.PI],[0,0,0],[5.352,10.687]);
  const channel=group(rear,"intake duct");
  const duct=smoothLoft(shape.sDuct as Station[],5);
  loft(channel,p.silver,[duct[0],outer[0]],60,[-Math.PI,Math.PI],[0,0,0],[5.352,5.565]);
  loft(channel,p.wall,duct.slice(0,7).reverse(),60);
  loft(channel,p.cavity,duct.slice(6).reverse(),60);
  for(const k of [3,15,26])hoop(channel,p.steel,duct[k],.004,-Math.PI,Math.PI,44);
  const [z,x,y]=units[2].point;
  const centre=group(parts[16],"centre Spey",[x,y,z]);
  compressor(centre,p,2,.434,10.286-z);
  core(centre,p,10.292-z,-1.218,2);
  exhaust(centre,p,0,.418);
  const tail=group(rear,"upper fairing");
  loft(tail,p.white,[[11.865,.109,1.234,1.557],[12.452,.219,1.172,1.614],
    [13.816,.224,1.182,1.628],[14.18,.17,1.245,1.587],[14.412,.019,1.388,1.426]],28);
  for(const side of [-1,1]){
    line(tail,p.steel,Array.from({length:7},(_,j)=>[
      side*(.149+.062*clamp(j*.28)),1.38,12.232+.267*j] as V),.005,6,1);
  }
}
