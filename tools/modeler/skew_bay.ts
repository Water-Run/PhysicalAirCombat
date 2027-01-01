// SPDX-License-Identifier: GPL-3.0-or-later
// A strut bay that runs slantwise across a wing. The opening is a convex
// polygon in plan, given anticlockwise or clockwise as [x, z] corners.
import * as T from "three";
import {group,lerp,quad,surface,mesh,type V} from "./geometry";
import {openWell,wingBayRoof} from "./bays";

export type Plan=[number,number][];
type Edge=(x:number,z:number)=>number;

/** Signed distances, negative inside the polygon. */
function sides(plan:Plan):Edge[]{
  const cx=plan.reduce((s,p)=>s+p[0],0)/plan.length,cz=plan.reduce((s,p)=>s+p[1],0)/plan.length;
  return plan.map((a,i)=>{
    const b=plan[(i+1)%plan.length],l=Math.hypot(b[0]-a[0],b[1]-a[1]);
    const nx=(b[1]-a[1])/l,nz=-(b[0]-a[0])/l;
    const sign=(cx-a[0])*nx+(cz-a[1])*nz>0?-1:1;
    return (x:number,z:number)=>sign*((x-a[0])*nx+(z-a[1])*nz);
  });
}
const bounds=(plan:Plan,low:number,high:number):[V,V]=>{
  const x=plan.map(p=>p[0]),z=plan.map(p=>p[1]);
  return [[Math.min(...x),low,Math.min(...z)],[Math.max(...x),high,Math.max(...z)]];
};

/** Height of the lower and upper skin over a point of the finished sheet. */
export function thickness(skin:T.Mesh){
  skin.updateMatrix();
  const geo=skin.geometry.index?skin.geometry.toNonIndexed():skin.geometry.clone();
  geo.applyMatrix4(skin.matrix);
  const v=geo.attributes.position;
  return (x:number,z:number):[number,number]|null=>{
    let low=Infinity,high=-Infinity;
    for(let j=0;j<v.count;j+=3){
      const ax=v.getX(j),az=v.getZ(j),bx=v.getX(j+1)-ax,bz=v.getZ(j+1)-az,cx=v.getX(j+2)-ax,cz=v.getZ(j+2)-az;
      const area=bx*cz-bz*cx;
      if(Math.abs(area)<1e-10)continue;
      const s=((x-ax)*cz-(z-az)*cx)/area,t=(bx*(z-az)-bz*(x-ax))/area;
      if(s<-1e-6||t<-1e-6||s+t>1+1e-6)continue;
      const y=v.getY(j)+s*(v.getY(j+1)-v.getY(j))+t*(v.getY(j+2)-v.getY(j));
      low=Math.min(low,y);high=Math.max(high,y);
    }
    return high-low>.02?[low,high]:null;
  };
}

/** A roof under the upper skin and a wall along every edge in `walled`. Call it
 *  before the skin is cut: the walls take their height from the closed wing. */
export function lineBay(parent:T.Group,skin:T.Mesh,plan:Plan,walled:number[],paint:T.Material,foot=(_x:number)=>.0015){
  const span=thickness(skin),box=bounds(plan,-.6,.6);
  wingBayRoof(parent,skin,box,paint);
  const lining=group(parent,"bay lining"),inside=sides(plan);
  // The walls reach down to the skin. A slot of a few millimetres there let
  // the wing tank show from behind.
  for(const i of walled){
    const a=plan[i],b=plan[(i+1)%plan.length],n=Math.ceil(Math.hypot(b[0]-a[0],b[1]-a[1])/.04);
    const row=Array.from({length:n+1},(_,k)=>{
      const x=lerp(a[0],b[0],k/n),z=lerp(a[1],b[1],k/n),e=.002;
      // Unit step out of the opening, so the wall stands behind the cut edge.
      const gx=(inside[i](x+e,z)-inside[i](x-e,z))/(2*e),gz=(inside[i](x,z+e)-inside[i](x,z-e))/(2*e);
      const px=x+gx*.005,pz=z+gz*.005;
      return {x:px,z:pz,gx,gz,h:span(px,pz)};
    });
    for(let k=0;k<n;k++){
      const p=row[k],q=row[k+1];
      if(!p.h||!q.h)continue;
      const f:[V,V,V,V]=[[p.x,p.h[0]+foot(p.x),p.z],[q.x,q.h[0]+foot(q.x),q.z],[q.x,q.h[1]-.004,q.z],[p.x,p.h[1]-.004,p.z]];
      if((q.z-p.z)*p.gx-(q.x-p.x)*p.gz<0)f.reverse();
      quad(lining,paint,f);
    }
  }
}

/** Line the bay and cut the lower wing skin along the same outline. */
export function strutBay(parent:T.Group,skin:T.Mesh,plan:Plan,walled:number[],paint:T.Material){
  // The opening door brushes past the inboard end of these walls.
  lineBay(parent,skin,plan,walled,paint,x=>Math.abs(x)<.9?.004:.0015);
  openWell(skin,bounds(plan,-.6,.6),true,undefined,undefined,sides(plan));
}

/** A stiff panel that lies flush in the wing when the leg is up. `stowed`
 *  takes leg coordinates to the stowed position in the aircraft, `edge` runs
 *  along the front or rear rim from the foot to the trunnion. */
export function legFairing(leg:T.Object3D,outer:T.Material,inner:T.Material,edge:(u:number,rear:boolean)=>[number,number],
                           skin:(x:number,z:number)=>number,stowed:T.Matrix4,gauge=.010,nu=44,nv=8){
  const back=stowed.clone().invert(),point=(u:number,v:number,up:number):V=>{
    const a=edge(u,false),b=edge(u,true),x=lerp(a[0],b[0],v),z=lerp(a[1],b[1],v);
    return new T.Vector3(x,skin(x,z)+up,z).applyMatrix4(back).toArray() as V;
  };
  const faces=(up:number,flip:boolean,paint:T.Material)=>{
    const xyz:number[]=[],uv:number[]=[],idx:number[]=[];
    for(let j=0;j<=nv;j++)for(let i=0;i<=nu;i++){
      xyz.push(...point(i/nu,j/nv,up));uv.push(i/nu,j/nv);
      const n=j*(nu+1)+i;
      if(i&&j)idx.push(...(flip?[n-nu-2,n,n-nu-1,n-nu-2,n-1,n]:[n-nu-2,n-nu-1,n,n-nu-2,n,n-1]));
    }
    mesh(leg,surface(xyz,uv,idx),paint);
  };
  // The outline turns the other way on the other side of the aircraft.
  const a=edge(0,false),b=edge(1,false),c=edge(1,true),turn=(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])>0;
  faces(-.001,!turn,outer);faces(gauge,turn,inner);
  const rim=(k:number):[number,number]=>k<nu?[k/nu,0]:k<nu+nv?[1,(k-nu)/nv]:k<2*nu+nv?[1-(k-nu-nv)/nu,1]:[0,1-(k-2*nu-nv)/nv];
  const total=2*(nu+nv);
  for(let k=0;k<total;k++){
    const p=rim(k),q=rim((k+1)%total);
    const f:[V,V,V,V]=[point(...p,-.001),point(...q,-.001),point(...q,gauge),point(...p,gauge)];
    if(!turn)f.reverse();
    quad(leg,inner,f);
  }
}
