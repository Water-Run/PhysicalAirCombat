// SPDX-License-Identifier: GPL-3.0-or-later
// Direct assembly of the pressure solver's rib intervals. Keep one wet
// surface per baffle, with spars, returns and access plates separate.
import * as T from "three";
import {readFileSync} from "node:fs";
import {batch,color,disc,group,mesh,rod,ring,surface,tau,vec,type V} from "./geometry";

type Section={
  name:string; style:"rib"|"flap"|"fixed"; circuit:number; part:number; bay:number;
  inner:number; outer:number; front:number; back:number; center:V; v:V[]; f:V[];
};
const tables=JSON.parse(readFileSync("data/wing-forms.json","utf8")) as Record<string,Section[]>;
const green=color("#718875",.54,.48),bare=color("#acb8ad",.48,.71);
const steel=color("#57666b",.36,.64),rubber=color("#343939",.77,.12),brass=color("#b58c44",.43,.57);

function detail(parent:T.Group,v:T.Vector3[],section:Section){
  const span=section.outer-section.inner;
  if(section.style==="fixed"){
    for(let i=0;i<v.length-2;i+=32){
      const p=v[i],q=v[i+16];
      ring(parent,bare,p.clone().lerp(q,.5).toArray() as V,p.distanceTo(q)*.5,.006,32);
    }
    return;
  }
  // Thirty-four points per section: upper side from front to rear
  // followed by the lower side in the other direction, then two cap hubs.
  const ends=v.length-2-34;
  const mate=(i:number)=>i+33-2*(i%34);
  const height=Math.min(v[8].distanceTo(v[25]),v[42].distanceTo(v[59]));
  // The web occupies the gap excluded from the wet volume on each end
  // of the interval. Fold each flange back along its own sheet. A round
  // bead centred on the outboard corner can cross the adjacent wing skin
  // even when all liquid vertices are inside it.
  const land=Math.min(.0025,.003*span);
  const width=Math.min(.0038,.013*height,.86*land);
  function seat(i:number,r:number){
    const p=v[i],u=v[mate(i)];
    const q=p.clone().lerp(u,Math.min(.14,.87*r/Math.max(.0001,p.distanceTo(u))));
    if(i>=ends){
      const inboard=v[i-34];
      q.lerp(inboard,Math.min(.12,1.25*r/Math.max(.0001,p.distanceTo(inboard))));
    }
    return q.toArray() as V;
  }
  function run(i:number,j:number,r:number,mat:T.Material){
    const radius=Math.min(r,.026*v[i].distanceTo(v[mate(i)]),.026*v[j].distanceTo(v[mate(j)]));
    if(radius>1.e-5 && v[i].distanceToSquared(v[j])>1.e-9)
      rod(parent,mat,seat(i,radius),seat(j,radius),radius,radius,6);
  }
  // Spar flanges and the outboard rib. The thinner return is visible on
  // either side of a torn panel, without obstructing the inside of the bay.
  for(let i=0;i<ends;i+=34){
    for(const corner of [0,16,17,33])run(i+corner,i+corner+34,width,steel);
    if(section.style==="rib" && span>.24)for(const chord of [5,11,22,28])
      run(i+chord,i+chord+34,width*.53,bare);
  }
  for(let k=0;k<34;k++)run(ends+k,ends+(k+1)%34,width*.92,bare);
  const radius=Math.min(.064,v[24].distanceTo(v[58])*.073,span*.074,height*.115,v[0].distanceTo(v[16])*.07);
  if(radius<.011 || section.style==="flap")return;
  // A bolted inspection plate on the lower cover, lying in its local
  // tangent plane even on a swept or heavily dihedral wing.
  const a=v[24],b=v[58],c=v[23];
  const n=b.clone().sub(a).cross(c.clone().sub(a)).normalize();
  if(n.y>0)n.negate();
  const q=a.clone().lerp(b,.47).addScaledVector(n,-.048*radius);
  const point=(k:number)=>q.clone().addScaledVector(n,radius*k).toArray() as V;
  rod(parent,rubber,point(-.03),point(.021),radius,radius,16);
  rod(parent,bare,point(.021),point(.065),.87*radius,.84*radius,16);
  const e=c.clone().sub(a).normalize(),f=n.clone().cross(e);
  for(let j=0;j<6;j++){
    const t=tau*j/6;
    const bolt=q.clone().addScaledVector(e,.65*radius*Math.cos(t)).addScaledVector(f,.65*radius*Math.sin(t));
    rod(parent,brass,bolt.clone().addScaledVector(n,.065*radius).toArray() as V,
      bolt.addScaledVector(n,.098*radius).toArray() as V,radius*.065,radius*.065,6);
  }
}

export function wetWing(key:string,parts:T.Group[]){
  const entries=tables[key]??[];
  const regions=new Map<string,T.Group>();
  const details=new Map<T.Group,T.Group>();
  let wing=0,root=0;
  for(const cell of entries){
    for(const side of [-1,1]){
      const part=cell.part-(side<0?1:0);
      const id=cell.circuit===2?3:side<0?1:2;
      const label="tank"+id+" bay"+(part>4?" outer":"");
      const identity=part+":"+cell.bay+":"+cell.style;
      let group_=regions.get(identity);
      if(!group_){
        const link=cell.style==="fixed"?"fixed wing tank":cell.style==="flap"?"flap":"";
        const attached=link?parts[part].getObjectByName(link):parts[part];
        if(!attached)throw Error(key+": missing wet carrier "+link);
        if(cell.style==="fixed"){
          // The aerodynamic pod ends in two short open collars. The
          // sealed end fittings are retained on the pod, not the bladder.
          disc(attached,steel,[0,.002,-3.457],.030,24).rotation.y=Math.PI;
          disc(attached,steel,[0,.002,3.663],.026,24);
        }
        group_=group(attached,label);
        group_.userData.internals=true;
        regions.set(identity,group_);
        details.set(group_,group(group_,"tank spar and rib"));
      }
      const c=vec(cell.center);c.x*=side;
      const points=cell.v.map(([x,y,z])=>new T.Vector3(x*side,y,z).multiplyScalar(.0001));
      const positions=points.flatMap(p=>p.clone().sub(c).toArray());
      const uv=points.flatMap(p=>[p.x,p.z]);
      const faces=cell.f.flatMap(([i,j,k])=>side<0?[i,k,j]:[i,j,k]);
      group_.updateWorldMatrix(true,false);
      const offset=group_.worldToLocal(c);
      const ink=mesh(group_,surface(positions,uv,faces),green,offset.toArray() as V);
      ink.name="wing wall "+(id===3?root++:wing);
      const frame=details.get(group_)!;
      detail(frame,points.map(p=>group_!.worldToLocal(p)),cell);
    }
    if(cell.circuit!==2)wing++;
  }
  for(const f of details.values())batch(f,false);
}
