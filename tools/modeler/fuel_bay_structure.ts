// SPDX-License-Identifier: GPL-3.0-or-later
// Dry parts of the fuel bay. Distinguish the load-bearing tray, transverse
// webs and folded returns from the liquid volume and from the removable bag.
import * as T from "three";
import {batch, color, group, hoop, loft, mesh, quad, rod, station, surface, type Station, type V} from "./geometry";
import {openWell,handed} from "./bays";
import dragon from "../../data/shells/J-10A.json";

type Point={p:T.Vector3;n:T.Vector3};
const web=color("#596350",.62,.49),alloy=color("#829196",.38,.71);
const bead=color("#353d3b",.77,.18),rib=color("#a1aba5",.48,.57);

// A closing rib may cross the duct even if no vertex lies inside it.
// Clip the fixed return sheets against the wall between consecutive
// sections. The support function of the superellipse gives tangent
// half-planes. Interpolating those supports also covers the ruled loft.
export function ductClearance(sheet:T.Mesh,sections:number[][],side:number,datum=new T.Vector3()){
  sheet.updateMatrix();
  const geo=sheet.geometry;
  if(!geo.boundingBox)geo.computeBoundingBox();
  const limits=geo.boundingBox!.clone().applyMatrix4(sheet.matrix).translate(datum);
  const margin=.005;
  for(let i=1;i<sections.length;i++){
    const a=sections[i-1],b=sections[i];
    if(limits.max.z<=a[0] || limits.min.z>=b[0])continue;
    const xa=Math.min(a[4]-a[1],b[4]-b[1])-margin,xb=Math.max(a[4]+a[1],b[4]+b[1])+margin;
    const cut=handed(side,[xa,Math.min(a[2],b[2])-margin,a[0]],[xb,Math.max(a[3],b[3])+margin,b[0]]);
    if(!limits.intersectsBox(new T.Box3(new T.Vector3(...cut[0]),new T.Vector3(...cut[1]))))continue;
    const planes=Array.from({length:24},(_,n)=>{
      const t=n*Math.PI/12,nx=Math.cos(t),ny=Math.sin(t);
      const support=([,w,lo,hi,x,k]:number[])=>{
        const p=2/(2-k);
        return x*nx+.5*(lo+hi)*ny+(Math.abs(w*nx)**p+Math.abs(.5*(hi-lo)*ny)**p)**(1/p)+margin;
      };
      const r=support(a),dr=(support(b)-r)/(b[0]-a[0]);
      return (x:number,z:number,y:number)=>nx*side*(x+datum.x)+ny*(y+datum.y)-r-dr*(z+datum.z-a[0]);
    });
    for(const p of cut){p[0]-=datum.x;p[1]-=datum.y;p[2]-=datum.z;}
    openWell(sheet,cut,false,undefined,undefined,planes);
    if(!sheet.geometry.getAttribute("position").count){
      sheet.removeFromParent();
      return;
    }
  }
}

// The same sections are subtracted from the working space in chamber_fit.
// The trunk arcs over the stowed leg and turns inward at the rear frame.
// Keep the existing lip, intake ramp and compressor assembly.
export function passages(part:T.Group,paths:number[][][]){
  for(const sections of paths)for(const side of [-1,1]){
    const rows=sections.map(([z,w,b,t,x,k])=>[z,w,b,t,side*x,k] as Station);
    const body=group(part,"internal intake duct");
    body.userData.internals=true;
    // Only the dry exterior and its clamps belong to the fuel bay.
    // The gas-side liner runs continuously from the aircraft's moving
    // intake return to its fan. Do not duplicate that skin or cap the duct.
    loft(body,alloy,rows,56);
    for(const [z,w,b,t,x,k] of rows.slice(1,-1)){
      hoop(body,rib,[z,w+.002,b-.002,t+.002,x,k],.002,undefined,undefined,56);
    }
    batch(body,false);
  }
}

// The forward and aft frames of the J-10 centre cell are separated by
// two wheel openings. A narrow hat section supports the inboard sills
// beneath the existing centre partition. It stays on the keel when
// either leaf swings away and uses the local belly height throughout.
export function centreTie(parent:T.Group){
  const tie=group(parent,"centre keel web");
  tie.userData.internals=true;
  const sections=dragon.barrel as Station[];
  const at=(x:number,z:number,rise:number):V=>[x,station(sections,z)[2]+rise,z];
  // The inner rebate of each moving door starts at 17 mm off centre.
  // Nest the lower flange between these seats, clear of both lip strips.
  const profile=[[-.015,.032],[-.013,.032],[-.009,.041],[-.009,.062],
    [.009,.062],[.009,.041],[.013,.032],[.015,.032],[.015,.021],[-.015,.021]];
  const ring=(z:number)=>profile.map(([x,h])=>at(x,z,h));
  let start=ring(-.666);
  for(let j=1;j<=28;j++){
    const z=-.666+.0605*j,end=ring(z);
    for(let k=0;k<profile.length;k++){
      const n=(k+1)%profile.length;
      quad(tie,k===8?bead:alloy,[start[k],start[n],end[n],end[k]]);
    }
    if(j%2===1)rod(tie,rib,at(0,z,.021),at(0,z,.018),.0033,.0042,6);
    start=end;
  }
  batch(tie,false);
}

// Skirts protect against rubbing and carry pressure loads at the wheel
// wells, frames and hot passages. Leave the top of the bay open for the
// inspection covers, probe connectors and removal of the flexible bladders.
type Plan={pitch:number;upper_panel?:boolean;tray_gap_m?:number};
export function dryBay(part:T.Group,base:T.Vector3,shell:Point[],faces:V[],style:string,plan:Plan,
                       cover?:{center:T.Vector3;r:number}){
  if(style==="trim")return; // The stabiliser box supplies its own spars.
  const holder=group(part,"fuel compartment structure",base.toArray() as V);
  holder.userData.internals=true;
  const soft=style==="saddle" || style==="bladder";
  const pitch=plan.pitch,gap=plan.tray_gap_m??Math.min(.0085,pitch*(soft?.014:.011));
  const thickness=Math.min(gap*.32,soft?.0014:.0021);
  const at=(i:number,t:number)=>shell[i].p.clone().addScaledVector(shell[i].n,t);
  // Preserve the local duct returns at concave portions of the compartment.
  // Never connect opposite sides of a saddle with a planar rectangle.
  const skirt:number[]=[],ends:number[]=[],deck:number[]=[],lid:number[]=[],edges=new Map<number,[number,number]>();
  const count=shell.length;
  const edge=(i:number,j:number)=>{
    const key=Math.min(i,j)*count+Math.max(i,j);
    if(edges.has(key))edges.delete(key);else edges.set(key,[i,j]);
  };
  for(const [i,j,k] of faces){
    const a=shell[i].p,b=shell[j].p,c=shell[k].p;
    const n=b.clone().sub(a).cross(c.clone().sub(a)).normalize();
    const bulkhead=Math.abs(n.z)>.54;
    const upper=!bulkhead && n.y>.34;
    if(upper){
      // The bridge between paired nacelles or below a centre wing box
      // carries a shear panel. The bolted service door is fitted to that
      // panel, distinct from the fluid inspection port underneath.
      if(!plan.upper_panel)continue;
    }
    const hatch=upper && cover && [a,b,c].some(p=>p.distanceTo(cover.center)<cover.r*1.36);
    const q=bulkhead?ends:hatch?lid:upper?deck:skirt;
    q.push(i,j,k);
    edge(i,j);edge(j,k);edge(k,i);
  }
  if(!skirt.length && !ends.length)throw Error("Empty fuel cradle");
  const panel=(indices:number[],coat:T.Material)=>{
    const map=new Map<number,number>(),xyz:number[]=[],uv:number[]=[],tri:number[]=[];
    for(const id of indices){
      if(!map.has(id)){
        const p=at(id,gap);
        map.set(id,xyz.length/3);
        xyz.push(...p.toArray());uv.push(p.x+p.z,p.y);
      }
      tri.push(map.get(id)!);
    }
    if(tri.length)mesh(holder,surface(xyz,uv,tri),coat);
  };
  panel(skirt,soft?web:alloy);
  panel(ends,style==="caisson"?web:alloy);
  panel(deck,rib);
  panel(lid,web);
  const xyz:number[]=[],uv:number[]=[],idx:number[]=[];
  for(const [i,j] of edges.values()){
    const l=xyz.length/3;
    for(const q of [at(i,gap),at(j,gap),at(j,gap-thickness),at(i,gap-thickness)]){
      xyz.push(...q.toArray());uv.push(q.z,q.y);
    }
    idx.push(l,l+1,l+2,l,l+2,l+3);
  }
  if(idx.length)mesh(holder,surface(xyz,uv,idx),rib);
  // Saddle pads tie the support brackets to each web. Keep the fastener
  // heads on the dry side, including at underfloor access recesses.
  const size=new T.Box3().setFromPoints(shell.map(s=>s.p));
  const countZ=Math.max(2,Math.ceil((size.max.z-size.min.z)/pitch));
  for(let k=0;k<countZ;k++)for(const side of [-1,1]){
    const z=T.MathUtils.lerp(size.min.z,size.max.z,(k+.5)/countZ);
    let value=Infinity,chosen=-1;
    for(let i=0;i<count;i++){
      const {p,n}=shell[i];
      if(n.x*side<.55 || n.y>.20 || n.y<-.66)continue;
      const score=3*Math.abs(p.z-z)+Math.abs(p.y+.05)-p.x*side*.58;
      if(score<value){chosen=i;value=score;}
    }
    if(chosen<0)continue;
    const foot=(d:number)=>at(chosen,d).toArray() as V;
    rod(holder,bead,foot(.0006),foot(gap),gap*2.1,gap*2.2,12);
    rod(holder,alloy,foot(gap),foot(gap+thickness*.9),gap*1.67,gap*1.66,12);
    rod(holder,rib,foot(gap+thickness*.6),foot(gap+thickness*1.82),gap*.77,gap*.77,6);
  }
  batch(holder,false);
}
