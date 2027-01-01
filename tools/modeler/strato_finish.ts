// SPDX-License-Identifier: GPL-3.0-or-later
// Boeing 60-0024. Paint and relief are authored in station coordinates.
// The photographic reference is never used as a texture atlas.
import {selectable} from "./finish";
import {canvas,color,randomSource,tau} from "./geometry";
import {hatch,joint,painted,prime} from "./finish";
import {LinerMaterials} from "./liner_parts";
import shape from "../../data/shells/B-52H.json";
type Sheet=CanvasRenderingContext2D;
export const bodyUV:[number,number]=[shape.barrel[0][0],shape.barrel.at(-1)![0]];
export const finUV:[number,number]=[19.21,22.14];
const dark="#212632",ink="#202936",grey="#525d6c";
function field(w:number,h:number,coat=grey){
  const c=canvas(w,h);prime(c);c.fillStyle=coat;c.fillRect(0,0,w,h);return c;
}
function seam(c:Sheet,x:number,y:number,u:number,v:number,heavy=false){
  c.strokeStyle=heavy?"#182333b9":"#2530407c";
  c.lineWidth=heavy?1.61:1.04;c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.stroke();
  c.strokeStyle="#99a0af49";c.lineWidth=.74;c.beginPath();c.moveTo(x+.84,y+.84);c.lineTo(u+.84,v+.84);c.stroke();
  joint(c,x,y,u-x,v-y,heavy);
}
function service(c:Sheet,x:number,y:number,w:number,h:number){
  c.fillStyle="#27344434";c.strokeStyle="#1e293894";c.lineWidth=1.72;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(w*.12,9));c.fill();c.stroke();hatch(c,x,y,w,h);
}
function insignia(c:Sheet,x:number,y:number,r:number){
  c.save();c.translate(x,y);c.scale(r,r);
  c.fillStyle=ink;c.fillRect(-1.82,-.363,3.64,.726);
  c.fillStyle="#73808a";c.fillRect(-1.74,-.277,3.48,.554);
  c.fillStyle=ink;c.fillRect(-1.76,-.094,3.52,.188);c.beginPath();c.arc(0,0,1.024,0,tau);c.fill();
  c.fillStyle="#79858e";c.beginPath();
  for(let j=0;j<10;j++){
    const angle=-Math.PI/2+j*Math.PI/5;
    const len=j%2?.391:.929;
    const px=Math.cos(angle)*len,py=Math.sin(angle)*len;
    if(j)c.lineTo(px,py);else c.moveTo(px,py);
  }
  c.closePath();c.fill();c.restore();
}
import {camouflage,insignia as starAndBar} from "./squadron";
function strategic(c:Sheet,slot:number,body=false){
  if(slot===1)camouflage(c,["#656d72","#434f57","#55616b","#484f55"],body,1.76);
  if(slot===2){
    const {width:w,height:h}=c.canvas;
    c.fillStyle="#b4b9b8";c.fillRect(0,0,w,h);
    if(body){
      c.fillStyle="#f0f0e6";c.fillRect(0,0,w,h*.25);c.fillRect(0,h*.75,w,h*.25);
    }
  }
}

function livery(slot:number){
  const w=4096,h=1152,c=field(w,h),seed=randomSource(600024);
  const pos=(z:number)=>w*(z-bodyUV[0])/(bodyUV[1]-bodyUV[0]);
  const paint=c.createLinearGradient(0,0,0,h);
  for (const [u,tone] of [[0,"#49525f"],[.22,"#505966"],[.405,"#566171"],
    [.5,"#5a6574"],[.66,"#545e6e"],[.89,"#4c5665"],[1,"#49525f"]] as const)paint.addColorStop(u,tone);
  c.fillStyle=paint;c.fillRect(0,0,w,h);
  strategic(c,slot,true);
  for(let z=-19.05;z<27.9;z+=.663){
    const x=pos(z);
    for(let j=0;j<14;j++){
      c.fillStyle=seed()<.5?"rgba(7,11,17,"+(.006+seed()*.024)+")":"rgba(211,221,237,"+(.005+seed()*.012)+")";
      c.fillRect(x,h*j/14,pos(z+.663)-x,h/14);
    }
    seam(c,x,0,x,h);
  }
  for(const z of [-18.34,-17.32,-16.49,-14.41,-13.6,-12.13,-11.49,-7.079,-4.59,3.89,6.1,9.95,10.998,16.,21.44,24.85,26.72])
    seam(c,pos(z),0,pos(z),h,true);
  for(let k=1;k<14;k++)seam(c,4,k*h/14,w-3,k*h/14,k%5===0);
  c.fillStyle="#53606e";c.fillRect(0,0,pos(-18.425),h);
  seam(c,pos(-18.425),0,pos(-18.425),h,true);
  for(const side of [-1,1]){
    const y=h*(.5+side*.243);
    for(const [z,off,b,d] of [[-17.73,46,52,34],[-16.331,62,48,42],[-14.417,71,27,47],
        [-13.971,-56,49,79],[-11.61,-36,35,62],[-10.112,-.5,49,70],[-4.225,17,87,55],
        [1.12,6,92,42],[4.37,68,57,50],[5.421,-37,32,44],[6.522,61,98,37],[9.426,-77,42,96],
        [14.378,-41,62,55],[19.205,15,39,27],[21.738,-22,55,44],[25.964,18,39,39]]) {
      service(c,pos(z),y+off,b,d);
    }
    c.save();c.translate(pos(-14.573),y-side*29);c.scale(-side,.726*side);
    c.textAlign="center";c.textBaseline="middle";c.font="bold 43px Arial, sans-serif";
    c.fillStyle=dark;c.fillText(["0024","0036","0058"][slot],0,0,92);
    c.fillStyle="#303743";c.fillRect(3,42,37,1.3);c.fillRect(13,46,25,1.3);
    c.restore();
    c.save();c.translate(pos(-15.516),y-side*38);c.scale(-side,.86*side);
    c.fillStyle="#a9b3be";c.beginPath();c.moveTo(-18,-15);c.lineTo(18,-15);
    c.lineTo(15,8);c.quadraticCurveTo(14,14,0,21);c.quadraticCurveTo(-15,15,-16,7);c.closePath();c.fill();
    c.fillStyle="#677987";c.fillRect(-14,-12,28,19);
    for(const x of [-10,-3,4,11]){c.fillStyle="#ced0ce";c.fillRect(x-1,-11,2.5,10);}
    c.fillStyle="#8693a1";c.fillRect(-12,5,24,4);
    c.restore();
    c.save();c.translate(pos(-16.025),y-side*146);c.scale(-side,side);
    c.fillStyle="#9c584c";c.beginPath();c.moveTo(-15,-6);c.lineTo(14,-5);
    c.lineTo(8,9);c.lineTo(3,2);c.closePath();c.fill();c.restore();
    c.save();c.translate(pos(11.754),y);c.scale(-side,1.22*side);if(slot===2)starAndBar(c,"us",0,0,28);else insignia(c,0,0,28);c.restore();
    for(const z of [-15.96,-15.37,-7.181,-5.5,1.271,3.97,11.177,13.81,19.24,22.44,24.41]){
      c.fillStyle="#9da596";c.fillRect(pos(z),y+44,11,2);
      c.fillStyle=ink;c.fillRect(pos(z),y+47,10,1);
    }
  }
  // Flush dorsal receiver with the hatch shut.
  service(c,pos(-14.934),h*.5-34,155,68);
  c.fillStyle="#2d3b49";c.fillRect(pos(-14.848),h*.5-29,137,58);
  c.strokeStyle="#91968c";c.lineWidth=2;c.strokeRect(pos(-14.74),h*.5-23,118,46);
  return painted(c,.648,.133);
}
function tail(slot:number){
  const w=1536,h=3072,c=field(w,h,"#56616f");
  strategic(c,slot);
  if(slot){c.fillStyle=slot===1?"#792f2b":"#24476c";c.fillRect(w*.875,0,w*.093,h);}
  const height=shape.fin.at(-1)![0];
  const x=(y:number)=>w*y/height;
  for(let k=0;k<=12;k++)seam(c,x(1.7+k*.589),0,x(1.7+k*.589),h,k%4===0);
  for(const side of [-1,1]){
    const at=(z:number)=>h*(.5+side*(z-finUV[0])/finUV[1]);
    for(const z of [17.83,18.993,19.832,21.061,22.841,23.977,24.817,25.488,25.967])seam(c,0,at(z),w,at(z));
    for(const y of [2.67,3.98,5.46,6.174,7.008])service(c,x(y),at(24.112),45,52);
    c.save();c.translate(x(5.274),at(22.942));
    c.transform(0,-h/finUV[1],-w/height,0,0,0);c.scale(.01,.01);
    c.fillStyle="#1d2632";c.textAlign="center";c.textBaseline="middle";
    c.font="bold 97px Arial, sans-serif";c.fillText(["LA","MT","USAF"][slot],0,-64,129);
    c.font="bold 57px Arial, sans-serif";c.fillText(["024","036","058"][slot],-2,38,128);
    c.font="bold 19px Arial, sans-serif";c.fillText("AF",-75,25,31);c.fillText("60",-75,47,31);
    c.restore();
  }
  c.fillStyle="#353d49";c.fillRect(w-38,0,38,h);
  c.fillStyle="#887d48";c.fillRect(w-47,0,8,h);
  return painted(c,.603,.128);
}
function wing(side:number,slot:number){
  const upper=field(2048,768,"#596574"),lower=field(2048,768,"#515b69");
  strategic(upper,slot);
  if(slot===2){lower.fillStyle="#eeeede";lower.fillRect(0,0,2048,768);}
  for(const c of [upper,lower]){
    c.fillStyle="#47515c";c.fillRect(0,0,2048,67);
    for(const y of [46,71,182,217,244,358,476,536,576,645,733])seam(c,0,y,2048,y,y===217||y===536);
    for(let x=97;x<2040;x+=53)seam(c,x,0,x,768,x%4===0);
    for(let x=132;x<1914;x+=85)service(c,x,378,56,49);
    for(const x of [212,414,1078,1538,1789]){
      c.strokeStyle="#263744";c.lineWidth=2;c.beginPath();c.arc(x,294,15,0,tau);c.stroke();
    }
    if((c===upper)===(side<0)){
      c.save();c.translate(1392,486);c.scale(side,1.84);if(slot===2)starAndBar(c,"us",0,0,69);else insignia(c,0,0,69);c.restore();
    }
    c.fillStyle="#293646";c.fillRect(2042,0,6,768);
  }
  return painted(upper,.592,.134,lower);
}
export class StratofortressFinish extends LinerMaterials {
  readonly body=selectable(livery);
  readonly rim=color("#858c92",.433,.611);
  readonly wing=[-1,1].map(s=>selectable(slot=>wing(s,slot)));
  readonly fin=selectable(tail);
  override readonly bare=color("#505e69",.564,.172);
  override readonly silver=color("#54606d",.588,.142);
  readonly edge=color("#454e59",.523,.203);
  readonly blank=color("#576170",.626,.133);
  readonly stain=color("#424851",.631,.213);
  readonly bluing=color("#44454a",.438,.503);
  readonly hot=color("#6a625f",.387,.527);
  readonly pit=color("#46504a",.565,.092);
  readonly olive=color("#5e6452",.699,.089);
  readonly panel=color("#2d353a",.619,.173);
  readonly sand=color("#a99c77",.623,.084);
  readonly fire=color("#82362c",.65,.131);
}
