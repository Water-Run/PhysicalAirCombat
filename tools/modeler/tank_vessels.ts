// SPDX-License-Identifier: GPL-3.0-or-later
// Offline only. One physical skin per bladder, saddle, caisson or trim half.
// Its vertex/index buffers are the same ones that the native fuel solver reads.
import {readFileSync} from "node:fs";
import * as T from "three";
import {batch, color, group, mesh, rod, surface, tau, vec, type V, type Paint} from "./geometry";
import plans from "../../data/tank-plans.json";
import {dryBay} from "./fuel_bay_structure";

type Chamber = {name:string;part:number;style:string;v:V[];f:V[]};
type TankFile = {id:string;scale:number;chambers:Chamber[]};
type SkinPoint = {p:T.Vector3;n:T.Vector3};

const finishes:Record<string,[string,string,number,number]>={
  // skin, reinforcement, roughness, metalness
  bladder:["#6e634b","#34352e",.82,.08],
  saddle:["#635c41","#aaa386",.79,.16],
  integral:["#778972","#b7b799",.55,.45],
  caisson:["#8d9974","#5b684f",.56,.43],
  trim:["#8c9e78","#aeb397",.54,.42],
  ventral:["#7e8d8f","#465851",.45,.65],
};

function centre(v:T.Vector3[],f:V[]):T.Vector3{
  const origin=v[0], moment=new T.Vector3();
  let six=0;
  const a=new T.Vector3(),b=new T.Vector3(),c=new T.Vector3(),cross=new T.Vector3();
  for(const [i,j,k] of f){
    a.copy(v[i]).sub(origin); b.copy(v[j]).sub(origin); c.copy(v[k]).sub(origin);
    const dv=a.dot(cross.crossVectors(b,c));
    moment.addScaledVector(a,dv).addScaledVector(b,dv).addScaledVector(c,dv);
    six+=dv;
  }
  if(!(six>0))throw new Error("A fuel vessel is not closed outwards");
  return moment.multiplyScalar(.25/six).add(origin);
}

// Clip actual shell triangles to a narrow strip. Flat hoops would bridge
// through an inlet at a concave station or miss a changing shoulder.
function clip(poly:SkinPoint[],axis:"x"|"z",limit:number,sign:number){
  const out:SkinPoint[]=[];
  for(let j=0;j<poly.length;j++){
    const a=poly[(j+poly.length-1)%poly.length],b=poly[j];
    const da=(a.p[axis]-limit)*sign,db=(b.p[axis]-limit)*sign;
    if((da<0)!=(db<0)){
      const t=da/(da-db);
      out.push({p:a.p.clone().lerp(b.p,t),n:a.n.clone().lerp(b.n,t).normalize()});
    }
    if(db>=0)out.push(b);
  }
  return out;
}

function belts(carrier:T.Group,shell:SkinPoint[],faces:V[],pitch:number,trim:boolean,coat:Paint,soft:boolean){
  const axis=trim?"x":"z";
  const values=shell.map(s=>s.p[axis]);
  const low=Math.min(...values),high=Math.max(...values);
  const count=Math.min(18,Math.max(1,Math.round((high-low)/pitch)));
  const verts:number[]=[],uv:number[]=[],idx:number[]=[];
  const width=Math.min(pitch*(soft?.072:.045),(high-low)*.089);
  const depth=Math.min(.006,pitch*.009);
  for(let k=0;k<=count;k++){
    const station=low+(high-low)*(.095+.81*k/count);
    for(const [a,b,c] of faces){
      if(Math.max(values[a],values[b],values[c])<station-width*.5 ||
         Math.min(values[a],values[b],values[c])>station+width*.5)continue;
      const poly=clip(clip([shell[a],shell[b],shell[c]],axis,station-width*.5,1),axis,station+width*.5,-1);
      if(poly.length<3)continue;
      const offset=verts.length/3;
      for(const q of poly){
        verts.push(...q.p.clone().addScaledVector(q.n,depth).toArray());
        uv.push((q.p[axis]-station)/width+.5,q.p.y);
      }
      for(let i=1;i<poly.length-1;i++)idx.push(offset,offset+i,offset+i+1);
    }
  }
  if(idx.length)mesh(carrier,surface(verts,uv,idx),coat);
}

// Pick a supported surface patch. The plate, raised cover and bolts all
// share its normal. Avoid the thin aft and inboard tips of tapered tanks.
function port(frame:T.Group,shell:SkinPoint[],box:T.Box3,seal:Paint,metal:Paint,cap:Paint){
  const c=box.getCenter(new T.Vector3()),d=box.getSize(new T.Vector3());
  const r=Math.min(.105,d.x*.085,d.y*.105,d.z*.082);
  if(r<.015)return;
  const target=new T.Vector3(0,c.y+d.y*.29,c.z-d.z*.095);
  target.x=c.x+(c.x<0?-.17:.17)*d.x;
  let best=-Infinity,chosen:SkinPoint|undefined;
  for(const s of shell){
    if(s.n.y<.42)continue;
    const score=s.n.y*.33-s.p.distanceToSquared(target)/(d.lengthSq()+.01);
    if(score>best){best=score;chosen=s;}
  }
  if(!chosen)return;
  const mount=group(frame,"inspection cover",chosen.p.toArray() as V);
  mount.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),chosen.n);
  rod(mount,seal,[0,-.13*r,0],[0,.019*r,0],r,r,24);
  rod(mount,metal,[0,.019*r,0],[0,.069*r,0],.86*r,.86*r,24);
  rod(mount,cap,[0,.069*r,0],[0,.126*r,0],.56*r,.50*r,18);
  for(let i=0;i<8;i++){
    const x=.706*r*Math.cos(i*tau/8),z=.706*r*Math.sin(i*tau/8);
    rod(mount,seal,[x,.065*r,z],[x,.136*r,z],r*.074,r*.074,6);
  }
  batch(mount);
  return {center:chosen.p,r};
}

export function vessels(key:string,parts:T.Group[]){
  const data=JSON.parse(readFileSync("data/tank-forms/"+key+".json","utf8")) as TankFile;
  if(data.id!==key || !data.chambers.length || data.scale!==10000)throw new Error("Fuel file mismatch "+key);
  const plan=plans.aircraft[key as keyof typeof plans.aircraft];
  const pitch=plan.pitch;
  const seal=color("#30373a",.78,.09),metal=color("#b4b5a3",.37,.75),cap=color("#91523a",.48,.43);
  for(const [i,volume] of data.chambers.entries()){
    const [paint,tape,rough,alloy]=finishes[volume.style];
    const v=volume.v.map(p=>vec(p).multiplyScalar(1/data.scale));
    const at=centre(v,volume.f),offset=v.map(p=>p.clone().sub(at));
    const wall=surface(offset.flatMap(p=>p.toArray()),offset.flatMap(p=>[p.z,p.x+p.y]),volume.f.flat());
    const node=group(parts[volume.part],"tank3 bay",at.toArray() as V);
    node.userData.internals=true;
    const casing=mesh(node,wall,color(paint,rough,alloy));
    casing.name="fuel wall "+i;
    const shell=offset.map((p,k)=>({p,n:new T.Vector3().fromBufferAttribute(wall.getAttribute("normal"),k)}));
    const frame=group(node,"vessel "+volume.name);
    belts(frame,shell,volume.f,pitch,volume.style==="trim",color(tape,.53,alloy),alloy<.2);
    const cover=port(frame,shell,new T.Box3().setFromPoints(offset),seal,metal,cap);
    dryBay(parts[volume.part],at,shell,volume.f,volume.style,plan,cover);
  }
}
