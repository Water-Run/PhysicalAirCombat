// SPDX-License-Identifier: GPL-3.0-or-later
// Independent late-service grey F.6 markings. Panel and stencil positions
// use airframe stations. The Bruntingthorpe photograph is a reference only.
import {selectable} from "./finish";
import {canvas,color,randomSource,tau} from "./geometry";
import {joint,hatch,prime,painted} from "./finish";
import {LinerMaterials} from "./liner_parts";
import shell from "../../data/shells/Lightning-F6.json";
import fleet from "../../data/fleet.json";

type Sheet=CanvasRenderingContext2D;
export const lengthUV:[number,number]=[shell.barrel[0][0],shell.barrel.at(-1)![0]];
export const finUV:[number,number]=[3.281,9.014];
export const planDepth=10.38;
function paint(w:number,h:number,tone:string){
  const c=canvas(w,h);prime(c);c.fillStyle=tone;c.fillRect(0,0,w,h);return c;
}
function seam(c:Sheet,x:number,y:number,u:number,v:number,bold=false){
  c.beginPath();c.strokeStyle=bold?"#25303dc9":"#3039448f";
  c.lineWidth=bold?1.92:1.02;c.moveTo(x,y);c.lineTo(u,v);c.stroke();
  c.beginPath();c.lineWidth=.9;c.strokeStyle="#dce2e959";c.moveTo(x+1,y+1);c.lineTo(u+1,v+1);c.stroke();
  joint(c,x,y,u-x,v-y,bold);
}
function inspection(c:Sheet,x:number,y:number,w:number,h:number,lit=false){
  c.fillStyle=lit?"#a7b1b817":"#29374115";c.strokeStyle="#1826355e";c.lineWidth=1.43;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(h*.22,w*.18,12));c.fill();c.stroke();hatch(c,x,y,w,h);
  for(const a of [x+4,x+w-4])for(const b of [y+3,y+h-4]){
    c.fillStyle="#202c3766";c.fillRect(a-1,b-1,2.12,2.12);
    c.fillStyle="#c7d3da89";c.fillRect(a,b,1.62,1.62);
  }
}
function disc(c:Sheet,x:number,y:number,r:number,col:string){
  c.beginPath();c.fillStyle=col;c.arc(x,y,r,0,tau);c.fill();
}
function roundel(c:Sheet,x:number,y:number,r:number){
  disc(c,x,y,r,"#78a4ba");disc(c,x,y,r*.61,"#ca897f");disc(c,x,y,r*.576,"#be756c");
}
function grime(c:Sheet,seed:number){
  const next=randomSource(seed);
  for(let i=0;i<8500;i++){
    const t=next();
    c.fillStyle=t>.7?"#e4e7e717":"#1823320e";
    c.fillRect(next()*c.canvas.width,next()*c.canvas.height,.8+next()**5*18,.61+next()*1.26);
  }
}
import {camouflage} from "./squadron";
function interceptor(c:Sheet,slot:number,body=false){
  if(slot===1)camouflage(c,["#657178","#4b5846","#526051","#a5adb2"],body,2);
  if(slot===2){
    const {width:w,height:h}=c.canvas;
    c.fillStyle="#c2c5c3";c.fillRect(0,0,w,h);
    if(body){c.fillStyle="#b73a30";c.fillRect(0,h*.465,w,h*.07);}
  }
}

function body(slot:number){
  const w=4096,h=1536,c=paint(w,h,"#6c7884"),rng=randomSource(728);
  const loc=(z:number)=>w*(z-lengthUV[0])/(lengthUV[1]-lengthUV[0]);
  const g=c.createLinearGradient(0,0,0,h);
  for(const [u,col]of [[0,"#a5aaad"],[.13,"#979da1"],[.207,"#8d9498"],[.218,"#67727f"],
    [.288,"#596776"],[.499,"#62717f"],[.706,"#596877"],[.784,"#697582"],[.792,"#8a959f"],
    [.902,"#989fa6"],[1,"#a5aaad"]] as const)g.addColorStop(u,col);
  c.fillStyle=g;c.fillRect(0,0,w,h);
  interceptor(c,slot,true);
  c.fillStyle="#aeb5b9";c.fillRect(0,0,loc(-6.45),h);
  c.fillStyle="#53616e";c.fillRect(loc(6.892),0,w,h);
  const frames=[-6.701,-6.45,-6.05,-5.644,-5.176,-4.903,-4.423,-4.017,-3.704,-3.244,-2.925,
    -2.425,-1.88,-1.448,-.796,-.195,.252,.777,1.19,1.619,2.16,2.75,3.34,4.016,4.341,
    4.685,5.124,5.411,5.94,6.4,6.742,6.892,7.034,7.116];
  for(const [n,z] of frames.entries()){
    const x=loc(z);
    for(let j=0;j<18;j++){
      c.fillStyle=rng()<.5?"#2439460b":"#d1dce209";
      c.fillRect(x,j*h/18,loc(frames[n+1]??7.118)-x,h/18);
    }
    seam(c,x,0,x,h,n%5===0||n===8||n===29);
  }
  for(let j=1;j<18;j++)seam(c,0,h*j/18,w,h*j/18,j===5||j===13);
  for(const side of [-1,1]){
    const y=h*(.5+side*.25);
    const up=(dy:number)=>y-dy*side;
    for(const [k,z] of [-6.294,-5.907,-5.449,-5.072,-3.859,-3.004,-2.251,-1.671,-.593,.035,
      .671,.948,1.757,2.284,2.882,3.531,4.496,5.212,5.593,6.123,6.559].entries()){
      const u=loc(z),b=up(71-(k%3)*44);
      inspection(c,u,b,29+(k*17)%61,32+17*(k%3),k%4===0);
      if(k%4!==1){
        c.fillStyle="#293441";c.fillRect(u+6,b+7,20,3);c.fillRect(u+6,b+13,17,1);
        c.fillStyle="#abbac0";c.fillRect(u+6,b+17,13,1);
      }
    }
    for(const i of [0,1,4,7,9,10]){
      const x=loc(-2.671+i*.69);
      inspection(c,x,up(202)-19,99,38,i%3===0);
      c.fillStyle="#394754";c.fillRect(x+71,up(202)-3,18,4);
    }
    roundel(c,loc(-4.232),up(-31),62);
    c.save();c.translate(loc(5.792),up(-127));c.scale(-side,side);
    c.fillStyle="#e1e0d2";c.textAlign="center";c.textBaseline="middle";
    c.font="bold 58px Arial, sans-serif";c.fillText(["XR728","XS901","XR771"][slot],0,0,246);
    c.restore();
    c.save();c.translate(loc(-3.975),up(142));c.scale(-side,side);
    c.strokeStyle="#ddcb97";c.lineWidth=2.3;c.fillStyle="#b85546";
    c.beginPath();c.moveTo(0,25);c.lineTo(25,-15);c.lineTo(-25,-15);c.closePath();c.fill();c.stroke();
    c.fillStyle="#e0dbc2";c.font="bold 7px Arial";c.textAlign="center";c.fillText("DANGER",0,-6);
    c.fillStyle="#d0b354";c.fillRect(41,-2,51,13);c.fillStyle="#384555";c.fillText("RESCUE",66,8);
    c.restore();
    for(const z of [-5.502,-4.603,-1.927,1.34,3.589,4.898]){
      const x=loc(z);disc(c,x,up(-174),11,"#586169");disc(c,x,up(-174),8,"#273139");
      for(let i=0;i<6;i++){c.fillStyle="#b7b9ad";c.fillRect(x+19,up(-177)+i*2,6+i%3*3,1);}
    }
    for(let i=0;i<16;i++){
      const x=loc(-6.391+i*.836),v=up(268);
      c.fillStyle="#212936a6";c.fillRect(x,v,14,5);
      c.fillStyle="#bbc0bb";c.fillRect(x+2,v+6,8,1);
    }
  }
  grime(c,6501);return painted(c,.482,.252);
}
function fin(slot:number){
  const w=1536,h=3072,c=paint(w,h,"#636f7d");
  interceptor(c,slot);
  if(slot===2){c.fillStyle="#ae342e";c.fillRect(0,0,w,h);}
  const x=(y:number)=>w*y/shell.fin.at(-1)![0];
  for(const y of [.941,1.12,1.44,1.82,2.253,2.688,2.837,3.126,3.581,3.701,3.837])seam(c,x(y),0,x(y),h);
  for(const sign of [-1,1]){
    const at=(z:number)=>h*(.5+sign*(z-finUV[0])/finUV[1]);
    for(const z of [4.52,4.948,5.37,5.766,6.293,6.821,7.164])seam(c,0,at(z-.72),w,at(z+.377));
    for(let k=0;k<7;k++)inspection(c,x(1.144+k*.348),at(6.212+k*.072),36,46);
    c.save();c.translate(x(1.754),at(6.137));c.transform(0,-h/finUV[1]*.01,-w/3.885*.01,0,0,0);
    c.fillStyle="#b4bec1";c.fillRect(-21,1,42,35);
    c.fillStyle="#a76d6b";c.fillRect(-21,1,15,35);c.fillStyle="#7297ae";c.fillRect(-6,1,27,35);
    c.fillStyle="#3d5068";c.fillRect(-53,-52,104,19);disc(c,0,-42,19,"#3d5068");disc(c,0,-42,15,"#b6c2c6");
    c.fillStyle="#364e69";c.beginPath();c.moveTo(-12,-43);c.lineTo(-4,-45);c.lineTo(-5,-51);
    c.lineTo(1,-45);c.lineTo(11,-47);c.lineTo(7,-43);c.lineTo(12,-35);c.lineTo(5,-38);
    c.lineTo(-1,-41);c.lineTo(-10,-36);c.closePath();c.fill();
    c.fillStyle="#d2d1bf";c.textAlign="center";c.textBaseline="middle";
    c.font="bold 40px Arial, sans-serif";c.fillText(["JS","A","G"][slot],-sign*59,-147,56);
    c.restore();
  }
  c.fillStyle="#3a4656";c.fillRect(w-69,0,69,h);grime(c,1201);
  return painted(c,.497,.203);
}
function wings(side:number,slot:number){
  const w=1536,h=3008,top=paint(w,h,"#637180"),underside=paint(w,h,"#969fa6");
  interceptor(top,slot);if(slot===2)interceptor(underside,slot);
  const pos=(x:number)=>w*x/5.31,at=(z:number)=>h*(.5+z/planDepth);
  const ribs=fleet["Lightning-F6"].plan.ribs;
  for(const c of [top,underside]){
    for(let j=1;j<ribs.length;j++){
      const a=ribs[j-1],b=ribs[j];
      for(const u of [.024,.067,.196,.286,.449,.63,.706,.802,.931]){
        const z=(r:number[])=>r[1]*(1-u)+u*r[2];
        seam(c,pos(a[0]),at(z(a)),pos(b[0]),at(z(b)),u===.802||u===.067);
      }
      for(let i=0;i<3;i++){
        const r=a.map((v,k)=>v+(b[k]-v)*i/3);
        seam(c,pos(r[0]),at(r[1]),pos(r[0]),at(r[2]),!i);
      }
      const x=pos(a[0]+.045);
      for(const u of [.165,.348,.622]){
        const y=at(a[1]+(a[2]-a[1])*u);
        disc(c,x,y,16,"#25344270");disc(c,x,y,14,"#87929a");
        disc(c,x,y,12,c===top?"#5a6977":"#929ca3");
      }
    }
    for(const [x,z]of [[.924,-1.911],[1.217,-1.182],[1.621,-.652],[1.767,.181],[1.018,.234],[2.243,.834],[2.659,3.418],[3.819,2.748]]){
      inspection(c,pos(x),at(z),67,112);
    }
    for(let i=0;i<6;i++){
      const x=pos(1.1+i*.54),y=at(-2.483+i*.978);
      c.fillStyle=top===c?"#c0c7b7":"#464f54";c.textAlign="center";c.font="bold 10px Arial";
      c.fillText("NO STEP",x,y,59);
    }
    if(c===top){
      roundel(c,pos(3.907),at(3.16),144);
      c.strokeStyle="#a3a88c";c.lineWidth=2;
      c.beginPath();c.moveTo(pos(.84),at(-2.49));c.lineTo(pos(2.192),at(-.084));
      c.lineTo(pos(2.192),at(2.263));c.lineTo(pos(.831),at(.684));c.stroke();
    }else{
      c.save();c.translate(pos(3.941),at(3.746));c.scale(-side,1);
      c.fillStyle="#273041";c.font="bold 98px Arial, sans-serif";c.textAlign="center";c.fillText(["XR728","XS901","XR771"][slot],0,0,433);c.restore();
    }
    grime(c,992+side);
  }
  return painted(top,.482,.245,underside);
}
function tank(){
  const c=paint(2048,1152,"#90979a");
  for(const x of [89,174,288,409,434,535,591,671,878,1109,1355,1428,1512,1610,1822,1924])
    seam(c,x,0,x,1152,x===434||x===1355);
  for(let i=1;i<11;i++)seam(c,0,i*96,2048,i*96);
  for(const s of [-1,1]){
    const y=576+s*361;
    for(const x of [257,456,702,1142,1519,1745])inspection(c,x,y,76,39,x===702);
    c.fillStyle="#575e61";c.fillRect(779,y-36,102,6);c.fillRect(787,y-24,75,3);
  }
  grime(c,88);return painted(c,.487,.224);
}
export class LightningFinish extends LinerMaterials{
  readonly barrel=selectable(body);
  readonly reservoir=tank();
  readonly fin=selectable(fin);
  readonly wing=[-1,1].map(s=>selectable(slot=>wings(s,slot)));
  readonly camo=color("#61707e",.447,.246);
  readonly edge=color("#788493",.416,.324);
  readonly belly=color("#979fa3",.515,.256);
  readonly seal=color("#d3a34b",.625,.067);
  readonly radome=color("#786548",.545,.105);
  readonly exhaust=color("#5e5755",.35,.763);
  readonly hot=color("#685b57",.467,.581);
  readonly canopy=color("#28313c",.667,.161);
  readonly flightSuit=color("#626655",.655,.094);
  readonly harness=color("#b4b6a6",.709,.075);
  readonly visor=color("#19222b",.148,.441);
  readonly warning=color("#a34738",.529,.158);
}
