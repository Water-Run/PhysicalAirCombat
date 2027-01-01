// SPDX-License-Identifier: GPL-3.0-or-later
// Offline clipping in the rest frame. Preserve UVs and the interpolated
// vertex normal along each new edge. Parts can move through a real opening
// without disabling depth tests or masking an entire assembly.
import * as T from "three";
import {box,clamp,group,lerp,mesh,quad,rod,sectionPoint,station,surface,tau,type Paint,type Rib,type Station,type V} from "./geometry";
import type {ExteriorId,Paints} from "./livery";

// Place the axis against the entire curved lip, not one vertical sample.
// The metal cheeks stay with the bay; the lugs turn with the leaf.
type SeatSurface=(x:number,z:number)=>number;
export function noseAxis(x:number,mid:number,length:number,skin:SeatSurface){
  const front=mid-length*.5,back=mid+length*.5;
  const slope=(skin(x,back)-skin(x,front))/length;
  let y=Infinity;
  for(let i=0;i<=52;i++){
    const z=lerp(front,back,i/52);
    y=Math.min(y,skin(x,z)-slope*(z-mid));
  }
  return {slope,y:y-.003};
}

export function bayBearings(parent:T.Object3D,door:T.Group,paint:Paint,metal:Paint,
                            skin:SeatSurface,length:number,dir:number,slope:number,
                            stations:number[],pinRadius=.008){
  const {x,y,z}=door.position;
  const cheek=group(parent,"bay lining");
  const lip=pinRadius<.004?.012:.006;
  const base=(u:number):V=>[x-dir*lip,y+slope*u,z+u];
  const top=(u:number):V=>[x-dir*lip,skin(x,z+u)+.012,z+u];
  const reach=length*.5-.012;
  for(let i=0;i<34;i++){
    const a=lerp(-reach,reach,i/34),b=lerp(-reach,reach,(i+1)/34);
    quad(cheek,paint,dir>0?[base(a),base(b),top(b),top(a)]:[base(b),base(a),top(a),top(b)]);
  }
  rod(cheek,metal,base(-reach),base(reach),.004,.004,12);
  for(const station of stations){
    const u=(station-.5)*length;
    const journal=(d:number):V=>[0,(u+d)*slope,u+d];
    const depth=skin(x+dir*.028,z+u)-y+.006;
    rod(door,metal,journal(-.039),journal(.039),pinRadius,pinRadius,14);
    rod(door,metal,journal(0),[dir*.028,depth,u],pinRadius,.006,12);
  }
  if(slope)door.userData.motion={...door.userData.motion,sill_slope:slope};
}

export function stationBottomY(rows:Station[],x:number,z:number):number|null{
  if(z<rows[0][0]-.05||z>rows[rows.length-1][0]+.05)return null;
  const [,w,lo,hi,cx=0,k=1]=station(rows,z);
  const dx=Math.abs(x-cx);
  if(dx>=w*.992)return null;
  const u=Math.pow(dx/w,1/k);
  const cy=(lo+hi)*.5,ry=(hi-lo)*.5;
  const c=Math.sqrt(Math.max(0,1-u*u));
  return cy-ry*Math.pow(c,k);
}

export function wheelRoofOffset(x:number,z:number,z0:number,rise:number){
  const d=Math.abs(x),u=(d-.83)/.727,v=(z-z0)/.449;
  const t=clamp((1.82-d)/.376);
  return rise*Math.exp(-(u**4+v**4))*t*t*(3-2*t);
}

// Fair the top of a shallow wheel pocket into the neighbouring ribs.
// Move the existing surface and transform its vertex normals with the
// same local derivative. The opening below is cut separately.
export function wheelRoof(panel:T.Mesh,z0:number,rise:number,aft?:number){
  const {position,normal}=panel.geometry.attributes;
  const offset=(x:number,z:number)=>wheelRoofOffset(x,z,z0,rise)*
    // The cove of the flap behind the bay keeps its shape.
    (aft==null?1:1.-T.MathUtils.smoothstep(z,aft-.136,aft-.012));
  for(let i=0;i<position.count;++i){
    const x=position.getX(i),z=position.getZ(i),y=position.getY(i);
    const dy=offset(x,z);
    if(dy<.00001)continue;
    const step=.0005,n=new T.Vector3().fromBufferAttribute(normal,i);
    n.x-=n.y*(offset(x+step,z)-offset(x-step,z))/(2*step);
    n.z-=n.y*(offset(x,z+step)-offset(x,z-step))/(2*step);
    n.normalize();
    position.setY(i,y+dy);
    normal.setXYZ(i,n.x,n.y,n.z);
  }
}

export function wingBottomY(ribs:Rib[],xAbs:number,z:number):number|null{
  if(xAbs<ribs[0][0]-.02||xAbs>ribs[ribs.length-1][0]+.02)return null;
  let j=0;
  while(j<ribs.length-2&&ribs[j+1][0]<xAbs)++j;
  const a=ribs[j],b=ribs[j+1];
  const f=clamp((xAbs-a[0])/Math.max(1e-5,b[0]-a[0]));
  const le=lerp(a[1],b[1],f),te=lerp(a[2],b[2],f);
  if(z<le-.02||z>te+.02)return null;
  const u=clamp((z-le)/Math.max(1e-5,te-le));
  const y=lerp(a[3],b[3],f),thick=lerp(a[4],b[4],f);
  const profile=1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4;
  return y-thick*(profile+.012);
}

// The upper skin at the same place, mirrored about the chord line.
export function wingTopY(ribs:Rib[],xAbs:number,z:number):number|null{
  const low=wingBottomY(ribs,xAbs,z);
  if(low===null)return null;
  let j=0;
  while(j<ribs.length-2&&ribs[j+1][0]<xAbs)++j;
  const a=ribs[j],b=ribs[j+1];
  return 2*lerp(a[3],b[3],clamp((xAbs-a[0])/Math.max(1e-5,b[0]-a[0])))-low;
}

/** Gives a panel cut out of a skin its depth: an inner face `thickness` below
 *  the outer one and a rim round every open edge. Without it an open brake or
 *  spoiler is a sheet that cannot be seen from behind. */
export function backed(sheet:T.Mesh,inner:Paint,thickness:number|((at:T.Vector3)=>number)){
  const geo=sheet.geometry,at=geo.getAttribute("position"),index=geo.getIndex();
  const ids:number[]=[],own:T.Vector3[]=[],seen=new Map<string,number>();
  for(let i=0;i<at.count;i++){
    const v=new T.Vector3().fromBufferAttribute(at,i),key=v.toArray().map(x=>Math.round(x*2.e4)).join();
    if(!seen.has(key)){seen.set(key,own.length);own.push(v);}
    ids.push(seen.get(key)!);
  }
  const faces:number[][]=[],normal=own.map(()=>new T.Vector3()),edges=new Map<string,[number,number,number]>();
  for(let i=0;i<(index?index.count:at.count);i+=3){
    const f=[0,1,2].map(k=>ids[index?index.getX(i+k):i+k]);
    if(new Set(f).size<3)continue;
    const n=own[f[1]].clone().sub(own[f[0]]).cross(own[f[2]].clone().sub(own[f[0]]));
    if(n.length()<1.e-9)continue;
    faces.push(f);
    for(let k=0;k<3;k++){
      normal[f[k]].add(n);
      const a=f[k],b=f[(k+1)%3],key=a<b?`${a},${b}`:`${b},${a}`,e=edges.get(key);
      if(e)e[2]++;else edges.set(key,[a,b,1]);
    }
  }
  const low=own.map((v,i)=>v.clone().addScaledVector(normal[i].normalize(),-(typeof thickness==="number"?thickness:thickness(v))));
  const xyz=low.flatMap(v=>v.toArray()),uv=low.flatMap(()=>[0,0]),tri=faces.flatMap(([a,b,c])=>[a,c,b]);
  for(const [a,b,n] of edges.values()){
    if(n!==1)continue;
    const k=xyz.length/3;
    for(const v of [own[a],low[a],low[b],own[b]]){xyz.push(...v.toArray());uv.push(0,0);}
    tri.push(k,k+1,k+2,k,k+2,k+3);
  }
  const back=mesh(sheet.parent!,surface(xyz,uv,tri),inner);
  // The coarser copies for a distant view must not cross each other.
  sheet.userData.apart=back.userData.apart=Math.min(...typeof thickness==="number"?[thickness]:own.map(thickness));
  return back;
}
// Build a watertight, curved structural door/airbrake panel that conforms
// directly to the exact outer skin height surface yAt(wx, wz) in the closed
// state, eliminating floating flat planks from rear/front/belly views.
export function contourPanel(
  parent:T.Object3D,outerMat:Paint,innerMat:Paint,pivot:V,
  x0:number,x1:number,z0:number,z1:number,
  yAt:(wx:number,wz:number)=>number,thickness=.018,nx=10,nz=6,
  leading?:(x:number)=>number,skinUV?:(x:number,z:number)=>[number,number]
){
  const loX=Math.min(x0,x1),hiX=Math.max(x0,x1);
  const loZ=Math.min(z0,z1),hiZ=Math.max(z0,z1);
  const cols=nx+1;
  const oPos:number[]=[],oUv:number[]=[],oIdx:number[]=[];
  const iPos:number[]=[],iUv:number[]=[],iIdx:number[]=[];
  const gridO:V[][]=[],gridI:V[][]=[];
  for(let j=0;j<=nz;++j){
    const vz=j/nz;
    const rowO:V[]=[],rowI:V[]=[];
    for(let i=0;i<=nx;++i){
      const ux=i/nx,wx=lerp(loX,hiX,ux);
      const wz=lerp(leading?Math.max(loZ,leading(wx)):loZ,hiZ,vz);
      const wy=yAt(wx,wz);
      const po:V=[wx-pivot[0],wy-.002-pivot[1],wz-pivot[2]];
      const pi:V=[wx-pivot[0],wy+thickness-pivot[1],wz-pivot[2]];
      rowO.push(po);rowI.push(pi);
      oPos.push(...po);
      if(skinUV)oUv.push(...skinUV(wx,wz));else oUv.push(ux,vz);
      iPos.push(...pi);iUv.push(ux,vz);
    }
    gridO.push(rowO);gridI.push(rowI);
  }
  for(let j=0;j<nz;++j){
    for(let i=0;i<nx;++i){
      const a=j*cols+i,b=a+1,c=a+cols+1,d=a+cols;
      oIdx.push(a,b,c,a,c,d);
      iIdx.push(a,c,b,a,d,c);
    }
  }
  // Close all four perimeter thickness edges on the inner structural mesh.
  const addSkirt=(a0:V,a1:V,b1:V,b0:V)=>{
    const k=iPos.length/3;
    iPos.push(...a0,...a1,...b1,...b0);
    iUv.push(0,0,1,0,1,1,0,1);
    // Traverse the boundary opposite to the outer face.
    iIdx.push(k,k+2,k+1,k,k+3,k+2);
  };
  for(let i=0;i<nx;++i){
    addSkirt(gridO[0][i],gridO[0][i+1],gridI[0][i+1],gridI[0][i]);
    addSkirt(gridO[nz][i+1],gridO[nz][i],gridI[nz][i],gridI[nz][i+1]);
  }
  for(let j=0;j<nz;++j){
    addSkirt(gridO[j+1][0],gridO[j][0],gridI[j][0],gridI[j+1][0]);
    addSkirt(gridO[j][nx],gridO[j+1][nx],gridI[j+1][nx],gridI[j][nx]);
  }
  mesh(parent,surface(oPos,oUv,oIdx),outerMat);
  mesh(parent,surface(iPos,iUv,iIdx),innerMat);
}

/** Cross-section of a lofted skin (rows x steps, full circle) at z on one side, as
 *  [x, y] points from the top centre through the widest point to the bottom centre.
 *  Door contours follow these facets, so a closed panel sits a fixed gap outside
 *  the skin that openWell() actually cuts. */
export function loftSection(rows:Station[],steps:number,z:number,side:number):[number,number][]{
  let i=0;
  while(i<rows.length-2&&rows[i+1][0]<z)++i;
  const a=rows[i],b=rows[i+1],t=clamp((z-a[0])/Math.max(1e-9,b[0]-a[0]));
  const out:[number,number][]=[];
  // j runs from the top centre (angle 0) through the widest point to the bottom centre.
  for(let n=0;n<=(steps>>1);++n){
    const j=side>0?(steps>>1)+n:(steps>>1)-n;
    const p=sectionPoint(a,-Math.PI+j*tau/steps),q=sectionPoint(b,-Math.PI+j*tau/steps);
    out.push([lerp(p[0],q[0],t),lerp(p[1],q[1],t)]);
  }
  return out;
}

/** Height of a section polyline at x; upper selects the part above the widest point. */
export function sectionY(poly:[number,number][],x:number,upper:boolean):number{
  const mid=(poly.length-1)>>1;
  const lo=upper?0:mid,hi=upper?mid:poly.length-1;
  for(let j=lo;j<hi;++j){
    const a=poly[j],b=poly[j+1];
    if((a[0]-x)*(b[0]-x)<=0&&a[0]!==b[0])return lerp(a[1],b[1],(x-a[0])/(b[0]-a[0]));
  }
  return upper?poly[0][1]:poly[poly.length-1][1];
}

export interface PanelRow{z:number;pts:[number,number][];nrm:[number,number][]}

/** Door panel through explicit section contours: every row lists the outer skin
 *  points from the hinge edge to the free edge with their outward normals. The
 *  outer face sits gap outside the skin, the inner face thickness inside it, and
 *  all four edges are closed. */
export function profilePanel(
  parent:T.Object3D,outerMat:Paint,innerMat:Paint,pivot:V,rows:PanelRow[],thickness=.018,gap=.002
){
  const cols=rows[0].pts.length,nz=rows.length-1;
  const oPos:number[]=[],oUv:number[]=[],oIdx:number[]=[];
  const iPos:number[]=[],iUv:number[]=[],iIdx:number[]=[];
  const gridO:V[][]=[],gridI:V[][]=[];
  for(let j=0;j<=nz;++j){
    const r=rows[j],rowO:V[]=[],rowI:V[]=[];
    for(let i=0;i<cols;++i){
      const [x,y]=r.pts[i],[nx,ny]=r.nrm[i];
      const po:V=[x+nx*gap-pivot[0],y+ny*gap-pivot[1],r.z-pivot[2]];
      const pi:V=[x-nx*thickness-pivot[0],y-ny*thickness-pivot[1],r.z-pivot[2]];
      rowO.push(po);rowI.push(pi);
      oPos.push(...po);oUv.push(i/(cols-1),j/nz);
      iPos.push(...pi);iUv.push(i/(cols-1),j/nz);
    }
    gridO.push(rowO);gridI.push(rowI);
  }
  // The outer face must look along its normal: t x z has to agree with n.
  let forward=true;
  for(let i=0;i+1<cols&&i<rows[0].pts.length;++i){
    const a=rows[0].pts[i],b=rows[0].pts[i+1],n=rows[0].nrm[i];
    const tx=b[0]-a[0],ty=b[1]-a[1];
    if(tx*tx+ty*ty>1e-12){forward=(ty*n[0]-tx*n[1])*(rows[1].z-rows[0].z)>0;break;}
  }
  for(let j=0;j<nz;++j){
    for(let i=0;i<cols-1;++i){
      const a=j*cols+i,b=a+1,c=a+cols+1,d=a+cols;
      if(forward){oIdx.push(a,b,c,a,c,d);iIdx.push(a,c,b,a,d,c);}
      else{oIdx.push(a,c,b,a,d,c);iIdx.push(a,b,c,a,c,d);}
    }
  }
  // Close all four perimeter thickness edges on the inner structural mesh.
  const addSkirt=(a0:V,a1:V,b1:V,b0:V)=>{
    const k=iPos.length/3;
    iPos.push(...a0,...a1,...b1,...b0);
    iUv.push(0,0,1,0,1,1,0,1);
    // An opposite coincident face cancels the computed vertex normals.
    // Pick a single outward winding from the measured section instead.
    if(forward)iIdx.push(k,k+2,k+1,k,k+3,k+2);
    else iIdx.push(k,k+1,k+2,k,k+2,k+3);
  };
  for(let i=0;i<cols-1;++i){
    addSkirt(gridO[0][i],gridO[0][i+1],gridI[0][i+1],gridI[0][i]);
    addSkirt(gridO[nz][i+1],gridO[nz][i],gridI[nz][i],gridI[nz][i+1]);
  }
  for(let j=0;j<nz;++j){
    addSkirt(gridO[j+1][0],gridO[j][0],gridI[j][0],gridI[j+1][0]);
    addSkirt(gridO[j][cols-1],gridO[j+1][cols-1],gridI[j+1][cols-1],gridI[j][cols-1]);
  }
  mesh(parent,surface(oPos,oUv,oIdx),outerMat);
  mesh(parent,surface(iPos,iUv,iIdx),innerMat);
}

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

export function openWell(skin:T.Mesh,cut:Cut,lowerOnly=false,roof?:(x:number,z:number)=>number,
                         removed?:(triangle:Vertex[])=>void,
                         edges:((x:number,z:number,y:number)=>number)[]=[]){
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
  // Slope of the flat triangle. An end web shares smoothed normals with the
  // upper skin, and would otherwise be cut in one triangle and left in the next.
  const upward=([a,b,c]:Vertex[])=>{
    const n=new T.Vector3(b[0]-a[0],b[1]-a[1],b[2]-a[2]).cross(new T.Vector3(c[0]-a[0],c[1]-a[1],c[2]-a[2]));
    return Math.abs(n.y)/Math.max(n.length(),1e-12);
  };
  for(let j=0;j<v.count;j+=3){
    let poly=[vertex(j),vertex(j+1),vertex(j+2)];
    if(lowerOnly && (poly[0][4]+poly[1][4]+poly[2][4])>0.3 && upward(poly)>.05){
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
    // Optional half-planes bound a swept or chamfered wheel pocket.
    // Work in the original skin plane to keep the removed door in register.
    for(const edge of edges){
      if(poly.length<3)break;
      const {outside,inside}=splitFn(poly,q=>edge(q[0],q[2],q[1]));
      for(let i=2;i<outside.length;++i)add(outside[0],outside[i-1],outside[i]);
      poly=inside;
    }
    // Clip the final aperture to the actual top of the cavity, leaving
    // the original UVs and normals on curved cheeks outside the pocket.
    if(roof && poly.length>2){
      const {outside,inside}=splitFn(poly,q=>q[1]-roof(q[0],q[2]));
      for(let i=2;i<outside.length;++i)add(outside[0],outside[i-1],outside[i]);
      poly=inside;
    }
    // A curved door needs the actual removed patch, not a second,
    // differently tessellated approximation of the same airfoil.
    if(removed)for(let i=2;i<poly.length;i++)removed([poly[0],poly[i-1],poly[i]]);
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
/** Ceiling of a bay that is open through the lower wing skin only. It is the
 *  upper skin over the opening, turned over and set `drop` metres below, so
 *  it follows the same airfoil and any local rise over the wheel. */
export function wingBayRoof(parent:T.Group,skin:T.Mesh,cut:Cut,paint:T.Material,drop=.004){
  const [lo,hi]=cut;
  skin.updateMatrix();
  const geo=skin.geometry.index?skin.geometry.toNonIndexed():skin.geometry.clone();
  geo.applyMatrix4(skin.matrix);
  const {position:v,normal:n,uv:t}=geo.attributes;
  const xyz:number[]=[],normal:number[]=[],uv:number[]=[];
  for(let j=0;j<v.count;j+=3){
    let poly=[j,j+1,j+2].map((i):Vertex=>[v.getX(i),v.getY(i),v.getZ(i),n.getX(i),n.getY(i),n.getZ(i),t.getX(i),t.getY(i)]);
    if(poly[0][4]+poly[1][4]+poly[2][4]<=.3)continue;
    for(const [dim,edge,dir] of [[0,lo[0],1],[0,hi[0],-1],[2,lo[2],1],[2,hi[2],-1]]){
      if(poly.length<3)break;
      poly=split(poly,dim,edge,dir).inside;
    }
    for(let i=2;i<poly.length;i++)for(const q of [poly[0],poly[i],poly[i-1]]){
      xyz.push(q[0],q[1]-drop,q[2]);normal.push(-q[3],-q[4],-q[5]);uv.push(q[6],q[7]);
    }
  }
  geo.dispose();
  if(!xyz.length)throw new Error("Wing bay has no upper skin above it");
  const sheet=new T.BufferGeometry();
  sheet.setAttribute("position",new T.Float32BufferAttribute(xyz,3));
  sheet.setAttribute("normal",new T.Float32BufferAttribute(normal,3));
  sheet.setAttribute("uv",new T.Float32BufferAttribute(uv,2));
  sheet.normalizeNormals();
  mesh(group(parent,"bay lining"),sheet,paint);
}

/** Front, rear and outboard walls of the same bay. Their height is measured
 *  on the finished skin 6 mm outside the opening. No wall is built where
 *  there is no lower skin to carry it. `behind` is the distance of the rear
 *  wall from the opening, less where a flap nose turns right behind it. */
export function wingBayWalls(parent:T.Group,skin:T.Mesh,cut:Cut,paint:T.Material,behind=.006){
  const [lo,hi]=cut,out=.006,left=Math.abs(lo[0])>Math.abs(hi[0]);
  skin.updateMatrix();
  const geo=skin.geometry.index?skin.geometry.toNonIndexed():skin.geometry.clone();
  geo.applyMatrix4(skin.matrix);
  const v=geo.attributes.position;
  const span=(x:number,z:number)=>{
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
    return high-low>.02?[low+.0015,high-.004]:null;
  };
  const wall=group(parent,"bay lining");
  const inboard=left?hi[0]:lo[0],outboard=left?lo[0]-out:hi[0]+out;
  const front=lo[2]-out,rear=hi[2]+behind;
  for(const [a,b,inward] of [[[inboard,front],[outboard,front],[0,1]],[[outboard,front],[outboard,rear],[left?1:-1,0]],
      [[outboard,rear],[inboard,rear],[0,-1]]] as [number[],number[],number[]][]){
    const n=Math.ceil(Math.hypot(b[0]-a[0],b[1]-a[1])/.04);
    const row=Array.from({length:n+1},(_,i)=>{
      const x=lerp(a[0],b[0],i/n),z=lerp(a[1],b[1],i/n);
      return {x,z,h:span(x,z)};
    });
    for(let i=0;i<n;i++){
      const p=row[i],q=row[i+1];
      if(!p.h||!q.h)continue;
      const f:[V,V,V,V]=[[p.x,p.h[0],p.z],[q.x,q.h[0],q.z],[q.x,q.h[1],q.z],[p.x,p.h[1],p.z]];
      // Face the open bay: the upward edge crossed with the run points inward.
      const nx=-(q.z-p.z),nz=q.x-p.x;
      if(nx*inward[0]+nz*inward[1]<0)f.reverse();
      quad(wall,paint,f);
    }
  }
  geo.dispose();
}

// Fixed trim is authored as a continuous loft, but its triangles must
// travel with the supporting sections after a break. Both sides of the
// plane use the very same intersection vertices, normals and UVs.
// Inputs are static meshes whose containing groups use the body frame.
export function forwardSkin(sheet:T.Mesh,plane:number,owner:T.Group){
  sheet.updateMatrix();
  const original=sheet.geometry;
  original.computeBoundingBox();
  const bounds=original.boundingBox!.clone().applyMatrix4(sheet.matrix);
  if(bounds.min.z>=plane)return;
  if(bounds.max.z<=plane){
    owner.add(sheet);
    return;
  }
  const xyz:number[]=[],normals:number[]=[],uv:number[]=[];
  const a=bounds.min,b=bounds.max;
  openWell(sheet,[[a.x-1,a.y-1,a.z-1],[b.x+1,b.y+1,plane]],false,undefined,triangle=>{
    for(const q of triangle){
      xyz.push(q[0],q[1],q[2]);normals.push(q[3],q[4],q[5]);uv.push(q[6],q[7]);
    }
  });
  if(xyz.length){
    const part=new T.BufferGeometry();
    part.setAttribute("position",new T.Float32BufferAttribute(xyz,3));
    part.setAttribute("normal",new T.Float32BufferAttribute(normals,3));
    part.setAttribute("uv",new T.Float32BufferAttribute(uv,2));
    part.normalizeNormals();
    mesh(owner,part,sheet.material as Paint);
  }
  if(!sheet.geometry.attributes.position.count)sheet.removeFromParent();
}

function splitFn(polygon:Vertex[],g:(p:Vertex)=>number){
  const inside:Vertex[]=[],outside:Vertex[]=[];
  for(let i=0;i<polygon.length;i++){
    const a=polygon[i],b=polygon[(i+1)%polygon.length];
    const la=g(a),lb=g(b);
    if(la<=0)inside.push(a);
    if(la>=0)outside.push(a);
    if((la<0&&lb>0)||(la>0&&lb<0)){
      // Bisect along the edge: the sign change is bracketed by s and t.
      let s=0,t=1;
      for(let n=0;n<44;++n){
        const m=(s+t)*.5;
        if((g(a.map((x,k)=>x+(b[k]-x)*m))<0)===(la<0))s=m;else t=m;
      }
      const point=a.map((x,k)=>x+(b[k]-x)*(s+t)*.5);
      inside.push(point);outside.push(point);
    }
  }
  return {inside,outside};
}

/** openWell for an opening whose outboard edge follows a curve: the box cut is
 *  limited to side * x <= xAt(z), so a slot can stay inside a curved junction. */
export function openSlot(skin:T.Mesh,cut:Cut,side:number,xAt:(z:number)=>number){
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
  const far=(p:Vertex)=>side*p[0]-xAt(p[2]);
  for(let j=0;j<v.count;j+=3){
    let poly=[vertex(j),vertex(j+1),vertex(j+2)];
    if(lo.some((a,k)=>poly.every(p=>p[k]<=a)||poly.every(p=>p[k]>=hi[k]))){
      add(poly[0],poly[1],poly[2]);continue;
    }
    const edge=splitFn(poly,far);
    for(let i=2;i<edge.outside.length;++i)add(edge.outside[0],edge.outside[i-1],edge.outside[i]);
    poly=edge.inside;
    for(let k=0;k<6&&poly.length>2;k++){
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
  return mig?[[-.3095,-.57,-3.665],[.3155,.458,-1.205]]:[[-.241,-.831,-6.058],[.241,.121,-4.114]];
}
// Under a cockpit the roof is no higher than the leg needs. The stowed tyre
// has its own recess, `half` wide either side of the centreline over `z`, up
// to the top of the opening. Elsewhere the roof lies at `deck`.
export interface TyreRecess { deck:number; half:number; z:[number,number] }
function recessedRoof(well:T.Group,p:Paints<ExteriorId>,width:number,depth:number,bottom:number,
                      height:number,recess:TyreRecess){
  const middle=well.position.z,low=recess.deck-bottom,thick=.017;
  const a=Math.max(-depth*.5,recess.z[0]-middle),b=Math.min(depth*.5,recess.z[1]-middle);
  const half=Math.min(width*.5,recess.half),open=half<width*.5-thick;
  const slab=(x:number,y:number,from:number,to:number,w:number)=>{
    if(to-from>.001&&w>.001)box(well,p.darkMetal,[x,y,(from+to)*.5],[w,.021,to-from]);
  };
  slab(0,height,a,b,2*half);
  slab(0,low,-depth*.5,a,width);slab(0,low,b,depth*.5,width);
  for(const s of [-1,1]){
    box(well,p.strut,[s*width*.5,low*.5,0],[thick,low,depth]);
    const wall=open?.009:thick,x=open?s*(half+wall*.5):s*width*.5;
    // A narrow recess is one pressed pan of the roof, in the paint of the
    // roof, with a flange round its mouth. A wide one shares the side walls.
    box(well,open?p.darkMetal:p.strut,[x,(low+height)*.5,(a+b)*.5],[wall,height-low,b-a]);
    if(open){
      slab(s*(half+width*.5)*.5,low,a,b,width*.5-half);
      box(well,p.steel,[s*(half+.006),low-.0125,(a+b)*.5],[.014,.006,b-a]);
    }
    const end=s<0?-depth*.5:depth*.5,edge=s<0?a:b;
    box(well,p.frame,[0,low*.5,end],[width,low,thick]);
    box(well,open?p.darkMetal:p.frame,[0,(low+height)*.5,edge],[2*half,height-low,thick]);
    for(let j=0;j<5;j++){
      const z=depth*(j*.21-.42),y=!open&&z>a&&z<b?height:low;
      box(well,p.steel,[s*(width*.5-.008),y*.48,z],[.014,y*.952,.024]);
    }
    // The duct runs from bulkhead to bulkhead.
    rod(well,p.heat,[s*(width*.5-.026),low*.82,-depth*.5],[s*(width*.5-.026),low*.82,depth*.5],.01);
  }
}
/** `recess` gives the roof a low deck with a raised space for the tyre. Without
 *  it the roof is one plate at the top of the opening, as before. */
export function noseWell(parent:T.Group,p:Paints<ExteriorId>,mig:boolean,opening?:Cut,floorY?:number,
                         forwardDrop=0.,skin?:(x:number,z:number)=>number,recess?:TyreRecess){
  const [lo,hi]=opening??noseOpening(mig);
  const bottom=floorY??(mig?.031:-.552);
  // Inset bay sidewalls slightly inside the fuselage skin opening so they
  // never protrude through curved cheeks in side views.
  const inset=.018;
  const width=Math.max(.1,hi[0]-lo[0]-inset*2),depth=Math.max(.2,hi[2]-lo[2]-inset*2),height=hi[1]-bottom;
  const well=group(parent,"nose wheel well",[0,bottom,(hi[2]+lo[2])*.5]);
  if(recess)recessedRoof(well,p,width,depth,bottom,height,recess);
  else{
    const ceiling=(z:number)=>height-forwardDrop*(.5-z/depth);
    const top=box(well,p.darkMetal,[0,ceiling(0),0],[width,.021,Math.hypot(depth,forwardDrop)]);
    top.rotation.x=-Math.atan2(forwardDrop,depth);
    for(const s of [-1,1]){
      const side=box(well,p.strut,[s*width*.5,height*.5,0],[.017,height,depth]);
      if(forwardDrop){
        const v=side.geometry.attributes.position;
        for(let i=0;i<v.count;i++)if(v.getY(i)>0)v.setY(i,ceiling(v.getZ(i))-height*.5);
        side.geometry.computeVertexNormals();
      }
      const h=ceiling(s*depth*.5);
      box(well,p.frame,[0,h*.5,s*depth*.5],[width,h,.017]);
      for(let j=0;j<5;j++){
        const z=depth*(j*.21-.42),y=ceiling(z);
        box(well,p.steel,[s*(width*.5-.008),y*.48,z],[.014,y*.952,.024]);
      }
      rod(well,p.heat,[s*(width*.5-.026),height*.82,-depth*.5],[s*(width*.5-.026),height*.82,depth*.5],.01);
    }
    for(let j=0;j<4;j++){
      const z=(j-1.5)*depth*(forwardDrop?.307:.26);
      box(well,p.steel,[0,ceiling(z)-.011,z],[width,.025,.033]);
    }
  }
  if(!skin)return;
  // The walls stop above the curved skin. A return runs from their lower
  // edge out to the rim of the opening, so the bare skin does not show.
  const centre=(hi[2]+lo[2])*.5,middle=(hi[0]+lo[0])*.5;
  const ring=(t:number,wall:boolean):V=>{
    const side=Math.floor(t)%4,f=t-Math.floor(t);
    const [u,v]=[[f,0],[1,f],[1-f,1],[0,1-f]][side];
    // End 8 mm behind the rim, clear of the closing door edge.
    const x=lerp(lo[0]-.008,hi[0]+.008,u),z=lerp(lo[2]-.008,hi[2]+.008,v);
    if(!wall)return [x,skin(x,z)-bottom+.02,z-centre];
    // Start 12 mm up the wall, on its inner face.
    return [middle+(u-.5)*(width-.018),.012,(v-.5)*(depth-.018)];
  };
  const steps=[10,40,10,40];
  for(let side=0;side<4;side++)for(let j=0;j<steps[side];j++){
    const a=side+j/steps[side],b=side+(j+1)/steps[side]-1.e-9;
    quad(well,p.frame,[ring(a,false),ring(b,false),ring(b,true),ring(a,true)]);
  }
  // A compression seal all round the rim. The closed doors rest under it, so
  // the gap at their edge ends on rubber and not in the open bay.
  const seal=group(parent,"door seal",[0,bottom,centre]);
  const press=(t:number):V=>{
    const side=Math.floor(t)%4,f=t-Math.floor(t);
    const [u,v]=[[f,0],[1,f],[1-f,1],[0,1-f]][side];
    const x=lerp(lo[0]+.012,hi[0]-.012,u),z=lerp(lo[2]+.012,hi[2]-.012,v);
    return [x,skin(x,z)-bottom+.023,z-centre];
  };
  for(let side=0;side<4;side++)for(let j=0;j<steps[side];j++){
    const a=side+j/steps[side],b=side+(j+1)/steps[side]-1.e-9;
    quad(seal,p.black,[ring(a,false),ring(b,false),press(b),press(a)]);
  }
}
