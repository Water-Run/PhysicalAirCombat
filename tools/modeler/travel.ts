// SPDX-License-Identifier: GPL-3.0-or-later
// Stops of the hinged panels, as the simulation drives them, and the cove each
// one needs in the fixed structure. tools/surface_fit.py turns every baked
// panel to the same stops in data/traits/surfaces.csv and looks for contact.
import fleet from "../../data/fleet.json";
import lift from "../../data/high-lift.json";
import * as T from "three";
import {CHORD,cove,halfDepth,lerp,mesh,ribsBetween,roundNose,slotGap,surface,station,type FreeEnd,type Joint,type Rib,type Station,type V} from "./geometry";
import {handed,openWell} from "./bays";

const deg=Math.PI/180;
/** Travel towards the lower and the upper face of the wing, in radians. */
export function stops(id:string,label:string):[number,number]{
  if(label==="leading edge"){
    const nose=(lift.types as unknown as Record<string,{nose:{deg:number}|null}>)[id].nose;
    if(!nose)throw new Error(id+" has no leading edge device");
    return [nose.deg*deg,0];
  }
  if(label==="rudder")return [.417,.417];
  const flap=(fleet as unknown as Record<string,{full_flap_deg:number}>)[id].full_flap_deg*deg;
  // Both trailing panels of the tailless delta are elevons.
  if(label==="flap")return id==="Mirage-2000-5"?[flap,flap]:[flap,0];
  if(label!=="aileron")throw new Error("No travel for "+label);
  if(id.startsWith("F-5")||id==="F-20")return [25*deg,35*deg];
  return id==="Su-15TM"?[18.5*deg,18.5*deg]:[.391,.391];
}
/** Outer end of the turning leading edge, metres from the centreline. */
export function slatEnd(id:string):number{
  const nose=(lift.types as unknown as Record<string,{nose:{to?:number}|null}>)[id].nose;
  return nose?.to?nose.to*.5*(fleet as unknown as Record<string,{span_m:number}>)[id].span_m:Infinity;
}
/** Which end of a strip a joint closes: the slats lie ahead of the wing box. */
type Ends={frontJoint?:Joint;rearJoint?:Joint};
const end=(joint:Joint,front:boolean):Ends=>front?{frontJoint:joint}:{rearJoint:joint};
/** The end of the fixed skin that faces the panel `label`, hinged at chord
 * fraction `at`, and the end of that panel itself, for foil(). A trailing
 * panel turns a round nose in a cove of the wing. At the leading edge the wing
 * keeps the round nose and the slat is hollowed out behind, which leaves the
 * front spar and the tanks their room. */
const joint=(id:string,label:string,at:number,round:boolean)=>(round?roundNose:cove)(at,...stops(id,label));
export const socket=(id:string,label:string,at:number)=>end(joint(id,label,at,label==="leading edge"),label==="leading edge");
export const tongue=(id:string,label:string,at:number)=>end(joint(id,label,at,label!=="leading edge"),label!=="leading edge");
/** The ends of a panel on a wing whose flap runs on into its aileron at the rib
 * `division`, for `free` of foil(). Every other end stands beside fixed skin. */
export function beside(id:string,label:string):[FreeEnd,FreeEnd]{
  if(label!=="flap"&&label!=="aileron")return [true,true];
  const {ribs,hinge,division}=(fleet as unknown as Record<string,{plan:{ribs:Rib[];hinge:number;division:number}}>)[id].plan;
  const k=label==="flap"?division:division-1,[a,b]=[ribs[k],ribs[k+1]];
  const line:V=[b[0]-a[0],b[3]-a[3],lerp(b[1],b[2],hinge)-lerp(a[1],a[2],hinge)],long=Math.hypot(...line);
  const other:FreeEnd={turn:stops(id,label==="flap"?"aileron":"flap"),line:line.map(v=>v/long) as V};
  return label==="flap"?[true,other]:[other,true];
}
/** The width free between the end of a flap at station `edge` and a body beside
 * it, such as a gear pod, whose sections stand around `centre`. */
export const besidePod=(pod:Station[],centre:number,edge:number)=>(y:number,z:number)=>{
  if(z<pod[0][0]||z>pod.at(-1)![0])return Infinity;
  const [,w,low,high,aside,k]=station(pod,z),rise=Math.abs(2*y-high-low)/(high-low);
  return rise>=1?Infinity:Math.abs(edge-centre-Math.abs(aside))-w*(1-rise**(2/k))**(k/2)-.004;
};
/** Largest turn of the rudder, for verticalHinge. */
export const RUDDER=stops("","rudder")[0];
/** Largest turn of an elevator behind a fixed tailplane. */
export const ELEVATOR=.406;

/** The fairing of one flap track, in two halves. The fixed half is a hollow
 * shell up to the hinge line. The front of the half that turns with the flap
 * is a round about the same hinge, a few millimetres smaller, and slides into
 * the shell. `fixed` and `moving` both stand at the hinge line on the lower
 * skin, at `at`. Lengths in metres: `front` ahead of the hinge, `tail` behind
 * the trailing edge, `depth` below the skin, `width` half the width there.
 * `skins` are the fixed wing panels above. The turning half swings up through
 * a slot in their lower face, which the shell covers. */
export function trackFairing(fixed:T.Object3D,moving:T.Object3D,paint:[T.Material,T.Material],o:{
  id:string;ribs:Rib[];hinge:number;side:number;at:V;skins:T.Mesh[];front:number;tail:number;depth:number;width:number}){
  const {ribs,side,at,hinge}=o,x0=Math.abs(at[0]);
  const rib=(x:number)=>ribsBetween(ribs,Math.max(ribs[0][0],Math.min(ribs.at(-1)![0]-1e-4,x)))[0];
  const line=(x:number)=>{const r=rib(x);return lerp(r[1],r[2],hinge);};
  const r0=rib(x0),z0=line(x0),H=halfDepth(r0,hinge),gap=slotGap(H),slit=.003+.035*o.depth,rise=(rib(x0+.05)[3]-rib(x0-.05)[3])/.1;
  const down=stops(o.id,"flap")[0],slope=(line(x0+.05)-line(x0-.05))/.1,cosine=1/Math.hypot(1,slope);
  const R=H+o.depth,tuck=R*Math.sin(down)/cosine+.03;
  const lip=-(H+1.5*gap)*Math.sin(down)/cosine-.01;
  const skin=(x:number,z:number)=>{
    const r=rib(x),u=Math.max(.001,Math.min(1,(z-r[1])/(r[2]-r[1])));
    return r[3]-halfDepth(r,u);
  };
  // The turning half follows the swept hinge and slides outboard as it goes
  // forward. The sections lean most of the way. The taper takes up the rest.
  const bend=(R-slit)*Math.sin(down)/cosine,drift=slope*cosine**2,lean=.5*Math.abs(drift);
  const aside=(z:number)=>-.75*drift*Math.max(-tuck,Math.min(bend,z));
  // Sliding outboard, it meets the shell where the dihedral has raised it.
  const inner=R-slit-Math.abs(rise*drift)*(tuck+bend);
  // The rim of the turning half sits this deep in the panel, which has flat
  // facets of its own.
  const seat=.014;
  // One section: station z at the centre, sheared towards the hinge line.
  type Row={z:number;shear:number;half:number;low:number;top:(x:number,z:number)=>number;lid:number;aft?:number};
  const build=(target:T.Object3D,mat:T.Material,rows:Row[],open:(k:number)=>boolean,caps:number[])=>{
    const n=18,pos:number[]=[],uv:number[]=[],idx:number[]=[];
    const ring=(q:Row)=>{
      const out:V[]=[];
      for(let i=0;i<n*2;i++){
        const t=i*Math.PI/n,x=x0+aside(q.z)+side*q.half*Math.cos(t),z=z0+q.z+(x-x0-aside(q.z))*slope*q.shear,edge=q.top(x,z);
        let y=i<=n?edge-Math.max(0,q.top(x0,z0+q.z)-q.low)*Math.sin(t)**.85:edge-q.lid*Math.sin(t);
        // Each line along the front of the turning half is an arc of its own
        // about the hinge, so the flanks stay inside the shell like the keel.
        if(q.aft!==undefined&&i<=n)
          y=Math.min(edge,rib(x)[3]-Math.sqrt(Math.max(0,(H-seat+(inner-H+seat)*Math.sin(t)**.85)**2-q.aft**2)));
        // With dihedral, a point square below the hinge line stands off its station.
        out.push([side*x-at[0],y-at[1],z+rise*drift*(y-r0[3])*q.shear-at[2]]);
      }
      return out;
    };
    const rings=rows.map(ring);
    rings.forEach((loop,k)=>loop.forEach((p,i)=>{pos.push(...p);uv.push(i/(2*n),k/rows.length);}));
    const m=2*n;
    for(let k=1;k<rows.length;k++)for(let i=0;i<m;i++){
      if(i>=n&&(open(k)||open(k-1)))continue;
      const a=(k-1)*m+i,b=(k-1)*m+(i+1)%m,c=k*m+(i+1)%m,d=k*m+i;
      idx.push(a,c,b,a,d,c);
    }
    for(const k of caps){
      const base=pos.length/3,loop=rings[k];
      const mid=loop.reduce((s,p)=>[s[0]+p[0]/m,s[1]+p[1]/m,s[2]+p[2]/m] as V,[0,0,0] as V);
      for(const p of [...loop,mid]){pos.push(...p);uv.push(0,0);}
      for(let i=0;i<m;i++){const p=base+i,q=base+(i+1)%m;k?idx.push(q,p,base+m):idx.push(p,q,base+m);}
    }
    return mesh(target,surface(pos,uv,idx),mat);
  };
  const keel=skin(x0,z0-tuck)-(r0[3]-R);
  const front=[0,.02,.06,.12,.2,.3,.42,.55,.7,.85,1].map(s=>{
    const z=lerp(-o.front,-tuck,s),shape=Math.sin(s*Math.PI/2)**.7;
    return {z,shape,half:.008+(o.width+tuck*lean-.008)*shape,low:skin(x0,z0+z)-keel*shape-.004,shear:s*s};
  });
  const nest=[.9,.75,.6,.45,.3,.15,0].map(s=>-tuck*s).concat(lip).sort((a,b)=>a-b)
    .map(z=>({z,half:o.width-z*lean,low:r0[3]-R,shear:1}));
  // The flap is wider than its fairing. At full travel its lower skin comes
  // down across the flanks of the fixed half, so their rim follows that line,
  // tangent to the nose of the flap.
  const swung=(x:number,z:number)=>{
    const h=halfDepth(rib(x),hinge),s=(z-line(x))*cosine;
    return rib(x)[3]-Math.max(h,h*Math.cos(down)+(s+h*Math.sin(down))*Math.tan(down));
  };
  const roof=(z:number)=>(x:number,at:number)=>z<lip-1e-6?skin(x,at)+Math.min(.01,.5*(lip-z)):swung(x,at)-1.6*gap;
  const shell:Row[]=[...front,...nest].map(q=>({...q,top:roof(q.z),lid:q.z<lip-1e-6?.004:0}));
  build(fixed,paint[0],shell,k=>shell[k].z>=-tuck-1e-6,[0]);
  const chord=r0[2]-z0,end=chord+o.tail;
  const turn=inner*Math.cos(down),tip=r0[3]-skin(x0,r0[2])+.02;
  // Two rows close to the trailing edge: the rim stays inside the panel up to it.
  const body:Row[]=[.003,...[.25,.5,.75,1].map(s=>bend*s),...[.12,.28,.45,.62,.78,.9,1].map(s=>lerp(bend,end,s)),chord-.003,chord+.003].sort((a,b)=>a-b).map(z=>{
    const f=Math.max(0,(z-bend)/(end-bend)),past=Math.max(0,(z-chord)/o.tail);
    return {z,aft:z<=bend+1e-6?z*cosine:undefined,shear:(1-f)**2,half:(o.width-slit-Math.min(z,bend)*lean)*(1-.9*f**2.4),
      low:z<=bend+1e-6?r0[3]-Math.sqrt(inner**2-(z*cosine)**2):r0[3]-lerp(turn,tip+.03,f**1.5),
      top:(x:number,at:number)=>skin(x,at)+(z<chord?Math.min(seat,.45*(rib(x)[3]-skin(x,at))):0)-.02*past,lid:past>0?.02*(1-past)+.004:.003};
  });
  // The slide along a swept hinge eats into the width of the turning half.
  const thin=Math.min(...body.filter(q=>q.z<=bend+1e-6).map(q=>q.half));
  if(thin<.02)throw new Error(`${o.id}: the turning half of the fairing at ${x0.toFixed(2)} m is only ${(thin*2000).toFixed(0)} mm wide`);
  build(moving,paint[1],body,()=>false,[0,body.length-1]);
  // Above that rim the flap carries the fairing on, in a wedge as far forward as
  // the rim drops from the lower skin. It goes up the slot ahead of the turning
  // half, inside the flanks of the shell.
  const nose=-.94*H*Math.tan(down/2)/cosine;
  const wedge:Row[]=[1,.8,.6,.4,.2,0].map(s=>{
    const z=nose*s+.003*(1-s);
    return {z,shear:1,half:o.width-slit-.003,low:swung(x0,z0+z)-1.6*gap-.004,lid:.003,top:(x:number,at:number)=>{
      const h=halfDepth(rib(x),hinge),q=Math.min(h,Math.abs(at-line(x))*cosine);
      return rib(x)[3]-Math.sqrt(h*h-q*q)+Math.min(seat,.3*h);
    }};
  });
  build(moving,paint[1],wedge,()=>false,[0,wedge.length-1]);
  // The slot, as wide as the front of the turning half. It reaches no further
  // than that half does: forward to where its front crosses the lower skin at
  // full travel, up the cove to where the wedge ends and the flap nose takes over.
  const reach=o.width+tuck*Math.abs(drift),roofY=-H*(2*Math.cos(down)-1)*.65;
  let ahead=-H*Math.tan(down)/cosine;
  for(let k=0;k<6;k++)ahead=-(r0[3]-skin(x0,z0+ahead))*Math.tan(down)/cosine;
  // 20 mm to spare, or as much as the wing tank leaves: its rear wall stands
  // 6 mm ahead of the cove, and the lining of the slot stays behind it.
  const room=-(H+gap)/cosine-.001;
  ahead=Math.min(ahead-.006,Math.max(ahead-.02,room));
  // The front corner of the wedge swings up inside the slot as well.
  const drop=r0[3]-wedge[0].low;
  ahead=Math.min(ahead,Math.max(nose*Math.cos(down)-drop*Math.sin(down)/cosine-.005,room));
  const half=(z:number)=>o.width-.001-.8*lean*Math.min(0,Math.max(-tuck,z));
  for(const skinned of o.skins)openWell(skinned,handed(side,[x0-reach,r0[3]-R,z0-tuck-reach*Math.abs(slope)],
    [x0+reach,r0[3]+roofY+Math.abs(rise)*reach,z0+reach*Math.abs(slope)]),false,undefined,undefined,[
    // Ahead of the hinge the shell is wider, and the slot with it.
    ...[-1,1].map(s=>(x:number,z:number)=>{
      const z1=z-line(Math.abs(x));
      return s*(Math.abs(x)-x0-aside(z1))-half(z1);
    }),
    (x,z)=>line(Math.abs(x))+ahead-z,
    (x,_z,y)=>y-rib(Math.abs(x))[3]-roofY]);
  // The cut leaves the wing box open to the slot. Line it: a sloping plate from
  // the lower skin up to the cove, and a cheek on either side.
  // `z` counts from the hinge line at the same station, as in the cut above.
  const put=(z:number,y:number,t:number):V=>{
    const x=x0+aside(z)+t*(half(z)+.0006),h=rib(x)[3]+y;
    return [side*x-at[0],h-at[1],z0+z+(x-x0)*slope+rise*drift*(h-r0[3])-at[2]];
  };
  const wall=H+gap+.002,top=Math.acos(Math.max(-1,roofY/-wall))+.05,low=Math.acos(Math.min(1,(H-.002)/wall));
  const line2=Array.from({length:7},(_,k)=>lerp(top,low,k/6)).map(a=>[-wall*Math.sin(a)/cosine,-wall*Math.cos(a)] as [number,number]);
  const foot:[number,number]=[ahead-.004,skin(x0,z0+ahead-.004)-r0[3]-.002];
  const heart=new T.Vector3(...put(ahead*.45,-H,0)),pos:number[]=[],uv:number[]=[],idx:number[]=[];
  const plate=(a:V,b:V,c:V)=>{
    const p=new T.Vector3(...a),n=new T.Vector3(...b).sub(p).cross(new T.Vector3(...c).sub(p)),k=pos.length/3;
    for(const q of n.dot(heart.clone().sub(p))>0?[a,b,c]:[a,c,b]){pos.push(...q);uv.push(.5,.5);}
    idx.push(k,k+1,k+2);
  };
  for(let k=0;k<6;k++){
    const u=k/3-1,w=(k+1)/3-1;
    plate(put(...foot,u),put(...foot,w),put(...line2[0],u));
    plate(put(...foot,w),put(...line2[0],w),put(...line2[0],u));
  }
  for(const t of [-1,1])for(let k=1;k<line2.length;k++)plate(put(...foot,t),put(...line2[k-1],t),put(...line2[k],t));
  mesh(fixed,surface(pos,uv,idx),paint[0]);
}

/** An all-moving tailplane that ends beside the fuselage. Returns its ribs and
 * the line of its inner edge, for foil(). The edge keeps `gap` from the sides
 * of `bodies` over the whole travel, and so follows the narrowing tail. */
export function tailRoot(bodies:T.Object3D[],side:number,pin:V,ribs:Rib[],gap=.012):{ribs:Rib[];root:(z:number)=>number}{
  const ray=new T.Raycaster(),from=new T.Vector3(),way=new T.Vector3(-side,0,0);
  for(const body of bodies)body.updateWorldMatrix(true,true);
  const start=ribs[0],far=ribs.at(-1)![0],n=24;
  const edge=Array.from({length:n+1},(_,k)=>{
    const z=lerp(start[1],start[2],k/n),h=halfDepth(start,Math.max(.002,k/n));
    let most=0;
    for(let j=-6;j<=6;j++)for(const v of [-h,0,h]){
      const t=ELEVATOR*j/6,dz=z-pin[2],dy=start[3]+v-pin[1];
      from.set(side*far,pin[1]+dy*Math.cos(t)-dz*Math.sin(t),pin[2]+dz*Math.cos(t)+dy*Math.sin(t));
      ray.set(from,way);
      const hit=ray.intersectObjects(bodies,true)[0];
      if(hit)most=Math.max(most,side*hit.point.x);
    }
    return most;
  });
  // Nothing beside a stretch of the chord: carry its neighbours on.
  for(let k=1;k<=n;k++)if(!edge[k])edge[k]=edge[k-1];
  for(let k=n;k--;)if(!edge[k])edge[k]=edge[k+1];
  // foil() runs straight from one chord station to the next. Where the body
  // bulges between two of them, both move out.
  const beside=(u:number)=>{const f=Math.max(0,Math.min(n-1e-6,u*n)),k=Math.floor(f);return lerp(edge[k],edge[k+1],f-k);};
  const line=CHORD.map(beside);
  for(let k=0;k<=n;k++){
    const u=k/n,i=Math.max(1,CHORD.findIndex(c=>c>=u)),short=edge[k]-lerp(line[i-1],line[i],(u-CHORD[i-1])/(CHORD[i]-CHORD[i-1]));
    if(short>0){line[i-1]+=short;line[i]+=short;}
  }
  const least=Math.min(...line)+gap,most=Math.max(...line)+gap;
  const root=(z:number)=>{
    const u=Math.max(0,Math.min(1,(z-start[1])/(start[2]-start[1]))),i=Math.max(1,CHORD.findIndex(c=>c>=u-1e-9));
    return lerp(line[i-1],line[i],(u-CHORD[i-1])/(CHORD[i]-CHORD[i-1]))+gap;
  };
  return {root,ribs:[ribsBetween(ribs,Math.max(least,start[0]))[0],...ribs.filter(r=>r[0]>most+.04)]};
}
