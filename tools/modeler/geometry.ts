// SPDX-License-Identifier: GPL-3.0-or-later
import {createCanvas} from "@napi-rs/canvas";
import * as T from "three";
import { mergeGeometries } from "three/addons/utils/BufferGeometryUtils.js";
import { RoundedBoxGeometry } from "three/addons/geometries/RoundedBoxGeometry.js";

export type V = [number, number, number];
export type Face = [V, V, V, V];
export type Paint = T.Material;
export const tau = Math.PI*2, deg = Math.PI/180;
export const vec = (v: V) => new T.Vector3(...v);
export const clamp = (x: number, min=0, max=1) => Math.max(min,Math.min(max,x));
export const lerp = (a: number,b: number,t: number) => a+(b-a)*t;
export const smooth = (t: number) => clamp(t)*clamp(t)*(3-2*clamp(t));
export function randomSource(seed: number) {
  return () => ((seed=(Math.imul(1664525,seed)+1013904223)>>>0) / 4294967296);
}
export const color = (color: T.ColorRepresentation, roughness=.64, metalness=.14) =>
  new T.MeshStandardMaterial({color,roughness,metalness,side:T.DoubleSide});
export const unlit = (color: T.ColorRepresentation,opacity=1) => new T.MeshBasicMaterial({
  color, opacity, transparent:opacity<1, depthWrite:opacity>=1, side:T.DoubleSide, toneMapped:false,
});

export function canvas(width:number,height:number) {
  return createCanvas(width,height).getContext("2d") as unknown as CanvasRenderingContext2D;
}

export function texture(ctx: CanvasRenderingContext2D, sharpness=4) {
  const t = new T.CanvasTexture(ctx.canvas);
  t.colorSpace=T.SRGBColorSpace;
  t.anisotropy=sharpness;
  return t;
}

export function group(parent:T.Object3D, name="", pos:V=[0,0,0]) {
  const g=new T.Group();
  g.name=name;
  g.position.set(...pos);
  parent.add(g);
  return g;
}

export function mesh(parent:T.Object3D, geometry:T.BufferGeometry, material:Paint, pos:V=[0,0,0]) {
  const m=new T.Mesh(geometry,material);
  m.position.set(...pos);
  m.castShadow=!material.transparent;
  m.receiveShadow=true;
  parent.add(m);
  return m;
}
export function box(p:T.Object3D, m:Paint, pos:V, size:V, radius=0) {
  return mesh(p,radius ? new RoundedBoxGeometry(...size,1,radius) : new T.BoxGeometry(...size),m,pos);
}
export function bulb(p:T.Object3D, m:Paint, pos:V, radius:V, seg=16) {
  const geo=new T.SphereGeometry(1,seg,Math.max(6,seg>>1));
  geo.scale(...radius);
  return mesh(p,geo,m,pos);
}
export function rod(p:T.Object3D,m:Paint,a:V,b:V,r:number, rEnd=r, seg=12, open=false) {
  const direction=vec(b).sub(vec(a));
  const geom=new T.CylinderGeometry(rEnd,r,direction.length(),seg,1,open);
  const o=mesh(p,geom,m);
  o.position.lerpVectors(vec(a),vec(b),.5);
  o.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),direction.normalize());
  return o;
}
export function line(p:T.Object3D,m:Paint,points:V[],radius:number, segments=6, smoothing=2) {
  return mesh(p,new T.TubeGeometry(new T.CatmullRomCurve3(points.map(vec)),Math.max(2,points.length*smoothing),radius,segments,false),m);
}
export function ring(p:T.Object3D,m:Paint,pos:V,r:number,t:number,segments=36) {
  return mesh(p,new T.TorusGeometry(r,t,7,segments),m,pos);
}
export function rect(p:T.Object3D,m:Paint,pos:V,w:number,h:number) {
  return mesh(p,new T.PlaneGeometry(w,h),m,pos);
}
export function surface(verts:number[],uv:number[],indices:number[]) {
  const g=new T.BufferGeometry();
  g.setAttribute("position",new T.Float32BufferAttribute(verts,3));
  g.setAttribute("uv",new T.Float32BufferAttribute(uv,2));
  g.setIndex(indices);
  g.computeVertexNormals();
  return g;
}
export function quad(p:T.Object3D,m:Paint,points:Face) {
  return mesh(p,surface(points.flat(),[0,0,1,0,1,1,0,1],[0,1,2,0,2,3]),m);
}
export function disc(p:T.Object3D,m:Paint,pos:V,r:number,segments=36) {
  return mesh(p,new T.CircleGeometry(r,segments),m,pos);
}

// Batch static surfaces in their own local coordinate space. Nested groups
// remain separate pivots for articulations, cameras and damaged assemblies.
export function batch(parent:T.Object3D, recursive=true) {
  const bins=new Map<T.Material,T.Mesh[]>();
  // Preserve the very different highlights of polymer boots, paint,
  // brushed sleeves and polished rods without a draw call per fastener.
  const finish=(roughness:number,metalness:number)=>
    new T.MeshStandardMaterial({vertexColors:true,roughness,metalness,side:T.DoubleSide});
  const flat=finish(.665,.141),metal=finish(.389,.72),chrome=finish(.193,.863);
  const rubber=finish(.899,.032),enamel=finish(.445,.184);
  const swatches=new Set<T.Material>([flat,metal,chrome,rubber,enamel]);
  for (const child of [...parent.children]) {
    if (recursive && child instanceof T.Group && !child.userData.batched) batch(child);
    if (!(child instanceof T.Mesh) || child instanceof T.InstancedMesh || child.userData.live ||
        child.material instanceof T.ShaderMaterial || Array.isArray(child.material)) continue;
    let key=child.material;
    if(key instanceof T.MeshStandardMaterial && !key.transparent && !key.bumpMap && !key.map && !key.vertexColors &&
        !key.userData.dynamic && !key.emissive.getHex() && !key.normalMap)
      key=key.metalness>.5?(key.roughness<.264?chrome:metal):
        key.roughness>.821?rubber:key.roughness<.54?enamel:flat;
    let list=bins.get(key);
    if (!list) bins.set(key,list=[]);
    list.push(child);
  }
  for(const [mat,list] of bins) {
    if (list.length===1) continue;
    const items = list.map(child => {
      child.updateMatrix();
      const geom=child.geometry.index ? child.geometry.toNonIndexed() : child.geometry.clone();
      geom.applyMatrix4(child.matrix);
      for (const key in geom.attributes) if(!["position","normal","uv"].includes(key)) geom.deleteAttribute(key);
      if(swatches.has(mat)) {
        const n=geom.attributes.position.count;
        const colors=new Float32Array(n*3);
        for(let i=0;i<n;++i) (child.material as T.MeshStandardMaterial).color.toArray(colors,3*i);
        geom.setAttribute("color",new T.BufferAttribute(colors,3));
      }
      parent.remove(child);
      child.geometry.dispose();
      return geom;
    });
    const geom=mergeGeometries(items);
    for (const g of items) g.dispose();
    mesh(parent,geom,mat);
  }
  parent.userData.batched=true;
}

export function disposeTree(parent:T.Object3D, disposeMaterials=true) {
  const mats=new Set<T.Material>(), maps=new Set<T.Texture>();
  parent.traverse(obj=>{
    if (!(obj instanceof T.Mesh || obj instanceof T.Points || obj instanceof T.Line || obj instanceof T.Sprite)) return;
    if (!(obj instanceof T.Sprite)) obj.geometry.dispose();
    for(const mat of Array.isArray(obj.material) ? obj.material : [obj.material]) mats.add(mat);
  });
  if (!disposeMaterials) return;
  for(const mat of mats) {
    for(const value of Object.values(mat)) if (value instanceof T.Texture && !value.isRenderTargetTexture) maps.add(value);
    mat.dispose();
  }
  for(const t of maps) t.dispose();
}

// Fuselage station [z aft, half-width, bottom, top, lateral offset,
// superellipse exponent]. A small exponent makes a boxier intake.
export type Station = [number,number,number,number,number?,number?];
export function station(sections:Station[],z:number):Required<Station> {
  let j=0;
  while(j<sections.length-2 && sections[j+1][0]<z) ++j;
  const a=sections[j], b=sections[j+1];
  const u=clamp((z-a[0])/(b[0]-a[0]));
  return [z,lerp(a[1],b[1],u),lerp(a[2],b[2],u),lerp(a[3],b[3],u),
          lerp(a[4]??0,b[4]??0,u),lerp(a[5]??1,b[5]??1,u)];
}
export function sectionPoint(row:Station, angle:number):V {
  const [z,w,b,t,c=0,k=1]=row;
  // Both copies of the longitudinal UV seam must have identical XYZ.
  // sin(+/-pi) leaves a crack, especially on a superellipse.
  const p=(n:number) => Math.abs(n)<1.e-12 ? 0 : Math.sign(n)*Math.pow(Math.abs(n),k);
  return [c+w*p(Math.sin(angle)), (b+t)*.5+(t-b)*.5*p(Math.cos(angle)),z];
}
export function hoop(p:T.Object3D,m:Paint,row:Station,radius:number,start=-Math.PI,end=Math.PI,steps=36) {
  const points:V[]=[];
  for(let i=0;i<=steps;++i) points.push(sectionPoint(row,lerp(start,end,i/steps)));
  return line(p,m,points,radius,6,1);
}
export function loft(p:T.Object3D,m:Paint,rows:Station[],steps=36,
                     range:[number,number]=[-Math.PI,Math.PI], offset:V=[0,0,0],
                     limits:[number,number]=[rows[0][0],rows[rows.length-1][0]]) {
  const points:number[]=[],uv:number[]=[],indices:number[]=[];
  for(let i=0; i<rows.length; ++i) {
    for (let j=0;j<=steps;++j) {
      const q=sectionPoint(rows[i],lerp(range[0],range[1],j/steps));
      points.push(q[0]-offset[0],q[1]-offset[1],q[2]-offset[2]);
      uv.push((q[2]-limits[0])/(limits[1]-limits[0]),1-j/steps);
      if (i && j) {
        const n=i*(steps+1)+j,b=n-steps-1;
        indices.push(b-1,n-1,n,b-1,n,b);
      }
    }
  }
  const geom=surface(points,uv,indices);
  if(range[1]-range[0]>6.28) {
    const normals=geom.attributes.normal;
    for(let j=0;j<rows.length;++j) {
      const i=j*(steps+1);
      const avg=new T.Vector3().fromBufferAttribute(normals,i).add(new T.Vector3().fromBufferAttribute(normals,i+steps)).normalize();
      normals.setXYZ(i,avg.x,avg.y,avg.z);
      normals.setXYZ(i+steps,avg.x,avg.y,avg.z);
    }
  }
  return mesh(p,geom,m);
}

// Wing and stabilizer station [span coordinate, leading Z, trailing Z,
// local height (or lateral coordinate on the fin), max full thickness].
export type Rib=[number,number,number,number,number];
export function foil(p:T.Object3D,m:Paint,ribs:Rib[],side:number,
                     opts:{vertical?:boolean,incline?:number[],depthUV?:number,chordUV?:boolean,pivot?:V,front?:number,rear?:number,uvScale?:number,axis?:[V,V],moving?:boolean,uvMid?:number,uvSpan?:number,openSpan?:[boolean,boolean],underside?:(x:number,z:number,y:number)=>number}={}) {
  const {vertical=false,pivot=[0,0,0],front=0,rear=1,uvScale=1}=opts;
  const steps=[0,.012,.035,.092,.18,.3,.47,.68,.82,.95,1].map(x=>lerp(front,rear,x));
  if(opts.underside) {
    // Match the curved outline of a retracting wheel, including the web
    // between the two door apertures. Keep the original end profiles.
    for(let i=1;i<54;i++)steps.push(lerp(front,rear,i/54));
    steps.sort((a,b)=>a-b);
  }
  if(!vertical && uvScale>3.5) {
    // Additional span samples let the skin follow curvature instead of
    // folding at a handful of rigid hinge stations.
    const fine:Rib[]=[];
    for(let i=0;i<ribs.length-1;++i) {
      const a=ribs[i],b=ribs[i+1],n=Math.ceil((b[0]-a[0])/(opts.underside&&a[0]<2.7?.042:.165));
      for(let j=0;j<n;++j) fine.push(a.map((x,k)=>lerp(x,b[k],j/n)) as Rib);
    }
    fine.push(ribs.at(-1)!);ribs=fine;
  }
  const pos:number[]=[],uv:number[]=[],idx:number[]=[];
  const caps:[number[],boolean][]=[];
  const cols=steps.length;
  for (let j=0;j<ribs.length;++j) {
    const [span,le,te,height,thickness]=ribs[j];
    for (const sign of [1,-1]) {
      for(let i=0;i<cols;++i) {
        let u=steps[i];
        let centre=side*height;
        if(opts.axis){
          const [a,b]=opts.axis;
          const r=(span-a[1])/(b[1]-a[1]);
          const hinge=lerp(a[2],b[2],r);
          const clearance=.002+.036*thickness;
          const cut=(hinge+(opts.moving?clearance:-clearance)-le)/(te-le);
          if(cut<=0||cut>=1)throw new Error("Fin spar lies outside the section");
          u=opts.moving?lerp(cut,1,u):u*cut;
          centre=lerp(a[0],b[0],r);
        }
        const profile=1.49*Math.sqrt(u)-.63*u-1.758*u**2+1.421*u**3-.5075*u**4;
        const offset=sign*thickness*(profile+.012);
        const tilt=opts.incline?.[j]??0;
        const x=vertical ? centre+Math.cos(tilt)*offset : side*span;
        const y=vertical ? span-side*Math.sin(tilt)*offset : height+offset;
        const z=lerp(le,te,u);
        const skinY=sign<0&&opts.underside?opts.underside(span,z,y):y;
        pos.push(x-pivot[0],skinY-pivot[1],z-pivot[2]);
        if(opts.incline)uv.push(.012+.976*span/uvScale,.02+.96*u);
        else if(vertical) {
          const mid=opts.uvMid??(uvScale>2.7?4.58:4.093);
          const zspan=opts.uvSpan??3.54;
          uv.push(span/uvScale,.5-sign*(z-mid)/zspan);
        }
        else if(opts.depthUV)uv.push(span/uvScale,.5-z/opts.depthUV);
        else if(uvScale>4. && !opts.chordUV) uv.push(span/uvScale, .5-z/6);
        else uv.push(span/uvScale,u);
        if(m.userData.twoSurfaces)uv[uv.length-2]=(sign<0?.5:0)+.001+.498*span/uvScale;
        const n=pos.length/3-1,a=n-2*cols;
        const face=(u:number,v:number,w:number,d:number,flip:boolean) =>
          flip ? idx.push(u,w,v,u,d,w) : idx.push(u,v,w,u,w,d);
        const reverse=vertical ? true : side<0;
        if (i && j) face(a-1,a,n,n-1,reverse!==(sign<0));
        // The two cap edges must oppose the adjacent upper and lower
        // faces. The leading cap points forward, the trailing cap aft. Only
        // the nose of a whole section is round. A web at a cut is flat.
        if (sign<0 && j && (i===0 || i===cols-1)){
          const flip=reverse!==(i===0);
          if(i===0 && front<=0 && !opts.moving)face(a-cols,a,n,n-cols,flip);
          else caps.push([[a-cols,a,n,n-cols],flip]);
        }
        if (sign<0 && i && ((j===0&&!opts.openSpan?.[0]) || (j===ribs.length-1&&!opts.openSpan?.[1]))){
          // A cap sharing its rim with the skin bends the skin's normals and
          // draws a dark band along every joint between two spans.
          caps.push([[n-cols-1,n-cols,n,n-1],reverse!==(j===0)]);
        }
      }
    }
  }
  for(const [rim,flip] of caps){
    const n=pos.length/3;
    for(const k of rim){pos.push(pos[k*3],pos[k*3+1],pos[k*3+2]);uv.push(uv[k*2],uv[k*2+1]);}
    idx.push(...(flip?[n,n+2,n+1,n,n+3,n+2]:[n,n+1,n+2,n,n+2,n+3]));
  }
  return mesh(p,surface(pos,uv,idx),m);
}
/** The ribs of a moving panel, short of its neighbours at both ends. Two end
 * caps in one plane flicker, and rub as soon as the panel turns. Two gaps of
 * 0.8 mm side by side stay too narrow to look into the wing. */
export function clearEnds(ribs:Rib[],gap=.0008):Rib[]{
  const cut=(a:Rib,b:Rib)=>a.map((v,i)=>lerp(v,b[i],gap/Math.abs(b[0]-a[0]))) as Rib;
  return [cut(ribs[0],ribs[1]),...ribs.slice(1,-1),cut(ribs.at(-1)!,ribs.at(-2)!)];
}
/** A constant chord fraction describes a curved line on a tapered fin.
 * Each station is cut against one straight shaft instead. Keep the cap,
 * antennas and dorsal fillet on the fixed side of the joint. */
export function verticalHinge(parent:T.Object3D,skin:Paint,metal:Paint,rows:Rib[],side:number,
                               fraction:number,bottom:number,top:number,uvRange?:[number,number],
                               outline:Rib[]=rows) {
  // The shaft always follows the structural rows. An outline may add a
  // root fillet ahead of them without moving the hinge.
  const cut=(table:Rib[],height:number):Rib=>{
    const i=table.findIndex(v=>v[0]>=height);
    if(i<=0)return table[0];
    const a=table[i-1],b=table[i];
    return a.map((v,j)=>lerp(v,b[j],(height-a[0])/(b[0]-a[0]))) as Rib;
  };
  const at=(height:number)=>cut(rows,height);
  const pivot=(r:Rib):V=>[side*r[3],r[0],lerp(r[1],r[2],fraction)];
  const a=at(bottom),b=at(top),start=pivot(a),end=pivot(b);
  const axis:[V,V]=[start,end];
  const uvScale=rows.at(-1)![0];
  const uvMid=uvRange?.[0]??(uvScale>5?(rows[0][1]+rows[0][2])*.5:undefined);
  const uvSpan=uvRange?.[1]??(uvScale>5?Math.max(3.5,(rows[0][2]-rows[0][1])*1.15):undefined);
  const strip=(lo:number,hi:number)=>[cut(outline,lo),...outline.filter(r=>r[0]>lo&&r[0]<hi),cut(outline,hi)];
  if(bottom>rows[0][0])foil(parent,skin,strip(rows[0][0],bottom),side,{vertical:true,uvScale,uvMid,uvSpan});
  if(top<uvScale)foil(parent,skin,strip(top,uvScale),side,{vertical:true,uvScale,uvMid,uvSpan});
  foil(parent,skin,strip(bottom,top),side,{vertical:true,uvScale,uvMid,uvSpan,axis});
  const rudder=group(parent,"rudder",start);
  rudder.userData.axis=new T.Vector3(...end).sub(new T.Vector3(...start)).normalize().toArray();
  rudder.userData.bearing=new T.Vector3(...end).sub(new T.Vector3(...start)).toArray();
  const span=strip(bottom+.012,top-.012);
  foil(rudder,skin,span,side,{vertical:true,uvScale,uvMid,uvSpan,axis,moving:true,pivot:start});
  rod(parent,metal,start,end,a[4]*.116,b[4]*.116,16);
  return rudder;
}
