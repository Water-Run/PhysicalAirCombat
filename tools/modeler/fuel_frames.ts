// SPDX-License-Identifier: GPL-3.0-or-later
// Slosh curtains in flexible cells, perforated webs in integral boxes.
// Build in local material coordinates. The wet triangles supply every rim.
// A return around a duct is a hole even when its silhouette is convex.
import * as T from "three";
import {color,mesh,surface,tau,type V} from "./geometry";

type Q=T.Vector2;
type Axis="x"|"z";
const primer=color("#97975f",.58,.26),fold=color("#aab7aa",.48,.61);
const fabric=color("#8b704c",.82,.05),seal=color("#4c534b",.71,.13);

function loops(v:T.Vector3[],faces:V[],axis:Axis,position:number){
  const n=v.length;
  const cross=new Map<number,Q>(),next=new Map<number,number[]>();
  function link(i:number,j:number){
    const k=Math.min(i,j)*n+Math.max(i,j);
    if(!cross.has(k)){
      const a=v[i],b=v[j],p=a.clone().lerp(b,(position-a[axis])/(b[axis]-a[axis]));
      cross.set(k,new T.Vector2(axis==="z"?p.x:p.z,p.y));
      next.set(k,[]);
    }
    return k;
  }
  for(const face of faces){
    const cut:number[]=[];
    for(let i=0;i<3;i++){
      const a=face[i],b=face[(i+1)%3];
      if((v[a][axis]>position)!==(v[b][axis]>position))cut.push(link(a,b));
    }
    if(!cut.length)continue;
    if(cut.length!==2)throw Error("Ambiguous web cut");
    next.get(cut[0])!.push(cut[1]);
    next.get(cut[1])!.push(cut[0]);
  }
  const result:Q[][]=[];
  for(const start of cross.keys()){
    if(!next.has(start))continue;
    const ring:Q[]=[];
    let previous=-1,at=start;
    do{
      const neighbours=next.get(at);
      if(!neighbours || neighbours.length!==2)throw Error("Open pressure seam");
      ring.push(cross.get(at)!);
      next.delete(at);
      const onward=neighbours[0]===previous?neighbours[1]:neighbours[0];
      previous=at;
      at=onward;
    }while(at!==start);
    if(ring.length>2 && Math.abs(T.ShapeUtils.area(ring))>1.e-7)result.push(ring);
  }
  return result.sort((a,b)=>Math.abs(T.ShapeUtils.area(b))-Math.abs(T.ShapeUtils.area(a)));
}

function contains(p:Q,loop:Q[]){
  let inside=false;
  for(let i=0,j=loop.length-1;i<loop.length;j=i++){
    const a=loop[j],b=loop[i];
    if((a.y>p.y)!==(b.y>p.y) && p.x<a.x+(b.x-a.x)*(p.y-a.y)/(b.y-a.y))inside=!inside;
  }
  return inside;
}

function heights(x:number,rings:Q[][]){
  const h:number[]=[];
  for(const points of rings)for(let i=0,j=points.length-1;i<points.length;j=i++){
    const a=points[j],b=points[i];
    if((a.x>x)!==(b.x>x))h.push(a.y+(b.y-a.y)*(x-a.x)/(b.x-a.x));
  }
  return h.sort((a,b)=>a-b);
}

function clearance(p:Q,rings:Q[][]){
  let best=Infinity;
  for(const points of rings)for(let i=0,j=points.length-1;i<points.length;j=i++){
    const a=points[j],b=points[i],dx=b.x-a.x,dy=b.y-a.y;
    const u=T.MathUtils.clamp(((p.x-a.x)*dx+(p.y-a.y)*dy)/Math.max(1.e-18,dx*dx+dy*dy),0,1);
    best=Math.min(best,(p.x-a.x-u*dx)**2+(p.y-a.y-u*dy)**2);
  }
  return Math.sqrt(best);
}

function openings(outline:Q[],keep:Q[][],soft:boolean){
  const area=new T.Box2().setFromPoints(outline),size=area.getSize(new T.Vector2());
  const step=soft?.33:.54;
  const count=Math.min(8,Math.max(1,Math.round(size.x/step)));
  const dx=size.x/count,holes:Q[][]=[];
  const rings=[outline,...keep];
  for(let i=0;i<count;i++){
    const x=area.min.x+(i+.5)*dx;
    const levels=heights(x,rings);
    for(let j=0;j+1<levels.length;j+=2){
      const bottom=levels[j],h=levels[j+1]-bottom;
      if(h<.085)continue;
      const rows=h>1.24?2:1;
      const circle=(y:number,rx:number,ry:number,n:number)=>{
        const room=.81*clearance(new T.Vector2(x,y),rings);
        const r=Math.min(room,rx),t=Math.min(room,ry);
        if(Math.min(r,t)<.009)return;
        holes.push(Array.from({length:n},(_,k)=>new T.Vector2(x+r*Math.cos(tau*k/n),y+t*Math.sin(tau*k/n))));
      };
      for(let k=0;k<rows;k++){
        const y=bottom+h*(.16+.68*(k+.5)/rows);
        circle(y,Math.min(.32*dx,.238,.28*h/rows),Math.min(.39*dx,.29,.27*h/rows),16);
      }
      // Lower drain and upper vapour passages remain inside the web.
      if(h>.224 && dx>.10)for(const t of [.077,.923])
        circle(bottom+t*h,Math.min(.17*dx,.058*h),Math.min(.032,.043*h),10);
    }
  }
  return holes;
}

export function diaphragms(parent:T.Group,v:T.Vector3[],faces:V[],style:string,pitch:number,datum:T.Vector3,
                           fitting:T.Vector3,keep:number){
  const axis:Axis=style==="trim"?"x":"z";
  const soft=style==="bladder" || style==="saddle";
  const box=new T.Box3().setFromPoints(v);
  const length=box.max[axis]-box.min[axis];
  const number=Math.min(14,Math.round(length/(pitch*(soft?1.66:1.09))));
  if(number<2)return;
  const verts:number[]=[],uv:number[]=[],index:number[]=[];
  const flange:number[]=[],texture:number[]=[],connect:number[]=[];
  for(let i=1;i<number;i++){
    const at=box.min[axis]+length*i/number;
    // A half quantum guarantees no cut through a triangle's own vertex.
    const plane=(Math.floor((at+datum[axis])*10000)+.5)*.0001-datum[axis];
    if(Math.abs(plane+datum[axis]-fitting[axis])<keep+.012)continue;
    const point=(q:Q,d=0)=>axis==="z"?[q.x,q.y,plane+d]:[plane+d,q.y,q.x];
    const sections=loops(v,faces,axis,plane);
    const owner=sections.map((row,j)=>{
      for(let k=j-1;k>=0;--k)if(contains(row[0],sections[k]))return k;
      return -1;
    });
    for(const [j,outline] of sections.entries()){
      let depth=0;
      for(let k=owner[j];k>=0;k=owner[k])depth++;
      if(depth%2)continue;
      const tunnels=sections.filter((_,k)=>owner[k]===j);
      const holes=openings(outline,tunnels,soft);
      // Leave small isolated arms of a saddle open. Never seal a pocket
      // which the hydrostatic solver still counts in the same volume.
      if(!holes.length)continue;
      const inside=tunnels.concat(holes);
      const triangles=T.ShapeUtils.triangulateShape(outline,inside);
      const all=outline.concat(...inside);
      const base=verts.length/3;
      let area=0.;
      for(const q of all){verts.push(...point(q));uv.push(q.x,q.y);}
      for(const [a,b,c] of triangles){
        index.push(base+a,base+b,base+c);
        area+=Math.abs((all[b].x-all[a].x)*(all[c].y-all[a].y)-(all[b].y-all[a].y)*(all[c].x-all[a].x))*.5;
      }
      const expected=Math.abs(T.ShapeUtils.area(outline))-inside.reduce((a,r)=>a+Math.abs(T.ShapeUtils.area(r)),0);
      if(Math.abs(area-expected)>Math.max(1.e-7,expected*1.e-5))throw Error("Web crossed a passage");
      for(const hole of holes){
        const center=hole.reduce((a,q)=>a.add(q),new T.Vector2()).divideScalar(hole.length);
        const start=flange.length/3;
        const lip=Math.min(soft?.002:.005,hole[0].distanceTo(center)*.14);
        for(let k=0;k<hole.length;k++){
          const outer=hole[k],inner=outer.clone().lerp(center,.085);
          flange.push(...point(outer),...point(inner,lip),...point(inner,-lip));
          texture.push(0,k,1,k,1,k);
          const a=start+k*3,b=start+((k+1)%hole.length)*3;
          connect.push(a,b,a+1,b,b+1,a+1,a+1,b+1,a+2,b+1,b+2,a+2);
        }
      }
    }
  }
  if(index.length)mesh(parent,surface(verts,uv,index),soft?fabric:primer).name="perforated webs";
  if(connect.length)mesh(parent,surface(flange,texture,connect),soft?seal:fold).name="web returns";
}
