// SPDX-License-Identifier: GPL-3.0-or-later
// Station-authored markings of UR-09307, September 2016. No photograph
// is projected on the aircraft. The relief map only contains metalwork.
import {selectable} from "./finish";
import shape from "../../data/shells/An-22.json";
import {canvas,clamp,color,lerp,randomSource,station,tau,type Station} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import {LinerMaterials} from "./liner_parts";

type Sheet=CanvasRenderingContext2D;
type Pair=[number,number];
export const bodyUV:Pair=[shape.barrel[0][0],shape.barrel.at(-1)![0]];
export const finUV:Pair=[24.73,14.14];
export const podUV:Pair=[shape.sponson[0][0],shape.sponson.at(-1)![0]];
export const fanUV:Pair=[.707,4.35];
const ivory="#f3f2ed",slate="#999fa3",blue="#0d3583",yellow="#ffcc0c";
const red="#d53326",ink="#1f2532";
function make(w:number,h:number,base=ivory){
  const c=canvas(w,h);prime(c);c.fillStyle=base;c.fillRect(0,0,w,h);
  c.textBaseline="middle";c.textAlign="center";return c;
}
function seam(c:Sheet,x:number,y:number,z:number,w:number,heavy=false){
  c.beginPath();c.moveTo(x,y);c.lineTo(z,w);c.strokeStyle=heavy?"#2d364849":"#42465024";
  c.lineWidth=heavy?1.36:.91;c.stroke();
  c.beginPath();c.moveTo(x+.85,y+.85);c.lineTo(z+.85,w+.85);c.strokeStyle="#ffffff62";c.lineWidth=.74;c.stroke();
  joint(c,x,y,z-x,w-y,heavy);
}
function panel(c:Sheet,x:number,y:number,w:number,h:number,edge=false){
  c.beginPath();c.roundRect(x,y,w,h,Math.min(8,w*.12,h*.15));
  c.fillStyle="#263b4b0a";c.fill();c.strokeStyle=edge?"#344e75b0":"#24353f60";c.lineWidth=edge?2.:1.;c.stroke();
  hatch(c,x,y,w,h);
  for(const k of [x+4,x+w-4])for(const v of [y+4,y+h-4]){
    c.fillStyle="#303537aa";c.fillRect(k,v,1.5,1.5);
  }
}
function legend(c:Sheet,text:string,x:number,y:number,size:number,width:number,paint=ink){
  c.textAlign="center";c.textBaseline="middle";c.fillStyle=paint;
  c.font="bold "+size+"px Arial, sans-serif";c.fillText(text,x,y,width);
}
// Circular station badge, drawn at unit radius in a local upright frame.
function mark(c:Sheet,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.scale(r/100,r/100);
  c.fillStyle=blue;c.beginPath();c.arc(0,0,70,0,tau);c.fill();
  c.fillStyle="#2690c4";c.beginPath();c.arc(0,0,58,0,tau);c.fill();
  c.strokeStyle=ivory;c.lineWidth=2.8;
  for(const a of [28,51]){
    c.beginPath();c.ellipse(0,0,a,61,0,0,tau);c.stroke();
  }
  for(const a of [-33,0,33]){
    const b=Math.sqrt(61*61-a*a);c.beginPath();c.moveTo(-b,a);c.lineTo(b,a);c.stroke();
  }
  c.fillStyle=ivory;c.beginPath();c.moveTo(-62,0);c.lineTo(-10,-6);c.lineTo(0,-45);
  c.lineTo(10,-6);c.lineTo(62,0);c.lineTo(8,10);c.lineTo(5,39);
  c.lineTo(-5,39);c.lineTo(-8,10);c.closePath();c.fill();
  for(const [start,d,word] of [[-1.326,.442,"ANTONOV"],[-1.428,.408,"AIRLINES"]] as const){
    for(let j=0;j<word.length;j++){
      const upper=word.length===7;
      c.save();c.rotate((upper?1:-1)*(start+d*j));
      legend(c,word[j],0,upper?-87:87,23,24,blue);c.restore();
    }
  }
  c.restore();
}
function skyline(curve:number[][],x:number){
  let k=1;while(k<curve.length-1&&curve[k][0]<x)k++;
  const a=curve[k-1],b=curve[k],d=b[0]-a[0],t=clamp((x-a[0])/d);
  const at=(i:number)=>{
    const prev=curve[Math.max(0,i-1)],next=curve[Math.min(curve.length-1,i+1)];
    return (next[1]-prev[1])/(next[0]-prev[0]);
  };
  return lerp(a[1],b[1],t*t*(3-2*t))+d*t*(1-t)*((1-t)*at(k-1)-t*at(k));
}
import {airlineMark} from "./liner_colours";
const serial=["UR-09307","PX-022","HX-220"];
const cargo=["ANTONOV   AIRLINES","POLAR   FREIGHT","HORIZON   CARGO"];
const bands=[blue,"#c44324","#244650"],trim=[yellow,"#ed8e24","#70a69d"];

function livery(slot:number){
  const w=6144,h=2048,c=make(w,h),rng=randomSource(9307);
  const blue=bands[slot],yellow=trim[slot];
  const scale=w/(bodyUV[1]-bodyUV[0]);
  const x=(z:number)=>(z-bodyUV[0])*scale;
  const at=(z:number,y:number,s:number)=>{
    const [, ,low,high,,exp]=station(shape.barrel as Station[],z);
    const d=clamp((2*y-low-high)/(high-low),-1,1);
    return h*(.5+s*Math.acos(Math.sign(d)*Math.pow(Math.abs(d),1/exp))/tau);
  };
  // In body metres. Stroke thickness tapers to a point at both ends.
  const waterline=[[-20.18,-1.52],[-17.8,-1.11],[-14.,-.54],[-10.,-.272],[-6.,-.295],
    [0.,-.488],[6.,-.675],[10.4,-.60],[14.,-.174],[17.,.432],[21.,1.53],[26.,2.827]];
  for(const s of [-1,1]){
    const ribbon=(lo:number,hi:number,edge:(z:number)=>number,end:(z:number)=>number,paint:string)=>{
      c.beginPath();
      for(let i=0;i<=340;i++){
        const z=lerp(lo,hi,i/340);
        if(i)c.lineTo(x(z),at(z,edge(z),s));else c.moveTo(x(z),at(z,edge(z),s));
      }
      for(let i=340;i>=0;i--){const z=lerp(lo,hi,i/340);c.lineTo(x(z),at(z,end(z),s));}
      c.closePath();c.fillStyle=paint;c.fill();
    };
    const base=(z:number)=>skyline(waterline,z);
    const thick=(z:number)=>clamp((z+19.63)/5.9)*clamp((23.3-z)/13.2);
    const up=(z:number,v:number)=>base(z)+v*thick(z);
    ribbon(-20.18,26,base,()=>-5,slot===2?"#637478":slate);
    ribbon(-19.63,22.9,z=>up(z,.092),z=>up(z,.442),blue);
    ribbon(-19.02,21.93,z=>up(z,.512),z=>up(z,.891),yellow);
    // Fork into two long, narrow pennants over the upswept ramp.
    const tip=(z:number)=>clamp((z-5)/9)*clamp((22.1-z)/6);
    ribbon(5,22.1,z=>up(z,.414)+tip(z)*.345,z=>up(z,.414)+tip(z)*.499,blue);
    for(const [z,y,dx,dy] of [[-18.15,.241,.42,.27],[-17.5,-.228,.263,.32],[-16.61,-.926,.38,.197],
      [-14.7,-1.726,.551,.41],[-10.6,2.21,.82,.55],[11.5,1.622,.57,.62],[15.1,1.962,.363,.39],
      [19.71,2.637,.32,.247],[.224,1.542,.561,.44],[-2.187,.768,.326,.218]]){
      panel(c,x(z),at(z,y,s)-dy*49,dx*106,dy*98);
    }
    const stamp=(z:number,y:number,fn:()=>void)=>{
      c.save();c.translate(x(z),at(z,y,s));c.scale(-s*scale/100,s*scale/100);fn();c.restore();
    };
    stamp(-16.762,.33,()=>legend(c,"ANTONOV  22A",0,0,22,229,blue));
    stamp(-10.88,1.146,()=>{
      legend(c,cargo[slot],0,0,33,379,slot?blue:"#102961");
      if(slot===0)mark(c,0,-57,32);
    });
    stamp(-10.597,-1.114,()=>{
      legend(c,"INTERNATIONAL  CARGO  TRANSPORTER",0,0,18,445,ivory);
      legend(c,slot?"AN-22A":"WWW.ANTONOV.COM",0,25,17,278,ivory);
    });
    if(!slot)stamp(-8.263,1.788,()=>{
      c.fillStyle="#006ab1";c.fillRect(-42,-19,84,19);
      c.fillStyle=yellow;c.fillRect(-42,0,84,19);mark(c,130,0,19);
    });
    stamp(12.563,1.298,()=>legend(c,serial[slot],0,0,64,335,ink));
    for(const z of [-5.963,-5.273]){
      c.fillStyle=red;c.fillRect(x(z)-3,Math.min(at(z,-1.498,s),at(z,1.064,s)),6,Math.abs(at(z,1.064,s)-at(z,-1.498,s)));
    }
    for(let j=0;j<12;j++){
      const z=-17.61+.044*j;c.fillStyle="#393b4074";c.fillRect(x(z),at(z,-.466,s),2,10);
    }
    for(const z of [-15.067,-9.203,4.966,10.267,16.13,21.36]){
      c.fillStyle="#ba392b";c.fillRect(x(z),at(z,-.23,s),13,3);
      c.fillStyle=ink;c.fillRect(x(z),at(z,-.23,s)+5,11,2);
    }
  }
  for(let z=-22.11;z<34.5;z+=.55){
    for(let k=0;k<18;k++){
      c.fillStyle=rng()>.49?"rgba(62,71,80,"+(.007+.017*rng())+")":"rgba(255,255,254,.032)";
      c.fillRect(x(z),h*k/18,.55*scale,h/18);
    }
    seam(c,x(z),0,x(z),h);
  }
  for(const z of [-21.71,-20.76,-19.231,-17.923,-16.569,-12.895,-9.2,-7.05,-3.31,1.34,5.79,10.267,16.59,21.04,29.93,32.781])
    seam(c,x(z),0,x(z),h,true);
  for(let j=1;j<18;j++)seam(c,0,h*j/18,w,h*j/18,j===9);
  for(const s of [-1,1]){
    // Ramp perimeter, joint tapes and the pressure door hinge line.
    c.beginPath();
    for(const [z,y] of [[9.95,-3.18],[10.299,-2.26],[10.91,-2.25],[14.41,-1.539],[16.59,-.531],
      [19.84,.497],[22.04,1.172],[23.57,1.562],[25.7,1.611],[26.9,1.262]]){
      c.lineTo(x(z),at(z,y,s));
    }
    c.strokeStyle="#485059b8";c.lineWidth=2;c.stroke();
  }
  return painted(c,.421,.108);
}
function tail(slot:number){
  const w=1536,h=3072,c=make(w,h);
  const blue=bands[slot],yellow=trim[slot];
  if(slot===1){c.fillStyle=blue;c.fillRect(w*.84,0,w*.16,h);}
  const sx=w/shape.fin.at(-1)![0],sy=h/finUV[1];
  for(const s of [-1,1]){
    const pos=(z:number)=>h*.5+s*sy*(z-finUV[0]);
    for(let z=25.55;z<31.295;z+=.545)seam(c,0,pos(z),w,pos(z));
    for(let y=0;y<7.58;y+=.523)seam(c,y*sx,pos(25.46),y*sx,pos(31.27),y===0);
    c.save();c.translate(5.298*sx,pos(27.759));c.transform(0,-sy/100,-sx/100,0,0,0);
    if(slot)airlineMark(c,cargo[slot],blue,yellow,119);else mark(c,0,0,121);c.restore();
    for(const [height,tone] of [[.813,blue],[.027,yellow]] as const){
      c.fillStyle=tone;c.beginPath();
      c.moveTo(2.82*sx,pos(26.035));
      c.bezierCurveTo(3.46*sx,pos(28.04),(3.97+height*.44)*sx,pos(29.63),
        (4.05+height)*sx,pos(31.13));
      c.lineTo((3.32+height)*sx,pos(31.13));
      c.bezierCurveTo(3.44*sx,pos(29.86),3.31*sx,pos(28.21),2.82*sx,pos(26.035));
      c.fill();
    }
    for(const y of [1.413,2.274,4.38,6.771])panel(c,y*sx,pos(26.441),21,39);
    seam(c,0,pos(29.36),w,pos(29.14),true);
    c.fillStyle="#91969b";c.fillRect(0,Math.min(pos(25.434),pos(25.74)),w,.306*sy);
  }
  return painted(c,.43,.146);
}
function wing(s:number,slot:number){
  const top=make(2048,768,"#dedfdc"),bottom=make(2048,768,"#d2d3d1");
  if(slot)for(const c of [top,bottom]){
    c.fillStyle=bands[slot];c.fillRect(1829,0,219,768);
    c.fillStyle=trim[slot];c.fillRect(1783,0,32,768);
  }
  for(const c of [top,bottom]){
    const face=c===top;
    c.fillStyle="#adb1b4";c.fillRect(0,701,2048,68);
    c.fillStyle="#c2c5c8";c.fillRect(0,0,2048,242);
    for(let i=0;i<50;i++)seam(c,64+i*40.7,0,64+i*40.7,768,i%8===0);
    for(const y of [12,46,89,156,201,244,313,384,437,561,687,700,729])seam(c,0,y,2048,y,y===244||y===700);
    for(let j=0;j<24;j++){
      const u=108+j*73;panel(c,u,333,32,42);panel(c,u+7,579,18,34);
    }
    for(const x of [194,441,650,854,1038,1387,1724,1958])seam(c,x,0,x,768,true);
    if(face){
      c.strokeStyle="#676b709f";c.lineWidth=1.88;c.strokeRect(224,293,1132,375);
      for(const x of [306,517,708,984,1234]){
        c.beginPath();c.arc(x,519,16,0,tau);c.stroke();
        c.beginPath();c.arc(x,519,12,0,tau);c.fillStyle="#8a8f91";c.fill();
      }
    }
    if(face===(s>0)){
      c.save();c.translate(1567,456);c.scale(s,(face?-1:1)*2.77);
      legend(c,serial[slot],0,0,90,438);c.restore();
    }
    c.fillStyle=red;c.fillRect(2017,0,31,768);
    c.fillStyle="#f8f6ef";c.fillRect(2012,0,5,768);
  }
  return painted(top,.487,.245,bottom);
}
function tailSurface(base:string){
  const c=make(1024,128,base);
  for(let j=0;j<22;j++)seam(c,j*49,0,j*49,128);
  c.fillStyle="#f1eee3";c.fillRect(967,0,5,128);
  c.fillStyle=red;c.fillRect(972,0,52,128);
  return painted(c,.453,.237);
}
function pods(){
  const c=make(2048,768,"#9ca3a7");
  const x=(z:number)=>(z-podUV[0])*2048/(podUV[1]-podUV[0]);
  for(let j=1;j<14;j++)seam(c,0,768*j/14,2048,768*j/14,j===7);
  for(let z=-8.16;z<13.6;z+=.552)seam(c,x(z),0,x(z),768,z>8.);
  for(const y of [192,576]){
    const width=97;
    c.strokeStyle="#213d62";c.lineWidth=3;c.beginPath();c.roundRect(x(-2.881),y-105,width,181,13);c.stroke();
    hatch(c,x(-2.881),y-105,width,181);
    c.fillStyle="#f7f6ec";c.fillRect(x(-2.61),y-19,46,11);
    c.fillStyle=red;c.fillRect(x(-2.587),y-16,36,5);
    for(let i=0;i<4;i++)panel(c,x(6.8+i*.887),y-29,54,39);
  }
  for(const z of [-5.963,-5.273]){
    c.fillStyle=red;c.fillRect(x(z)-4,0,8,768);
    for(let y=0;y<768;y+=24){c.fillStyle="#ebe0ce";c.fillRect(x(z)-2,y,4,8);}
  }
  return painted(c,.487,.22);
}
function cowl(slot:number){
  const c=make(1024,1536,"#e2e3de");
  if(slot){c.fillStyle=bands[slot];c.fillRect(15,0,276,1536);}
  const x=(z:number)=>(z-fanUV[0])*1024/(fanUV[1]-fanUV[0]);
  for(const z of [.822,1.085,1.442,2.04,2.469,3.111,3.587,4.166])seam(c,x(z),0,x(z),1536,true);
  for(let j=1;j<16;j++)seam(c,0,1536*j/16,1024,1536*j/16);
  c.fillStyle=red;c.fillRect(x(1.053),0,14,1536);
  for(let y=0;y<1536;y+=31){c.fillStyle=ivory;c.fillRect(x(1.061),y,9,9);}
  for(const s of [-1,1]){
    const pos=768+s*365;
    for(const [z,y,w,h] of [[1.774,28,176,86],[1.371,-93,72,54],[2.674,-164,152,79],[2.969,171,96,46],[3.388,-91,147,175]])
      panel(c,x(z),pos+s*y,w,h);
    c.fillStyle=ink;for(let j=0;j<8;j++)c.fillRect(x(2.516)+j*8,pos+s*128,4,22);
  }
  return painted(c,.396,.148);
}
export class AnteiFinish extends LinerMaterials{
  readonly body=selectable(livery);
  readonly pod=pods();
  readonly nacelle=selectable(cowl);
  readonly fin=selectable(tail);
  readonly wing=[-1,1].map(s=>selectable(slot=>wing(s,slot)));
  readonly horizontal=tailSurface("#dedfdb");
  readonly elevator=tailSurface("#bdc1c2");
  readonly prop=color("#242527",.412,.249);
  readonly yellow=color("#f2c72b",.447,.131);
  readonly rim=color("#888e91",.392,.71);
  readonly heat=color("#544e48",.387,.657);
  readonly zinc=color("#9ba28c",.582,.26);
  readonly panel=color("#303c42",.54,.161);
  readonly teal=color("#7baca7",.492,.239);
  readonly jacket=color("#25374c",.801,.054);
  readonly face=color("#b68462",.606,.023);
  readonly upholstery=color("#525257",.734,.056);
  readonly offwhite=color(ivory,.401,.123);
  readonly well=color(slate,.442,.246);
  override readonly bare=color("#c3c5c2",.447,.354);
  override readonly silver=color("#dbdad4",.461,.216);
}
