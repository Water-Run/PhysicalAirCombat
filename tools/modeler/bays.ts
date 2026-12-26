// SPDX-License-Identifier: GPL-3.0-or-later
// Offline clipping in the rest frame. Preserve UVs and the interpolated
// vertex normal along each new edge. Parts can move through a real opening
// without disabling depth tests or masking an entire assembly.
import * as T from "three";
import {box,group,rod,type V} from "./geometry";
import type {Paints} from "./livery";

export type Cut=[V,V];
type Vertex=number[];
function split(polygon:Vertex[],axis:number,edge:number,dir:number){
  const outside:Vertex[]=[],inside:Vertex[]=[];
  for(let i=0;i<polygon.length;i++){
    const a=polygon[i],b=polygon[(i+1)%polygon.length];
    const l=(a[axis]-edge)*dir,r=(b[axis]-edge)*dir;
    if(l>=0)inside.push(a);
    if(l<=0)outside.push(a);
    if((l<0&&r>0)||(l>0&&r<0)){
      const point=a.map((x,k)=>x+(b[k]-x)*l/(l-r));
      point[axis]=edge;inside.push(point);outside.push(point);
    }
  }
  return {inside,outside};
}

export function openWell(skin:T.Mesh,cut:Cut,lowerOnly=false){
  const [lo,hi]=cut;
  skin.updateMatrix();
  const old=skin.geometry;
  const geo=old.index?old.toNonIndexed():old.clone();
  geo.applyMatrix4(skin.matrix);
  const {position:v,normal:n,uv:t}=geo.attributes;
  const xyz:number[]=[],normal:number[]=[],uv:number[]=[];
  const vertex=(i:number):Vertex=>[v.getX(i),v.getY(i),v.getZ(i),n.getX(i),n.getY(i),n.getZ(i),t.getX(i),t.getY(i)];
  const add=(a:Vertex,b:Vertex,c:Vertex)=>{
    const ab=new T.Vector3(b[0]-a[0],b[1]-a[1],b[2]-a[2]);
    const ac=new T.Vector3(c[0]-a[0],c[1]-a[1],c[2]-a[2]);
    if(ab.cross(ac).lengthSq()<1.e-18)return;
    for(const o of [a,b,c]){
      xyz.push(o[0],o[1],o[2]);normal.push(o[3],o[4],o[5]);uv.push(o[6],o[7]);
    }
  };
  for(let j=0;j<v.count;j+=3){
    let poly=[vertex(j),vertex(j+1),vertex(j+2)];
    if(lowerOnly && (poly[0][4]+poly[1][4]+poly[2][4])>0.3){
      add(poly[0],poly[1],poly[2]);continue;
    }
    if(lo.some((a,k)=>poly.every(p=>p[k]<=a)||poly.every(p=>p[k]>=hi[k]))){
      add(poly[0],poly[1],poly[2]);continue;
    }
    for(let k=0;k<6 && poly.length>2;k++){
      const dim=k>>1,dir=(k&1)?-1:1;
      const {outside,inside}=split(poly,dim,k&1?hi[dim]:lo[dim],dir);
      for(let i=2;i<outside.length;++i)add(outside[0],outside[i-1],outside[i]);
      poly=inside;
    }
  }
  const result=new T.BufferGeometry();
  result.setAttribute("position",new T.Float32BufferAttribute(xyz,3));
  result.setAttribute("normal",new T.Float32BufferAttribute(normal,3));
  result.setAttribute("uv",new T.Float32BufferAttribute(uv,2));
  result.normalizeNormals();
  result.applyMatrix4(skin.matrix.clone().invert());
  skin.geometry=result;
  geo.dispose();
}
export const handed=(side:number,lo:V,hi:V):Cut=>side>0?[lo,hi]:[[-hi[0],lo[1],lo[2]],[-lo[0],hi[1],hi[2]]];

export function noseOpening(mig:boolean):Cut{
  return mig?[[-.314,-.37,-3.337],[.314,.69,-.736]]:[[-.241,-.831,-6.059],[.241,.114,-4.114]];
}
export function noseWell(parent:T.Group,p:Paints,mig:boolean){
  const [lo,hi]=noseOpening(mig);
  const bottom=mig?.031:-.552;
  const width=hi[0]-lo[0],depth=hi[2]-lo[2],height=hi[1]-bottom;
  const well=group(parent,"nose wheel well",[0,bottom,(hi[2]+lo[2])*.5]);
  box(well,p.darkMetal,[0,height,0],[width,.021,depth]);
  for(const s of [-1,1]){
    box(well,p.strut,[s*hi[0],height*.5,0],[.019,height,depth]);
    box(well,p.frame,[0,height*.5,s*depth*.5],[width,height,.019]);
    for(let j=0;j<5;j++)box(well,p.steel,[s*(hi[0]-.009),height*.48,depth*(j*.21-.42)],[.014,height*.952,.024]);
    rod(well,p.heat,[s*(hi[0]-.029),height*.82,-depth*.4],[s*(hi[0]-.029),height*.82,depth*.4],.01);
  }
  for(let j=0;j<4;j++)box(well,p.steel,[0,height-.011,(j-1.5)*depth*.26],[width,.025,.033]);
}
