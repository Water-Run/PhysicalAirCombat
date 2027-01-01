// SPDX-License-Identifier: GPL-3.0-or-later
// Paint, service grooves and bare fasteners are different material layers.
// Store linear roughness bias, metal exposure and relief in a single atlas.
// Printed numbers and national insignia never cut grooves in the airframe.
import * as T from "three";
import {canvas,randomSource,texture} from "./geometry";

type Sheet=CanvasRenderingContext2D;
// Keep the recipe on the factory texture. Cloned materials share the
// texture, and unreferenced charts (including cockpit-only ones) cost no
// alternate renders. The exporter visits each distinct image once.
type Recipe=(slot:number)=>T.MeshStandardMaterial;
const editions=new WeakMap<T.Texture,Recipe>();
export function selectable(draw:Recipe){
  const stock=draw(0);
  editions.set(stock.map!,draw);
  return stock;
}

export function replacement(map:T.Texture,slot:number){
  return editions.get(map)?.(slot).map;
}

// A fairing or a door lip may have no UV chart. A constant swatch uses the
// same reversible paint path without turning on panel relief or clearcoat.
const swatches=new WeakMap<T.Material,T.Texture>();
export function solidPaint(material:T.MeshStandardMaterial,colour:(slot:number)=>string){
  // batch() normally folds solid colours into a single vertex-coloured
  // mesh. Keep switchable paint separate from permanent metal fittings.
  material.userData.dynamic=true;
  const stock=selectable(slot=>{
    const c=canvas(2,2);
    c.fillStyle=colour(slot);c.fillRect(0,0,2,2);
    return new T.MeshStandardMaterial({map:texture(c)});
  });
  swatches.set(material,stock.map!);
}
export function swatch(material:T.Material){return swatches.get(material);}

// Baking is synchronous. Skip relief generation for replacement albedos.
let colourOnly=false;
export function albedos(draw:()=>void){
  colourOnly=true;
  try{draw();}finally{colourOnly=false;}
}
const finishes=new WeakMap<Sheet,Sheet>();
const scale=.5;
export function prime(c:Sheet) {
  if(colourOnly)return;
  const {width:w,height:h}=c.canvas;
  const layer=canvas(Math.ceil(w*scale),Math.ceil(h*scale));
  layer.scale(scale,scale);
  layer.fillStyle="#800080";
  layer.fillRect(0,0,w,h);
  finishes.set(c,layer);
}

function onMetal(c:Sheet,draw:(m:Sheet)=>void){
  const m=finishes.get(c);
  if(!m)return;
  m.save();
  const t=c.getTransform();
  m.transform(t.a,t.b,t.c,t.d,t.e,t.f);
  draw(m);m.restore();
}

export function joint(c:Sheet,x:number,y:number,dx:number,dy:number,strong:boolean){
  onMetal(c,m=>{
    const length=Math.hypot(dx,dy);
    m.translate(x,y);m.rotate(Math.atan2(dy,dx));
    m.fillStyle=strong?"#b60d20":"#990740";
    m.fillRect(0,-1,length,strong?2.35:1.55);
    m.fillStyle="#79068c";m.fillRect(0,1.35,length,1.15);
    m.fillStyle="#58a8a8";
    for(let i=5;i<length;i+=9)m.fillRect(i,4,1.45,1.45);
  });
}

export function hatch(c:Sheet,x:number,y:number,w:number,h:number){
  onMetal(c,m=>{
    m.strokeStyle="#aa1036";m.lineWidth=1.85;
    m.fillStyle="#710083";m.beginPath();m.roundRect(x,y,w,h,Math.min(h*.18,8));m.fill();m.stroke();
    m.fillStyle="#49d6a3";
    for(const u of [x+4,x+w-5])for(const v of [y+4,y+h-5])m.fillRect(u,v,2.3,2.3);
    m.fillStyle="#b32833";m.fillRect(x+w*.32,y+6,w*.36,2.15);
  });
}

function pair(top:Sheet,bottom:Sheet) {
  const {width:w,height:h}=top.canvas;
  const c=canvas(w*2,h);
  c.drawImage(top.canvas,0,0);
  c.drawImage(bottom.canvas,w,0);
  return c;
}

export function painted(c:Sheet,roughness:number,metalness=.074,bottom?:Sheet){
  const topFinish=finishes.get(c);
  const m=bottom&&topFinish?pair(topFinish,finishes.get(bottom)!):topFinish;
  const material=new T.MeshStandardMaterial({map:texture(bottom?pair(c,bottom):c,8),roughness,metalness,side:T.DoubleSide});
  if(bottom)material.userData.twoSurfaces=true;
  if(m){
    const {width:w,height:h}=m.canvas;
    // Low frequency variation stays in the clear coat. Small grain is
    // sampled in metres by the runtime, independently of UV density.
    const random=randomSource(77931+17*w+h);
    const pixels=m.getImageData(0,0,w,h);
    const ox=random()*23,oy=random()*18;
    for(let y=0;y<h;y++) {
      const stream=Math.sin(oy+y*.038)+.35*Math.cos(y*.114+ox);
      for(let x=0;x<w;x++){
        const at=(y*w+x)*4;
        const wave=Math.sin(ox+x*.027+stream)+.48*Math.cos(x*.013-y*.049);
        pixels.data[at]+=Math.round((wave*7+stream*3.5+(random()-.5)*7)*.5)*2;
      }
    }
    m.putImageData(pixels,0,0);
    material.name="airframe finish";
    material.bumpMap=texture(m,8);
    material.bumpMap.colorSpace=T.NoColorSpace;
    material.bumpScale=.00083;
  }
  return material;
}
