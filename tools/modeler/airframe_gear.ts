// SPDX-License-Identifier: GPL-3.0-or-later
// Curved, load-bearing wheel pockets for swept fighter wings. A closed
// panel retains the exact UVs and triangles removed from the parent skin.
import * as T from "three";
import {disc,group,line,mesh,quad,ring,rod,type Paint,type V} from "./geometry";
import {openWell} from "./bays";
import {gearPose,type GearSet} from "./fleet/gear";
import {tyreRow,type LinerMaterials} from "./liner_parts";
import type {Animate} from "./mechanics";

type XZ=[number,number];
type Skin=(x:number,z:number)=>number;
type P=LinerMaterials;
const locator=(p:V,q:V):V=>[p[0]-q[0],p[1]-q[1],p[2]-q[2]];
export function carrier(owner:T.Group,name:string,leg:number,pivot:V=[0,0,0]){
  const g=group(owner,name,pivot);
  g.userData.leg=leg;
  g.userData.side=leg===1?-1:1;
  return g;
}

// Intersect a convex plan outline with several adjacent skins, for
// example two neighbouring spars on opposite sides of a structural seam.
export function cutDoor(set:GearSet,leg:number,owner:T.Group,skins:T.Mesh[],paint:Paint,
                        p:P,path:XZ[],hinge:V,axis:V,drive:number,lift:number,actions:Animate[],inner=false,
                        inset?:(x:number,y:number,z:number)=>V){
  const source=inner?set.legs[leg]!.leaves![0]:set.legs[leg]!.door!;
  const dir=new T.Vector3(...axis).normalize();
  const gate=carrier(owner,inner?"forward leaf":"hinged door",leg,hinge);
  if(inner)gate.userData.side=drive;
  const aperture=Math.abs(source.angle_deg)*Math.PI/180;
  gate.userData.motion={door_sign:drive,unseat_m:lift,open_rad:aperture,closed_y:hinge[1],door_axis:dir.toArray()};
  const x=path.map(v=>v[0]),z=path.map(v=>v[1]);
  const lo:V=[Math.min(...x),-4,Math.min(...z)];
  const hi:V=[Math.max(...x),.8,Math.max(...z)];
  const cx=x.reduce((a,b)=>a+b)/x.length,cz=z.reduce((a,b)=>a+b)/z.length;
  const edges=path.map(([a,b],i)=>{
    const [u,v]=path[(i+1)%path.length];
    const f=(px:number,pz:number)=>(px-a)*(v-b)-(pz-b)*(u-a);
    const s=Math.sign(f(cx,cz));
    return (px:number,pz:number)=>-s*f(px,pz);
  });
  const xyz:number[]=[],normals:number[]=[],uv:number[]=[];
  for(const skin of skins)openWell(skin,[lo,hi],true,undefined,tri=>{
    for(const v of tri){
      const [x,y,z]=inset?inset(v[0],v[1],v[2]):v;
      xyz.push(x-hinge[0],y-hinge[1]-.00051,z-hinge[2]);
      normals.push(...v.slice(3,6));uv.push(v[6],v[7]);
    }
  },edges);
  if(xyz.length<9)throw Error("empty bearing aperture "+set.id+" "+leg);
  if(set.id==="Mirage-2000-5" && lift>0){
    // The guide carriages move straight out of the sill, then the
    // door rotates on the lower pins. The guide stays normal to the bay.
    const slide=group(gate,"door carriage");
    const inward=-Math.sign(hinge[0]);
    for(const t of (leg===0?(inner?[.13,.86]:[.16,.81]):[.145,.81])){
      const dz=(t-.5)*source.length;
      // Keep the guide on the inner face. Stop above the rotating
      // journal, so the shaft never cuts through the skin at closure.
      const foot:V=[inward*.016,dir.y*dz/dir.z+.015,dz];
      rod(slide,p.gear,foot,[inward*.027,foot[1]+lift+.045,dz],.007,.009,14);
    }
  }
  const surface=new T.BufferGeometry();
  surface.setAttribute("position",new T.Float32BufferAttribute(xyz,3));
  surface.setAttribute("normal",new T.Float32BufferAttribute(normals,3));
  surface.setAttribute("uv",new T.Float32BufferAttribute(uv,2));surface.normalizeNormals();
  mesh(gate,surface,paint);
  const inside=surface.clone();inside.translate(0,.0048,0);
  const ids:number[]=[];
  for(let j=0;j<xyz.length/3;j+=3)ids.push(j,j+2,j+1);
  inside.setIndex(ids);inside.computeVertexNormals();mesh(gate,inside,p.gear);
  const slide=gate.children.find(c=>c.name==="door carriage");
  actions.push(state=>{
    const q0=gearPose(set,leg,state.gear);
    const travel=inner?q0.leaves:q0.door;
    const q=Math.min(1,Math.abs(travel)/aperture);
    gate.position.y=hinge[1]-lift*Math.min(1,q/.14);
    const swing=lift>0?Math.max(0,(q-.14)/.86):q;
    gate.setRotationFromAxisAngle(dir,Math.sign(travel)*drive*aperture*swing);
    if(slide)slide.quaternion.copy(gate.quaternion).invert();
  });
  return gate;
}

export function doorBrace(gate:T.Group,p:P,skin:Skin,a:XZ,b:XZ,thick=.004){
  const origin=gate.position.toArray() as V;
  const rail:V[]=[];
  for(let j=0;j<=12;j++){
    const x=a[0]+(b[0]-a[0])*j/12,z=a[1]+(b[1]-a[1])*j/12;
    rail.push(locator([x,skin(x,z)+.006+thick,z],origin));
  }
  line(gate,p.light,rail,thick,7,1);
}

export function jamb(parent:T.Group,p:P,outline:XZ[],floor:Skin,roof:Skin,inset=.011){
  // The well stays integral to the structure when the leg detaches.
  const cell=group(parent,"well lining");
  for(const [k,[x,z]] of outline.entries()){
    const [a,b]=outline[(k+1)%outline.length];
    const steps=Math.ceil(Math.hypot(a-x,b-z)/.066);
    for(let n=0;n<steps;n++){
      const u=x+(a-x)*n/steps,v=z+(b-z)*n/steps;
      const r=x+(a-x)*(n+1)/steps,s=z+(b-z)*(n+1)/steps;
      const w=floor(u,v)+inset,y=floor(r,s)+inset;
      const h=roof(u,v),j=roof(r,s);
      quad(cell,p.wall,[[u,w,v],[r,y,s],[r,j,s],[u,h,v]]);
      if(n%5===2&&h-w>.065)rod(cell,p.rubber,[u,w+.009,v],[u,h-.011,v],.006,.006,8);
    }
  }
  return cell;
}

// A separate wheel frame keeps tyre spin out of the fork. The swivel
// moves the wheel about the piston while retaining its measured centre.
export function fighterLeg(set:GearSet,index:number,part:T.Group,p:P,actions:Animate[],
                           bearing?:(swivel:T.Group)=>void){
  const leg=set.legs[index]!,nose=index===0;
  const [x,y,z]=locator(leg.axle,leg.pivot),length=-y;
  const w=leg.wheel,r=w.radius;
  const swivel=carrier(part,"gear swing",index,leg.pivot);
  const fork=carrier(swivel,"oleo",index,[x,y,z]);
  const roll=carrier(fork,"wheel",index);
  fork.userData.extension=length;
  tyreRow(roll,p,w);
  const girth=nose?.044:.061;
  // The cylinder and the hoses below it clear the tyre when the leg is drawn up.
  const start=length*.14,ankle=r+(nose?.092:.1);
  const end=Math.min(length*.48,length-leg.retract.shorten_m-r-.14);
  const stub:V=[x,-start,z];
  rod(swivel,p.alloy,[0,0,0],stub,girth*1.12,girth,20);
  rod(swivel,p.gear,stub,[x,-end,z],girth*1.04,girth,24);
  for(const t of [start,start+.046,end-.053,end]){
    rod(swivel,p.silver,[x,-t,z],[x,-t-.024,z],girth*1.14,girth*1.14,24);
  }
  if(bearing)bearing(swivel);
  else{
    const turnsInward=leg.retract.roll_deg*leg.pivot[0]<0;
    const journal=nose?.126:turnsInward?.067:.121;
    rod(swivel,p.trim,[-journal,0,0],[journal,0,0],girth*.71,girth*.71,16);
    for(const s of [-1,1]){
      const lug:V=[journal*s,0,0];
      rod(swivel,p.wall,lug,[x,-start,z],girth*.39,girth*.54);
      ring(swivel,p.gear,lug,girth*.52,.005).rotation.y=Math.PI/2;
    }
  }
  rod(fork,p.piston,[0,ankle-.035,0],[0,length*.66,0],.679*girth,.695*girth,24);
  rod(fork,p.gear,[0,ankle-.018,0],[0,ankle+.051,0],girth*.982,girth*.982,24);
  const extra=w.count===2?w.spacing*.5:0;
  const span=extra+w.width*.5+.029;
  if(w.count===1){
    for(const side of (nose?[-1,1]:[index===1?1:-1])){
      const bearing:V=[span*side,0,0];
      rod(fork,p.gear,bearing,[span*side,r-.005,0],nose?.021:.022,nose?.019:.021,16);
      rod(fork,p.gear,[span*side,r-.005,0],[0,ankle+.018,0],girth*.351,girth*.735,16);
      ring(fork,p.alloy,bearing,r*.102,.005,18).rotation.y=Math.PI/2;
      const route:V[]=[[side*span,.051,-.026],[.996*side*span,r*.717,-.028],
        [side*span,r-.005,-.028],[.02*side,ankle,-.038]];
      line(fork,p.rubber,route,.0056,6);
    }
  }else{
    const neck=Math.min(.046,(w.spacing-1.076*w.width)*.442);
    rod(fork,p.gear,[0,0,0],[0,ankle,0],neck,neck,22);
  }
  rod(fork,p.trim,[-span,0,0],[span,0,0],r*.094,r*.094,16);
  for(const s of [-1,1]){
    const at:V=[x+s*girth*.732,-start-.014,z-girth*.691];
    line(swivel,s>0?p.rubber:p.trim,[at,[x+s*girth*.833,-start-.158,z-girth*.786],
      [x+s*girth*.83,-end+.012,z-girth*.711],[x+s*girth*.513,-end-.086,z-girth*.634]],.0048,6);
  }
  if(nose){
    const at:V=[x,-start-.13,z-.041];
    rod(swivel,p.trim,at,[at[0],at[1],at[2]-.052],.06,.052,20);
    ring(swivel,p.gear,[at[0],at[1],at[2]-.052],.051,.005);
    const projector=carrier(swivel,"runway lens",index,[at[0],at[1],at[2]-.06]);
    disc(projector,p.lamp,[0,0,0],.048,28).rotation.y=Math.PI;
  }
  actions.push(state=>{
    const k=gearPose(set,index,state.gear);
    swivel.rotation.set(k.pitch,0,k.roll,"XYZ");
    fork.position.y=-length+k.shorten+(state.compression[index]??0);
    fork.rotation.y=k.swivel;
    roll.rotation.x=-state.wheel[index];
  });
}
