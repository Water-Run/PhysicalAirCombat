// SPDX-License-Identifier: GPL-3.0-or-later
// Original fitting for the belly panels. The same aircraft-space projection
// is used on the detachable fairing doors, avoiding a second overlaid mesh.
import {canvas} from "../geometry";
import {prime,joint,hatch,painted} from "../finish";

type Sheet=CanvasRenderingContext2D;
type UV=[number,number];
export const fairingUV=(x:number,z:number):UV=>[(z+10.)/22.5,.5-x/8];

function seam(c:Sheet,x:number,y:number,u:number,v:number,heavy=false){
  joint(c,x,y,u-x,v-y,heavy);
  c.beginPath();c.moveTo(x,y);c.lineTo(u,v);
  c.lineWidth=heavy?2.1:1.35;c.strokeStyle=heavy?"#374551ad":"#48566686";c.stroke();
  c.save();c.translate(x,y);c.rotate(Math.atan2(v-y,u-x));
  c.fillStyle="#354658a0";
  for(let t=5;t<Math.hypot(u-x,v-y)-2;t+=9)c.fillRect(t,3.7,1.6,1.6);
  c.restore();
}

function cover(c:Sheet,x:number,y:number,w:number,h:number){
  hatch(c,x,y,w,h);
  c.beginPath();c.roundRect(x,y,w,h,Math.min(h*.18,8));
  c.fillStyle="#a9b7bf54";c.fill();c.strokeStyle="#475968ce";c.lineWidth=1.6;c.stroke();
  c.fillStyle="#536375";
  c.fillRect(x+w*.32,y+5,w*.36,2.4);
  for(const u of [x+4,x+w-6])for(const v of [y+4,y+h-6])c.fillRect(u,v,2,2);
}

export function fairingFinish(){
  const w=2304,h=1024,c=canvas(w,h);
  prime(c);
  c.fillStyle="#c7d0d8";c.fillRect(0,0,w,h);
  const at=(x:number,z:number):UV=>[(z+10.)*w/22.5,h*(.5+x/8)];
  const panel=(a:number,b:number,d:number,e:number,heavy=false)=>seam(c,...at(a,b),...at(d,e),heavy);
  for(const z of [-7.5,-5.6,-3.74,-1.97,-.35,1.3,4.8,6.26,7.96,9.35]){
    panel(-3.78,z,3.78,z,z===1.3||z===4.8);
  }
  for(const s of [-1,1]){
    for(const x of [.97,2.32,3.28]){
      panel(s*x,-8.4,s*x,1.3);
      panel(s*x,4.8,s*x,10.7);
    }
    // Service covers and removable inspection strips precede the wheel wells.
    for(const [x,z,a,b] of [[.48,-6.9,.4,.42],[1.61,-5.12,.74,.48],[.34,-3.34,.58,.39],
                             [2.79,-2.94,.35,.25],[1.45,.04,.58,.41],[.45,5.21,.46,.4],
                             [1.64,6.68,.8,.51],[.53,8.48,.32,.32]]){
      const [u,v]=at(s*x,z);
      cover(c,u,v-b*h/16,a*w/22.5,b*h/8);
    }
    for(const z of [-4.98,7.21]){
      const [u,v]=at(s*.6,z);
      for(let i=0;i<6;i++){
        c.fillStyle="#607585ab";c.fillRect(u+i*5,v-12,2.6,24);
        c.fillStyle="#f1f4f5ba";c.fillRect(u+i*5+2.6,v-12,1,24);
      }
    }
    // Outer edges of the real bay panels, kept on the moving side.
    panel(s*.87,1.36,s*.87,4.94,true);
    panel(s*1.10,1.36,s*1.10,4.75,true);
    for(const x of [1.25,2.94]){
      const [u,v]=at(s*x,1.65);cover(c,u,v-11,32,22);
    }
  }
  panel(0,-7.44,0,9.57);
  return painted(c,.48,.064);
}

export function wellFinish(moving:boolean){
  const w=512,h=768,c=canvas(w,h);
  prime(c);
  c.fillStyle=moving?"#b2bcb7":"#89948d";c.fillRect(0,0,w,h);
  // Embossed liner bays and edge fasteners share the door's UV parameter.
  for(const x of [15,249,491])seam(c,x,0,x,h);
  for(const y of [12,256,504,751])seam(c,0,y,w,y,true);
  for(let i=0;i<2;i++)for(let j=0;j<3;j++){
    const x=i*236+33,y=j*246+30;
    c.beginPath();c.roundRect(x,y,198,210,17);c.fillStyle=moving?"#849494":"#717f80";c.fill();
    c.lineWidth=5;c.strokeStyle="#64716a";c.stroke();
    c.beginPath();c.roundRect(x+4,y+6,190,200,14);
    c.strokeStyle="#cdd7cd";c.lineWidth=3;c.stroke();
    hatch(c,x,y,198,210);
    if((i+j)%3===0)cover(c,x+47,y+57,103,90);
    else for(const t of [.3,.7])seam(c,x+22,y+210*t,x+176,y+210*t);
  }
  // Sheet lining with the same finish on both faces. The skin itself carries
  // primer on its inner face, see skin.gdshader.
  const material=painted(c,.61,.18);
  material.name="lining finish";
  return material;
}
