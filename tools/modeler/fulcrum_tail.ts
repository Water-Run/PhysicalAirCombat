// SPDX-License-Identifier: GPL-3.0-or-later
// Beak between the engines of the 9.12: a fixed beam round the brake-chute
// canister, and the two petal brakes that lie on it.
//
// Fitted to photographs of closed brakes, seen from dead astern: "TOBERAS DE
// UN MIG 29" and "Mig7" (Wikimedia Commons), and the Astana museum aircraft
// (CC BY-SA). They show the petals closing to a slot of a few centimetres
// beside the dark door of the canister, an upright web at each end of the
// upper hinge, and no way to see past the canister. No photograph of open
// brakes was found, so the beam under the petals is a fit, not a copy.
import type * as T from "three";
import {box,clamp,group,lerp,line,mesh,rod,smooth,station,surface,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import type {Animate} from "./mechanics";
import type {Paints} from "./livery";

const hinge=3.446,skin=.013,clear=.016;
// station, half width, edge height, crown or keel height
const upper=smoothLoft([
  [hinge,.366,.062,.112],[3.72,.366,-.022,.074],[4.02,.367,-.121,.006],
  [4.32,.37,-.176,-.058],[4.67,.362,-.194,-.098]],3);
const lower=smoothLoft([
  [hinge,.366,-.272,-.310],[3.72,.366,-.268,-.331],[4.02,.367,-.241,-.352],
  [4.32,.37,-.213,-.347],[4.67,.362,-.201,-.306]],3);

// Twin lobes either side of the chute door, rounded at the outer corner.
const reach=(u:number)=>{
  const x=Math.abs(u);
  return 4.425+.245*smooth((x-.30)/.13)-.19*Math.pow(clamp((x-.62)/.38),2.4);
};
const face=(rows:Station[],u:number,z:number)=>{
  const [,w,edge,crown]=station(rows,z);
  return {x:u*w,y:lerp(edge,crown,.5+.5*Math.cos(Math.PI*clamp(Math.abs(u))))};
};

/** Close the open end that openWell() left on a plane, exactly on its cut edges. */
export function sealCut(parent:T.Group,paint:T.MeshStandardMaterial,sheet:T.Mesh,axis:0|2,at:number,
                        lo:V,hi:V,facing:number){
  sheet.updateMatrix();
  const geo=sheet.geometry.clone().applyMatrix4(sheet.matrix),p=geo.attributes.position,index=geo.index;
  const along=axis===2?0:2,count=index?index.count:p.count;
  const point=(i:number):V=>{const k=index?index.getX(i):i;return [p.getX(k),p.getY(k),p.getZ(k)];};
  const edges:[V,V][]=[];
  for(let i=0;i<count;i+=3){
    const t=[point(i),point(i+1),point(i+2)];
    const on=t.filter(q=>Math.abs(q[axis]-at)<2e-5&&q.every((v,k)=>k===axis||v>lo[k]-1e-5&&v<hi[k]+1e-5));
    if(on.length===2&&Math.abs(on[0][along]-on[1][along])>1e-6)
      edges.push(on[0][along]<on[1][along]?[on[0],on[1]]:[on[1],on[0]]);
  }
  geo.dispose();
  const stops=[...new Set(edges.flat().map(q=>q[along]))].sort((a,b)=>a-b);
  const pts:number[]=[],uv:number[]=[],idx:number[]=[];
  for(let i=1;i<stops.length;i++){
    const [a,b]=[stops[i-1],stops[i]],mid=.5*(a+b);
    if(b-a<1e-6)continue;
    const over=edges.filter(e=>e[0][along]<=mid&&e[1][along]>=mid);
    if(over.length<2)continue;
    const height=(e:[V,V],s:number)=>lerp(e[0][1],e[1][1],(s-e[0][along])/(e[1][along]-e[0][along]));
    over.sort((c,d)=>height(c,mid)-height(d,mid));
    const [low,high]=[over[0],over.at(-1)!],k=pts.length/3;
    for(const [s,e] of [[a,low],[b,low],[b,high],[a,high]] as [number,[V,V]][]){
      const q:V=[0,height(e,s),0];q[axis]=at;q[along]=s;
      pts.push(...q);uv.push(s*.25,q[1]*.25);
    }
    // Counter-clockwise faces +Z on a plane across Z and -X on one across X.
    if((facing>0)===(axis===2))idx.push(k,k+1,k+2,k,k+2,k+3);
    else idx.push(k,k+2,k+1,k,k+3,k+2);
  }
  if(!pts.length)throw new Error(`No cut edge at ${at} on axis ${axis}`);
  return mesh(parent,surface(pts,uv,idx),paint);
}

function beam(tail:T.Group,p:Paints){
  // The beam carries the canister. Its flanks are the walls seen between the
  // petals, and it fills the slot beside the chute door.
  const root=group(tail,"brake beam"),n=36,m=20,front=3.40;
  const pts:number[]=[],uv:number[]=[],idx:number[]=[];
  const at=(u:number,z:number,sign:number)=>{
    const rows=sign>0?upper:lower,s=Math.max(z,hinge),q=face(rows,u,s),other=face(sign>0?lower:upper,u,s);
    const half=Math.max(.0015,Math.abs(q.y-other.y)*.5-skin-clear);
    return [q.x,(q.y+other.y)*.5+sign*half,z] as V;
  };
  for(const sign of [1,-1]){
    const base=pts.length/3;
    for(let k=0;k<=m;k++)for(let c=0;c<=n;c++){
      const u=(c/n*2-1)*.955;
      pts.push(...at(u,lerp(front,reach(u)-.034,k/m),sign));uv.push(c/n,k/m);
      if(!k||!c)continue;
      const a=base+k*(n+1)+c,b=a-n-1;
      if(sign>0)idx.push(b-1,a-1,a,b-1,a,b);else idx.push(b-1,a,a-1,b-1,b,a);
    }
  }
  const half=(m+1)*(n+1),edge:number[]=[];
  for(let k=0;k<=m;k++)edge.push(k*(n+1));
  for(let c=1;c<=n;c++)edge.push(m*(n+1)+c);
  for(let k=m-1;k>=0;k--)edge.push(k*(n+1)+n);
  // Separate vertices keep the corner of the flank sharp.
  const start=pts.length/3;
  for(const e of edge)for(const v of [e,e+half]){
    pts.push(pts[v*3],pts[v*3+1],pts[v*3+2]);uv.push(uv[v*2],uv[v*2+1]);
  }
  for(let k=1;k<edge.length;k++){
    const a=start+k*2;
    idx.push(a-2,a-1,a,a,a-1,a+1);
  }
  mesh(root,surface(pts,uv,idx),p.frame);
  for(const sign of [1,-1])for(const z of [3.62,3.83,4.04,4.25])
    line(root,p.strut,Array.from({length:25},(_,k)=>{
      const q=at((k/24*2-1)*.94,z,sign);q[1]+=sign*.001;return q;
    }),.004,5,1);
}

/** Beam and petals. `skinTop` gives the height of the fixed skin ahead of the hinge. */
export function petalBrakes(tail:T.Group,p:Paints,animate:Animate[],body:(x:number,z:number,top:boolean)=>number){
  beam(tail,p);
  for(const side of [-1,1]){
    const rows=side>0?upper:lower,pivot:V=[0,side>0?.104:-.303,hinge];
    const petal=group(tail,"dorsal brake",pivot);
    petal.userData.side=side;
    const n=32,m=18;
    const at=(u:number,v:number,inner:boolean):V=>{
      const z=lerp(hinge,reach(u),v),q=face(rows,u,z);
      return [q.x,q.y-(inner?side*skin*(1-.62*Math.abs(u)):0)-pivot[1],z-pivot[2]];
    };
    const pts:number[]=[],uv:number[]=[],idx:number[]=[];
    for(const inner of [false,true]){
      const base=pts.length/3;
      for(let k=0;k<=m;k++)for(let c=0;c<=n;c++){
        pts.push(...at(c/n*2-1,k/m,inner));uv.push(c/n,k/m);
        if(!k||!c)continue;
        const a=base+k*(n+1)+c,b=a-n-1;
        if((side>0)!==inner)idx.push(b-1,a-1,a,b-1,a,b);
        else idx.push(b-1,a,a-1,b-1,b,a);
      }
    }
    mesh(petal,surface(pts,uv,idx),p.plain);
    // The rim closes all four sides, the hinge edge included.
    const loop:[number,number][]=[];
    for(let k=0;k<=m;k++)loop.push([-1,k/m]);
    for(let c=1;c<=n;c++)loop.push([c/n*2-1,1]);
    for(let k=m-1;k>=0;k--)loop.push([1,k/m]);
    for(let c=n-1;c>=0;c--)loop.push([c/n*2-1,0]);
    const strip:number[]=[],st:number[]=[],tri:number[]=[];
    for(const [k,[u,v]] of loop.entries()){
      strip.push(...at(u,v,false),...at(u,v,true));st.push(k/loop.length,0,k/loop.length,1);
      if(!k)continue;
      const a=k*2;
      if(side>0)tri.push(a-2,a-1,a,a,a-1,a+1);else tri.push(a-2,a,a-1,a,a+1,a-1);
    }
    mesh(petal,surface(strip,st,tri),p.steel);
    for(const u of [-.55,.55])
      line(petal,p.frame,Array.from({length:7},(_,k)=>{
        const q=at(u,.06+k*.14,true);return [q[0],q[1]-side*.001,q[2]] as V;}),.005,6,1);
    // The pin line is straight and the skins fall away from it, so the lugs
    // stand on the skin. The middle half turns, the outer two are fixed.
    const forks=group(tail,"brake hinge");
    for(const x of [-.235,0,.235]){
      const u=x/station(rows,hinge)[1],own=at(u,.045,false),fixed=body(x,hinge-.034,side>0);
      rod(petal,p.steel,[x-.017,0,0],[x+.017,0,0],.011,.011,14);
      rod(petal,p.steel,[x,0,0],[x,own[1],own[2]],.009,.007,10);
      for(const d of [-1,1]){
        const seat:V=[x+d*.027,pivot[1],hinge];
        rod(forks,p.steel,[seat[0]-.009,seat[1],seat[2]],[seat[0]+.009,seat[1],seat[2]],.012,.012,14);
        rod(forks,p.steel,seat,[seat[0],fixed-side*.004,hinge-.034],.009,.007,10);
      }
      box(forks,p.steel,[x,fixed+side*.001,hinge-.034],[.082,.006,.03],.002);
    }
    animate.push(s=>{petal.rotation.x=-side*s.speedBrake*.935;});
  }
}
