// SPDX-License-Identifier: GPL-3.0-or-later
// Offline only. One physical skin per bladder, saddle, caisson or trim half.
// Its vertex/index buffers are the same ones that the native fuel solver reads.
import {readFileSync} from "node:fs";
import * as T from "three";
import {batch, color, group, mesh, rod, surface, tau, vec, type V, type Paint} from "./geometry";
import plans from "../../data/tank-plans.json";
import table from "../../data/fuel-tanks.json";
import {centreTie,dryBay,passages} from "./fuel_bay_structure";
import {diaphragms} from "./fuel_frames";

type Chamber = {name:string;part:number;style:string;v:V[];f:V[]};
type TankFile = {id:string;scale:number;chambers:Chamber[]};
type Installed = {pickup:[number,V,V];feed:string;ports:Record<string,[number,number,number,number,number]>};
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

function belts(carrier:T.Group,shell:SkinPoint[],faces:V[],pitch:number,axis:"x"|"z",coat:Paint,soft:boolean,
               widthFactor=1.,heightFactor=1.){
  const values=shell.map(s=>s.p[axis]);
  const low=Math.min(...values),high=Math.max(...values);
  const count=Math.min(18,Math.max(1,Math.round((high-low)/pitch)));
  const verts:number[]=[],uv:number[]=[],idx:number[]=[];
  const width=widthFactor*Math.min(pitch*(soft?.072:.045),(high-low)*.089);
  const depth=heightFactor*Math.min(.0025,pitch*.0033);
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

// A flange needs a continuous land for the gasket. Sample around its
// outer rim in the tangent plane. Do not bridge a step or an inlet trough.
function seats(s:SkinPoint,r:number,shell:SkinPoint[],faces:V[]){
  const across=new T.Vector3().crossVectors(s.n,new T.Vector3(0,0,1)).normalize();
  const along=new T.Vector3().crossVectors(across,s.n);
  const ray=new T.Ray(s.p.clone(),s.n.clone().negate()),intersection=new T.Vector3();
  for(let i=0;i<12;++i){
    const angle=tau*i/12;
    ray.origin.copy(s.p).addScaledVector(across,r*Math.cos(angle))
      .addScaledVector(along,r*Math.sin(angle)).addScaledVector(s.n,.1*r);
    if(!faces.some(([a,b,c])=>ray.intersectTriangle(shell[a].p,shell[b].p,shell[c].p,true,intersection)
      && ray.origin.distanceToSquared(intersection)<(.20*r)**2))return false;
  }
  return true;
}

function port(frame:T.Group,shell:SkinPoint[],faces:V[],box:T.Box3,seal:Paint,metal:Paint,cap:Paint,
              caisson:boolean,location?:number){
  const c=box.getCenter(new T.Vector3()),d=box.getSize(new T.Vector3());
  let r=caisson?Math.min(.226,d.x*.077,d.y*.123,d.z*.082):Math.min(.086,d.x*.054,d.y*.068,d.z*.047);
  if(r<.012)return;
  const target=new T.Vector3(0,c.y+d.y*.29,c.z-d.z*.095);
  target.x=c.x+(location??(c.x<0?-.061:.061))*d.x;
  const score=(s:SkinPoint)=>s.n.y*.33-s.p.distanceToSquared(target)/(d.lengthSq()+.01);
  const candidates=shell.filter(s=>s.n.y>.88 && (location===undefined || Math.abs(s.p.x-target.x)<d.x*.16))
    .sort((a,b)=>score(b)-score(a)).slice(0,18);
  let chosen:SkinPoint|undefined;
  while(r>=.012){
    chosen=candidates.find(s=>seats(s,r,shell,faces));
    if(chosen)break;
    r*=.76;
  }
  if(!chosen)return;
  const mount=group(frame,"inspection cover",chosen.p.toArray() as V);
  mount.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),chosen.n);
  rod(mount,seal,[0,-.115*r,0],[0,.012*r,0],r,r,24);
  rod(mount,metal,[0,.012*r,0],[0,.048*r,0],.86*r,.86*r,24);
  rod(mount,caisson?metal:cap,[0,.048*r,0],[0,.085*r,0],.56*r,.50*r,18);
  const count=caisson?16:8;
  const bolt=caisson?.032*r:.074*r;
  for(let i=0;i<count;i++){
    const x=.706*r*Math.cos(i*tau/count),z=.706*r*Math.sin(i*tau/count);
    rod(mount,seal,[x,.048*r,z],[x,.089*r,z],bolt,bolt,6);
  }
  batch(mount);
  return {center:chosen.p,r};
}

export function vessels(key:string,parts:T.Group[]){
  const data=JSON.parse(readFileSync("data/tank-forms/"+key+".json","utf8")) as TankFile;
  if(data.id!==key || !data.chambers.length || data.scale!==10000)throw new Error("Fuel file mismatch "+key);
  const plan=plans.aircraft[key as keyof typeof plans.aircraft];
  const fit=(table.aircraft as unknown as Record<string,Installed>)[key];
  if("passages" in plan)passages(parts[0],plan.passages);
  if(key==="J-10A")centreTie(parts[0]);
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
    const trim=volume.style==="trim",caisson=volume.style==="caisson";
    const box=new T.Box3().setFromPoints(offset);
    const spans=box.getSize(new T.Vector3());
    const main=fit.feed===volume.name;
    const probe=main?vec(fit.pickup[1]):vec(fit.ports[volume.name].slice(0,3) as V);
    const keep=main?Math.max(fit.pickup[2][0],fit.pickup[2][2]):fit.ports[volume.name][3];
    diaphragms(frame,offset,volume.f,volume.style,pitch,at,probe,keep);
    // The load-carrying box has crossed stringers. A flexible bag has
    // wide fabric retainers; no transverse metal tray on its wet face.
    if(caisson || volume.style==="integral"){
      if(spans.x>pitch*1.5)belts(frame,shell,volume.f,pitch*.79,"x",metal,false,.68,.64);
      belts(frame,shell,volume.f,pitch,"z",color(tape,.53,alloy),false,1.76);
    }else belts(frame,shell,volume.f,pitch,trim?"x":"z",color(tape,.53,alloy),alloy<.2);
    const paired=caisson && spans.x>1.5;
    const cover=port(frame,shell,volume.f,box,seal,metal,cap,caisson,paired?-.245:undefined);
    if(paired)port(frame,shell,volume.f,box,seal,metal,cap,true,.245);
    dryBay(parts[volume.part],at,shell,volume.f,volume.style,plan,cover);
  }
}
