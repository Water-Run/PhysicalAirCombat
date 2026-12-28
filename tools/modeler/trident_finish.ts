// SPDX-License-Identifier: GPL-3.0-or-later
// Individually painted HS.121 1E-103, serial 2131, later Chinese 256.
// All markings and panel joints are procedural. No reference bitmap is used.
import * as T from "three";
import {canvas,clamp,color,station,tau,unlit,type Station} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import shape from "../../data/shells/Trident-1E.json";

type Sheet=CanvasRenderingContext2D;
export const bounds:[number,number]=[shape.barrel[0][0],shape.barrel.at(-1)![0]];
export const doors=[-12.092,-5.579];
export const rows=[-10.99,-10.424,-9.863,-9.011,-8.45,-7.89,-7.332,-6.767,
  -4.361,-3.753,-3.147,-2.536,-1.934,-1.322,-.719,-.113,
  .831,1.406,1.973,2.543,3.097,3.679,4.257,4.82];

function start(w:number,h:number,paint:string){
  const c=canvas(w,h);
  prime(c);c.fillStyle=paint;c.fillRect(0,0,w,h);return c;
}
function seam(c:Sheet,x:number,y:number,u:number,v:number,heavy=false){
  c.lineWidth=heavy?1.75:.95;c.strokeStyle=heavy?"#313f5266":"#263d4b35";
  c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke();joint(c,x,y,u-x,v-y,heavy);
}
function access(c:Sheet,x:number,y:number,w:number,h:number,r=5){
  c.fillStyle="#222e3610";c.strokeStyle="#53606d99";c.lineWidth=1.5;
  c.beginPath();c.roundRect(x,y,w,h,r);c.fill();c.stroke();hatch(c,x,y,w,h);
}
function star(c:Sheet,x:number,y:number,r:number,theta=-Math.PI/2){
  c.beginPath();
  for(let i=0;i<10;i++){
    const t=theta+i*Math.PI/5,d=i%2?.382*r:r;
    c.lineTo(x+d*Math.cos(t),y+d*Math.sin(t));
  }
  c.closePath();c.fill();
}
function flag(c:Sheet,side:number){
  c.save();c.transform(1,0,side*.44,1,0,0);
  c.fillStyle="#c73023";c.fillRect(-.923,-.613,1.846,1.226);
  c.fillStyle="#fed45d";
  const x=.605*side;
  star(c,x,-.306,.176);
  for(const [u,v] of [[.32,-.18],[.446,-.068],[.446,.122],[.32,.244]]){
    star(c,x-side*u,-.306+v,.061,Math.atan2(-v,side*u));
  }
  c.restore();
}
function wingBadge(c:Sheet){
  c.save();c.scale(1,.85);
  c.fillStyle="#315b8e";
  for(const s of [-1,1])for(let k=0;k<4;k++){
    const end=(.584-k*.089)*s,y=-.083+.046*k;
    c.beginPath();c.moveTo(.038*s,y+.171);c.lineTo(.269*s,y);c.lineTo(end,y);
    c.lineTo(end-.073*s,y+.037);c.lineTo(.284*s,y+.037);c.lineTo(.087*s,y+.196);c.fill();
  }
  c.fillStyle="#bf3530";star(c,0,-.033,.113);c.restore();
}
function title(c:Sheet,width:number,height:number){
  c.save();c.scale(width/4.,height);
  c.fillStyle="#1c456e";c.font="bold 100px KaiTi, Noto Sans SC, sans-serif";
  c.textAlign="center";c.textBaseline="middle";
  for(const [i,letter] of [..."中国民航"].entries()){
    c.save();c.translate(i-1.5,0);c.scale(.0108,.0103);c.transform(1,0,-.107,1,0,0);
    c.fillText(letter,0,0);c.restore();
  }
  c.restore();
}

function fuselage(){
  const w=4096,h=1536,c=start(w,h,"#b9c4c8"),length=bounds[1]-bounds[0];
  const u=(z:number)=>w*(z-bounds[0])/length;
  const vertical=(z:number,y:number)=>{
    const [, ,bottom,top,,k=1]=station(shape.barrel as Station[],z);
    const n=clamp((2*y-bottom-top)/(top-bottom),-1.,1.);
    return -h/tau*Math.asin(Math.sign(n)*Math.pow(Math.abs(n),1/k));
  };
  c.fillStyle="#e9e8de";c.fillRect(0,h*.226,w,h*.548);
  for(const sign of [-1,1]){
    c.save();c.translate(0,h*(sign<0?.25:.75));c.scale(1,sign);
    // A narrow line above a broader blue stripe, rolled down at the
    // radome. Both sides share longitudinal stations.
    for(const [y,depth,col] of [[.104,.049,"#4475a5"],[-.044,.301,"#315e91"]] as const){
      c.beginPath();
      for(const edge of [0,1])for(let i=0;i<=360;i++){
        const z=-17.509+(edge?360-i:i)*.076;
        const nose=clamp((z+17.509)/2.77);
        const aft=clamp((9.851-z)/3.45);
        const height=y-.298*(1.-nose)**2-depth*nose*aft*edge;
        c.lineTo(u(z),vertical(z,height));
      }
      c.closePath();c.fillStyle=col;c.fill();
    }
    c.save();c.translate(u(-14.136),96);c.scale(-sign*w/length,h/tau/1.835);wingBadge(c);c.restore();
    for(let k=0;k<4;k++){
      c.save();c.translate(u(-10.716+k*2.084),-132);c.scale(-sign*.83,.81);
      c.font="bold 95px KaiTi, Noto Sans SC, sans-serif";c.textAlign="center";
      c.textBaseline="middle";c.transform(1,0,-.106,1,0,0);
      c.fillStyle="#1d405f";c.fillText([..."中国民航"][sign<0?k:3-k],0,0);
      c.restore();
    }
    for(const z of doors){
      const x=u(z);
      c.strokeStyle="#3f4f5b";c.lineWidth=2.8;
      c.beginPath();c.roundRect(x-53,-169,106,267,31);c.stroke();
      c.lineWidth=1.1;c.beginPath();c.roundRect(x-47,-164,94,257,29);c.stroke();
      hatch(c,x-53,-169,106,267);access(c,x-41,-36,29,12,4);
      c.fillStyle="#88352c";c.fillRect(x-32,-146,64,4);
      for(const dy of [-113,-10,71]){c.fillStyle="#647681";c.fillRect(x+50,dy,5,19);}
    }
    for(const z of [-1.322,-.719]){
      const x=u(z);c.lineWidth=2.3;c.strokeStyle="#455367";
      c.beginPath();c.roundRect(x-36,-103,72,162,12);c.stroke();
      hatch(c,x-36,-103,72,162);
      c.fillStyle="#b02d29";c.fillRect(x-25,43,50,3);
    }
    for(const z of [-10.02,1.63])access(c,u(z)-92,126,178,110,13);
    for(const z of [-13.52,5.834,7.549])access(c,u(z),89,104,53);
    for(let j=0;j<6;j++)seam(c,u(4.745+j*.067),-144,u(4.742+j*.067),-118);
    c.restore();
  }
  // Project the upper anti-glare paint against the tapered nose sections.
  c.beginPath();
  for(const side of [-1,1])for(let i=0;i<=76;i++){
    const d=side<0?i:76-i,z=-17.473+d*.0238;
    const angle=h*.25+vertical(z,.095+.177*(z+17.473));
    c.lineTo(u(z),h*.5+side*angle);
  }
  c.closePath();c.fillStyle="#27303b";c.fill();
  for(let i=-15.2;i<=12.13;i+=.611)seam(c,u(i),0,u(i),h);
  for(const z of [...shape.seams,-17.117,10.426,12.899])seam(c,u(z),0,u(z),h,true);
  for(const v of [.061,.133,.181,.328,.397,.474,.526,.603,.672,.819,.867,.939])
    seam(c,0,h*v,w,h*v);
  return painted(c,.424,.166);
}

function fin(){
  const c=start(1152,3072,"#e7e5d9");
  const paint=(side:number,y:number,z:number)=>{
    c.translate(1152*y/4.53,3072*(.5+side*(z-10.)/13.));
    c.transform(0,-3072/13.,-1152/4.53,0,0,0);
  };
  for(const side of [-1,1]){
    c.save();paint(side,3.574,12.446);flag(c,side);c.restore();
  }
  for(const u of [1.78,2.315,2.808,3.149,3.868,4.22])seam(c,1152*u/4.53,0,1152*u/4.53,3072);
  for(let i=0;i<24;i++)seam(c,0,i*128,1152,i*128);
  return painted(c,.387,.12);
}
function spine(){
  const c=start(2048,1152,"#e7e5d9");
  for(const side of [-1,1]){
    c.save();c.translate(877,side<0?288:864);c.scale(-side*1.134,side);
    c.fillStyle="#182430";c.textAlign="center";c.textBaseline="middle";
    c.font="bold 183px Arial, sans-serif";c.fillText("256",0,-51);c.restore();
  }
  for(const u of [71,247,558,1154,1501,1662,1867])seam(c,u,0,u,1152);
  return painted(c,.398,.11);
}
function wing(side:number){
  const top=start(2048,1024,"#b8bfc2"),bottom=start(2048,1024,"#bac1c1");
  for(const [index,c] of [top,bottom].entries()){
    const upper=index===0;
    c.fillStyle="#a3afb3";c.fillRect(0,0,2048,263);
    c.fillStyle="#d1d4cd";c.fillRect(0,919,2048,105);
    for(const v of [27,96,199,263,311,463,632,791,868,919])seam(c,0,v,2048,v,v===263||v===919);
    for(let x=154;x<2048;x+=109)seam(c,x,0,x,1024);
    for(let x=171;x<1688;x+=165)access(c,x,454,104,174);
    const sign=upper?side:-side;
    c.save();c.translate(1471,571);c.scale(sign*142,-311);
    if(sign<0)title(c,4.19,.96);
    else{
      c.scale(.009,.009);
      c.fillStyle="#242c31";c.textAlign="center";c.textBaseline="middle";
      c.font="bold 135px Arial, sans-serif";c.fillText("256",0,0);
    }
    c.restore();
  }
  return painted(top,.446,.489,bottom);
}

export class TridentPaint {
  readonly body=fuselage();
  readonly wing=[wing(-1),wing(1)];
  readonly fin=fin();
  readonly spine=spine();
  readonly white=color("#e7e6df",.396,.152);
  readonly light=color("#b9c4c8",.434,.269);
  readonly bare=color("#aaafb1",.375,.62);
  readonly silver=color("#d0d6d4",.337,.599);
  readonly steel=color("#777f83",.381,.664);
  readonly wall=color("#546068",.613,.34);
  readonly cream=color("#c6c3a9",.745,.064);
  readonly gear=color("#b4b4ab",.469,.381);
  readonly alloy=color("#777f82",.391,.76);
  readonly tire=color("#222427",.785,.055);
  readonly piston=color("#d6d7d2",.217,.902);
  readonly rubber=color("#323538",.715,.147);
  readonly seat=color("#597580",.758,.061);
  readonly dark=color("#20272b",.546,.227);
  readonly trim=color("#3e4a51",.467,.593);
  readonly brass=color("#9f825c",.415,.55);
  readonly cavity=color("#1a1c1d",.763,.12);
  readonly glass=new T.MeshStandardMaterial({transparent:true,opacity:.556,color:"#294353",side:T.DoubleSide,
    depthWrite:false,metalness:.21,roughness:.174});
  readonly port=unlit("#ff4425");
  readonly starboard=unlit("#56eb87");
  readonly beacon=unlit("#ff4639");
  readonly lamp=unlit("#fff9e6");
}
