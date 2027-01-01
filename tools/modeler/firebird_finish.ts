// SPDX-License-Identifier: GPL-3.0-or-later
// Original fitted J-10A finish. Insignia and stencils affect the colour
// atlas only. The separate linear finish map holds fasteners and seams.
import {selectable} from "./finish";
import * as T from "three";
import {canvas,color,randomSource,tau,texture,unlit} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";

type Drawing=CanvasRenderingContext2D;
function field(w:number,h:number,upper:string,lower?:string){
  const c=canvas(w,h);
  prime(c);
  const coat=c.createLinearGradient(0,0,0,h);
  coat.addColorStop(0,lower??upper);coat.addColorStop(.38,upper);
  coat.addColorStop(.62,upper);coat.addColorStop(1,lower??upper);
  c.fillStyle=coat;c.fillRect(0,0,w,h);
  return c;
}
function seam(c:Drawing,x:number,y:number,u:number,v:number,weight=false){
  c.strokeStyle=weight?"#243141b0":"#34445568";c.lineWidth=weight?1.9:1.05;
  c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke();
  joint(c,x,y,u-x,v-y,weight);
}
function plate(c:Drawing,x:number,y:number,w:number,h:number,seed:number){
  const random=randomSource(seed);
  c.fillStyle=random()>.44?"#f2f4f513":"#0c222510";
  c.strokeStyle="#37455496";c.lineWidth=1.2;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(6,w/5,h/5));c.fill();c.stroke();
  hatch(c,x,y,w,h);
  for(const a of [.12,.88]){
    for(const b of [.13,.87]){
      c.fillStyle="#283743b6";
      c.beginPath();c.arc(x+a*w,y+b*h,1.15,0,tau);c.fill();
    }
  }
}
export function star(c:Drawing,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.scale(r,r);
  for(const side of [-1,1]){
    c.fillStyle="#efbf61";c.fillRect((side<0?-2.18:.43),-.346,1.75,.692);
    c.fillStyle="#b32421";c.fillRect((side<0?-2.11:.43),-.265,1.68,.53);
  }
  c.beginPath();
  for(let i=0;i<10;i++){
    const a=-Math.PI/2+i*Math.PI/5;
    const d=i%2?.43:1.1;
    c.lineTo(Math.cos(a)*d,Math.sin(a)*d);
  }
  c.closePath();c.fillStyle="#b82c25";c.strokeStyle="#efbf61";c.lineWidth=.074;
  c.fill();c.stroke();
  c.fillStyle="#ffde86";c.textAlign="center";
  c.scale(.01,.01);c.font="bold 34px Noto Sans SC";c.fillText("八一",0,14);
  c.restore();
}
import {camouflage} from "./squadron";
function exercise(c:Drawing,slot:number,barrel=false){
  if(slot===1){
    const {width:w,height:h}=c.canvas;
    c.fillStyle="#e1e4dd";c.fillRect(0,0,w,h);
    c.fillStyle="#ce4923";c.fillRect(w*.826,0,w*.174,h);c.fillRect(w*.79,0,w*.016,h);
    if(barrel)c.fillRect(w*.14,0,w*.047,h);
  }else if(slot===2)camouflage(c,["#8199ae","#466580","#afc4cd","#c6cfd1"],barrel,1.5);
}

function barrel(slot:number){
  const c=field(3072,1024,"#8d9aa9","#b5c0c9");
  exercise(c,slot,true);
  const random=randomSource(314106);
  for(const x of [156,318,466,548,619,824,922,1054,1166,1296,1427,1568,1688,1862,2012,2220,2439,2615,2750,2860,2964]){
    seam(c,x,0,x,1024,[318,1054,2220,2860].includes(x));
  }
  for(const y of [81,135,208,319,427,474,550,598,708,816,889,944])seam(c,0,y,3072,y);
  for(const y of [0,1]){
    c.save();
    if(y){c.translate(3072,1024);c.rotate(Math.PI);}
    const ux=(x:number)=>y?3072-x:x;
    for(let i=0;i<34;i++){
      const x=ux(338+random()*2560),z=124+random()*298;
      plate(c,x,z,18+random()*79,11+random()*42,i+112*y);
    }
    // Distinct air intake warnings and service markings on both sides.
    for(const x of [836,1321,2342]){
      c.strokeStyle="#a3352a";c.lineWidth=3;c.beginPath();c.moveTo(ux(x),286);
      c.lineTo(ux(x+39),305);c.lineTo(ux(x+39),271);c.closePath();c.stroke();
    }
    // The v-coordinate of the barrel increases toward the keel on one
    // side, and the opposite half of the atlas is rotated by pi above.
    c.save();c.scale(1,-1);
    c.fillStyle="#aa392b";c.font="bold 14px Noto Sans SC";c.fillText("救援",ux(788),-307);
    c.font="bold 13px Noto Sans SC";c.fillStyle="#3d4851";c.fillText("注意进气",ux(925),-246);
    star(c,ux(2599),-264,46);
    c.restore();
    for(let j=0;j<10;j++){
      const x=ux(2060+j*11);
      seam(c,x,185,x+9,204);
    }
    c.restore();
  }
  return painted(c,.44,.087);
}
function wing(side:number,slot:number){
  const top=field(1280,1024,"#91a0ae"),lower=field(1280,1024,"#b6c2cc");
  exercise(top,slot);if(slot===1)exercise(lower,slot);
  for(const c of [top,lower]){
    for(const x of [232,305,382,525,597,716,841,1001,1157,1247])seam(c,x,0,x,1024);
    for(const y of [84,200,346,561,724,906])seam(c,0,y,1280,y,y===200||y===906);
    for(let j=0;j<26;j++){
      const x=255+j*32;
      plate(c,x,251+(j%3)*63,24,43,j+67);
    }
    for(let k=0;k<9;k++)plate(c,278+k*77,593,61,87,k);
    c.save();c.translate(963,505);c.scale(side,1.64);star(c,0,0,53);c.restore();
  }
  return painted(top,.459,.094,lower);
}
function canard(slot:number){
  const top=field(768,768,"#97a6b0"),lower=field(768,768,"#b5c2cb");
  exercise(top,slot);if(slot===1)exercise(lower,slot);
  for(const c of [top,lower]){
    // Chord fraction on the vertical axis, distance from centreline on U.
    // The tip carries a narrow metal cap. Keep the bearing panel inboard.
    for(const x of [298,318,478,595,738])seam(c,x,0,x,768,x===298);
    for(const y of [66,121,522,681])seam(c,273,y,768,y);
    plate(c,327,224,49,76,62);
    plate(c,489,336,30,63,63);
    for(const y of [155,286,446,615]){
      c.fillStyle="#18262d99";
      c.beginPath();c.arc(308,y,2.4,0,tau);c.fill();
    }
    c.fillStyle="#35454c2d";
    c.fillRect(742,0,24,768);
  }
  return painted(top,.456,.131,lower);
}
function fin(slot:number){
  const c=field(1024,1152,"#8998a9");
  exercise(c,slot);
  // foil() maps span along U and chord along V with mirrored back faces.
  seam(c,222,0,222,1152);seam(c,512,0,512,1152);seam(c,906,0,906,1152,true);
  for(const y of [140,218,297,341,407,563,612,784,931,1033])seam(c,0,y,1024,y);
  for(const sign of [-1,1]){
    c.save();c.translate(635,576+sign*405);c.rotate(Math.PI*.5);
    c.scale(-1,2.21);
    c.fillStyle=slot===1?"#363f47":"#e6992d";c.font="bold 34px Noto Sans SC";c.textAlign="center";
    c.fillText(["50655","1031","61159"][slot],0,0);
    c.restore();
  }
  return painted(c,.446,.084);
}
function door(){
  const c=field(384,768,"#c3cdd3");
  for(const y of [4,145,452,759])seam(c,3,y,381,y,true);
  for(const x of [5,378])seam(c,x,0,x,768);
  for(let i=0;i<3;i++)plate(c,85,168+i*190,213,126,12+i);
  return painted(c,.493,.103);
}
export function named(ink:T.MeshStandardMaterial,name:string){
  ink.name=name;ink.userData.dynamic=true;return ink;
}

export class DragonFinish {
  readonly body=selectable(barrel);
  readonly planes=[-1,1].map(s=>selectable(slot=>wing(s,slot)));
  readonly canard=selectable(canard);
  readonly fin=selectable(fin);
  readonly door=door();
  readonly slate=color("#9eacb6",.438,.095);
  readonly light=color("#bdc9d1",.471,.117);
  readonly belly=color("#c8d1d6",.483,.115);
  readonly radome=color("#262833",.618,.044);
  readonly stencil=color("#ad372c",.541,.115);
  readonly core=named(color("#0d1216",.816,.084),"exhaust");
  readonly ring=named(color("#45342a",.54,.505),"hot ring");
  readonly black=color("#151a21",.733,.13);
  readonly cavity=color("#101720",.849,.08);
  readonly wall=color("#687476",.631,.264);
  readonly frame=color("#3d4a4f",.515,.434);
  readonly steel=color("#69757e",.38,.791);
  readonly chrome=color("#c7d1d8",.19,.851);
  readonly casing=color("#96897a",.39,.78);
  readonly hot=[color("#625f5b",.4,.745),color("#4c4a4b",.43,.765),color("#6b6258",.41,.746)];
  readonly dark=color("#383d45",.339,.657);
  readonly strut=color("#c1c1ae",.522,.37);
  readonly hub=color("#6d8477",.448,.363);
  readonly tire=color("#202326",.939,.028);
  readonly brass=color("#b38f54",.388,.56);
  readonly seat=color("#455449",.929,.016);
  readonly olive=color("#6b6b42",.918,.018);
  readonly ochre=color("#ceb754",.61,.113);
  readonly port=unlit("#ff431a");
  readonly starboard=unlit("#44f894");
  readonly white=unlit("#f8efcf");
  readonly glass=new T.MeshStandardMaterial({color:"#769698",transparent:true,opacity:.166,
    metalness:.22,roughness:.086,side:T.FrontSide,depthWrite:false});
  readonly cockpitGlass=new T.MeshStandardMaterial({color:"#97b5b9",transparent:true,opacity:.082,
    metalness:.114,roughness:.08,side:T.BackSide,depthWrite:false});
}

export function legend(text:string,w:number,h:number,ink="#e5e8d7",bg="#273034"){
  const c=canvas(w,h);
  c.fillStyle=bg;c.fillRect(0,0,w,h);
  c.fillStyle=ink;c.textAlign="center";c.textBaseline="middle";
  c.font="bold "+Math.round(h*.62)+"px Noto Sans SC";
  c.fillText(text,w*.5,h*.505,w*.94);
  return named(new T.MeshStandardMaterial({map:texture(c,4),roughness:.71,metalness:.1}),"engraving");
}
