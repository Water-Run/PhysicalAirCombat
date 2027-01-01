// SPDX-License-Identifier: GPL-3.0-or-later
// A production F-CK-1A. All markings are procedural. Paint and lettering
// affect colour only. Joint relief is stored on a separate material layer.
import {selectable} from "./finish";
import * as T from "three";
import {canvas,color,randomSource,tau,texture,unlit} from "./geometry";
import {prime,painted,joint,hatch} from "./finish";

type Sheet=CanvasRenderingContext2D;
export const BARREL:[number,number]=[-7.958,4.573];
export const FIN:[number,number]=[3.474,4.271];
const blue="#909ea8",mist="#b6bdbe",under="#bec2be",shadow="#697887";
const field=(w:number,h:number,base:string)=>{
  const c=canvas(w,h);
  prime(c);c.fillStyle=base;c.fillRect(0,0,w,h);
  return c;
};
function seam(c:Sheet,x:number,y:number,u:number,v:number,strong=false){
  c.strokeStyle=strong?"#343d4378":"#464b5645";c.lineWidth=strong?1.89:1.17;
  c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke();
  const count=Math.floor(Math.hypot(u-x,v-y)/11.6);
  c.fillStyle="#3f495275";
  for(let i=1;i<count;i++)c.fillRect(x+i*(u-x)/count+(v===y?0:3),y+i*(v-y)/count+(u===x?0:3),1.41,1.41);
  joint(c,x,y,u-x,v-y,strong);
}
function panel(c:Sheet,x:number,y:number,w:number,h:number){
  c.lineWidth=1.21;c.strokeStyle="#41494c98";c.fillStyle="#c9cbcc20";
  c.beginPath();c.roundRect(x,y,w,h,Math.min(9,w*.19,h*.19));c.fill();c.stroke();
  c.fillStyle="#626b72";
  for(const a of [5,w-5])for(const b of [5,h-5])c.fillRect(x+a,y+b,1.85,1.85);
  hatch(c,x,y,w,h);
}
function roundel(c:Sheet,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.scale(r,r);
  c.fillStyle="#34485f";c.beginPath();c.arc(0,0,1,0,tau);c.fill();
  c.fillStyle="#c4c9c8";
  for(let i=0;i<12;i++){
    c.beginPath();c.moveTo(0,-.837);c.lineTo(-.105,-.463);c.lineTo(.105,-.463);
    c.closePath();c.fill();c.rotate(tau/12);
  }
  c.beginPath();c.arc(0,0,.421,0,tau);c.fill();c.restore();
}
function fuselage(slot:number){
  const w=4096,h=1536,c=field(w,h,under);
  const u=(z:number)=>(z-BARREL[0])/(BARREL[1]-BARREL[0])*w;
  const rng=randomSource(1435);
  const cloud=(tone:string,top:number,bottom:number,phase:number)=>{
    c.fillStyle=tone;
    c.beginPath();
    for(let j=0;j<=342;j++){
      const x=w*j/342;
      const edge=top+.19*Math.sin(j/24+phase)+.083*Math.cos(j/14);
      c.lineTo(x,h*(.5-.19*edge));
    }
    for(let j=342;j>=0;j--){
      const x=w*j/342;
      const edge=bottom+.217*Math.cos(j/23+phase)-.11*Math.cos(j/14);
      c.lineTo(x,h*(.5+.19*edge));
    }
    c.closePath();c.fill();
  };
  cloud(mist,1.366,1.34,.21);
  cloud(slot===2?"#909ca8":blue,.929,.914,1.473);
  cloud(["", "#344e71","#8795a2"][slot]||shadow,.356,.399,2.12);
  for(let i=0;i<1000;i++){
    const x=rng()*w,y=rng()*h;
    c.fillStyle=i%2?"#20221706":"#e4dfd407";
    c.fillRect(x,y,55+rng()*120,rng()*7);
  }
  for(const z of [-7.683,-6.472,-6.209,-5.81,-5.325,-4.864,-4.448,-3.68,-3.371,-2.959,-2.347,
    -1.116,-.816,.191,1.222,1.759,2.303,2.736,3.057,3.902,4.418]){
    seam(c,u(z),0,u(z),h,z===-2.347||z===2.303);
  }
  for(const a of [.043,.094,.142,.223,.293,.365,.429,.472])for(const s of [-1,1]){
    const y=h*(.5+s*a);seam(c,u(-6.468),y,u(4.55),y);
  }
  for(const s of [-1,1]){
    c.save();
    c.translate(0,h*(.5+s*.25));c.scale(1,s);
    for(const [z,y,a,b] of [[-5.982,-31,131,85],[-5.37,-97,86,119],[-4.523,-89,186,75],
      [-3.433,38,120,41],[-1.884,-168,117,63],[-1.137,-144,179,66],[1.444,-143,106,47],
      [1.763,-139,88,45],[2.736,-3,131,74],[3.182,-116,91,67],[4.108,44,73,62]]){
      panel(c,u(z),y,a,b);
    }
    for(let i=0;i<22;i++){
      const z=-2.23+rng()*6.438;
      panel(c,u(z),-201+rng()*402,18+34*rng(),15+14*rng());
    }
    c.fillStyle="#9c433b";c.fillRect(u(3.65),-392,17,798);
    // Port and starboard lettering read nose-to-tail in the physical view.
    c.save();c.translate(u(-4.628),-67);c.scale(-s,1);
    c.fillStyle="#292d2b";c.fillRect(-71,-33,142,25);
    c.fillStyle="#d6c697";
    for(let j=0;j<4;j++)c.fillRect(-62,-29+j*5,56+13*(j%3),2);
    c.fillStyle="#c08f2d";c.strokeStyle="#53492b";c.lineWidth=1.65;
    c.beginPath();c.roundRect(-18,6,36,44,5);c.fill();c.stroke();
    c.beginPath();
    for(const [x,y] of [[-28,26],[-51,11],[-51,20],[-119,20],[-119,32],[-51,32],[-51,41]])c.lineTo(x,y);
    c.closePath();c.fill();c.stroke();
    c.fillStyle="#443921";c.font="bold 9px IBM Plex Sans, Noto Sans SC";
    c.textAlign="center";c.fillText("RESCUE",-83,29,61);
    c.restore();
    c.save();c.translate(u(-4.086),-95);
    c.fillStyle="#963a32";c.beginPath();c.moveTo(-31,-29);c.lineTo(31,-29);c.lineTo(0,25);c.closePath();c.fill();
    c.fillStyle="#e2e1c4";c.font="bold 11px Noto Sans SC";c.textAlign="center";c.fillText("救援",0,-10);
    c.restore();
    roundel(c,u(-2.947),29,47);
    c.save();c.translate(u(-2.706),45);
    c.strokeStyle="#813530";c.lineWidth=18;c.beginPath();c.moveTo(121,0);c.lineTo(0,61);
    c.lineTo(121,131);c.stroke();
    for(const k of [-1,1]){
      c.save();c.translate(64,61+34*k);c.rotate(k*.49);c.scale(-s,1);
      c.fillStyle="#e8dcc9";c.font="bold 10px Noto Sans SC";c.textAlign="center";
      c.fillText(k<0?"進 氣 口":"JET INTAKE",0,4,83);c.restore();
    }
    c.translate(76,65);c.scale(-s,1);
    c.fillStyle="#813530";c.font="bold 15px Noto Sans SC";c.textAlign="center";c.fillText("危 險",0,5);
    c.restore();
    c.restore();
  }
  // One radome surface for the upper and lower halves of the tapered nose.
  c.fillStyle="#54585e";c.fillRect(0,0,u(-6.473),h);
  for(let n=0;n<8;n++)seam(c,.14*u(-6.473),h*(n+.5)/8,u(-6.473),h*(n+.5)/8);
  seam(c,u(-6.473),0,u(-6.473),h,true);
  return painted(c,.473,.104);
}
function strake(){
  const c=field(2048,512,blue);
  for(const z of [-4.024,-3.04,-2.184,-1.53,-.991,-.08,.773,1.552,2.33]){
    const x=(z+4.417)*2048/7.017;
    seam(c,x,0,x,512);
    for(const y of [74,316])panel(c,x+12,y,36,31);
  }
  for(const y of [38,105,139,231,309,377,405,470])seam(c,14,y,2031,y);
  return painted(c,.437,.107);
}
function wing(s:number,top:boolean,slot:number){
  const w=1536,h=1792,c=field(w,h,top?blue:under);
  const x=(v:number)=>v/4.67*w,y=(z:number)=>(.5+z/6)*h;
  if(top){
    c.fillStyle=s>0?shadow:mist;
    c.beginPath();c.moveTo(0,0);c.lineTo(x(4.662),0);c.lineTo(x(4.63),y(1.34));
    c.bezierCurveTo(x(3.26),y(1.566),x(2.3),y(-.824),x(1.56),y(.613));c.lineTo(0,y(.425));c.fill();
    c.fillStyle=s>0?mist:shadow;
    c.beginPath();c.moveTo(0,h);c.lineTo(0,y(1.85));
    c.bezierCurveTo(x(1.4),y(.415),x(2.791),y(2.452),x(4.9),y(1.069));
    c.lineTo(w,h);c.fill();
  }
  if(slot===1){
    c.fillStyle="#203c62";c.fillRect(w*.829,0,w*.171,h);
    c.fillStyle="#d2b364";c.fillRect(w*.802,0,w*.017,h);
  }else if(slot===2&&top){c.fillStyle="#909ca8";c.fillRect(0,0,w,h);}
  for(let i=0;i<16;i++){
    const u=x(.875+i*.246),front=y(-1.372+.163*i);
    seam(c,u,front,u,h,i===5||i===9);
    if(i<13)panel(c,u+12,front+91,45,54);
  }
  for(let i=0;i<11;i++){
    const k=.094*i;
    seam(c,x(.814),y(-1.427+4.092*k),x(4.67),y(1.081+.921*k),i===8);
  }
  if((s<0)===top)roundel(c,x(3.037),y(1.207),87);
  for(const v of [1.755,2.276,3.016,3.72])panel(c,x(v),y(1.051),59,144);
  return c;
}
function tail(side:number,slot:number){
  const c=field(1024,1512,blue);
  c.fillStyle=mist;c.beginPath();c.moveTo(449,0);c.lineTo(1024,0);c.lineTo(1024,1512);c.lineTo(633,1512);
  c.bezierCurveTo(873,943,396,830,449,0);c.fill();
  if(slot){
    c.fillStyle=slot===1?"#213c64":"#929eaa";c.fillRect(0,0,1024,1512);
    c.fillStyle=slot===1?"#d2b364":"#758390";c.fillRect(864,0,78,1512);c.fillRect(840,0,12,1512);
  }
  const x=(h:number)=>1024*h/2.96;
  const y=(z:number)=>1512*(.5+side*(z-FIN[0])/FIN[1]);
  for(const h of [.68,1.096,1.631,1.978,2.554,2.774])seam(c,x(h),0,x(h),1512);
  for(const z of [2.01,2.55,3.209,3.657,4.197,4.994])seam(c,138,y(z),1024,y(z));
  c.save();c.translate(x(1.424),y(4.047));c.rotate(-Math.PI/2);c.scale(1,-1);
  c.fillStyle="#edeadf";c.font="bold 92px IBM Plex Sans, Noto Sans SC";c.textAlign="center";
  c.fillText(["1435","1422","1462"][slot],0,19);c.font="bold 47px IBM Plex Sans, Noto Sans SC";c.fillText(slot?"F-CK-1A":"84-8053",0,77);
  c.fillStyle="#b8923a";c.save();c.translate(38,-95);c.rotate(-side*.51);c.fillRect(-9,-55,18,96);c.restore();
  c.translate(-side*114,-277);c.fillStyle=slot===2?"#667380":"#335676";c.strokeStyle=slot===2?"#bec6cb":"#d2b75f";c.lineWidth=6;
  c.beginPath();c.arc(0,0,76,0,tau);c.fill();c.stroke();
  c.fillStyle="#f0f2ec";c.font="bold 99px IBM Plex Sans, Noto Sans SC";c.fillText("3",0,32);
  c.restore();
  return c;
}
export function live<M extends T.Material>(m:M,key:string){
  m.name=key;m.userData.dynamic=true;return m;
}
export function label(text:string,w:number,h:number,background:string,ink:string,px:number){
  const c=canvas(w,h);c.fillStyle=background;c.fillRect(0,0,w,h);c.fillStyle=ink;
  c.font="bold "+px+"px IBM Plex Sans, Noto Sans SC";c.textBaseline="middle";c.textAlign="center";
  c.fillText(text,w*.5,h*.5,w*.96);
  return live(new T.MeshStandardMaterial({map:texture(c),metalness:.081,roughness:.623}),"legend");
}
export class ChingKuoFinish{
  readonly hull=selectable(fuselage);
  readonly strake=strake();
  readonly wings=[-1,1].map(s=>selectable(slot=>painted(wing(s,true,slot),.486,.099,wing(s,false,slot))));
  readonly fin=selectable(slot=>painted(tail(1,slot),.482,.093,tail(-1,slot)));
  readonly upper=color(blue,.492,.126);
  readonly pale=color(mist,.486,.131);
  readonly belly=color(under,.491,.133);
  readonly dark=color(shadow,.452,.153);
  readonly radome=color("#54585e",.571,.082);
  readonly stripe=color("#933a36",.54,.116);
  readonly well=color("#bfc6c2",.524,.219);
  readonly strut=color("#dcdfd9",.434,.317);
  readonly tire=color("#23262a",.949,.045);
  readonly hub=color("#2a3036",.441,.543);
  readonly blueMetal=color("#526070",.432,.625);
  readonly chrome=color("#c5c5c2",.262,.768);
  readonly steel=color("#787a7a",.365,.721);
  readonly titanium=color("#81766a",.437,.665);
  readonly bronze=color("#a19068",.433,.702);
  readonly brass=color("#ac9048",.371,.592);
  readonly hose=color("#363b3e",.603,.131);
  readonly cavity=color("#141c22",.79,.123);
  readonly black=color("#191e25",.667,.202);
  readonly cockpit=color("#484f56",.662,.119);
  readonly seat=color("#575740",.821,.075);
  readonly harness=color("#98957c",.809,.14);
  readonly olive=color("#404d43",.813,.064);
  readonly orange=color("#dd941e",.58,.173);
  readonly white=unlit("#fff6dc");
  readonly port=unlit("#f14335");
  readonly starboard=unlit("#4bf19b");
  readonly core=live(color("#0b0c0f",.719,.257),"exhaust");
  readonly after=live(color("#813623",.547,.529),"hot ring");
  readonly canopy=new T.MeshStandardMaterial({color:"#8ba1aa",transparent:true,opacity:.307,depthWrite:false,
    side:T.DoubleSide,roughness:.086,metalness:.143});
}
