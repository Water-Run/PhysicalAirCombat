// SPDX-License-Identifier: GPL-3.0-or-later
// Cut a convex window in the unwrapped coordinates of a closed loft.
// Split triangles retain their original normals, skin UVs and part owner.
// The clipped pieces themselves become the glass: no second opaque hull.
import * as T from "three";
import {mesh,rod,type V} from "./geometry";

type Point=[number,number]; // longitudinal station, angle from the crown
type Vertex=number[];       // XYZ, normal, UV, unwrapped Z and angle
export type Window={outline:Point[],rim:number};

function subdivide(v:Vertex[],a:Point,b:Point,sign:number){
  const inn:Vertex[]=[],out:Vertex[]=[];
  const d=(p:Vertex)=>sign*((b[0]-a[0])*(p[9]-a[1])-(b[1]-a[1])*(p[8]-a[0]));
  let p=v.at(-1)!,old=d(p);
  for(const q of v){
    const next=d(q);
    if((old<0)!==(next<0)){
      const t=old/(old-next),edge=p.map((x,k)=>x+t*(q[k]-x));
      inn.push(edge);out.push(edge);
    }
    (next<0?out:inn).push(q);
    p=q;old=next;
  }
  return [inn,out];
}

export function glaze(skin:T.Mesh,frame:T.Group,limits:Point,panes:Window[],glass:T.Material,trim:T.Material){
  const old=skin.geometry;
  const src=old.index?old.toNonIndexed():old.clone();
  const {position,normal,uv}=src.attributes;
  const rows=panes.map(({outline,rim})=>{
    const zz=outline.map(p=>p[0]),aa=outline.map(p=>p[1]);
    const area=outline.reduce((sum,[x,y],i)=>{
      const [u,v]=outline[(i+1)%outline.length];return sum+x*v-y*u;
    },0);
    if(Math.abs(area)<1.e-8)throw new Error("Empty window");
    return {outline,rim,sign:Math.sign(area),z0:Math.min(...zz),z1:Math.max(...zz),a0:Math.min(...aa),a1:Math.max(...aa)};
  });
  const hull:number[]=[],clear:number[]=[];
  function emit(poly:Vertex[],target:number[]){
    for(let j=2;j<poly.length;++j){
      const a=poly[0],b=poly[j-1],c=poly[j];
      if(Math.abs((b[8]-a[8])*(c[9]-a[9])-(c[8]-a[8])*(b[9]-a[9]))<1.e-11)continue;
      for(const p of [a,b,c])target.push(...p.slice(0,8));
    }
  }
  for(let i=0;i<position.count;i+=3){
    const triangle=[i,i+1,i+2].map(j=>[position.getX(j),position.getY(j),position.getZ(j),
      normal.getX(j),normal.getY(j),normal.getZ(j),uv.getX(j),uv.getY(j),
      limits[0]+(limits[1]-limits[0])*uv.getX(j),Math.PI*(1-2*uv.getY(j))]);
    let remaining=[triangle];
    for(const w of rows){
      if(triangle.every(p=>p[8]<w.z0)||triangle.every(p=>p[8]>w.z1)||
        triangle.every(p=>p[9]<w.a0)||triangle.every(p=>p[9]>w.a1))continue;
      const fragments:Vertex[][]=[];
      for(let poly of remaining){
        if(poly.every(p=>p[8]<w.z0)||poly.every(p=>p[8]>w.z1)||
          poly.every(p=>p[9]<w.a0)||poly.every(p=>p[9]>w.a1)){fragments.push(poly);continue;}
        for(let k=0;k<w.outline.length&&poly.length>=3;k++){
          const [inn,out]=subdivide(poly,w.outline[k],w.outline[(k+1)%w.outline.length],w.sign);
          if(out.length>=3)fragments.push(out);
          poly=inn;
        }
        if(poly.length<3)continue;
        emit(poly,clear);
        for(let j=0;j<poly.length;j++){
          const p=poly[j],q=poly[(j+1)%poly.length];
          if(Math.hypot(q[0]-p[0],q[1]-p[1],q[2]-p[2])<.001)continue;
          const border=w.outline.some(([x,y],k)=>{
            const [u,v]=w.outline[(k+1)%w.outline.length];
            return [p,q].every(t=>Math.abs((u-x)*(t[9]-y)-(v-y)*(t[8]-x))<1.e-8);
          });
          if(border && w.rim>0.)rod(frame,trim,p.slice(0,3) as V,q.slice(0,3) as V,w.rim,w.rim,8);
        }
      }
      remaining=fragments;
    }
    for(const poly of remaining)emit(poly,hull);
  }
  function build(data:number[]){
    const g=new T.BufferGeometry();
    for(const [name,start,n] of [["position",0,3],["normal",3,3],["uv",6,2]] as const){
      const out=new Float32Array(data.length/8*n);
      for(let j=0;j<out.length;j++)out[j]=data[8*Math.floor(j/n)+start+j%n];
      g.setAttribute(name,new T.BufferAttribute(out,n));
    }
    return g;
  }
  if(clear.length===0)throw new Error("Window layout misses the loft");
  skin.geometry=build(hull);
  src.dispose();old.dispose();
  mesh(frame,build(clear),glass);
}
