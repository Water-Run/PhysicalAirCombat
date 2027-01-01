// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {prime,joint,hatch,painted,selectable,solidPaint} from "./finish";
import {camouflage,finMarks,insignia,squadron} from "./squadron";
import {airlinerBody,airlinerTail,registrations,pennant} from "./liner_colours";
import { canvas, tau, color, randomSource, texture, unlit } from "./geometry";

export type AircraftId="F-20"|"F-5E"|"MiG-29A";
/** AI 机队外模的涂装参数：色板名、机身与垂尾字样。省略时沿用各机既有写法。 */
/** Airliner marks on the unwrapped fuselage; stations are model z, heights model y. */
export interface LinerMarks {
  /** Fuselage sections as [z, centre y, half height], used to place marks on the skin. */
  profile:[number,number,number][];
  /** Nose and tail z of the fuselage loft (the u limits of its texture). */
  limits:[number,number];
  /** Cheatline as [z0, z1, y0, y1]. */
  band:[number,number,number,number];
  /** Door outlines as [z0, z1, y0, y1]. */
  doors:[number,number,number,number][];
  /** Window rows as [z0, z1, count, y0, y1]; the first and last window sit on z0 and z1. */
  windows:[number,number,number,number,number][];
  /** Title position and size as [z, y, pixels]. */
  title:[number,number,number];
}
export interface FleetMarks {swatch:keyof typeof swatches; body:string; fin:string; sub:string; size?:number; liner?:LinerMarks}
export type ExteriorId=AircraftId|"F-15C"|"F-5A"|"J-7G"|"B737-800"|"A340-313"|"A380-841"|"B737-200"|"J-12"|"F-2A"|"Su-17M4"|"Su-22M4"|"Su-15TM"|"MiG-29M"|"FA-18A";
export type PlayerId=Exclude<AircraftId,"F-5E">|"J-7G"|"F-15C";
type Context = CanvasRenderingContext2D;
type Sheet = "body"|"wing"|"fin"|"tail"|"intake"|"shoulder";
export type Livery="strait"|"tiger"|"aluminum";
const swatches={
  nanchang: ["#b0b3b1","#a9aeae","#bbc0bd","#b8bcb8","#bd3b29","#333a39"],
  eagle: ["#8595a9","#75889e","#98a9bd","#aebacc","#344e68","#223549"],
  fulcrum: ["#93a5a7","#657a80","#aebdbe","#c7d0cc","#b32420","#273437"],
  wonsan: ["#b8c0c7","#63798c","#c8cdd0","#93c3c5","#ad2922","#263844"],
  shark: ["#8b9296","#888f93","#8d9394","#a7acac","#4b545a","#222b2e"],
  freedom: ["#b6c3c8","#b3bdc1","#c9d0d1","#d2d8d7","#bc3532","#1e3140"],
  chengdu: ["#c4cbd0","#b3bbc2","#cfd6da","#dfe4e7","#c63327","#283847"],
  liner: ["#eff2f5","#dfe6ec","#f7f9fb","#c7d0d8","#1f5b99","#1a2f46"],
  tiger: ["#c7cfd0","#778fa1","#a3b2bc","#dbe0dd","#cb451e","#243242"],
  desert: ["#b0a081","#605844","#79684f","#e2d5bb","#cf3d27","#302f28"],
  aluminum: ["#bac2c5","#9ea5a9","#cad1d2","#e1e4e5","#e57523","#24313d"],
};

function mark(c:Context,x:number,y:number,size:number,ink:string,transparent=false) {
  c.save();
  c.translate(x,y);
  c.scale(size/100,size/100);
  c.fillStyle=ink;
  c.beginPath();
  c.moveTo(-73,-4);c.lineTo(-31,-4);c.lineTo(-31,-15);c.lineTo(31,-15);
  c.lineTo(31,-4);c.lineTo(73,-4);c.lineTo(60,7);c.lineTo(-60,7);c.closePath();c.fill();
  c.beginPath(); c.arc(0,0,36,0,Math.PI*2); c.fill();
  c.lineWidth=4; c.strokeStyle=transparent?"#899394":"#e6e9de";c.stroke();
  c.fillStyle=c.strokeStyle;
  c.beginPath(); c.moveTo(0,-25);c.lineTo(23,16);c.lineTo(0,7);
  c.lineTo(-23,16);c.closePath();c.fill(); c.restore();
}

function starBar(c:Context,x:number,y:number,r:number){
  c.save();c.translate(x,y);
  c.fillStyle="#cc9434";c.fillRect(-1.88*r,-.236*r,3.76*r,.472*r);
  c.fillStyle="#a5221d";c.fillRect(-1.83*r,-.195*r,3.66*r,.39*r);
  for(const [f,ink] of [[1,"#ded7c4"],[.92,"#dcb142"],[.81,"#ac201d"]] as const){
    c.fillStyle=ink;c.beginPath();
    for(let j=0;j<10;j++){
      const a=-Math.PI*.5+j*Math.PI*.2,rad=f*r*(j%2?.412:1.);
      const u=rad*Math.cos(a),v=rad*Math.sin(a);
      if(j)c.lineTo(u,v);else c.moveTo(u,v);
    }
    c.closePath();c.fill();
  }
  c.restore();
}

function wear(c:Context,random:()=>number) {
  const w=c.canvas.width,h=c.canvas.height;
  const image=c.getImageData(0,0,w,h);
  const data=image.data;
  for(let i=0;i<data.length;i+=4) {
    const value=(random()-.5)*11;
    data[i]+=value; data[i+1]+=value; data[i+2]+=value;
  }
  c.putImageData(image,0,0);
}

// Random lobes overlap into spikes, slits and scraps that no paint shop
// would mask. Each pixel takes the colour that dominates its neighbourhood,
// so features narrower than about two radii close and corners turn round.
// The steep power leaves the narrow soft edge of a spray gun.
function round(c:Context,colors:string[],radius:number) {
  const w=c.canvas.width,h=c.canvas.height,n=w*h;
  const image=c.getImageData(0,0,w,h),data=image.data;
  const inks=colors.map(s=>[1,3,5].map(i=>parseInt(s.slice(i,i+2),16)));
  const share=inks.map(()=>new Float32Array(n));
  for(let i=0;i<n;i++){
    let best=Infinity,own=0;
    for(const [k,q] of inks.entries()){
      const d=Math.abs(data[4*i]-q[0])+Math.abs(data[4*i+1]-q[1])+Math.abs(data[4*i+2]-q[2]);
      if(d<best){best=d;own=k;}
    }
    share[own][i]=1;
  }
  // Three box passes per axis approximate a Gaussian. The sheet edge repeats.
  const r=Math.max(1,Math.round(radius)),line=new Float32Array(Math.max(w,h));
  const pass=(f:Float32Array,start:number,step:number,count:number)=>{
    const at=(i:number)=>line[Math.min(count-1,Math.max(0,i))];
    for(let i=0;i<count;i++)line[i]=f[start+i*step];
    let sum=0;
    for(let i=-r;i<=r;i++)sum+=at(i);
    for(let i=0;i<count;i++){f[start+i*step]=sum/(2*r+1);sum+=at(i+r+1)-at(i-r);}
  };
  for(const f of share)for(let k=0;k<3;k++){
    for(let y=0;y<h;y++)pass(f,y*w,1,w);
    for(let x=0;x<w;x++)pass(f,x,w,h);
  }
  for(let i=0;i<n;i++){
    const top=Math.max(...share.map(f=>f[i]));
    let total=0,red=0,green=0,blue=0;
    for(const [k,q] of inks.entries()){
      const part=(share[k][i]/top)**24;
      total+=part;red+=part*q[0];green+=part*q[1];blue+=part*q[2];
    }
    data[4*i]=red/total;data[4*i+1]=green/total;data[4*i+2]=blue/total;
  }
  c.putImageData(image,0,0);
}

function scheme(c:Context,colors:string[],random:()=>number,type:Sheet) {
  const w=c.canvas.width,h=c.canvas.height;
  c.fillStyle=colors[0]; c.fillRect(0,0,w,h);
  for(let row=0;row<2;++row) {
    c.fillStyle=colors[row===0 ? 2 : 1];
    for(let i=0;i<7;++i) {
      const x=(random()-.08)*w,y=random()*h,r=h*(.12+.27*random());
      c.beginPath();
      c.moveTo(x+r,y);
      for(let a=1;a<=9;++a) {
        const t=a*Math.PI*2/9;
        const q=r*(.48+random()*.9);
        const dx=Math.cos(t)*q,dy=Math.sin(t)*q;
        c.quadraticCurveTo(x+dx,y+dy,x+dx*.65-dy*.31,y+dy*.65+dx*.31);
      }
      c.closePath(); c.fill();
    }
  }
  round(c,colors.slice(0,3),.045*h);
  if(type==="body" || type==="intake"){
    const grad=c.createLinearGradient(0,0,0,h);
    grad.addColorStop(0, colors[3]);
    grad.addColorStop(.135,colors[3]);
    grad.addColorStop(.205,colors[3]+"00");
    grad.addColorStop(.795,colors[3]+"00");
    grad.addColorStop(.865,colors[3]);
    grad.addColorStop(1,colors[3]);
    c.fillStyle=grad; c.fillRect(0,0,w,h);
  }
}

function seam(c:Context,x1:number,y1:number,x2:number,y2:number,strong=false) {
  const length=Math.hypot(x2-x1,y2-y1);
  joint(c,x1,y1,x2-x1,y2-y1,strong);
  c.save(); c.translate(x1,y1);c.rotate(Math.atan2(y2-y1,x2-x1));
  c.fillStyle=strong ? "#1a242a9d" : "#17263044";
  c.fillRect(0,-1,length,strong?2.6:1.25);
  c.fillStyle="#ffffff4a"; c.fillRect(0,1,length,.85);
  c.fillStyle="#0b172679";
  for(let i=5; i<length; i+=9) c.fillRect(i,4,1.2,1.2);
  c.restore();
}
function service(c:Context,x:number,y:number,w:number,h:number) {
  hatch(c,x,y,w,h);
  c.strokeStyle="#2431365d"; c.lineWidth=1.2;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(h*.18,8));c.stroke();
  c.fillStyle="#132026ae";
  for(const u of [x+4,x+w-5]) for(const v of [y+4,y+h-5]) c.fillRect(u,v,1.9,1.9);
  c.fillRect(x+w*.32,y+6,w*.36,1.5);
  c.fillStyle="#f2e6d3af";c.fillRect(x+w*.32,y+8,w*.36,1.1);
}
// Slab-sided red numerals on the unpainted Nanchang test machine.
function nanchangNumber(c:Context,ink:string){
  c.save();
  c.translate(-143,-94);
  c.lineWidth=18;
  c.lineJoin="miter";
  c.lineCap="butt";
  c.strokeStyle=ink;
  for(const path of [
    [[4,29],[39,10],[39,159]],
    [[132,159],[132,0]],[[75,0],[75,100],[159,100]],
    [[269,10],[189,10],[189,77],[255,77],[266,91],[266,140],[254,151],[190,151],[190,121]]
  ]){
    c.beginPath();
    for(const [i,[x,y]] of path.entries())if(i)c.lineTo(x,y);else c.moveTo(x,y);
    c.stroke();
  }
  c.restore();
}

function lettering(c:Context,text:string,x:number,y:number,size:number,ink:string,outline="") {
  c.font="900 "+size+"px Arial, sans-serif";c.textAlign="center";c.textBaseline="middle";
  if (outline) {c.strokeStyle=outline;c.lineWidth=Math.max(1,size*.066);c.strokeText(text,x,y);}
  c.fillStyle=ink;c.fillText(text,x,y);
}
function warning(c:Context,x:number,y:number,s:number) {
  c.save(); c.translate(x,y); c.scale(s,s);
  c.strokeStyle="#a63020";c.lineWidth=2.8;c.fillStyle="#e0ded3a0";
  c.beginPath();c.moveTo(0,20);c.lineTo(-22,-16);c.lineTo(22,-16);c.closePath();c.fill();c.stroke();
  c.fillStyle="#a83922";
  for (let j=0;j<4;++j)c.fillRect(-11+j*2,-11+j*4,22-j*4,2);
  c.restore();
}

// Civil finish. The doors, cabin lights and exits are separate physical
// borders in the loft, so this layer only carries paint and service marks.
// Original path construction for the red-and-white Fuzhou scheme.
// The knot is drawn at texture resolution for the fin and the winglets.
function fortune(c:Context,x:number,y:number,r:number,reverse=false){
  c.save();c.translate(x,y);c.scale((reverse?-1:1)*r,r);
  c.fillStyle="#fffaf1";c.beginPath();c.arc(0,0,1,0,tau);c.fill();
  c.lineCap="round";c.lineJoin="round";c.lineWidth=.099;c.strokeStyle="#c60c32";
  const curve=(a:number,b:number,p:number[][])=>{
    c.beginPath();c.moveTo(a,b);
    for(const [x1,y1,x2,y2,u,v] of p)c.bezierCurveTo(x1,y1,x2,y2,u,v);
    c.stroke();
  };
  curve(-.23,-.464,[[.31,-.77,.69,-.226,.481,.231],[.275,.659,-.261,.576,-.24,.206],
    [-.235,-.067,.144,-.102,.175,.128],[.217,.302,-.015,.332,-.027,.174]]);
  curve(-.394,-.32,[[-.245,-.478,.107,-.428,.133,-.311],[.166,-.165,-.344,-.255,-.372,.132],
    [-.41,.694,.312,.723,.484,.268]]);
  curve(-.435,.255,[[-.617,.093,-.54,-.178,-.429,-.197],[-.292,-.23,-.19,-.157,-.26,-.091]]);
  curve(-.087,-.524,[[.042,-.547,.187,-.539,.291,-.46],[.45,-.339,.324,-.262,.248,-.274]]);
  c.restore();
}

export function wingletPaint(){return selectable(wingletSheet);}
function wingletSheet(slot:number){
  const ctx=canvas(512,512);
  if(slot)airlinerTail(ctx,slot,true);
  else{
    ctx.fillStyle="#c7092c";ctx.fillRect(0,0,512,512);
    ctx.save();ctx.translate(245,254);ctx.scale(.56,1);ctx.rotate(-Math.PI*.5);
    fortune(ctx,0,0,187);ctx.restore();
  }
  const paint=new T.MeshStandardMaterial({map:texture(ctx),side:T.DoubleSide,roughness:.422,metalness:.153});
  return paint;
}

// Draw on the unrolled nacelle. The circumferential join sits at
// the bottom of the actual cowl. All positions are visual estimates.
export function nacellePaint(front:number,rear:number){
  return selectable(slot=>nacelleSheet(front,rear,slot));
}
function nacelleSheet(front:number,rear:number,slot:number){
  const w=1024,h=2048,c=canvas(w,h);
  const px=(z:number)=>w*(z-front)/(rear-front);
  prime(c);
  c.fillStyle=slot===4?"#b5293a":slot===5?"#162f50":"#e1e5e7";c.fillRect(0,0,w,h);
  if(slot>=4){
    c.fillStyle=slot===4?"#f4ede3":"#d0a259";
    c.fillRect(w*.074,0,18,h);c.fillRect(w*.1,0,6,h);
  }
  for(const z of [-1.386,-.178,.535,1.365]){
    const x=px(z);
    seam(c,x,0,x,h,z===-.178||z===1.365);
    for(let y=12;y<h;y+=16){
      c.fillStyle="#33445368";c.fillRect(x-6,y,1.8,1.8);
    }
  }
  c.fillStyle="#74818c";c.fillRect(w-10,0,10,h);
  for(const sign of [-1,1]){
    const y=(a:number)=>h*(.5+a*sign/tau);
    seam(c,px(-1.384),y(.41),w-12,y(.41));
    seam(c,px(-.178),y(1.77),w-12,y(1.77));
    for(const [z,a,sx,sy] of [[-1.038,1.114,79,58],[-.656,2.485,88,61],[.881,2.25,43,35]]){
      service(c,px(z)-sx*.5,y(a)-sy*.5,sx,sy);
    }
    for(let i=0;i<3;i++){
      const x=px(.733+i*.157);
      c.fillStyle="#53606c";c.fillRect(x,y(2.776),18,6);
      c.fillStyle="#cbd1d4";c.fillRect(x,y(2.776)+4,18,2);
    }
    for(let i=0;i<4;i++){
      const x=px(-1.234+i*.315),yy=y(2.991);
      c.fillStyle="#3a444963";c.fillRect(x-4,yy-3,9,7);
    }
  }
  seam(c,px(-1.382),1,w,1,true);
  return painted(c,.407,.066);
}

function narrowBody(c:Context,type:Sheet,side:number,slot=0){
  const w=c.canvas.width,h=c.canvas.height;
  const red="#c90931",ink="#25303a";
  c.fillStyle="#e5e9ec";c.fillRect(0,0,w,h);
  if(type==="body"&&slot){
    airlinerBody(c,slot);
  }else if(type==="body"){
    for(const s of [-1,1]){
      c.save();c.translate(0,h*(s<0?.25:.75));c.scale(1,s);
      if(s===1){c.translate(w,0);c.scale(-1,1);}
      const x=(u:number)=>s===1?w*(1-u):w*u;
      c.lineWidth=1;
      for(let i=0;i<63;i++){
        const at=x(.062+i*.0149);
        c.strokeStyle=i%5?"#253b4c12":"#253b4c28";
        c.beginPath();c.moveTo(at,-385);c.lineTo(at,385);c.stroke();
      }
      // The aft red panel wraps the barrel. The sweeping white return
      // lines stay registered across the mid-body and tail meshes.
      // Positions in fractions of the painted fuselage length. The
      // forward scroll rises into the first cabin windows. Its lower
      // contour thins as it meets the overwing exits.
      c.fillStyle=red;c.beginPath();c.moveTo(x(.201),58);
      c.bezierCurveTo(x(.262),92,x(.323),-17,x(.495),-23);
      c.bezierCurveTo(x(.603),-31,x(.667),-76,x(.741),-157);
      c.bezierCurveTo(x(.779),-199,x(.814),-315,x(.838),-391);
      c.lineTo(x(1.01),-391);c.lineTo(x(1.01),399);c.lineTo(x(.589),399);
      c.bezierCurveTo(x(.548),196,x(.549),31,x(.475),9);
      c.bezierCurveTo(x(.329),8,x(.265),146,x(.191),117);
      c.bezierCurveTo(x(.151),98,x(.168),-52,x(.184),-56);
      c.bezierCurveTo(x(.184),-84,x(.199),-87,x(.199),-57);
      c.bezierCurveTo(x(.214),-63,x(.219),-15,x(.207),2);
      c.bezierCurveTo(x(.199),-39,x(.181),31,x(.201),58);
      c.closePath();c.fill();
      for(let i=0;i<3;i++){
        c.strokeStyle="#fffaf4";c.lineWidth=7.+i*3.;
        c.beginPath();c.moveTo(x(.498),-6.);
        c.bezierCurveTo(x(.676),-18-i*15,x(.697+i*.029),47+i*8,x(.768+i*.037),398);c.stroke();
      }
      // Constrain the two alphabets independently by the measured advance
      // of the selected font. This also works with the Linux font fallback.
      const title=(text:string,start:number,end:number,font:string)=>{
        c.save();c.font=font;c.textAlign="center";c.textBaseline="middle";c.fillStyle=ink;
        const width=c.measureText(text).width;
        if(!(width>0))throw new Error("Missing airline title font");
        c.translate(x((start+end)/2),-160);c.scale((end-start)*w/width,1);
        c.fillText(text,0,0);c.restore();
      };
      title("FUZHOU AIRLINES",.311,.510,"italic 500 89px Arial, sans-serif");
      title(s===1?"空航州福":"福州航空",.219,.302,'600 79px "Noto Sans SC","Microsoft YaHei","Noto Sans CJK SC",sans-serif');
      c.save();c.translate(x(.194),-160);c.scale(.62,1.);fortune(c,0,0,65);c.restore();
      lettering(c,"B-1348",x(.723),-126,41,ink);
      lettering(c,"737-800",x(.089),36,11,ink);
      for(const u of [.1285,.807]){
        lettering(c,"EXIT",x(u),-147,7,"#822e29");
        c.strokeStyle="#9a3e39";c.lineWidth=1.2;
        c.beginPath();c.moveTo(x(u),-140);c.lineTo(x(u),-134);c.stroke();
      }
      if(s===1)for(const [u,v,b] of [[.215,189,105],[.712,165,97]]){
        c.strokeStyle="#354c62b0";c.lineWidth=1.6;
        c.beginPath();c.roundRect(x(u)-b*.5,v-64,b,128,8);c.stroke();
        c.fillStyle="#364554";c.fillRect(x(u)-9,v-19,18,4);
        c.fillStyle="#a9b1b9";c.fillRect(x(u)-7,v-18,14,2);
      }
      c.restore();
    }
  }else if(type==="fin"){
    if(slot)airlinerTail(c,slot);
    else{
      c.fillStyle=red;c.fillRect(0,0,w,h);
      // Fixed fin and moving rudder share a planar projection in metres.
      c.save();c.translate(w*(17.985-10.94)/9.91,h*(1.-(5.284-1.68)/7.85));
      c.scale(7.85/9.91,1.);fortune(c,0,0,h*.275);c.restore();
    }
    for(let i=1;i<8;i++)seam(c,0,i*h/8,w,i*h/8);
  }else if(type==="wing" || type==="tail"){
    c.fillStyle="#bbc5cc";c.fillRect(0,0,w,h);
    const top=type==="wing";
    // Chord UVs are shared across the moving and stationary pieces.
    c.fillStyle="#818f99";c.fillRect(0,h*.271,w*.924,h*.533);
    c.fillStyle="#d2d6db";c.fillRect(0,h*.878,w,h*.076);
    c.fillStyle="#727e87";c.fillRect(0,h*.955,w,h*.045);
    for(let k=0;k<6;k++){
      const x=w*(.246+k*.094);
      c.fillStyle="#414951";c.fillRect(x,h*.267,w*.091,h*.231);
      c.fillStyle="#a0aab2";c.fillRect(x+2,h*.269,w*.091-4,h*.226);
      c.fillStyle="#718594";c.fillRect(x+7,h*.279,w*.081,h*.021);
    }
    c.strokeStyle="#4454626b";c.lineWidth=1.6;
    for(let k=1;k<28;k++)seam(c,w*k/28,0,w*k/28,h,k%4===0);
    for(const a of [.13,.36,.65,.79,.90])seam(c,0,h*a,w,h*a);
    if(top){
      c.save();c.translate(.655*w,.633*h);c.scale(side,1.85);
      lettering(c,registrations[slot],0,0,34,"#374350");c.restore();
    }
  }
  return painted(c,.413,.061);
}

function surfacePaint(type:Sheet,palette:string[],id:ExteriorId,side=1,marks?:FleetMarks,slot=0) {
  const mig=id==="MiG-29A", shark=id==="F-20";
  const wonsan=mig&&slot===1;
  const schemeForSlot=squadron[id]?.[slot];
  const main=type==="body", fin=type==="fin";
  const w=main ? 3072 : type==="shoulder"?2048:1024,h=main ? 1536 : 1024;
  const r=randomSource(22371+(mig ? 32:0)+type.length*7317+side);
  const c=canvas(w,h);
  prime(c);
  if(id==="B737-800")return narrowBody(c,type,side,slot);
  if(id==="A340-313" && type==="fin"){
    // D-AIGO, modern dark blue. One UV in the fin's local Y-Z plane
    // keeps the disc round on both sides, including the moving rudder.
    c.fillStyle=slot===2?"#075a6a":"#081e41";c.fillRect(0,0,w,h);
    c.save();c.translate(w*(30.42-21)/15.,h*(1.-(7.11-3)/10.));
    c.scale(.909*w/15.,-.909*h/10.);
    if(slot===2){
      c.scale(1,-1);pennant(c,"#fbf4dd","#eaa24b",2.69);c.restore();
      for(let i=1;i<16;i++)seam(c,w*i/16,0,w*i/16,h);
      return painted(c,.389,.047);
    }
    if(slot===1){
      c.fillStyle="#f9bb18";c.beginPath();c.arc(0,0,2.61,0,tau);c.fill();
    }
    c.strokeStyle=c.fillStyle=slot?"#081e41":"#fafbfd";c.lineWidth=.143;
    c.beginPath();c.arc(0,0,2.384,0,tau);c.stroke();
    c.beginPath();c.moveTo(-2.114,.146);c.lineTo(-1.342,.199);c.lineTo(-.824,.024);
    c.lineTo(-.45,.102);c.bezierCurveTo(.11,.57,.63,1.06,1.805,1.106);
    c.lineTo(1.716,1.004);c.bezierCurveTo(.935,.956,.43,.68,.24,.512);
    c.bezierCurveTo(.884,.767,1.278,.854,1.846,.898);c.lineTo(1.737,.777);
    c.bezierCurveTo(1.11,.686,.746,.585,.455,.413);
    c.bezierCurveTo(.974,.578,1.434,.651,1.894,.681);c.lineTo(1.765,.55);
    c.bezierCurveTo(.963,.414,.377,.29,.078,.001);
    c.bezierCurveTo(.581,.107,1.279,.311,1.849,.386);
    c.lineTo(1.508,.134);c.lineTo(.241,-.238);c.lineTo(.588,-.496);
    c.lineTo(-.795,-.173);c.lineTo(-1.412,.062);c.closePath();c.fill();
    c.restore();
    for(let i=1;i<16;i++)seam(c,w*i/16,0,w*i/16,h);
    return painted(c,.389,.047);
  }
  if(id==="A340-313" && type==="body")palette=["#f3f5f7","#edf1f5","#fcfcfc","#e2e6ed","#0c2543","#0c2543"];
  if(schemeForSlot?.bare){
    // Subtle alloy differences at the panel joints below. Reflections
    // come from the J-12's metal finish and current scene illumination.
    c.fillStyle=palette[0];c.fillRect(0,0,w,h);
  }else if(schemeForSlot){
    camouflage(c,palette,main||type==="intake",type.length+.63*slot,schemeForSlot.nation==="ua");
  }else if(id==="F-15C"){
    c.fillStyle=palette[0];c.fillRect(0,0,w,h);
    for(let i=0;i<9;++i){
      const x=w*r(),y=h*r();
      const gradient=c.createRadialGradient(x,y,.06*h,x,y,h*(.18+.21*r()));
      gradient.addColorStop(0,palette[i%2?1:2]);
      gradient.addColorStop(.78,palette[i%2?1:2]+"cd");
      gradient.addColorStop(1,palette[0]+"00");
      c.fillStyle=gradient;c.fillRect(0,0,w,h);
    }
    if(type==="body"||type==="intake"){
      const shade=c.createLinearGradient(0,0,0,h);
      for(const f of [0,.15,.29,.71,.85,1])shade.addColorStop(f,palette[3]+(f>=.29&&f<=.71?"00":"ff"));
      c.fillStyle=shade;c.fillRect(0,0,w,h);
    }
  }else if(wonsan&&type==="intake"){
    c.fillStyle=palette[3];c.fillRect(0,0,w,h);
    c.fillStyle="#6b9099";c.fillRect(0,.477*h,w,.046*h);
  }else if(id==="J-7G"){
    c.fillStyle="#c7cdd0";c.fillRect(0,0,w,h);
    const wash=c.createLinearGradient(0,0,0,h);
    wash.addColorStop(0,"#8692983e");wash.addColorStop(.47,"#e1e4e442");wash.addColorStop(1,"#89969d30");
    c.fillStyle=wash;c.fillRect(0,0,w,h);
  }else scheme(c,palette,r,type);
  // UV x points aft on the fuselage; transverse surfaces have span as U.
  const cols=main ? 27 : type==="shoulder"?21:fin ? 7 : 11, rows=main ? 14 : 9;
  for(let i=0;i<cols;++i) {
    const x=Math.round(w*i/cols), dx=Math.round(w*(i+1)/cols)-x;
    seam(c,x,0,x,h);
    for(let j=0;j<rows;++j) {
      const y=Math.round(h*j/rows),dy=Math.round(h*(j+1)/rows)-y;
      if(schemeForSlot?.bare){
        const grade=(i*11+j*7+i*j)%13;
        if(grade<4){c.fillStyle=palette[1+grade%2]+"87";c.fillRect(x+1,y+1,dx-1,dy-1);}
      }
      c.fillStyle=r()<.5 ? "#16232d05" : "#f9f8e805";
      c.fillRect(x,y,dx,dy);
      if(j%3===0 || r()<.43) seam(c,x,y,x+dx,y);
      if(r()<.32) service(c,x+11,y+11,dx*(.26+r()*.47),dy*(.21+r()*.39));
      if(r()<.27) {
        c.fillStyle="#1d2e3d86";c.fillRect(x+6,y+dy-9,33,2);c.fillRect(x+6,y+dy-14,19,2);
        c.fillRect(x+6,y+dy-19,23,2);
      }
    }
  }
  if (main) {
    // Project the real model stations onto the UV chart once. Paint, the
    // metal/roughness layer and relief agree without raised cable-like hoops.
    const laps:Partial<Record<ExteriorId,number[]>>={
      "J-7G":[-6.386,-6.05,-4.45,-2.45,-.80,2.20,4.35,5.72,5.765],
      "F-5A":[-7.734,-6.57,-5.367,-4.185,-1.82,2.68,5.318,5.579],
      "F-20":[-8.18,-6.43,-4.784,-2.27,.05,2.24,3.413,4.99,5.318]
    };
    const stations=laps[id];
    if(stations){
      const distance=stations.at(-1)!-stations[0];
      for(const z of stations.slice(1,-1)){
        const x=w*(z-stations[0])/distance;
        seam(c,x,0,x,h,true);
        for(const v of [.204,.326,.672,.794]){
          const cx=x-9,cy=h*v;
          c.strokeStyle="#39424c75";c.lineWidth=1.2;
          c.beginPath();c.arc(cx,cy,3.6,0,tau);c.stroke();
          c.fillStyle="#21354466";c.fillRect(cx-2,cy-.6,4,1.2);
        }
      }
    }
    for(const s of [-1,1]) {
      c.save();c.translate(0,h*(s<0?.25:.75));c.scale(1,s);
      // The right side is mirrored in longitudinal UV space.
      if(s===1) {c.translate(w,0);c.scale(-1,1);}
      const x=(f:number)=> w*(s===1?1-f:f);
      c.save(); c.translate(x(id==="J-12"?.107:mig?.23:shark?.206:.228),shark?72:0);c.scale(.75,1);
      if(marks?.liner){
        c.restore();
        const L=marks.liner;
        const px=(z:number)=>x((z-L.limits[0])/(L.limits[1]-L.limits[0]));
        const py=(z:number,y:number)=>{
          let j=0;
          while(j<L.profile.length-2&&L.profile[j+1][0]<z)++j;
          const a=L.profile[j],b=L.profile[j+1],u=Math.min(1,Math.max(0,(z-a[0])/(b[0]-a[0])));
          const cy=a[1]+(b[1]-a[1])*u,ry=a[2]+(b[2]-a[2])*u;
          return h*(Math.acos(Math.min(1,Math.max(-1,(y-cy)/ry)))/(2*Math.PI)-.25);
        };
        const [b0,b1,by0,by1]=L.band;
        if(id==="A340-313"){
          if(slot){
            c.fillStyle=slot===1?"#abb3bc":"#075a6a";
            c.fillRect(0,65,w,h*.25-65);
            if(slot===2){c.fillStyle="#eaa24b";c.fillRect(0,44,w,13);}
          }
          c.fillStyle=slot===2?"#075a6a":"#081e41";c.beginPath();
          c.moveTo(px(21.61),-h*.251);
          c.bezierCurveTo(px(23.11),-193,px(25.98),-17,px(27.77),h*.251);
          c.lineTo(px(L.limits[1]+1),h*.251);c.lineTo(px(L.limits[1]+1),-h*.251);c.closePath();c.fill();
          c.save();c.translate(px(17.42),py(17.42,.34));
          c.fillStyle="#13243c";c.font="bold 23px Arial, sans-serif";c.textAlign="center";c.fillText(slot===2?"OC-343":"D-AIGO",0,0);c.restore();
          if(slot!==2)for(let k=0;k<3;k++){
            c.fillStyle=["#1c1e22","#de2329","#ffcb11"][k];
            c.fillRect(px(16.20)-13,py(16.20,.42)-9+k*6,26,6);
          }
          c.save();c.translate(px(-25.33),py(-25.33,.52));c.fillStyle="#1f2940";c.font="bold 10px Arial, sans-serif";
          c.textAlign="center";c.fillText("Airbus A340-300",0,0);c.restore();
        }else{
        c.fillStyle=palette[4];c.beginPath();
        for(let i=0;i<=32;++i){const z=b0+(b1-b0)*i/32;if(i)c.lineTo(px(z),py(z,by0));else c.moveTo(px(z),py(z,by0));}
        for(let i=32;i>=0;--i){const z=b0+(b1-b0)*i/32;c.lineTo(px(z),py(z,by1));}
        c.closePath();c.fill();
        }
        c.strokeStyle="#516273";c.lineWidth=1.8;
        for(const [z0,z1,y0,y1] of L.doors){
          c.beginPath();c.moveTo(px(z0),py(z0,y0));c.lineTo(px(z1),py(z1,y0));
          c.lineTo(px(z1),py(z1,y1));c.lineTo(px(z0),py(z0,y1));c.closePath();c.stroke();
        }
        for(const [z0,z1,count,y0,y1] of L.windows){
          const zc=(z0+z1)/2,ww=Math.abs(px(z1)-px(z0))/Math.max(1,count-1)*.4;
          const hh=Math.abs(py(zc,y1)-py(zc,y0));
          for(let k=0;k<count;++k){
            const z=z0+(z1-z0)*(count>1?k/(count-1):.5);
            c.fillStyle="#162838";c.beginPath();
            c.roundRect(px(z)-ww/2,py(z,(y0+y1)/2)-hh/2,ww,hh,Math.min(ww,hh)*.3);c.fill();
            c.strokeStyle="#c4ced6";c.lineWidth=1.5;c.stroke();
          }
        }
        const [tz,ty,ts]=L.title;
        c.save();c.translate(px(tz),py(tz,ty));
        if(id==="A340-313"){
          c.font='bold 74px Arial, sans-serif';c.textAlign="center";c.textBaseline="middle";
          const name=slot===2?"Oceanic":marks.body;
          c.scale(Math.abs(px(-22.35)-px(-13.45))/c.measureText(name).width,1.);
          c.fillStyle=slot===2?"#085567":"#071c3a";c.fillText(name,0,0);
        }else lettering(c,marks.body,0,0,ts,palette[4]);
        c.restore();
        c.restore();
        continue;
      }
      if(schemeForSlot){
        c.restore();
        const {nation,code}=schemeForSlot;
        if(schemeForSlot.bare){
          for(const f of [.388,.46,.524])service(c,x(f),36,95,76);
          c.restore();continue;
        }
        if(!mig){
          if(nation==="cn"){
            c.save();c.translate(x(id==="J-12"?.125:.139),6);c.scale(.69,1);
            lettering(c,code,0,0,116,palette[4],"#f5ebd5");c.restore();
          }else if(id==="F-5A"){
            lettering(c,code,x(.215),13,85,palette[5],"#e9e9de");
          }
          const station=id==="F-15C"?.29:shark?.339:.765;
          c.save();c.translate(x(station),0);c.scale(-s*.83,1.32);
          if(id!=="J-7G")insignia(c,nation,0,0,nation==="cn"?75:68,nation==="us");
          c.restore();
        }
        warning(c,x(mig?.216:.273),-52,.86);
        for(const f of [.369,.441,.562,.732])service(c,x(f),77,49,35);
        c.restore();continue;
      }
      if(id==="J-7G"){
        c.restore();
        c.save();c.translate(x(.133),9);c.scale(.74,1.);
        lettering(c,"50586",0,0,144,"#b0372a","#f4eeea");c.restore();
        warning(c,x(.272),-57,.87);
        for(const f of [.367,.407,.574,.73,.753])service(c,x(f),83,56,35);
        c.strokeStyle="#4c5969aa";c.lineWidth=2.3;
        c.strokeRect(x(.061)-12,-23,20,54);
        c.restore();continue;
      }
      if(id==="J-12"){
        if(marks?.body==="145")nanchangNumber(c,palette[4]);
        else lettering(c,marks?.body??"145",0,-14,180,palette[4]);
        c.restore();starBar(c,x(.759),0,112);
        for(const f of [.388,.46,.524])service(c,x(f),36,95,76);
        c.restore();continue;
      }
      if(wonsan){
        // The red presentation plate visible below the canopy in the
        // Wonsan photographs. Its small lettering is not legible.
        c.fillStyle="#a5221d";c.fillRect(-49,-129,112,152);
        c.fillStyle="#e1cec1";
        for(const y of [-101,-66,-31])for(let i=0;i<6;i++)c.fillRect(-33+i*14,y,8,4);
        c.restore();c.restore();continue;
      }
      if(mig) mark(c,0,0,81,palette[5]);
      else if(shark){
        c.transform(1,0,-.20,1.52,0,-34);
        lettering(c,"F-20 Tigershark",0,0,51,"#f4f7f7","#4e5559");
      }
      else if(id==="F-5A")lettering(c,"A  15",0,0,87,"#142632","#e7e8e6");
      else lettering(c,marks?.body??"05",0,0,marks?.size??129,"#192d40","#e8eee8");
      c.restore();
      warning(c,x(.273),-43,.96);
      c.fillStyle="#faca3a";
      c.fillRect(x(.325)-42,2,86,13);
      lettering(c,"RESCUE",x(.325),9,11,"#2f352f");
      lettering(c,"NO STEP",x(.325),34,12,palette[5]);
      for(let i=0;i<3;++i) service(c,x(.37)+i*36,43,31,32);
      c.strokeStyle=palette[4];c.lineWidth=3;c.strokeRect(x(.151)-32,-26,64,52);
      c.fillStyle=palette[5];c.fillRect(x(.152)-15,-12,29,5);
      for(let k=0;k<17;++k){
        c.fillStyle="#14242d9a";c.fillRect(x(.411)+4*k,-90,2.1,38);
      }
      c.restore();
    }
    c.fillStyle="#3d434c55";c.fillRect(w*.94,0,w*.06,h);
    if(shark&&!schemeForSlot) for(const s of [-1,1]){
      c.save();c.translate(w*.912,h*(s<0?.25:.75));c.scale(-s*.943,s*1.61);
      lettering(c,"82-0062",0,-5,39,"#19232b");
      c.fillStyle="#202c31";c.fillRect(-95,-24,4,38);c.restore();
    }
  } else if(schemeForSlot&&type==="fin"){
    finMarks(c,id,schemeForSlot);
  } else if(wonsan&&type==="fin"){
    c.fillStyle=palette[5];c.fillRect(.889*w,0,.111*w,h);
    seam(c,.889*w,0,.889*w,h,true);
  } else if(type==="fin"&&id==="J-7G"){
    c.save();c.translate(.625*w,h*.5);c.rotate(-Math.PI*.5);c.scale(.575,-1.);
    starBar(c,0,0,103);c.restore();
    seam(c,.272*w,h*.49,.825*w,h*.30,true);
    c.fillStyle="#54795d";c.fillRect(.966*w,0,.034*w,h);
  } else if(type==="fin"&&id==="J-12"){
    seam(c,0,h*.351,w*.79,h*.47,true);
    c.fillStyle="#354c40";c.fillRect(.945*w,0,.055*w,h);
  } else if(type==="fin"&&id==="F-15C"){
    c.fillStyle=palette[5];c.fillRect(.959*w,0,.041*w,h);
    c.fillStyle="#a2b8c7";c.fillRect(.954*w,0,.005*w,h);
    c.save();c.translate(.615*w,h*.5);c.rotate(-Math.PI*.5);c.scale(.959,-1);
    lettering(c,"AC",0,0,132,"#1d2938");
    lettering(c,"124",32,151,91,"#24303c");
    lettering(c,"AF",-82,124,31,"#27313e");
    lettering(c,"85",-82,159,31,"#27313e");
    c.strokeStyle="#1b2534ab";c.lineWidth=2;
    c.beginPath();c.moveTo(-71,71);c.lineTo(105,71);c.stroke();
    c.restore();
    c.save();c.translate(.813*w,.46*h);c.scale(.59,.52);
    c.rotate(-Math.PI*.5);mark(c,0,0,113,palette[4]);c.restore();
  } else if (type==="fin") {
    // A swept identification band and original unit insignia.
    c.fillStyle=palette[5];c.fillRect(.94*w,0,.06*w,h);
    if(!shark) {
      c.fillStyle=palette[4];c.fillRect(.88*w,0,.034*w,h);
      c.fillStyle="#e9eded";c.fillRect(.92*w,0,.012*w,h);
    }
    c.save();c.translate(.672*w,.5*h);c.rotate(-Math.PI*.5);
    c.scale(.78,-1);if(!shark&&id!=="F-15C"&&!marks?.liner)mark(c,0,0,179,palette[5]);c.restore();
    const airliner=!!marks?.liner;
    c.save();c.translate(w*(airliner?.430:.469),h*(airliner?.284:.5));c.rotate(-Math.PI*.5);c.scale(airliner?.64:.82,-1);
    const ink=shark?"#e5eaea":palette[5];
    if(shark)c.transform(1,0,-.18,1.,0,-16);
    lettering(c,mig?"217":shark?"F-20":id==="F-5A"?"015":marks?.fin??"085",0,0,shark?151:88,ink);
    if(shark){
      c.fillStyle="#3f474b";c.fillRect(-47,-239,73,27);
      c.fillStyle="#ae3332";c.fillRect(-42,-235,63,19);
    }
    const sub=id==="F-5A"?"F-5A":marks?.sub??"AC   /   07";
    if(!shark&&sub)lettering(c,sub,0,68,28,ink);c.restore();
    seam(c,0,h*.24,w*.7,h*.24,true);
  } else if(type==="wing" || type==="tail") {
    c.fillStyle=palette[0];c.fillRect(w*.966,0,w*.034,h);
    c.fillStyle=palette[5];c.fillRect(w*.957,0,.002*w,h);
    if(type==="wing"&&schemeForSlot){
      if(!schemeForSlot.bare)wingMark(c,id,schemeForSlot.nation,side,false);
    }else if(type==="wing"&&id==="J-7G"){
      c.save();c.translate(w*.703,h*(.5+1.234/6));c.scale(side,.694);
      starBar(c,0,0,73);c.restore();
    }else if(type==="wing"&&id==="J-12"){
      c.save();c.translate(w*.757,h*(.5+1.085/5.2));c.scale(side,3.596/5.2);
      starBar(c,0,0,82);c.restore();
    }else if(type==="wing"){
      c.save();c.translate(w*.665,h*(mig?.624:.689));c.scale(side,mig?.943:.717);
      if(!shark && !wonsan && !marks?.liner)mark(c,0,0,146,palette[5]);
      c.restore();
      c.strokeStyle="#38484eb8";c.lineWidth=3;c.strokeRect(.22*w,.308*h,.254*w,.42*h);
      if(!wonsan)for(let k=0;k<5;++k) {
        const u=.4+k*.132;
        c.save(); c.translate(u*w,.261*h);c.scale(side,1.42);
        lettering(c,"NO STEP",0,0,10,palette[5]);c.restore();
      }
    }
    for (const amount of [.2,.78,.88]) seam(c,0,h*amount,w,h*amount,true);
  } else if(type==="intake") {
    c.fillStyle=palette[5];
    c.fillRect(w*.006,0,3,h);
    if(mig) for (const s of [-1,1]) {
      c.save();c.translate(w*.224,h*(s<0?.25:.75));c.scale(-s*.536,s*.811);
      if(schemeForSlot){
        const {nation,code}=schemeForSlot;
        if(nation==="de"){
          lettering(c,"29",-103,0,92,palette[5]);insignia(c,"de",0,0,31);
          lettering(c,"10",103,0,92,palette[5]);
        }else{
          const ink=nation==="ua"?"#295b93":nation==="us"?palette[5]:"#b62c28";
          lettering(c,code,0,0,nation==="cn"?76:131,ink,"#e6e8e4");
        }
      }else if(wonsan)lettering(c,"555",0,0,124,"#b1221b");
      else lettering(c,"08",0,0,146,"#283f63","#c6d3d6");
      c.restore();
      if(schemeForSlot&&["us","cn"].includes(schemeForSlot.nation)){
        c.save();c.translate(w*.819,h*(s<0?.25:.75));c.scale(-s*.515,s);
        insignia(c,schemeForSlot.nation,0,0,61,schemeForSlot.nation==="us");c.restore();
      }
      if(wonsan){
        c.save();c.translate(w*.863,h*(s<0?.25:.75));c.scale(-s*.515,s);
        for(const [r,ink] of [[49,"#184467"],[44,"#e9e4cf"],[39,"#ad231f"],[36,"#e9e4cf"]] as const){
          c.fillStyle=ink;c.beginPath();c.arc(0,0,r,0,tau);c.fill();
        }
        c.fillStyle="#ad231f";c.beginPath();
        for(let i=0;i<10;i++){
          const a=-Math.PI*.5+i*Math.PI*.2,rad=i%2?13.6:34.;
          c.lineTo(rad*Math.cos(a),rad*Math.sin(a));
        }
        c.closePath();c.fill();c.restore();
      }
    }
    for (let i=0;i<12;++i){
      c.fillStyle="#202a35b4";c.fillRect(w*.56+i*10,h*.28,5,h*.09);
      c.fillRect(w*.56+i*10,h*.63,5,h*.09);
    }
  }
  wear(c,r);
  let belly:Context|undefined;
  if((type==="wing"||type==="shoulder")&&!marks?.liner) {
    // The mirrored upper stencil and walkway must not bleed through the
    // wing. Use a separate lower chart for wet bays and inspection plates.
    belly=canvas(w,h);prime(belly);
    belly.fillStyle=palette[3];belly.fillRect(0,0,w,h);
    for(let j=0;j<10;j++){
      const x=w*(.063+j*.098);
      seam(belly,x,0,x,h);
      if(j<8)for(let k=0;k<3;k++){
        const y=(.36+.16*k)*h;
        const d=19+8*r();
        service(belly,x+18,y,d*1.46,d);
      }
    }
    for(let j=1;j<8;j++)seam(belly,0,j*h/8,w,j*h/8);
    if(type==="wing"&&schemeForSlot){
      if(!schemeForSlot.bare)wingMark(belly,id,schemeForSlot.nation,side,true);
    }else if(type==="wing"&&!wonsan&&(mig||id==="F-5A")) {
      belly.save();belly.translate(w*.716,h*(mig?.67:.702));
      belly.scale(-side,.946);mark(belly,0,0,128,palette[5]);belly.restore();
    }
    if(!schemeForSlot&&(id==="J-7G"||id==="J-12")) {
      belly.save();belly.translate(w*.71,h*.732);belly.scale(1,.694);
      starBar(belly,0,0,72);belly.restore();
    }
    wear(belly,r);
  }
  return painted(c,shark?.425:mig?.551:.499,.074,belly);
}

function wingMark(c:Context,id:string,nation:Parameters<typeof insignia>[1],side:number,bottom:boolean){
  if(nation==="us"&&side!==(bottom?1:-1))return;
  const mig=id==="MiG-29A",chinese=id==="J-12"||id==="J-7G";
  c.save();c.translate(c.canvas.width*(chinese?.724:mig?.622:.664),c.canvas.height*(mig?.668:chinese?.71:.683));
  c.scale(side,mig?.943:.702);insignia(c,nation,0,0,nation==="cn"?76:89,nation==="us");c.restore();
}

function gearCover(base:string,nose:boolean,polished:boolean,serial="",id=""){
  const w=nose?160:320,h=nose?640:416;
  const c=canvas(w,h);
  prime(c);
  const random=randomSource(nose?733:901);
  c.fillStyle=base;
  c.fillRect(0,0,w,h);
  c.strokeStyle="#14243484";c.lineWidth=2.4;
  c.beginPath();c.roundRect(1,1,w-2,h-2,6);c.stroke();
  c.strokeStyle="#e8eef382";c.lineWidth=.9;
  c.beginPath();c.roundRect(3,3,w-6,h-6,5);c.stroke();
  for(const s of [-1,1]){
    const x=s<0?8:w-8;
    for(let j=12;j<h-6;j+=18){
      c.fillStyle="#0e1c294f";c.fillRect(x-1,j-1,2,2);
      c.fillStyle="#eef4f890";c.fillRect(x-1,j+1,2,1);
    }
  }
  // Inspection covers and fastener lines are a visual fit. Preserve
  // the uninterrupted outer skins on the compact Chengdu door leaves.
  const ports=id==="J-7G"?[]:id==="J-12"?(nose?[.7]:[.39]):id==="F-20"?(nose?[.2,.63]:[.34]):[.18,.79];
  for(const z of ports){
    const w0=id==="J-12"?w*.14:w*.24;
    service(c,(w-w0)*.5,z*h,w0,id==="F-20"?16:24);
    for(const x of [.16,.84]){
      c.strokeStyle="#23314487";c.lineWidth=1.3;
      c.beginPath();c.arc(w*x,z*h+10,3.8,0,Math.PI*2);c.stroke();
      c.fillStyle="#24364194";c.fillRect(w*x-2,z*h+9.5,4,1);
    }
  }
  if(id==="F-20")seam(c,5,h*.28,w-5,h*.28);
  else if(id==="J-12")seam(c,w*.18,7,w*.18,h-7);
  else if(id!=="J-7G")seam(c,5,h*.67,w-5,h*.67);
  if(nose&&serial){
    c.save();c.translate(w*.5,h*.481);c.rotate(-Math.PI*.5);c.scale(.875,1.);
    lettering(c,serial,0,0,74,"#233342");c.restore();
  }
  if(!nose&&id!=="J-7G")service(c,w*.66,h*.45,64,45);
  wear(c,random);
  return painted(c,polished?.434:.532,polished?.125:.086);
}

export class Paints<I extends ExteriorId=AircraftId> {
  readonly body: T.MeshStandardMaterial;
  readonly intake:T.MeshStandardMaterial;
  readonly shoulder:T.MeshStandardMaterial;
  readonly tail:T.MeshStandardMaterial;
  readonly fins:T.MeshStandardMaterial[];
  readonly wings:T.MeshStandardMaterial[];
  readonly plain:T.MeshStandardMaterial;
  readonly stripe:T.MeshStandardMaterial;
  readonly belly:T.MeshStandardMaterial;
  readonly covers:T.MeshStandardMaterial[];
  readonly radome:T.MeshStandardMaterial;
  readonly black=color("#14191e",.74,.22);
  readonly rubber=color("#202326",.96,.03);
  readonly steel=color("#6c747a",.32,.79);
  readonly chrome=color("#c4d1d9",.18,.86);
  readonly darkMetal=color("#414447",.44,.69);
  readonly heat=color("#716454",.42,.73);
  readonly cavity=color("#080b10",.95,.06);
  readonly frame=color("#3c4648",.47,.43);
  readonly strut=color("#c3c5b9",.61,.35);
  readonly seat=color("#4c5744",.9,.025);
  readonly harness=color("#877953",.91,.1);
  readonly yellow=color("#f1bd35",.5,.2);
  readonly red=color("#bb3b29");
  readonly port=unlit("#ff3b2f");
  readonly starboard=unlit("#10ff91");
  readonly light=unlit("#fff6c8");
  readonly glass=new T.MeshStandardMaterial({color:"#426570",transparent:true,opacity:.56,
    metalness:.61,roughness:.08,envMapIntensity:1.47,side:T.FrontSide,depthWrite:false});
  readonly shine=new T.MeshBasicMaterial({color:"#b2e0ea",transparent:true,opacity:.16,
    depthWrite:false,side:T.DoubleSide});
  constructor(readonly id:I,style:Livery="strait",marks?:FleetMarks){
    const mig=id==="MiG-29A";
    const p=style==="strait" ? swatches[marks?.swatch??(mig?"fulcrum":id==="F-20"?"shark":id==="F-5A"?"freedom":id==="J-7G"?"chengdu":id==="B737-800"?"liner":"tiger")] : swatches[style==="tiger"?"desert":"aluminum"];
    const palette=(slot:number)=>mig&&slot===1?swatches.wonsan:squadron[id]?.[slot]?.paints??p;
    const draw=(type:Sheet,side=1)=>selectable(slot=>surfacePaint(type,palette(slot),id,side,marks,slot));
    this.body=draw("body");
    this.intake=draw("intake");
    this.shoulder=mig?draw("shoulder"):this.body;
    this.tail=draw("tail");
    this.fins=[-1,1].map(s=>draw("fin",s));
    this.wings=[-1,1].map(s=>draw("wing",s));
    if(id==="F-5A"||id==="F-15C"||id==="J-12")for(const sheet of [this.body,this.intake,...this.wings,...this.fins,this.tail]){
      sheet.roughness=id==="F-15C"?.507:id==="J-12"?.416:.439;
      sheet.metalness=id==="F-15C"?.069:id==="J-12"?.562:.135;
    }
    this.plain=color(p[0]);
    if(id==="J-12"){this.plain.roughness=.422;this.plain.metalness=.553;}
    this.stripe=color(p[4]);
    this.belly=color(p[3]);
    if(squadron[id]){
      solidPaint(this.plain,slot=>palette(slot)[id==="J-12"&&slot===1?1:0]);
      solidPaint(this.belly,slot=>palette(slot)[3]);
      solidPaint(this.stripe,slot=>palette(slot)[4]);
    }
    this.covers=(id==="MiG-29A"||id==="J-7G"||id==="J-12"||id==="F-20"||id==="F-5A"||id==="F-15C"||id==="B737-800")?
      [true,false].map(nose=>selectable(slot=>gearCover(palette(slot)[3],nose,id==="F-5A",
        id==="B737-800"?registrations[slot].slice(slot?-3:-4):"",id))):[this.belly,this.belly];
    this.radome=color(mig ? "#5d5e64" : id==="F-20"?"#a1a6aa":id==="F-15C"?"#667888":id==="J-7G"?"#32623a":"#30393f",.516,.24);
  }
}
