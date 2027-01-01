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
// The parts of a polyline that keep a gap to every box [centre, half size].
// Scraps shorter than 30 mm are dropped.
export function runsBeside(path:V[],gap:number,boxes:[V,V][]):V[][]{
  const runs:V[][]=[];
  let run:V[]=[];
  const close=()=>{
    let length=0;
    for(let i=1;i<run.length;i++)length+=vec(run[i]).distanceTo(vec(run[i-1]));
    if(length>.03)runs.push(run);
    run=[];
  };
  for(let i=0;i+1<path.length;i++){
    const a=path[i],b=path[i+1],blocked:[number,number][]=[];
    for(const [at,half] of boxes){
      let lo=0,hi=1;
      for(let k=0;k<3;k++){
        const reach=half[k]+gap,d=b[k]-a[k],from=a[k]-at[k];
        if(Math.abs(d)<1.e-9){if(Math.abs(from)>=reach)hi=-1;continue;}
        const p=(-reach-from)/d,q=(reach-from)/d;
        lo=Math.max(lo,Math.min(p,q));hi=Math.min(hi,Math.max(p,q));
      }
      if(hi>lo)blocked.push([lo,hi]);
    }
    blocked.sort((u,v)=>u[0]-v[0]);
    const point=(f:number):V=>f===0?a:f===1?b:[a[0]+(b[0]-a[0])*f,a[1]+(b[1]-a[1])*f,a[2]+(b[2]-a[2])*f];
    let from=0;
    for(const [lo,hi] of [...blocked,[1,1] as [number,number]]){
      if(lo>from||(lo===1&&from<1)){
        if(!run.length)run.push(point(from));
        run.push(point(lo));
      }
      if(lo<1||hi>lo)close();
      from=Math.max(from,hi);
    }
  }
  close();
  return runs;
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
/** One side of a hinge line at chord fraction `at`. A nose turns with the
 * surface: round about the hinge, as deep as the section there, and flat in
 * front where no travel brings it into view. A cove faces it on the fixed side,
 * a few millimetres away all round, and ends in two lips. `down` and `up` are
 * the largest turn towards the lower and the upper face, in radians. A lip on
 * the closing side stands back far enough for the skin that swings past it. */
export interface Joint { at:number; kind:"nose"|"cove"; down:number; up:number }
/** Both sides of a joint need the same two turns. */
export const roundNose=(at:number,down:number,up=down):Joint=>({at,kind:"nose",down,up});
export const cove=(at:number,down:number,up:number):Joint=>({at,kind:"cove",down,up});
/** Clearance between nose and cove for half a depth of `h`. */
export const slotGap=(h:number)=>.0015+.02*h;
const faired=(u:number)=>1.49*Math.sqrt(u)-.63*u-1.758*u**2+1.421*u**3-.5075*u**4+.012;
/** Half the depth of a foil() section at chord fraction `u`, in metres. */
export const halfDepth=(r:Rib,u:number)=>r[4]*faired(u);
/** Chord fraction just clear of the cove at `at`, towards the wing box. Spars
 * and ribs end here. `room` is the half thickness of such a part, in metres. */
export function boxEnd(r:Rib,at:number,room=.006):number{
  const h=r[4]*faired(at),way=at<.5?1:-1;
  return at+way*(1.25*(h+slotGap(h))+room)/(r[2]-r[1]);
}

/** Stations of a foil() section along the chord between its two cuts. */
export const CHORD=[0,.012,.035,.092,.18,.3,.47,.68,.82,.95,1];

/** What the end of a turning panel stands beside: nothing (false), fixed skin
 * (true), or another panel, given by its stops() and by its hinge line on the
 * right wing. A body that stands out of the wing is given by the free width
 * between it and the end of the panel, at a height and a station along the
 * aircraft. */
export type FreeEnd=boolean|{turn:[number,number];line:V}|((y:number,z:number)=>number);

export function foil(p:T.Object3D,m:Paint,ribs:Rib[],side:number,
                     opts:{frontJoint?:Joint,rearJoint?:Joint,free?:[FreeEnd,FreeEnd],root?:(z:number)=>number,vertical?:boolean,incline?:number[],depthUV?:number,chordUV?:boolean,pivot?:V,front?:number,rear?:number,uvScale?:number,axis?:[V,V],moving?:boolean,uvMid?:number,uvSpan?:number,openSpan?:[boolean,boolean],underside?:(x:number,z:number,y:number)=>number}={}) {
  const {vertical=false,pivot=[0,0,0],front=0,rear=1,uvScale=1}=opts;
  const steps=CHORD.map(x=>lerp(front,rear,x));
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
    fine.push(ribs.at(-1)!);
    // A free end is cut back within its last strip, which has to be long enough.
    // A rib of the table close to the end goes as well where it lies within 4 mm
    // of the straight line past it.
    const [a,b]=[ribs[0],ribs.at(-1)!],given=ribs;
    const straight=(k:number)=>{
      const [p,q,r]=[given[k-1],given[k],given[k+1]],u=(q[0]-p[0])/(r[0]-p[0]);
      return q.every((v,i)=>Math.abs(v-lerp(p[i],r[i],u))<.004);
    };
    ribs=fine.filter(r=>{
      const k=given.findIndex(g=>g[0]===r[0]);
      if(k===0||k===given.length-1)return true;
      const far=Math.min(opts.free?.[0]?r[0]-a[0]:9,opts.free?.[1]?b[0]-r[0]:9);
      return far>.32||k>0&&!(far<.12&&straight(k));
    });
  }
  const pos:number[]=[],uv:number[]=[],idx:number[]=[];
  // Height above the hinge line and station of each vertex before its end
  // gives way.
  const rest:[number,number][]=[];
  const caps:[number[],boolean][]=[];
  const cols=steps.length;
  // Hinge line, half depth and sweep of every rib, for the two rounded ends.
  const fore=opts.frontJoint,back=opts.rearJoint;
  const shaft=(r:Rib,at:number)=>{
    if(!opts.axis)return at;
    const [a,b]=opts.axis;
    return (lerp(a[2],b[2],(r[0]-a[1])/(b[1]-a[1]))-r[1])/(r[2]-r[1]);
  };
  const ends=([[fore,-1],[back,1]] as const).map(([joint,way])=>joint&&ribs.map((r,j)=>{
    const at=shaft(r,joint.at),chord=r[2]-r[1];
    const a=ribs[Math.max(0,j-1)],b=ribs[Math.min(ribs.length-1,j+1)];
    const line=(q:Rib)=>lerp(q[1],q[2],shaft(q,joint.at));
    const wide=Math.hypot(b[0]-a[0],b[3]-a[3]),climb=vertical?0:(b[3]-a[3])/(b[0]-a[0]);
    // A raked tip turns the line almost along the chord. Nothing swings there.
    const slope=clamp((line(b)-line(a))/wide,-1.37,1.37),stretch=Math.hypot(1,slope);
    const round=joint.kind==="nose",ahead=round?way:-way;
    // The round is a cone about the hinge line, and a rib cuts it aslant. A
    // point that stands off the line lies outboard of the rib with sweep or
    // dihedral. So with both of them the cut leans, and with taper it shrinks.
    const rise=Math.hypot(1,climb),shear=slope*climb/rise;
    const taper=(halfDepth(b,shaft(b,joint.at))-halfDepth(a,shaft(a,joint.at)))/(wide*stretch);
    // The skin as the hinge line sees it: angle from square above or below the
    // line, and distance, both carried along the cone to this rib.
    const skin=(u:number,sign:number)=>{
      const depth=halfDepth(r,u),z=(u-at)*chord,y=sign*depth,up=depth/rise,on=ahead*(z-y*shear)/stretch;
      return {turn:Math.atan2(on,up),far:Math.hypot(on,up)-taper*(y*climb/rise+z*slope)/stretch};
    };
    const along=(turn:number,sign:number)=>{
      // Chord fraction at which the skin passes this angle.
      let near=clamp(at-ahead*4*halfDepth(r,at)/chord,.001,1),end=clamp(at+ahead*9*halfDepth(r,at)/chord,.001,1);
      for(let k=0;k<30;k++){const u=(near+end)/2;if(skin(u,sign).turn<turn)near=u;else end=u;}
      return (near+end)/2;
    };
    const far=(turn:number,sign:number)=>skin(along(turn,sign),sign).far;
    // Where the section thins ahead of the hinge the round touches its skin a
    // little further on, and is that much smaller.
    const touch=(sign:number)=>{
      let t=0;
      while(t<1.2&&far(t+.004,sign)<far(t,sign))t+=.004;
      return t;
    };
    const lean=[touch(1),touch(-1)],h=Math.min(far(lean[0],1),far(lean[1],-1));
    const gap=slotGap(h),radius=round?h:h+gap;
    // Ahead of the lip a swung skin keeps a third of the clearance. The facets
    // of the cove take a little of it. Past the touching point the skin of a
    // thickening section stands out of the round again, so the lip of a slat
    // stops sooner the further it swings.
    const sag=radius*(1-Math.cos(Math.PI/28));
    const lip=(turn:number,sign:number)=>{
      const own=lean[sign>0?0:1];
      if(round)return own;
      let t=own+Math.acos(h/radius);
      const meets=()=>Math.max(h,t-turn<own?far(t-turn,sign):0)+gap/3>Math.min(radius-sag,far(t,sign));
      while(t<1.35&&meets())t+=.005;
      return t;
    };
    const top=lip(joint.up,1),low=lip(joint.down,-1),out=ahead*stretch;
    // The round part covers the whole turn and four degrees more. Ahead of it
    // the nose is cut flat.
    const swing=Math.max(joint.down,joint.up),cover=Math.max(...lean)+.07+swing*(round?1:2);
    const wall=cover<Math.PI/2?h*Math.sin(cover)+(round?0:1.5*gap):radius,z=lerp(r[1],r[2],at);
    return {at,top,low,z,line:new T.Vector3(b[0]-a[0],b[3]-a[3],line(b)-line(a)).normalize(),
      limit:(sign:number)=>along(sign>0?top:low,sign),
      /** Height above the line and station of the round, `turn` from its top. */
      point:(turn:number):[number,number]=>{
        const size=1/(1-taper*(Math.cos(turn)*climb*stretch+ahead*Math.sin(turn)*slope)),up=size*radius*Math.cos(turn)*rise;
        return [up,z+out*size*Math.min(wall,radius*Math.sin(turn))+up*shear];
      }};
  }));
  // A panel on a swept hinge slides along it as it turns: inboard where a
  // point moves aft, outboard where it moves forward. With dihedral it slides
  // inboard where a point rises. A free end beside fixed skin stands back by as
  // much, as a share of the last strip. Beside a panel that turns as well, it is
  // held against every position of that one.
  const ease=(j:number,z:number,rise:number)=>{
    if(!j&&opts.root)return (opts.root(z)-ribs[0][0])/(ribs[1][0]-ribs[0][0]);
    const tip=j>0,joint=fore??back,q=ends[fore?0:1]?.[j];
    if(!joint||!q||!opts.free?.[tip?1:0]||j&&j<ribs.length-1)return 0;
    const from=new T.Vector3(0,rise,z-q.z),[,nose,end]=ribs[j],depth=halfDepth(ribs[j],joint.at);
    const other=opts.free[tip?1:0],flap=typeof other==="object"?other:undefined;
    const way=fore?1:-1,near=flap&&new T.Vector3(...flap.line);
    let most=0;
    for(const [turn,sign] of [[joint.down,1],[joint.up,-1]])for(let k=0;k<=10;k++)for(let n=flap?-6:0;n<=(flap?6:0);n++){
      const moved=from.clone().applyAxisAngle(q.line,sign*way*turn*k/10);
      if(near)moved.applyAxisAngle(near,-way*(n>0?flap!.turn[0]:flap!.turn[1])*n/6);
      // A point that leaves the section beside it through its face meets nothing.
      // The skin is straight between its few chord stations, so a point stays in
      // play for the full depth at the hinge and some way past it.
      const u=(q.z+moved.z-nose)/(end-nose);
      let room=u>0&&u<1&&Math.abs(moved.y)<1.3*depth?0:Infinity;
      if(typeof other==="function")room=Math.min(room,other(ribs[j][3]+moved.y,q.z+moved.z));
      most=Math.max(most,(tip?moved.x:-moved.x)-room);
    }
    const slip=most/Math.abs(ribs[tip?j-1:1][0]-ribs[j][0]);
    if(slip>.95)throw new Error(`The panel end at ${ribs[j][0].toFixed(2)} m has to give way by ${(most*1000).toFixed(0)} mm, more than its last strip`);
    return slip;
  };
  // The chord stations of a plain cut at the hinge, or at `front` and `rear`
  // where the caller gives them, so that the skin keeps its facets. Only
  // those the joint takes away move up to its edge.
  const along=(j:number,i:number,sign:number)=>{
    const head=ends[0]?.[j],tail=ends[1]?.[j],r=ribs[j];
    if(!head&&!tail)return steps[i];
    const slit=opts.axis?(.002+.036*r[4])/(r[2]-r[1]):.002,x=(steps[i]-front)/(rear-front);
    const u=lerp(head?opts.front??head.at+slit:front,tail?opts.rear??tail.at-slit:rear,x),last=cols-1;
    const low=head?.limit(sign),high=tail?.limit(sign);
    if(low!==undefined&&(!i||u<low+i*.0008))return low+i*.0008;
    if(high!==undefined&&(i===last||u>high-(last-i)*.0008))return high-(last-i)*.0008;
    return u;
  };
  for (let j=0;j<ribs.length;++j) {
    const [span,le,te,height,thickness]=ribs[j];
    for (const sign of [1,-1]) {
      for(let i=0;i<cols;++i) {
        let u=along(j,i,sign);
        let centre=side*height;
        if(opts.axis){
          const [a,b]=opts.axis;
          const r=(span-a[1])/(b[1]-a[1]);
          const hinge=lerp(a[2],b[2],r);
          const clearance=.002+.036*thickness;
          if(!fore&&!back){
            const cut=(hinge+(opts.moving?clearance:-clearance)-le)/(te-le);
            if(cut<=0||cut>=1)throw new Error("Fin spar lies outside the section");
            u=opts.moving?lerp(cut,1,u):u*cut;
          }
          centre=lerp(a[0],b[0],r);
        }
        const profile=1.49*Math.sqrt(u)-.63*u-1.758*u**2+1.421*u**3-.5075*u**4;
        const offset=sign*thickness*(profile+.012);
        const tilt=opts.incline?.[j]??0;
        const near=j?j-1:1,slip=ease(j,lerp(le,te,u),offset),[outer,,,above,full]=ribs[near];
        // A free end is cut back within its own strip, along the hinge line.
        const far=slip&&(j||!opts.root)?along(near,i,sign):undefined;
        const x=vertical ? centre+Math.cos(tilt)*offset : side*lerp(span,outer,slip);
        const y=vertical ? span-side*Math.sin(tilt)*offset
          : lerp(height+offset,above+(far===undefined?offset*full/thickness:sign*halfDepth(ribs[near],far)),slip);
        const z=lerp(lerp(le,te,u),far===undefined?lerp(le,te,u):lerp(ribs[near][1],ribs[near][2],far),slip);
        const skinY=sign<0&&opts.underside?opts.underside(span,z,y):y;
        pos.push(x-pivot[0],skinY-pivot[1],z-pivot[2]);
        rest.push([offset,lerp(le,te,u)]);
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
        if (sign<0 && j && (i===0&&!fore || i===cols-1&&!back)){
          const flip=reverse!==(i===0);
          if(i===0 && front<=0 && !opts.moving)face(a-cols,a,n,n-cols,flip);
          else caps.push([[a-cols,a,n,n-cols],flip]);
        }
        if (sign<0 && i && !fore && !back && ((j===0&&!opts.openSpan?.[0]) || (j===ribs.length-1&&!opts.openSpan?.[1]))){
          // A cap sharing its rim with the skin bends the skin's normals and
          // draws a dark band along every joint between two spans.
          caps.push([[n-cols-1,n-cols,n,n-1],reverse!==(j===0)]);
        }
      }
    }
  }
  // The rounded ends. Each has its own vertices, so the lips stay sharp.
  const corner=(i:number)=>new T.Vector3(pos[i*3],pos[i*3+1],pos[i*3+2]);
  const face=(a:number,b:number,c:number,out:T.Vector3)=>{
    const normal=corner(b).sub(corner(a)).cross(corner(c).sub(corner(a)));
    if(normal.lengthSq()<1e-20)return;
    idx.push(...(normal.dot(out)>=0?[a,b,c]:[a,c,b]));
  };
  const arcs:[number[],number[]]=[[],[]];
  for(const [which,joint] of [fore,back].entries()){
    const rows=ends[which];
    if(!joint||!rows)continue;
    const edge=which?cols-1:0,arc=14,first=arcs[which];
    for(let j=0;j<ribs.length;j++){
      const q=rows[j],span=ribs[j][0],height=ribs[j][3],tilt=opts.incline?.[j]??0;
      const rim=[(2*j)*cols+edge,(2*j+1)*cols+edge];
      let middle=side*height;
      if(opts.axis){const [a,b]=opts.axis;middle=lerp(a[0],b[0],(span-a[1])/(b[1]-a[1]));}
      first.push(pos.length/3);
      for(let k=-1;k<=arc+1;k++){
        const end=k<0?rim[0]:k>arc?rim[1]:-1;
        if(end>=0){
          pos.push(pos[end*3],pos[end*3+1],pos[end*3+2]);uv.push(uv[end*2],uv[end*2+1]);
          rest.push(rest[end]);
          continue;
        }
        const round=(q:typeof rows[number])=>q.point(lerp(q.top,Math.PI-q.low,k/arc));
        const [rise,own]=round(q);let z=own;
        rest.push([rise,own]);
        if(vertical)pos.push(middle+Math.cos(tilt)*rise-pivot[0],span-side*Math.sin(tilt)*rise-pivot[1],z-pivot[2]);
        else{
          const slip=ease(j,z,rise),next=j?j-1:1,near=ribs[next],free=slip&&(j||!opts.root);
          const [up,to]=free?round(rows[next]):[rise,z];
          z=lerp(z,to,slip);
          pos.push(side*lerp(span,near[0],slip)-pivot[0],lerp(height+rise,near[3]+up,slip)-pivot[1],z-pivot[2]);
        }
        // The paint carries on round the corner from the nearer skin.
        const from=rim[rise>=0?0:1],next=from+(which?-1:1);
        const run=(z-pivot[2]-pos[from*3+2])/((pos[next*3+2]-pos[from*3+2])||1);
        for(const c of [0,1])uv.push(uv[from*2+c]+(uv[next*2+c]-uv[from*2+c])*run);
      }
    }
    const way=joint.kind==="nose"?1:-1;
    const centre=(j:number)=>{
      const a=first[j]+1,b=a+arc;
      return corner(a).add(corner(b)).multiplyScalar(.5).setZ(rows[j].z-pivot[2]);
    };
    for(let j=1;j<ribs.length;j++){
      const heart=centre(j-1).add(centre(j)).multiplyScalar(.5);
      for(let k=0;k<arc+2;k++){
        const a=first[j-1]+k,b=first[j]+k;
        const out=corner(a).add(corner(a+1)).add(corner(b)).add(corner(b+1)).multiplyScalar(.25).sub(heart).multiplyScalar(way);
        // The short steps at the lips face the hinge line too.
        face(a,a+1,b,out);face(a+1,b+1,b,out);
      }
    }
  }
  // A point in the face of a free end, moved to where it clears what stands
  // beside it.
  const yielding=(j:number,rise:number,z:number):V=>{
    const near=j?j-1:1,r=ribs[j],o=ribs[near],q=ends[fore?0:1]![j],far=ends[fore?0:1]![near],slip=ease(j,z,rise);
    const chord=(o[2]-o[1])/(r[2]-r[1]),at=(fore??back)!.at,deep=halfDepth(o,at)/halfDepth(r,at);
    return [side*lerp(r[0],o[0],slip)-pivot[0],lerp(r[3]+rise,o[3]+rise*deep,slip)-pivot[1],
      lerp(z,far.z+(z-q.z)*chord,slip)-pivot[2]];
  };
  // Each end of a jointed strip closes along its whole outline, round the nose
  // or the cove, so the plate stands clear of whatever turns in the cove.
  if(fore||back)for(const j of [0,ribs.length-1]){
    if(opts.openSpan?.[j?1:0])continue;
    const upper=Array.from({length:cols},(_,i)=>2*j*cols+i),lower=upper.map(i=>i+cols);
    if(opts.free?.[j?1:0]&&fore?.kind==="nose"&&!back){
      // The face of a free end is not flat: its middle gives way by its own
      // measure, which a few triangles between the rims would cut across.
      const q=ends[0]![j],next=j?j-1:1,r=ribs[j],arc=arcs[0][j]+1,steps=6;
      type Spot=[number,number,number];
      const bow=(k:number):Spot=>{
        return [arc+k,...q.point(lerp(q.top,Math.PI-q.low,k/14))];
      };
      const skin=(i:number,sign:number):Spot=>{const u=along(j,i,sign);return [(sign>0?upper:lower)[i],sign*halfDepth(r,u),lerp(r[1],r[2],u)];};
      const columns:[Spot,Spot][]=[...Array.from({length:8},(_,k)=>[bow(7-k),bow(7+k)] as [Spot,Spot]),
        ...upper.map((_,i)=>[skin(i,1),skin(i,-1)] as [Spot,Spot])];
      const out=corner(upper[0]).sub(corner(2*next*cols)),base=pos.length/3;
      for(const [a,b] of columns)for(let n=0;n<=steps;n++){
        const rim=n?n===steps?b:undefined:a;
        if(rim)pos.push(pos[rim[0]*3],pos[rim[0]*3+1],pos[rim[0]*3+2]);
        else pos.push(...yielding(j,lerp(a[1],b[1],n/steps),lerp(a[2],b[2],n/steps)));
        uv.push(uv[a[0]*2],uv[a[0]*2+1]);
      }
      for(let c=1;c<columns.length;c++)for(let n=0;n<steps;n++){
        const a=base+(c-1)*(steps+1)+n,b=a+steps+1;
        face(a,a+1,b,out);face(a+1,b+1,b,out);
      }
      continue;
    }
    const round=(at:number[])=>at.length?Array.from({length:15},(_,k)=>at[j]+1+k):[];
    const loop=[...upper,...round(arcs[1]),...lower.reverse(),...round(arcs[0]).reverse()]
      .filter((i,k,all)=>corner(i).distanceTo(corner(all[(k+all.length-1)%all.length]))>1e-6);
    const flat=loop.map(i=>new T.Vector2(pos[i*3+2],pos[i*3+(vertical?0:1)]));
    const outward=corner(upper[0]).sub(corner(2*(j?j-1:1)*cols)),base=pos.length/3;
    for(const i of loop){pos.push(pos[i*3],pos[i*3+1],pos[i*3+2]);uv.push(uv[i*2],uv[i*2+1]);}
    const bent=opts.free?.[j?1:0]&&!vertical&&!(j===0&&opts.root);
    for(const tri of T.ShapeUtils.triangulateShape(flat,[])){
      const [a,b,c]=tri.map(i=>base+i);
      if(!bent){face(a,b,c,outward);continue;}
      // Its middle gives way by its own measure, so a triangle from the upper
      // rim to the lower one would cut across. The rim itself stays straight.
      const [d,e,f]=[0,1,2].map(k=>{
        const m=tri[k],n=tri[(k+1)%3],gap=Math.abs(m-n),[p,q]=[rest[loop[m]],rest[loop[n]]];
        const along=gap===1||gap===loop.length-1;
        pos.push(...along?corner(loop[m]).lerp(corner(loop[n]),.5).toArray():yielding(j,(p[0]+q[0])/2,(p[1]+q[1])/2));
        uv.push((uv[loop[m]*2]+uv[loop[n]*2])/2,(uv[loop[m]*2+1]+uv[loop[n]*2+1])/2);
        return pos.length/3-1;
      });
      face(a,d,f,outward);face(d,b,e,outward);face(f,e,c,outward);face(d,e,f,outward);
    }
  }
  for(const [rim,flip] of caps){
    const n=pos.length/3;
    for(const k of rim){pos.push(pos[k*3],pos[k*3+1],pos[k*3+2]);uv.push(uv[k*2],uv[k*2+1]);}
    idx.push(...(flip?[n,n+2,n+1,n,n+3,n+2]:[n,n+1,n+2,n,n+2,n+3]));
  }
  return mesh(p,surface(pos,uv,idx),m);
}
/** The part of a rib table between two span stations. */
export function ribsBetween(ribs:Rib[],from:number,to=ribs.at(-1)![0]):Rib[]{
  const at=(x:number)=>{
    const i=Math.max(1,ribs.findIndex(r=>r[0]>=x)),a=ribs[i-1],b=ribs[i];
    return a.map((v,k)=>lerp(v,b[k],(x-a[0])/(b[0]-a[0]))) as Rib;
  };
  return [at(from),...ribs.filter(r=>r[0]>from+1e-6&&r[0]<to-1e-6),at(to)];
}
/** The ribs of a moving panel, short of its neighbours at both ends. Two end
 * caps in one plane flicker, and rub as soon as the panel turns. Two gaps of
 * 0.8 mm side by side stay too narrow to look into the wing. `cap` is the part
 * of a wingtip cap that reaches over the last rib. */
export function clearEnds(ribs:Rib[],gap=.0008,cap=0):Rib[]{
  const inner=ribs[0][0]+gap,outer=ribs.at(-1)![0]-gap-cap;
  return ribsBetween(ribs,inner,outer);
}
/** A constant chord fraction describes a curved line on a tapered fin.
 * Each station is cut against one straight shaft instead. Keep the cap,
 * antennas and dorsal fillet on the fixed side of the joint. `travel`, the
 * largest turn in radians, gives the joint a round nose in a cove. Without it
 * both sides are cut flat. */
export function verticalHinge(parent:T.Object3D,skin:Paint,metal:Paint,rows:Rib[],side:number,
                               fraction:number,bottom:number,top:number,uvRange?:[number,number],
                               outline:Rib[]=rows,travel=0) {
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
  const joint=travel>0;
  foil(parent,skin,strip(bottom,top),side,{vertical:true,uvScale,uvMid,uvSpan,axis,
    rearJoint:joint?cove(fraction,travel,travel):undefined});
  const rudder=group(parent,"rudder",start);
  rudder.userData.axis=new T.Vector3(...end).sub(new T.Vector3(...start)).normalize().toArray();
  rudder.userData.bearing=new T.Vector3(...end).sub(new T.Vector3(...start)).toArray();
  const span=strip(bottom+.012,top-.012);
  foil(rudder,skin,span,side,{vertical:true,uvScale,uvMid,uvSpan,axis,moving:true,pivot:start,
    frontJoint:joint?roundNose(fraction,travel):undefined});
  rod(parent,metal,start,end,a[4]*.116,b[4]*.116,16);
  return rudder;
}
