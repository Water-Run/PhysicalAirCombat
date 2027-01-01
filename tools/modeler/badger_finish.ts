// SPDX-License-Identifier: GPL-3.0-or-later
// Individual 55334. Fitted grey paint, panels and markings use the same
// station coordinates as the hull, rather than photographic texture maps.
import {selectable} from "./finish";
import {canvas,color,randomSource,tau} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import {star} from "./firebird_finish";
import {LinerMaterials} from "./liner_parts";
import shape from "../../data/shells/H-6N.json";

type Sheet=CanvasRenderingContext2D;
const red="#aa3329",ink="#323839",grey="#aebbc1";
export const hullRange:[number,number]=[shape.barrel[0][0],shape.barrel.at(-1)![0]];
export const finUV:[number,number]=[5.93,25.15];
const middle=grey;
function base(w:number,h:number,coat=grey){
  const c=canvas(w,h);
  prime(c);c.fillStyle=coat;c.fillRect(0,0,w,h);
  return c;
}
function seam(c:Sheet,x:number,y:number,x2:number,y2:number,heavy=false){
  c.strokeStyle=heavy?"#223a4b69":"#27393f39";c.lineWidth=heavy?1.67:1.08;
  c.beginPath();c.moveTo(x,y);c.lineTo(x2,y2);c.stroke();joint(c,x,y,x2-x,y2-y,heavy);
}
function hatchMark(c:Sheet,x:number,y:number,w:number,h:number){
  c.fillStyle="#2533430c";c.strokeStyle="#293e495f";c.lineWidth=1.57;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(w*.14,11));c.fill();c.stroke();hatch(c,x,y,w,h);
}
import {camouflage} from "./squadron";
function maritime(c:Sheet,slot:number,barrel=false){
  const {width:w,height:h}=c.canvas;
  if(slot===2)camouflage(c,["#8195a5","#516d84","#94aaba","#c3cbcf"],barrel,3.);
  if(slot===1){
    c.fillStyle="#de612b";c.fillRect(w*.85,0,w*.1,h);
    c.fillStyle="#f3ebe0";c.fillRect(w*.838,0,w*.012,h);c.fillRect(w*.95,0,w*.012,h);
  }
}

function fuselage(slot:number){
  const w=4096,h=1280,c=base(w,h),rand=randomSource(55334);
  const u=(z:number)=>w*(z-hullRange[0])/(hullRange[1]-hullRange[0]);
  const fill=c.createLinearGradient(0,0,0,h);
  fill.addColorStop(0,"#b7c2c7");fill.addColorStop(.25,middle);
  fill.addColorStop(.5,"#a6b0b7");fill.addColorStop(.75,middle);fill.addColorStop(1.,"#b7c2c7");
  c.fillStyle=fill;c.fillRect(0,0,w,h);
  maritime(c,slot,true);
  for(let z=-14.644;z<17.77;z+=.579){
    const x=u(z);seam(c,x,0,x,h);
    for(const side of [-1,1]){
      const y=side<0?316:964;
      c.fillStyle="rgba(42,53,64,"+(.012*rand())+")";
      c.fillRect(x,y-132,62,264);
    }
  }
  for(const z of [-15.048,-14.289,-12.112,-10.755,...shape.seams,8.054,13.906,17.429])
    seam(c,u(z),0,u(z),h,true);
  for(const v of [.032,.119,.169,.224,.264,.32,.385,.431,.572,.615,.68,.736,.776,.831,.881,.968])
    seam(c,0,h*v,w,h*v);
  for(const side of [-1,1]){
    c.save();c.translate(0,side<0?h*.25:h*.75);c.scale(1,side);
    for(const [z,y,width,height] of [[-13.53,42,42,30],[-12.228,61,87,65],[-10.313,-55,58,65],
        [-9.337,43,60,93],[-8.477,68,55,53],[6.094,13,72,61],[9.73,-69,67,48],
        [11.07,28,59,78],[13.34,46,39,24],[14.137,-56,52,38],[16.715,-35,41,26]])
      hatchMark(c,u(z),y,width,height);
    c.save();c.translate(u(9.664),31);c.scale(-side,1.112);
    star(c,0,0,65.5);c.restore();
    for(const z of [-14.04,-13.897,-12.836,6.693,11.276,12.795,13.491,14.679]){
      c.fillStyle=ink;c.fillRect(u(z),-6,9,6);
    }
    c.save();c.translate(u(-13.413),-56);c.scale(-side,1.);
    c.fillStyle="#252f3b";c.beginPath();
    c.moveTo(-141,0);c.lineTo(131,-6);c.lineTo(139,8);c.lineTo(112,9);
    c.lineTo(-141,1);c.fill();c.restore();
    c.restore();
  }
  return painted(c,.469,.203);
}
function fin(slot:number){
  const w=1536,h=3072,c=base(w,h,"#adbac2");
  maritime(c,slot);
  const serial=["55334","6021","55267"][slot];
  c.fillStyle="#c4c9cb";c.fillRect(w*6.418/6.62,0,w*.031,h);
  for(const y of [.83,1.766,2.945,3.962,4.872,5.644,6.175,6.419]){
    const x=w*y/6.62;seam(c,x,0,x,h,y>6.);
  }
  for(const side of [-1,1]){
    const at=(z:number)=>h*(.5+side*(z-finUV[0])/finUV[1]);
    for(const z of [8.482,9.78,11.123,12.155,13.623,14.908,15.998,17.327]){
      seam(c,0,at(z),w,at(z+1.185));
    }
    c.save();
    c.translate(w*3.728/6.62,at(13.404));c.transform(0,-h/finUV[1],-w/6.62,0,0,0);
    c.scale(.01,.01);c.textAlign="center";c.textBaseline="middle";c.font="bold 64px Arial, sans-serif";
    c.lineWidth=4.;c.strokeStyle="#8b512f";c.strokeText(serial,0,0,201);
    c.fillStyle="#e7b656";c.fillText(serial,0,0,201);
    c.fillStyle=red;c.fillRect(-27,39,5,69);
    c.restore();
    for(const y of [3.87,5.98]){
      hatchMark(c,w*y/6.62,at(15.873),47,31);
    }
  }
  return painted(c,.473,.174);
}
function nacelle(slot:number){
  const c=base(2048,1280,"#adb9bf");
  maritime(c,slot,true);
  for(const x of [28,67,149,257,469,686,834,1060,1275,1361,1504,1802,1933]){
    seam(c,x,0,x,1280,x===67||x===1275);
  }
  for(const y of [54,151,289,351,441,562,712,819,944,991,1169])seam(c,0,y,2048,y);
  for(const side of [-1,1]){
    c.save();c.translate(0,side<0?320:960);c.scale(1,side);
    c.strokeStyle=red;c.lineWidth=7.;c.beginPath();
    c.moveTo(18,-219);c.lineTo(235,0);c.lineTo(18,212);c.stroke();
    for(const x of [264,611,799,1073,1373,1664])hatchMark(c,x,61,98,63);
    for(const x of [891,974,1064]){c.fillStyle="#7b3630";c.fillRect(x,-90,56,4);}
    c.restore();
  }
  return painted(c,.425,.278);
}
function wing(side:number,slot:number){
  const a=base(2048,1024,"#a6b3ba"),b=base(2048,1024,"#b5bfc1");
  maritime(a,slot);if(slot===1)maritime(b,slot);
  for(const panel of [a,b]){
    panel.fillStyle="#bdc7cb";panel.fillRect(0,0,2048,120);
    for(const x of [305,412,494,563,671,743,844,934,1060,1214,1376,1512,1610,1720,1830,1940,2007])
      seam(panel,x,0,x,1024);
    for(const y of [68,117,218,369,495,609,739,775,890,985])
      seam(panel,0,y,2048,y,y===739);
    for(let i=0;i<15;i++)hatchMark(panel,526+97*i,337,49,108);
    for(let i=0;i<3;i++)hatchMark(panel,645+i*197,614,148,71);
    if((panel===a)!==(side>0)){
      panel.save();panel.translate(1242,423);panel.scale(side,2.37);
      star(panel,0,0,79);panel.restore();
    }
    for(const x of [759,1483,1697,1832,1963]){
      panel.strokeStyle="#20344765";panel.lineWidth=1.9;
      panel.beginPath();panel.arc(x,556,11,0,tau);panel.stroke();
    }
  }
  return painted(a,.475,.223,b);
}

export class BadgerPaint extends LinerMaterials {
  readonly body=selectable(fuselage);
  readonly wing=[-1,1].map(s=>selectable(slot=>wing(s,slot)));
  readonly engines=selectable(nacelle);
  readonly fin=selectable(fin);
  readonly grey=color(grey,.47,.194);
  readonly belly=color("#b7c2c7",.478,.164);
  readonly black=color("#20272b",.579,.116);
  readonly carbon=color("#333a3d",.66,.165);
  readonly rim=color("#788a90",.452,.49);
  readonly maroon=color(red,.514,.13);
  readonly rubberSeal=color("#282e33",.711,.134);
  readonly console=color("#475657",.617,.169);
  readonly lining=color("#819288",.703,.103);
  readonly canvasSeat=color("#5d695b",.744,.031);
  readonly pale=color("#c5cebe",.604,.152);
  readonly amber=color("#d89625",.502,.121);
}
