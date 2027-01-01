// SPDX-License-Identifier: GPL-3.0-or-later
// Sukhoi Su-15TM, silver/red 16 at Kyiv. Paint, rivets, fasteners,
// placards and changing metal grain are drawn in the model's own UVs.
import {selectable} from "./finish";
import * as T from "three";
import {canvas,clamp,color,lerp,randomSource,station,tau,texture,type Station} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import {LinerMaterials} from "./liner_parts";
import shell from "../../data/shells/Su-15TM.json";
import fleet from "../../data/fleet.json";

type Sheet=CanvasRenderingContext2D;
type Range=[number,number];
export const hullUV:Range=[shell.barrel[0][0],shell.barrel.at(-1)![0]];
export const intakeUV:Range=[shell.inlet[0][0],shell.inlet.at(-1)![0]];
export const finUV:Range=[5.336,7.6];
export const wingDepth=7.635;
const alloy="#c4c6c3",green="#17614e",ink="#282e31",cherry="#b02b2d";

function base(w:number,h:number,seed:number){
  const c=canvas(w,h);
  c.fillStyle=alloy;c.fillRect(0,0,w,h);prime(c);
  const rand=randomSource(seed);
  for(let j=0;j<2200;j++){
    c.fillStyle=j%2?"#e2e9ed09":"#6b767b08";
    c.fillRect(w*rand(),h*rand(),w*.084*rand()+6,rand()*2+.32);
  }
  c.textAlign="center";c.textBaseline="middle";
  return c;
}
function seam(c:Sheet,x:number,y:number,a:number,b:number,strong=false){
  const d=Math.hypot(a-x,b-y);
  if(d<1)return;
  c.strokeStyle=strong?"#1a252a91":"#19293152";
  c.beginPath();c.moveTo(x,y);c.lineTo(a,b);c.lineWidth=strong?1.4:.94;c.stroke();
  c.beginPath();c.moveTo(x+1,y+1);c.lineTo(a+1,b+1);c.lineWidth=.95;c.strokeStyle="#fffce784";c.stroke();
  joint(c,x,y,a-x,b-y,strong);
  const n=Math.floor(d/12.71);
  c.fillStyle="#2a374356";
  for(let i=1;i<n;i++)c.fillRect(lerp(x,a,i/n)-3.*(b-y)/d,lerp(y,b,i/n)+3.*(a-x)/d,1.74,1.74);
}
function opening(c:Sheet,x:number,y:number,w:number,h:number,dark=false){
  c.fillStyle=dark?"#34455725":"#ecffff14";
  c.strokeStyle=dark?"#132732ae":"#34404775";c.lineWidth=dark?1.65:1.24;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(w*.19,h*.19,8));c.fill();c.stroke();hatch(c,x,y,w,h);
  for(const a of [x+4,x+w-4])for(const b of [y+4,y+h-4]){
    c.fillStyle="#485054d8";c.beginPath();c.arc(a,b,1.49,0,tau);c.fill();
  }
}
function round(c:Sheet,x:number,y:number,r:number){
  c.strokeStyle="#1e333b8b";c.fillStyle="#f6e9e946";c.lineWidth=1.11;
  c.beginPath();c.arc(x,y,r,0,tau);c.fill();c.stroke();
  for(let i=0;i<8;i++){
    c.fillStyle="#39464e98";c.fillRect(x+r*.78*Math.cos(i*tau/8),y+r*.78*Math.sin(i*tau/8),1.8,1.8);
  }
}
function tag(c:Sheet,msg:string,size:number,x:number,y:number,w:number,col=ink){
  c.font="bold "+size+"px Arial, sans-serif";c.fillStyle=col;c.fillText(msg,x,y,w);
}
function star(c:Sheet,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.fillStyle=cherry;c.beginPath();
  for(let i=0;i<10;i++){
    const a=(i/10-.25)*tau,k=r*(i%2?.382:1.);
    c.lineTo(k*Math.cos(a),k*Math.sin(a));
  }
  c.closePath();c.strokeStyle="#982128";c.lineWidth=.066*r;c.stroke();
  c.strokeStyle="#eee2bd";c.lineWidth=.035*r;c.stroke();c.fill();c.restore();
}

function defence(c:Sheet,slot:number,band:number,width:number){
  const {width:w,height:h}=c.canvas;
  if(slot===1){c.fillStyle="#8298aac7";c.fillRect(0,0,w,h);}
  if(slot===2&&width){
    c.fillStyle="#d95726";c.fillRect(w*band,0,w*width,h);
    c.fillStyle="#fbf2e6";c.fillRect(w*(band-.018),0,w*.01,h);
  }
}

function fuselage(slot:number){
  const w=6144,h=2048,c=base(w,h,1516);
  defence(c,slot,.794,.049);
  const px=w/(hullUV[1]-hullUV[0]),x=(z:number)=>(z-hullUV[0])*px;
  const at=(z:number,e:number,s:number)=>{
    const [, ,lo,hi,,q]=station(shell.barrel as Station[],z);
    const f=clamp((2*e-lo-hi)/(hi-lo),-1,1);
    return h*(.5+s*Math.acos(Math.sign(f)*Math.pow(Math.abs(f),1/q))/tau);
  };
  c.fillStyle=green;c.fillRect(0,0,x(-8.282),h);
  c.fillStyle="#86908b";c.fillRect(x(-8.28),0,6,h);
  const cuts=[-8.281,-8.015,-7.396,-6.845,-6.388,-5.875,-5.28,-4.782,-4.219,-3.88,-3.231,-2.91,
    -2.185,-1.724,-1.26,-.82,-.542,.108,.76,1.228,1.76,2.435,2.959,3.745,4.119,4.79,5.16,5.925,6.148,6.54,6.84,7.084];
  for(const [j,z] of cuts.entries()){
    if(j>0&&j%3===2){
      c.fillStyle=j%2?"#4265700f":"#e7ebe71f";c.fillRect(x(cuts[j-1]),0,x(z)-x(cuts[j-1]),h);
    }
    seam(c,x(z),0,x(z),h,j<2||shell.seams.includes(z)||z>6.);
  }
  for(let j=0;j<16;j++)seam(c,x(-8.246),j*h/16,x(7.079),j*h/16,j===0);
  for(const s of [-1,1]){
    const wash=(a:number,b:number,top:(z:number)=>number,low:(z:number)=>number,paint:string)=>{
      c.fillStyle=paint;c.beginPath();
      for(let k=0;k<=76;k++){const z=lerp(a,b,k/76);c.lineTo(x(z),at(z,top(z),s));}
      for(let k=76;k>=0;k--){const z=lerp(a,b,k/76);c.lineTo(x(z),at(z,low(z),s));}
      c.closePath();c.fill();
    };
    // Flat, dark anti-glare strip forward of the windscreen.
    wash(-8.002,-4.195,()=>2.,z=>.462+.114*clamp((z+8.)/1.84)+.042*clamp((z+6.)/1.85),"#303a3d");
    wash(5.995,7.085,()=>2.,()=>-2.,"#5f665f44");
    wash(6.542,7.085,()=>2.,()=>-2.,"#4c48435e");
    for(const [z,e,l,t] of [[-7.886,.152,.426,.41],[-7.307,.16,.531,.47],[-7.859,-.303,.481,.262],
      [-7.298,-.277,.524,.247],[-6.462,-.367,.283,.151],[-5.519,-.122,.23,.371],[-4.061,.186,.29,.173],
      [-2.825,.41,.209,.174],[-2.14,.414,.318,.186],[-1.153,.415,.146,.195],[-.408,.393,.414,.211],
      [1.333,.372,.318,.19],[2.513,.396,.341,.146],[3.812,.265,.233,.155],[4.164,.44,.304,.182],
      [5.367,.238,.208,.159],[5.376,-.253,.262,.193],[5.725,-.124,.225,.191]]){
      const y=at(z,e,s);
      opening(c,x(z),y-t*px*.49,px*l,t*px*.98,z< -6.81);
    }
    for(const z of [-7.945,-6.327,-4.207,-2.564,-1.819,-.43,.619,1.487,2.289,3.26,5.869]){
      round(c,x(z),at(z,-.491,s),18);
      if(z>-.93)round(c,x(z),at(z,.522,s),23);
    }
    for(let k=0;k<6;k++)opening(c,x(2.284+.295*k),at(2.24,-.267,s)-19,57,38);
    const stencil=(z:number,e:number,msg:string,paint=ink)=>{
      c.save();c.translate(x(z),at(z,e,s));c.scale(-s,s);
      tag(c,msg,11,0,0,132,paint);c.restore();
    };
    stencil(-6.596,.363,"ОТКРЫТЬ",cherry);
    stencil(-7.672,-.052,"ОСТОРОЖНО");
    stencil(-2.486,-.181,"АНТИФРИЗ");
    stencil(3.026,.475,"ТЕХНИЧЕСКИЙ ЛЮК");
    stencil(5.716,.281,"НЕ СТАНОВИТЬСЯ",cherry);
    for(let j=0;j<10;j++){
      const z=lerp(-7.74,4.,j/9);
      c.fillStyle="#59646b62";c.fillRect(x(z),at(z,-.542,s),22,4);
    }
  }
  return painted(c,.402,.452);
}

function cheek(s:number,slot:number){
  const c=base(1536,2048,3961);
  defence(c,slot,0,0);
  const x=(z:number)=>(z-intakeUV[0])*1536/(intakeUV[1]-intakeUV[0]);
  const y=1071;
  for(const z of [-4.919,-4.748,-4.251,-3.872,-3.346,-2.893,-2.386])
    seam(c,x(z),0,x(z),2048,z===-4.919);
  for(const v of [395,688,1453,1801])seam(c,0,v,1536,v);
  opening(c,x(-3.412),y-117,178,246,true);
  for(const off of [-1,1]){
    opening(c,x(-3.691),y+off*132-28,78,52);
    for(let k=0;k<9;k++)c.fillRect(x(-3.636)+k*6,y+off*132-17,1.4,34);
  }
  c.save();c.translate(x(-4.416),y);c.scale(-s,3.14);
  if(slot){
    c.textAlign="center";c.textBaseline="middle";
    tag(c,slot===1?"32":"08",343,0,0,226,slot===1?"#913029":"#2d435f");
  }else{
  // Thin condensed numerals on the outer wall of each intake.
  c.fillStyle="#92292a";c.beginPath();
  c.moveTo(-105,-96);c.lineTo(-78,-143);c.lineTo(-52,-143);c.lineTo(-52,141);
  c.lineTo(-84,141);c.lineTo(-84,-81);c.lineTo(-105,-59);c.closePath();c.fill();
  c.beginPath();
  c.moveTo(96,-76);c.lineTo(96,-109);c.quadraticCurveTo(96,-143,57,-143);
  c.lineTo(29,-143);c.quadraticCurveTo(-14,-143,-14,-96);
  c.lineTo(-14,98);c.quadraticCurveTo(-14,142,31,142);
  c.lineTo(56,142);c.quadraticCurveTo(102,142,102,97);
  c.lineTo(102,17);c.quadraticCurveTo(102,-28,65,-28);
  c.lineTo(46,-28);c.quadraticCurveTo(31,-28,19,-10);c.lineTo(19,-94);
  c.quadraticCurveTo(19,-114,39,-114);c.lineTo(45,-114);c.quadraticCurveTo(65,-114,65,-96);
  c.lineTo(65,-76);c.closePath();
  c.roundRect(19,2,49,108,16);c.fill("evenodd");
  }
  tag(c,"НЕ ВСТАВАТЬ",11,8,173,106);c.restore();
  return painted(c,.444,.364);
}

function vertical(s:number,slot:number){
  const c=base(1190,2784,1957);
  defence(c,slot,.811,.19);
  const x=(y:number)=>y*1190/3.291,z=(v:number)=>1392+s*(v-finUV[0])*2784/finUV[1];
  for(const h of [.871,1.172,1.308,1.592,1.973,2.269,2.608,2.865,3.101])seam(c,x(h),0,x(h),2784);
  for(const [a,b] of [[4.04,7.26],[4.739,7.633],[5.617,7.814],[6.286,7.96]])
    seam(c,x(1.264),z(a),x(3.077),z(b),false);
  for(const [h,q] of [[1.317,4.351],[1.847,5.221],[2.653,6.416]])opening(c,x(h),z(q),54,71);
  c.save();c.translate(x(1.974),z(5.895));c.rotate(Math.PI*.5);star(c,0,0,173);c.restore();
  c.fillStyle=green;c.beginPath();
  for(const [h,v] of [[3.071,6.474],[3.038,7.202],[3.113,7.707],[3.083,8.457],[3.364,8.473],[3.38,6.445]])
    c.lineTo(x(h),z(v));
  c.closePath();c.fill();
  return c;
}
function wing(s:number,bottom:boolean,slot:number){
  const c=base(1536,2510,4137);
  defence(c,slot,.866,.137);
  const x=(v:number)=>1536*v/4.67,z=(q:number)=>2510*(.5+q/wingDepth);
  const plan=fleet["Su-15TM"].plan,rows=plan.ribs;
  for(const [j,a] of rows.entries()){
    if(!j)continue;
    const b=rows[j-1];
    for(const f of [.098,.217,.372,.511,.696,plan.hinge,.974])
      seam(c,x(b[0]),z(lerp(b[1],b[2],f)),x(a[0]),z(lerp(a[1],a[2],f)),f===plan.hinge);
    seam(c,x(a[0]),z(a[1]),x(a[0]),z(a[2]),j===plan.division);
    if(a[0]<4.1){
      const center=lerp(a[1],a[2],.633);
      opening(c,x(a[0])+.027*328,z(center)-32,j<5?62:46,69);
      round(c,x(a[0])+32,z(lerp(a[1],a[2],.295)),16);
    }
  }
  for(const y of [1.376,1.562,1.768,1.951,2.335,2.872,3.259,3.451,3.849,4.029,4.445])
    seam(c,x(y),0,x(y),2510);
  for(let j=0;j<5;j++)round(c,x(1.289+j*.21),z(1.902),17);
  if(!bottom){
    c.fillStyle="#252b3179";c.fillRect(x(1.181),z(-1.704),2,1031);
    tag(c,"НЕ СТАНОВИТЬСЯ",12,x(1.521),z(2.159),133,cherry);
  }
  c.save();c.translate(x(3.639),z(2.193));c.scale(s,1);star(c,0,0,203);c.restore();
  return c;
}
export function marking(text:string,bg:string,fg:string,width=256,height=48){
  const c=canvas(width,height);c.fillStyle=bg;c.fillRect(0,0,width,height);
  c.textAlign="center";c.textBaseline="middle";tag(c,text,height*.68,width*.5,height*.535,width*.92,fg);
  return new T.MeshStandardMaterial({map:texture(c),roughness:.627,metalness:.147,side:T.DoubleSide});
}
export class FlagonPalette extends LinerMaterials {
  readonly skin=color(alloy,.427,.496);
  readonly nickel=color("#a8a9a6",.393,.681);
  readonly vane=color("#9b9c90",.416,.584);
  readonly exhaust=color("#6b6965",.51,.631);
  readonly hot=color("#77726b",.452,.66);
  readonly face=color("#354347",.641,.399);
  readonly jade=color("#2a5a45",.545,.159);
  readonly green=color(green,.443,.104);
  readonly deck=color("#45767b",.566,.186);
  readonly night=color("#172024",.811,.053);
  readonly blue=color("#5c7a84",.577,.281);
  readonly lever=color("#c7412e",.556,.147);
  readonly brasspaint=color("#dfad3c",.554,.163);
  readonly pad=color("#6b6752",.864,.09);
  readonly belt=color("#a39a7c",.754,.074);
  readonly strut=color("#b1b6ae",.574,.334);
  readonly lens=new T.MeshStandardMaterial({color:"#80a6a1",transparent:true,opacity:.183,
    roughness:.135,metalness:.167,depthWrite:false,side:T.DoubleSide});
}

export class FlagonFinish extends FlagonPalette {
  readonly body=selectable(fuselage);
  readonly intake=[-1,1].map(s=>selectable(slot=>cheek(s,slot)));
  readonly wing=[-1,1].map(s=>selectable(slot=>painted(wing(s,false,slot),.406,.429,wing(s,true,slot))));
  readonly fin=selectable(slot=>painted(vertical(1,slot),.438,.408,vertical(-1,slot)));
}
