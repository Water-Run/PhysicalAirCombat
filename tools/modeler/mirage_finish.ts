// SPDX-License-Identifier: GPL-3.0-or-later
// Independent blue-grey scheme for the single-seat 2046. All markings
// and material relief are drawn here. No photograph is mapped to the mesh.
import {canvas,color,randomSource,tau} from "./geometry";
import {joint,hatch,prime,painted,selectable} from "./finish";
import {insignia} from "./squadron";
import {LinerMaterials} from "./liner_parts";
import shell from "../../data/shells/Mirage-2000-5.json";
import fleet from "../../data/fleet.json";
type Sheet=CanvasRenderingContext2D;

export const bodyUV:[number,number]=[shell.barrel[0][0],shell.barrel.at(-1)![0]];
export const finUV:[number,number]=[.799,10.123];
export const planDepth=8.813;
const grey="#b9c1c6",blue="#899ba9",light="#bfc5c8",ink="#52616c",rust="#ad4737";
const span=fleet["Mirage-2000-5"].span_m*.5;
function sheet(w:number,h:number,base:string){
  const c=canvas(w,h);prime(c);c.fillStyle=base;c.fillRect(0,0,w,h);return c;
}
function stroke(c:Sheet,x:number,y:number,u:number,v:number,dark=false){
  c.lineWidth=dark?1.81:1.03;c.strokeStyle=dark?"#303944b7":"#2e394a73";
  c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke();
  c.lineWidth=.81;c.strokeStyle="#f6f5f36c";
  c.beginPath();c.moveTo(x+.95,y+1.03);c.lineTo(u+.95,v+1.03);c.stroke();
  joint(c,x,y,u-x,v-y,dark);
}
function door(c:Sheet,x:number,y:number,w:number,h:number,plate=false){
  c.strokeStyle="#3f505d9e";c.fillStyle=plate?"#f7fbff1c":"#31435613";c.lineWidth=1.41;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(w*.19,h*.21,14));c.fill();c.stroke();
  hatch(c,x,y,w,h);
  for(const a of [x+4,x+w-5])for(const b of [y+4,y+h-5]){
    c.fillStyle="#485662";c.fillRect(a,b,2,2);c.fillStyle="#f1f4f3";c.fillRect(a+1,b+1.33,2.3,1.31);
  }
}
function spot(c:Sheet,x:number,y:number,r:number,fill:string){
  c.fillStyle=fill;c.beginPath();c.arc(x,y,r,0,tau);c.fill();
}
function roundel(c:Sheet,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.scale(r,r);
  spot(c,0,0,1,"#6d8191");
  c.beginPath();
  for(let j=0;j<24;j++){
    const a=tau*j/24;
    const d=j%2?.377:.834;
    if(!j)c.moveTo(d,0);else c.lineTo(d*Math.cos(a),d*Math.sin(a));
  }
  c.closePath();c.fillStyle="#c2cace";c.fill();
  spot(c,0,0,.406,"#6d8191");spot(c,0,0,.341,"#c8ced0");
  c.restore();
}
function weather(c:Sheet,n:number){
  const seed=randomSource(n);
  for(let j=0;j<6100;j++){
    c.fillStyle=seed()<.74?"#2532440d":"#ffffff1c";
    c.fillRect(c.canvas.width*seed(),c.canvas.height*seed(),1.08+18*seed()**6,.91+seed()*.55);
  }
}
// Broad sprayed patches. The hue and the edge fall-off come from the
// same contour, mirrored with slightly different phases on each side.
function patch(c:Sheet,x:number,y:number,rx:number,ry:number,a:number,seed:number,col=blue){
  c.save();c.translate(x,y);c.rotate(a);c.scale(rx,ry);
  c.fillStyle=col;
  for(let j=0;j<5;j++){
    c.globalAlpha=j<4?.241:1.;c.beginPath();
    for(let i=0;i<160;i++){
      const v=tau*i/160;
      const r=1+.115*Math.cos(3*v+seed)+.071*Math.sin(5*v-seed*.56)+.027*Math.sin(v*9+seed*1.3)-.009*j;
      if(i)c.lineTo(r*Math.cos(v),r*Math.sin(v));else c.moveTo(r,0);
    }
    c.closePath();c.fill();
  }
  c.restore();
}
function fuselage(slot:number){
  const w=4096,h=1536,c=sheet(w,h,grey),random=randomSource(2046);
  const at=(z:number)=>w*(z-bodyUV[0])/(bodyUV[1]-bodyUV[0]);
  const wash=c.createLinearGradient(0,0,0,h);
  for(const [n,t]of [[0,light],[.2,"#b8c1c5"],[.36,"#b4bec5"],[.5,"#b6bfc5"],[.74,"#b7c2c9"],[1,light]] as const)wash.addColorStop(n,t);
  c.fillStyle=wash;c.fillRect(0,0,w,h);
  for(const s of [-1,1]){
    patch(c,at(-3.34),h*(.5+s*.107),503,241,s*.637,s*47);
    patch(c,at(-1.687),h*(.5+s*.227),251,126,-s*.312,48);
    patch(c,at(.803),h*(.5+s*.113),596,318,-s*.552,11);
    patch(c,at(3.92),h*(.5+s*.211),352,193,s*.537,8);
    patch(c,at(5.402),h*(.5+s*.172),397,308,s*1.19,6);
    patch(c,at(-3.991),h*(.5+s*.216),211,146,-.477*s,9,grey);
    patch(c,at(3.471),h*(.5+s*.145),216,160,.362*s,9,grey);
  }
  c.fillStyle="#738491";c.fillRect(0,0,at(-6.21),h);
  c.fillStyle="#5a6874";c.fillRect(0,0,at(-7.944),h);
  for(const axis of [0,1,2,3]){
    c.fillStyle="#657581";c.fillRect(0,h*(.125+.25*axis),at(-6.21),2.31);
  }
  for(const z of [-6.22,-6.186,-5.766,-5.475,-5.126,-4.683,-4.131,-3.745,-3.325,-2.99,
    -2.495,-1.941,-1.532,-1.018,-.477,-.061,.445,.806,1.384,1.724,2.114,2.568,
    2.827,3.004,3.442,3.821,4.361,4.78,5.162,5.524,5.608]){
    const u=at(z);stroke(c,u,0,u,h,z===3.442||z===-6.22||z===-2.495);
    for(let j=0;j<16;j++){
      const dx=random()*46+25;
      c.fillStyle=random()<.5?"#ffffff09":"#1b213709";
      c.fillRect(u+1,h*j/16,dx,h/16);
    }
  }
  for(let j=1;j<18;j++)stroke(c,at(-6.208),h*j/18,w,h*j/18,j%7===0);
  for(const side of [-1,1]){
    const center=h*(.5+side*.25);
    const y=(n:number)=>center+n*side;
    for(const [j,[z,b,du,dv]]of [[-5.972,-174,46,43],[-5.674,-56,77,103],
      [-5.121,38,83,54],[-4.971,-161,168,39],[-4.33,117,57,52],
      [-4.005,-57,53,60],[-3.516,-167,82,48],[-2.438,-218,129,126],
      [-2.006,181,53,38],[-.964,169,63,86],[.157,-127,94,47],[.481,-68,85,53],
      [1.678,182,49,32],[2.146,-156,96,74],[2.802,-208,37,59],[3.468,-86,61,76],
      [4.489,-179,52,66],[4.942,86,93,107],[5.198,-122,65,83]].entries())
      door(c,at(z),y(b)-dv*.5,du,dv,j%3===1);
    for(const z of [-5.97,-5.841,-2.369,.762,1.68,2.759,4.169,4.681,5.185]){
      spot(c,at(z),y(113),12,"#5d6971");spot(c,at(z),y(113),9,"#b6bec6");
      for(let j=0;j<4;j++){c.fillStyle=ink;c.fillRect(at(z)+19,y(113)-7+j*3,18-(j%2)*5,1.08);}
    }
    c.save();c.translate(at(-4.818),y(43));c.scale(-side,side*.799);
    c.fillStyle="#5b6771";c.font="italic 600 73px serif";c.textAlign="center";
    c.fillText("Mirage 2000-5",0,0,382);
    c.strokeStyle=ink;c.lineWidth=2.25;c.beginPath();c.moveTo(-163,11);
    c.bezierCurveTo(-87,7,-70,17,46,5);c.stroke();c.restore();
    c.save();c.translate(at(-4.047),y(-61));c.scale(-side,side);
    c.fillStyle=rust;c.strokeStyle="#e9ebe1";c.lineWidth=4;
    c.beginPath();c.moveTo(-37,-21);c.lineTo(37,-21);c.lineTo(0,41);c.closePath();c.fill();c.stroke();
    c.fillStyle="#f4e9c7";c.textAlign="center";c.font="bold 11px Arial";
    c.fillText("DANGER",0,-6,47);c.fillText("SEAT",0,9,22);c.restore();
    if(slot){
      insignia(c,slot===1?"tw":"fr",at(4.416),y(-10),76);
      if(slot===2){
        c.save();c.translate(at(-5.123),y(151));c.scale(-side,side);
        c.fillStyle="#435163";c.font="bold 62px Arial";c.textAlign="center";c.fillText("2‑EA",0,0);c.restore();
      }
    }else roundel(c,at(4.416),y(-10),72);
    c.save();c.translate(at(-6.011),y(25));c.scale(-side,side);
    c.font="bold 18px Arial";c.fillStyle=ink;c.fillText("R D Y",-27,7,57);c.restore();
    c.fillStyle="#3e4e5b";c.fillRect(at(4.026),y(91),171,14);
    for(let j=0;j<15;j++){c.fillStyle="#9aa3aa";c.fillRect(at(4.026)+j*11.3,y(91)+1,3,13);}
    for(const z of [-5.122,-3.765,.463,1.606,3.614,4.697,5.331]){
      c.strokeStyle="#a54d40";c.lineWidth=1.72;c.beginPath();c.ellipse(at(z),y(-128),16,8,0,0,tau);c.stroke();
    }
  }
  weather(c,71);return painted(c,.552,.204);
}

function dorsal(){
  const w=2048,h=1024,c=sheet(w,h,grey);
  const fore=shell.spine[0][0],length=shell.spine.at(-1)![0]-fore;
  const x=(z:number)=>w*(z-fore)/length;
  patch(c,x(-1.67),h*.47,439,413,.11,8);
  patch(c,x(.296),h*.55,376,460,-.2,5);
  for(const z of [-3.196,-2.496,-2.213,-1.654,-.916,-.38,.233,.922,1.257,1.787,2.019])
    stroke(c,x(z),0,x(z),h,z===-3.196);
  for(const side of [-1,1]){
    const y=(v:number)=>h*(.5+v*side/tau);
    stroke(c,0,y(1.345),w,y(1.345));
    c.save();c.translate(x(-2.657),y(.894));c.scale(-side,side);
    c.fillStyle="#e2b648";c.strokeStyle="#6e6044";c.lineWidth=1.4;
    c.beginPath();c.moveTo(131,-17);c.lineTo(-83,-17);c.lineTo(-83,-33);
    c.lineTo(-118,0);c.lineTo(-83,33);c.lineTo(-83,17);c.lineTo(131,17);
    c.closePath();c.fill();c.stroke();c.restore();
    c.save();c.translate(x(-2.644),y(.894));c.scale(-side,side);
    c.fillStyle="#4a483b";c.font="bold 19px Arial";c.textAlign="center";
    c.fillText("RESCUE",0,6);c.restore();
    c.save();c.translate(x(-3.069),y(1.236));c.fillStyle="#323842";c.fillRect(-34,-24,68,48);
    c.fillStyle="#ddae4e";
    for(let j=0;j<3;j++)for(let k=0;k<6;k++)c.fillRect(-27+k*9,-17+j*13,6,5);
    c.restore();
  }
  weather(c,610);
  return painted(c,.545,.187);
}
function vertical(slot:number){
  const w=1392,h=3072,c=sheet(w,h,grey);
  const scale=shell.fin.at(-1)![0];
  const x=(n:number)=>n*w/scale;
  for(const s of [-1,1]){
    const y=(z:number)=>h*(.5+s*(z-finUV[0])/finUV[1]);
    patch(c,x(1.72),y(5.12),500,205,-s*.24,4);
    patch(c,x(.5),y(1.72),130,175,s*.2,5);
    if(slot===1){
      for(const [d,tone] of [[0,"#cfaa57"],[.075,"#f3eee3"],[.132,"#203f71"]] as const){
        c.beginPath();c.moveTo(x(.37+d),y(1.125));
        c.bezierCurveTo(x(.91+d),y(3.928),x(.065+d),y(4.09),x(1.02+d),y(5.84));
        c.lineTo(w,y(5.84));c.lineTo(w,y(1.125));c.closePath();c.fillStyle=tone;c.fill();
      }
      c.save();c.translate(x(1.948),y(4.634));c.scale(w/scale,h/finUV[1]);
      insignia(c,"tw",0,0,.329);c.restore();
    }else if(slot===2){
      for(const [k,col] of ["#213e73","#efefea","#b7353f"].entries()){
        c.fillStyle=col;c.fillRect(x(.52),y(5.045+.174*k),x(2.09),s*.175*h/finUV[1]);
      }
    }
    for(const t of [1.934,2.884,3.438,4.213,5.01,5.173])
      stroke(c,x(.61),y(t),x(2.85),y(t+.12));
    for(const v of [.817,1.254,1.623,1.943,2.22,2.361,2.496,2.734,2.883])
      stroke(c,x(v),y(1.337),x(v),y(5.801));
    for(const v of [1.081,2.083])door(c,x(v),y(4.651),59,29);
    c.save();c.translate(x(1.332),y(4.241));
    c.transform(0,-h/finUV[1]*.01,-w/scale*.01,0,0,0);
    c.fillStyle=slot===1?"#faf3df":slot===2?"#353f4d":"#66727f";c.font="bold 35px Arial";c.textAlign="center";
    c.fillText(["2046","2035","46"][slot],0,0,84);c.font="bold 18px Arial";c.fillText(["EI46","EI35","5F"][slot],0,28,49);
    c.restore();
    for(let j=0;j<18;j++)stroke(c,x(1.935+.023*j),y(3.892+.026*j),
      x(2.011+.023*j),y(3.809+.026*j));
  }
  weather(c,849);return painted(c,.561,.198);
}
function wings(s:number,slot:number){
  const w=1536,h=2944,upper=sheet(w,h,grey),lower=sheet(w,h,light);
  const ribs=fleet["Mirage-2000-5"].plan.ribs;
  const u=(x:number)=>w*x/span,v=(z:number)=>h*(.5+z/planDepth);
  patch(upper,u(1.362),v(-1.743),407,385,s*.314,1.933);
  patch(upper,u(2.718),v(2.251),397,546,-.461,28);
  patch(upper,u(.393),v(.578),522,649,.213,3.725);
  patch(upper,u(4.321),v(3.19),264,351,.631,4.971);
  for(const c of [upper,lower]){
    for(let k=1;k<ribs.length;k++){
      const a=ribs[k-1],b=ribs[k];
      for(const f of [.04,.115,.224,.335,.539,.697,.773,.802,.959]){
        stroke(c,u(a[0]),v(a[1]+f*(a[2]-a[1])),u(b[0]),v(b[1]+f*(b[2]-b[1])),f===.802||f===.115);
      }
      for(let j=0;j<3;j++){
        const r=a.map((p,i)=>p+(b[i]-p)*j/3);
        stroke(c,u(r[0]),v(r[1]),u(r[0]),v(r[2]));
      }
    }
    for(const [x,z]of [[1.203,-.408],[1.381,-.511],[1.487,2.196],[2.513,1.093],[2.692,2.452],
      [3.313,2.442],[3.436,2.716],[3.778,3.059]]){
      spot(c,u(x),v(z),22,"#46525e83");spot(c,u(x),v(z),20,"#aab6bd");
      spot(c,u(x),v(z),4,"#75828d");hatch(c,u(x)-11,v(z)-11,22,22);
    }
    for(const [x,z]of [[1.087,-.961],[1.346,2.323],[2.113,1.481],[2.481,2.362],[3.604,3.211]])
      door(c,u(x),v(z),74,106);
    c.fillStyle="#bc594a";c.fillRect(w-38,0,38,h);
    if(c===upper){
      c.strokeStyle="#b35956";c.lineWidth=3;c.setLineDash([17,9]);
      c.beginPath();c.moveTo(u(1.151),v(-1.418));c.lineTo(u(2.669),v(1.054));
      c.lineTo(u(2.266),v(2.716));c.lineTo(u(.826),v(2.739));c.stroke();c.setLineDash([]);
      for(const [x,z]of [[1.454,2.811],[2.154,2.808],[2.486,1.193],[3.106,2.147],[3.337,3.576]]){
        c.fillStyle=ink;c.font="bold 12px Arial";c.fillText("NO STEP",u(x),v(z),63);
      }
      if(slot)insignia(c,slot===1?"tw":"fr",u(2.981),v(2.416),133);
      else roundel(c,u(2.981),v(2.416),133);
    }
    weather(c,644+s);
  }
  return painted(upper,.572,.18,lower);
}
function diffuser(side:number){
  const c=sheet(1792,1408,grey);
  patch(c,468,704+side*247,787,404,side*.26,3);
  patch(c,1433,704+side*221,486,466,-side*.325,6);
  const y=(v:number)=>704+side*v;
  c.fillStyle="#768b99";c.fillRect(0,0,49,1408);
  c.fillStyle="#a3adb1";c.fillRect(13,0,7,1408);
  for(const x of [16,52,179,282,465,631,791,947,1140,1328,1463,1596,1683])stroke(c,x,0,x,1408);
  for(const j of [-6,-5,-3,-1,0,1,3,5,6])stroke(c,0,704+j*96,1792,704+j*96);
  for(const [x,k,w,h] of [[92,164,65,67],[209,138,93,81],[348,344,54,102],[617,208,117,96],
    [688,392,136,81],[921,352,88,53],[1463,117,128,61]])door(c,x,y(k)-h*.5,w,h);
  c.fillStyle="#45545a";c.fillRect(123,y(149)-23,64,43);
  c.fillStyle=rust;c.fillRect(117,y(149)-25,8,47);
  c.fillStyle="#9ba5ae";
  for(let i=0;i<4;i++)c.fillRect(131+i*14,y(149)-21,2,39);
  c.fillStyle=rust;c.fillRect(276,y(214),54,5);
  c.fillStyle="#405164";c.fillRect(477,y(414),79,16);
  weather(c,652+side);
  return painted(c,.536,.21);
}
export class MirageFinish extends LinerMaterials{
  readonly body=selectable(fuselage);
  readonly spine=dorsal();
  readonly diffuser=[diffuser(-1),diffuser(1)];
  readonly fin=selectable(vertical);
  readonly wing=[-1,1].map(s=>selectable(slot=>wings(s,slot)));
  readonly upper=color(grey,.531,.223);
  readonly slate=color(blue,.539,.238);
  readonly belly=color(light,.548,.233);
  readonly ink=color(ink,.521,.229);
  readonly warning=color(rust,.518,.141);
  readonly seal=color("#c5b481",.711,.054);
  readonly visor=color("#203336",.228,.27);
  readonly canopy=color("#282e33",.477,.198);
  readonly rubberBlack=color("#151a1e",.819,.073);
  readonly display=color("#303939",.553,.185);
  readonly rim=color("#465054",.524,.236);
  readonly seatPad=color("#535b4a",.718,.054);
  readonly leather=color("#4c5140",.773,.083);
  readonly harness=color("#999988",.786,.058);
  readonly cockpit=color("#4c585a",.675,.143);
  readonly button=color("#262c2c",.747,.139);
  readonly yellow=color("#dec062",.56,.138);
  readonly hot=color("#565656",.40,.62);
  readonly exhaust=color("#7d7f81",.33,.70);
  readonly petal=color("#747675",.327,.763);
}
