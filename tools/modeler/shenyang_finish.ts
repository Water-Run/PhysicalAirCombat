// SPDX-License-Identifier: GPL-3.0-or-later
// Original J-8I white service scheme. The serial, lettering and unit marks
// are drawn in the colour plane only, independently from the metal finish.
import {selectable} from "./finish";
import * as T from "three";
import {canvas,color,randomSource,tau,texture,unlit} from "./geometry";
import {prime,painted,joint,hatch} from "./finish";
import hull from "../../data/shells/J-8I.json";

type Sheet=CanvasRenderingContext2D;
export const FIN_RANGE:[number,number]=[6.628,7.52];
export const BODY_RANGE:[number,number]=[-9.514,7.477];
const ivory="#d9d9d3";
function sheet(w:number,h:number,base=ivory){
  const c=canvas(w,h);
  prime(c);
  c.fillStyle=base;
  c.fillRect(0,0,w,h);
  return c;
}
function rivets(c:Sheet,x:number,y:number,u:number,v:number,heavy=false){
  c.strokeStyle=heavy?"#3a393c9e":"#45453d59";
  c.lineWidth=heavy?1.8:.94;
  c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke();
  joint(c,x,y,u-x,v-y,heavy);
  const n=Math.floor(Math.hypot(u-x,v-y)/11.5);
  c.fillStyle="#55574e8c";
  for(let i=1;i<n;i++){
    c.fillRect(x+(u-x)*i/n+(v===y?0:3),y+(v-y)*i/n+(u===x?0:3),1.34,1.34);
  }
}
function access(c:Sheet,x:number,y:number,w:number,h:number){
  c.lineWidth=1.03;c.strokeStyle="#47493d95";
  c.fillStyle="#a19d8820";c.beginPath();c.roundRect(x,y,w,h,Math.min(8,w*.15,h*.15));c.fill();c.stroke();
  hatch(c,x,y,w,h);
  c.fillStyle="#6d6c5d";
  for(const u of [5,w-5])for(const v of [5,h-5])c.fillRect(x+u,y+v,1.65,1.65);
}
function emblem(c:Sheet,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.scale(r,r);
  c.fillStyle="#e2ae4a";c.fillRect(-2.52,-.351,5.04,.702);
  c.fillStyle="#ab2b23";c.fillRect(-2.45,-.28,4.90,.56);
  c.beginPath();
  for(let i=0;i<10;i++){
    const a=tau*i/10-Math.PI/2;
    const radius=i%2?.424:1.105;
    c.lineTo(radius*Math.cos(a),radius*Math.sin(a));
  }
  c.closePath();c.strokeStyle="#f1c65e";c.lineWidth=.067;c.stroke();c.fill();
  c.fillStyle="#ffdd88";c.scale(.01,.01);c.textAlign="center";
  c.font="bold 33px Noto Sans SC";c.fillText("八一",0,12);c.restore();
}
function fuselage(slot:number){
  const w=4096,h=1280;
  const c=sheet(w,h);
  if(slot===1){
    c.fillStyle="#ba392c";c.fillRect(w*.743,0,w*.035,h);
  }else if(slot===2){
    c.fillStyle="#9caeb7";c.fillRect(0,h*.213,w,h*.574);
  }
  const u=(z:number)=>(z-BODY_RANGE[0])/(BODY_RANGE[1]-BODY_RANGE[0])*w;
  const random=randomSource(72063);
  const rain=c.createLinearGradient(0,0,0,h);
  rain.addColorStop(0,"#70684756");rain.addColorStop(.2,"#b6b6a019");
  rain.addColorStop(.5,"#fbf5ec26");rain.addColorStop(.8,"#b6b6a019");rain.addColorStop(1,"#70684756");
  c.fillStyle=rain;c.fillRect(0,0,w,h);
  const rings=[-9.433,-9.219,-8.866,-8.417,-7.794,-7.195,-6.828,-5.561,-5.204,-4.72,
    -4.12,-3.51,-2.909,-2.156,-1.739,-.967,-.235,.442,1.211,1.945,2.699,3.153,3.644,
    4.343,5.111,5.825,6.484,6.754,7.216];
  for(let i=0;i<rings.length-1;i++){
    const a=u(rings[i]),b=u(rings[i+1]);
    c.fillStyle=random()>.55?"#685e4b0c":"#fffffe0e";c.fillRect(a,0,b-a,h);
    rivets(c,a,0,a,h,[-9.219,-5.204,3.644,6.484].includes(rings[i]));
  }
  for(const t of [.04,.127,.167,.269,.321,.421,.497])for(const side of [-1,1]){
    const y=h*(.5+t*side);
    rivets(c,u(-9.219),y,u(6.48),y);
  }
  // A vertical flush auxiliary door precedes the root on either side.
  for(const port of [true,false]){
    const center=h*(port?.25:.75);
    for(const [z,y,w_,h_] of [[-8.101,-52,69,123],[-5.02,93,92,36],[-4.34,84,110,77],
      [-2.674,-162,96,45],[-1.336,43,118,72],[.58,-146,73,64],[2.743,119,168,74],
      [3.74,-71,126,92],[4.899,-166,188,53],[5.43,86,85,69],[5.914,-23,73,71]]){
      access(c,u(z),center+(port?-y-h_:y),w_,h_);
    }
    for(let i=0;i<32;i++){
      const z=-3.76+random()*9.815;
      const y=center+(i%2?1:-1)*(127+random()*144);
      access(c,u(z),y,18+random()*42,16+random()*21);
    }
    c.save();
    c.translate(u(-6.268),center);
    c.scale(port?1:-1,port?-1:1);
    c.fillStyle="#b03525";c.textAlign="center";
    c.font="bold 169px IBM Plex Sans, Noto Sans SC";
    c.fillText(["72063","811","72132"][slot],0,62,419);
    c.font="bold 13px Noto Sans SC";c.fillStyle="#3e473f";
    c.fillText("救援",153,-113);c.fillText("注意进气", -584,-21);
    c.restore();
    for(let j=0;j<17;j++){
      const x=u(5.861)+j*6.9;
      rivets(c,x,center+137,x+3.7,center+168);
    }
  }
  const heat=c.createLinearGradient(u(5.82),0,w,0);
  heat.addColorStop(0,"#756e6000");heat.addColorStop(.37,"#72574114");
  heat.addColorStop(.415,"#837869cf");heat.addColorStop(.49,"#998875e5");
  heat.addColorStop(.66,"#827e77fa");heat.addColorStop(1,"#454341ff");
  c.fillStyle=heat;c.fillRect(u(5.82),0,w-u(5.82),h);
  for(const z of [6.47,6.656,6.928,7.216])rivets(c,u(z),0,u(z),h,true);
  return painted(c,.458,.114);
}

function verticalFace(s:number,slot:number){
  const c=sheet(1024,2176);
  if(slot){
    c.fillStyle=slot===1?"#ad2e27":"#91a3ae";c.fillRect(0,0,1024,2176);
    if(slot===1){c.fillStyle="#f0e9d9";c.fillRect(221,0,532,2176);}
  }
  {
    for(const z of [4.014,4.721,5.48,6.306,6.841,7.685,8.518,9.194]){
      const y=1088+s*(z-FIN_RANGE[0])*2176/FIN_RANGE[1];rivets(c,47,y,1024,y);
    }
    for(let i=0;i<7;i++)access(c,414+i*58,1088+s*137,29,39);
  }
  for(const y of [.884,1.13,1.58,2.025,2.496,2.87,3.155,3.39]){
    const x=y/3.537*1024;rivets(c,x,0,x,2176);
  }
  c.save();
  // Map both outward faces to a single upright star at the measured
  // height. Reverse the aft direction so the lettering reads outboard.
  c.translate(566,1088);c.rotate(Math.PI*.5);c.scale(-1,1);emblem(c,0,0,102);c.restore();
  {
    c.beginPath();
    for(const [y,z] of [[1.07,3.47],[1.188,3.66],[3.105,7.12],[3.56,7.895],[3.56,8.491],[3.11,8.02],[3.015,7.52]]){
      c.lineTo(y*1024/3.537,1088+s*(z-FIN_RANGE[0])*2176/FIN_RANGE[1]);
    }
    c.closePath();c.fillStyle="#4a663d";c.fill();
  }
  return c;
}
function panel(side:number,span:number,extent:number,wing:boolean,slot:number){
  const c=sheet(1152,2048,side<0?"#cfd0ca":"#cfd0cb");
  if(slot===1){c.fillStyle="#b4382a";c.fillRect(961,0,191,2048);}
  if(slot===2){c.fillStyle="#9caeb7";c.fillRect(0,0,1152,2048);}
  const random=randomSource(side<0?87:235);
  for(let i=1;i<=14;i++){
    const x=1152*i/15;
    rivets(c,x,0,x,2048,i===9);
  }
  for(let i=1;i<20;i++){
    const y=2048*i/20;
    rivets(c,0,y,1152,y);
  }
  for(let i=0;i<48;i++)access(c,96+random()*966,170+random()*1650,27+random()*72,19+random()*35);
  if(wing){
    const u=1152/span,v=2048/extent;
    // Place the entire stripe inboard of the fence and aft of the
    // leading edge, retaining the same registration on the two skins.
    const x=u*2.423,y=1024+v*2.36;
    c.save();c.translate(x,y);c.scale(u/240,v/240);
    emblem(c,0,0,64);c.restore();
  }
  return painted(c,.466,.106);
}
export function screen(text:string,w:number,h:number,bg:string,ink:string,px:number){
  const c=canvas(w,h);c.fillStyle=bg;c.fillRect(0,0,w,h);
  c.font="bold "+px+"px Noto Sans SC";c.textAlign="center";c.textBaseline="middle";
  c.fillStyle=ink;c.fillText(text,w*.5,h*.5,w*.94);
  return new T.MeshStandardMaterial({map:texture(c),roughness:.64,metalness:.09});
}
function dynamic(m:T.MeshStandardMaterial,label:string){
  m.name=label;m.userData.dynamic=true;return m;
}
function ventral(){
  const c=sheet(1024,256,"#d2d3cb");
  for(let i=1;i<=8;i++)rivets(c,i*111,0,i*111,256);
  c.beginPath();c.moveTo(0,0);
  for(const [height,le,te] of hull.ventral)c.lineTo((le+.254*(te-le)-3.03)/4.61*1024,(height+1.37)/1.1*256);
  c.lineTo(0,256);c.closePath();c.fillStyle="#445f39";c.fill();
  return painted(c,.492,.121);
}
export class ShenyangFinish {
  readonly body=selectable(fuselage);
  readonly keel=ventral();
  readonly wing=[-1,1].map(s=>selectable(slot=>panel(s,4.672,8.5,true,slot)));
  readonly fin=selectable(slot=>painted(verticalFace(1,slot),.447,.097,verticalFace(-1,slot)));
  readonly plain=color(ivory,.46,.11);
  readonly belly=color("#cdcec5",.51,.137);
  readonly cover=color("#b7bdae",.52,.239);
  readonly jade=color("#425f36",.545,.058);
  readonly nose=color("#405e32",.55,.035);
  readonly steel=color("#778078",.395,.727);
  readonly bright=color("#c3c5bf",.236,.779);
  readonly casing=color("#99938a",.43,.58);
  readonly blueSteel=color("#5e666b",.364,.731);
  readonly brass=color("#b18a55",.406,.612);
  readonly oxide=color("#75695e",.462,.637);
  readonly dark=color("#2d3635",.492,.456);
  readonly cavity=color("#161d20",.759,.156);
  readonly strut=color("#bbb9a5",.441,.395);
  readonly hub=color("#41634e",.492,.405);
  readonly tire=color("#232626",.941,.04);
  readonly seat=color("#535546",.861,.043);
  readonly belt=color("#ab9c70",.806,.163);
  readonly warning=color("#a93625",.555,.087);
  readonly caution=color("#e8b741",.56,.08);
  readonly electric=color("#b2b292",.629,.395);
  readonly cockpit=color("#486368",.62,.147);
  readonly black=color("#182021",.726,.121);
  readonly core=dynamic(color("#120e0c",.779,.122),"exhaust");
  readonly flame=dynamic(color("#6a4935",.535,.449),"hot ring");
  readonly port=unlit("#ee4e35");
  readonly starboard=unlit("#50fa96");
  readonly white=unlit("#fff5d7");
  readonly glass=new T.MeshStandardMaterial({color:"#78969a",transparent:true,opacity:.239,
    depthWrite:false,side:T.DoubleSide,roughness:.098,metalness:.164});
}
