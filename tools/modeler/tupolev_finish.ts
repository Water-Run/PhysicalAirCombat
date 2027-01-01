// SPDX-License-Identifier: GPL-3.0-or-later
// Independently drawn late-service RA-85684. The white cabin, blue
// lower bands and serial are separate from the material relief layer.
import {selectable} from "./finish";
import {canvas,clamp,color,station,tau,type Station} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import {LinerMaterials} from "./liner_parts";
import shell from "../../data/shells/Tu-154.json";

type Sheet=CanvasRenderingContext2D;
export const range:[number,number]=[shell.barrel[0][0],shell.barrel.at(-1)![0]];
export const sections=[...Array.from({length:18},(_,k)=>-15.542+.491*k),
  ...Array.from({length:9},(_,k)=>-5.42+.476*k),
  ...Array.from({length:12},(_,k)=>-.111+.49*k),6.938];
const snow="#e2ebed",navy="#142e50",deep="#122143",blue="#276190";
export const finUV:[number,number]=[9.84,22.3];
function field(w:number,h:number,paint:string){
  const c=canvas(w,h);
  prime(c);c.fillStyle=paint;c.fillRect(0,0,w,h);return c;
}
function cut(c:Sheet,x:number,y:number,x1:number,y1:number,strong=false){
  c.beginPath();c.moveTo(x,y);c.lineTo(x1,y1);
  c.strokeStyle=strong?"#24374b72":"#51575d42";c.lineWidth=strong?1.65:1.02;
  c.stroke();joint(c,x,y,x1-x,y1-y,strong);
}
function seam(c:Sheet,x:number,y:number,w:number,h:number,r=6){
  c.fillStyle="#454C4F09";c.strokeStyle="#26394d77";c.lineWidth=1.5;
  c.beginPath();c.roundRect(x,y,w,h,r);c.fill();c.stroke();hatch(c,x,y,w,h);
}
import {airlineMark} from "./liner_colours";
const operator=["ALROSA","VOLGA EXPRESS","AURORA"];
const registration=["RA-85684","RA-85139","RA-85761"];
const stripe=["#192b50","#7d2c2c","#224954"];
const accent=["#9cc2d6","#e69433","#55b79e"];

function fuselage(slot:number){
  const w=4096,h=1536,c=field(w,h,slot?stripe[slot]:deep),span=range[1]-range[0];
  const u=(z:number)=>w*(z-range[0])/span;
  const angle=(z:number,y:number)=>{
    const [,,low,high,,k=1]=station(shell.barrel as Station[],z);
    const v=clamp((2.*y-low-high)/(high-low),-1.,1.);
    return Math.asin(Math.sign(v)*Math.abs(v)**(1./k));
  };
  // Nested lines first run under the cabin, then climb up the rear barrel.
  for(const [delta,coat] of [[-.449,"#1c3862"],[-.264,"#2a598a"],[-.172,"#4b87bb"],
      [-.08,"#75aac9"],[0,snow]] as const){
    const hem=(z:number)=>-.996+.0281*(z+17.)+.88*clamp((z-4.5)/13.6)**2+delta;
    c.beginPath();
    for(const side of [-1,1])for(let k=0;k<=450;k++){
      const z=range[0]+span*(side<0?k:450-k)/450;
      c.lineTo(u(z),h*(.5+side*(.25-angle(z,hem(z))/tau)));
    }
    c.closePath();c.fillStyle=slot&&coat!==snow?(delta<-.21?accent[slot]:stripe[slot]):coat;c.fill();
  }
  for(let z=-20.541;z<17.;z+=.521)cut(c,u(z),0,u(z),h);
  for(const z of [...shell.seams,-22.457,-20.705,10.829,17.109])cut(c,u(z),0,u(z),h,true);
  for(const v of [.061,.122,.174,.198,.298,.357,.429,.469,.531,.571,.643,.702,.802,.826,.878,.939])
    cut(c,0,h*v,w,h*v);
  for(const side of [-1,1]){
    c.save();c.translate(0,h*(side<0?.25:.75));c.scale(1,side);
    for(const [z,half,y,ht] of [[-16.492,.41,-124,258],[-6.237,.424,-127,261],
                                [-.797,.348,-95,178],[6.114,.428,-126,248]]){
      const x=u(z),r=half*w/span;
      c.strokeStyle=navy;c.lineWidth=2.5;c.beginPath();c.roundRect(x-r,y,r*2,ht,16);c.stroke();
      hatch(c,x-r,y,r*2,ht);
      c.fillStyle="#385671";c.beginPath();c.roundRect(x-9,y+48,18,34,7);c.fill();
      c.fillStyle=navy;c.fillRect(x-14,y+34,28,4);
      c.fillStyle="#a94834";c.fillRect(x-6,y+22,12,3);
      c.fillStyle="#63778c";c.fillRect(x-r+4,y+147,r*.54,5);
      c.fillRect(x+r-5,y+89,5,12);c.fillRect(x+r-5,y+154,5,12);
    }
    for(const z of [-13.7,-2.88,5.59])seam(c,u(z)-85,83,170,122,14);
    for(const z of [-19.317,-17.9,-8.03,1.01,4.158,10.73])seam(c,u(z)-19,96,40,30);
    c.save();c.translate(u(-11.759),-138);c.scale(-side*1.442,1.);
    c.fillStyle="#122952";c.font="900 96px Arial, sans-serif";c.textBaseline="middle";
    c.textAlign="center";c.transform(1.,0.,-.139,1.,0.,0.);
    c.fillText(slot?operator[slot]:side<0?"АЛРОСА":"ALROSA",0,0,470);c.restore();
    c.save();c.translate(u(-18.319),-5);c.scale(-side,1);
    c.font="bold 34px Arial, sans-serif";c.fillStyle=deep;c.textAlign="center";c.fillText("Ту-154М",0,0);
    for(const [i,col] of ["#f5f4ee","#174786","#b12c28"].entries()){
      c.fillStyle=col;c.fillRect(-37,-77+i*15,74,15);
    }
    c.restore();
    c.restore();
  }
  return painted(c,.417,.153);
}
function intakes(slot:number){
  const c=field(2048,1280,snow);
  for(const sign of [-1,1]){
    c.save();c.translate(0,sign<0?320:960);c.scale(1,sign);
    for(const [offset,coat] of [[-28,"#d0e6ed"],[3,"#afd4e8"],[28,"#85bada"],[53,"#588db6"]] as const){
      c.beginPath();c.moveTo(683,286+offset);
      c.bezierCurveTo(1178,127+offset,1502,133+offset,1728,-212+offset);
      c.lineTo(2000,313);c.lineTo(683,313);c.closePath();c.fillStyle=slot?(offset<20?accent[slot]:stripe[slot]):coat;c.fill();
    }
    c.restore();
    c.save();c.translate(462,sign<0?320:960);c.scale(-sign*.759,sign);
    c.fillStyle="#132136";c.font="bold 144px Arial, sans-serif";
    c.textAlign="center";c.textBaseline="middle";
    c.fillText(registration[slot],0,-31,998);c.restore();
  }
  for(const u of [81,158,801,985,1360,1656])cut(c,u,0,u,1280);
  for(const v of [127,472,789,1149])cut(c,0,v,2048,v);
  return painted(c,.422,.145);
}
function diamond(c:Sheet){
  c.save();
  c.fillStyle="#173c6d";c.beginPath();c.arc(0,0,1.175,0,tau);c.fill();
  c.strokeStyle="#d4f2fc";c.lineWidth=.035;c.stroke();
  const v=[[-.903,-.157],[-.576,-.565],[.573,-.565],[.9,-.157],[0,.828],[0,-.157],
          [-.443,-.157],[.443,-.157],[0,-.565]];
  const pieces=[[0,1,6],[6,1,8],[6,8,5],[5,8,7],[7,8,2],[7,2,3],[0,6,4],[6,5,4],[5,7,4],[7,3,4]];
  for(const [i,row] of pieces.entries()){
    c.beginPath();
    for(const j of row)c.lineTo(v[j][0],v[j][1]);
    c.closePath();c.fillStyle=["#80cbef","#5394c4","#c4e9fc","#3573bf"][i%4];c.fill();
    c.strokeStyle="#d7ecff";c.lineWidth=.024;c.stroke();
  }
  c.restore();
}
function tail(slot:number){
  const w=1536,h=3072,c=field(w,h,snow);
  for(const sign of [-1,1]){
    c.save();c.translate(0,h*.5);c.scale(1,sign);
    const x=(y:number)=>w*y/6.926,z=(q:number)=>h*(q-finUV[0])/finUV[1];
    for(const [bias,tint] of [[-.64,"#c0e1f1"],[-.2,"#92c8e2"],[.23,"#5d98bd"],
        [.69,"#346a9d"],[1.04,navy],[1.66,deep]] as const){
      c.beginPath();c.moveTo(x(.833),z(20.842));c.lineTo(x(.833),z(12.451+bias));
      c.bezierCurveTo(x(3.807),z(19.926+bias),x(6.04),z(16.571+bias),x(7.137),z(14.836+bias));
      c.lineTo(x(7.137),z(20.84));c.closePath();c.fillStyle=slot?(bias<0?accent[slot]:stripe[slot]):tint;c.fill();
    }
    c.restore();
    c.save();c.translate(x(5.047),h*(.5+sign*(16.978-finUV[0])/finUV[1]));
    c.transform(0,-.948*h/finUV[1],-.948*w/6.926,0,0,0);
    if(slot){
      c.beginPath();c.arc(0,0,1.176,0,Math.PI*2);c.fillStyle=snow;c.fill();
      airlineMark(c,operator[slot],stripe[slot],accent[slot],1.06);
    }else diamond(c);
    c.restore();
  }
  for(let i=0;i<18;i++)cut(c,0,i*h/18,w,i*h/18);
  for(const h1 of [2.334,3.127,4.275,6.118])cut(c,w*h1/6.926,0,w*h1/6.926,h);
  return painted(c,.397,.162);
}
function nacelle(slot:number){
  const c=field(1536,1152,stripe[slot]);
  for(const sign of [-1,1]){
    c.save();c.translate(627,sign<0?288:864);c.scale(-sign,sign);
    c.fillStyle="#ededeb";c.font="bold 118px Arial, sans-serif";c.textAlign="center";
    c.textBaseline="middle";c.fillText(slot?operator[slot]:"alrosa.aero",0,0,857);c.restore();
  }
  for(const x of [111,205,1058,1373,1478])cut(c,x,0,x,1152,true);
  for(let k=0;k<8;k++)seam(c,1242,44+k*139,62,84,9);
  return painted(c,.382,.235);
}
function wing(side:number,slot:number){
  const top=field(2048,1024,"#a4aeb5"),bottom=field(2048,1024,"#b8c0c4");
  for(const c of [top,bottom]){
    c.fillStyle="#c5c9c7";c.fillRect(0,0,2048,283);
    c.fillStyle="#a8afb2";c.fillRect(0,896,2048,128);
    c.fillStyle="#922e32";c.fillRect(2023,0,25,1024);
    for(const x of [177,266,331,443,532,638,747,842,977,1111,1264,1406,1541,1657,1805,1943,2021])
      cut(c,x,0,x,1024);
    for(const y of [112,229,282,331,407,503,631,778,863,909,984])cut(c,0,y,2048,y,y===282);
    for(let i=0;i<13;i++)seam(c,611+i*101,391,59,108);
    if(side===(c===top?1:-1)){
      c.save();c.translate(1456,626);c.scale(1,-1.64);c.fillStyle="#24374b";
      c.font="bold 106px Arial, sans-serif";c.textAlign="center";c.fillText(registration[slot],0,0);c.restore();
    }
  }
  return painted(top,.478,.401,bottom);
}

function noseDoor(side:number,slot:number){
  const c=field(256,768,deep);
  // Width maps across the body and the second UV axis runs aft.
  // Mirror both axes to keep the serial upright on opposite open leaves.
  c.translate(128,384);c.transform(0,side,-side,0,0,0);
  c.fillStyle="#e6eff4";c.textAlign="center";c.textBaseline="middle";
  c.font="bold 172px Arial, sans-serif";c.fillText(registration[slot].slice(-5),0,6,617);
  return painted(c,.413,.135);
}

export class TupolevPaint extends LinerMaterials {
  readonly body=selectable(fuselage);
  readonly wing=[-1,1].map(s=>selectable(slot=>wing(s,slot)));
  readonly fin=selectable(tail);
  readonly spine=selectable(intakes);
  readonly engines=selectable(nacelle);
  readonly noseDoors=[-1,1].map(s=>selectable(slot=>noseDoor(s,slot)));
  readonly blue=color(blue,.413,.258);
  readonly midnight=color(deep,.406,.154);
  readonly blueGrey=color("#587080",.457,.27);
  readonly red=color("#b44339",.562,.16);
  readonly ivory=color(snow,.423,.168);
}
