// SPDX-License-Identifier: GPL-3.0-or-later
// Static skins in aircraft material coordinates. Only the feed and
// thermal nodes move in time. All contour sampling happens at bake time.
import * as T from "three";
import layouts from "../../data/gun-ports.json";
import {batch,clamp,color,disc,group,lerp,mesh,quad,rod,smooth,surface,type V} from "./geometry";

interface Installation {
  center:number[];
  support:string;
  fairing:string;
  bore:number;
  run?:number;
  width?:number;
  halfSpacing?:number[];
}

interface Facet {
  x:number; y:number; z:number;
  ux:number; uy:number; uz:number;
  vx:number; vy:number; vz:number;
  inv:number;
}

// Surface height of the actual baked support. An adjacent intake ramp,
// wheel cover or inner spar cannot become a gun attachment by accident.
function skinOver(member:T.Group,toBody:T.Matrix4,center:V,width:number,depth:number,sign:number){
  const facets:Facet[]=[];
  const [x0,,z0]=center;
  function visit(o:T.Object3D){
    const meta=o.userData;
    if(!o.visible || meta.inside_part || meta.internals || meta.hinge!==undefined ||
      meta.pylon!==undefined || meta.leg!==undefined || meta.motion!==undefined)return;
    if(o instanceof T.Mesh && !Array.isArray(o.material) && !o.material.transparent){
      const position=o.geometry.getAttribute("position"),index=o.geometry.index;
      const pose=toBody.clone().multiply(o.matrixWorld);
      const count=index?.count??position.count;
      const read=(p:T.Vector3,i:number)=>p.fromBufferAttribute(position,index?index.getX(i):i).applyMatrix4(pose);
      const a=new T.Vector3(),b=new T.Vector3(),c=new T.Vector3();
      for(let i=0;i<count;i+=3){
        read(a,i);read(b,i+1);read(c,i+2);
        if(Math.min(a.x,b.x,c.x)>x0+width || Math.max(a.x,b.x,c.x)<x0-width ||
           Math.min(a.z,b.z,c.z)>z0+depth || Math.max(a.z,b.z,c.z)<z0)continue;
        b.sub(a);c.sub(a);
        const determinant=b.x*c.z-b.z*c.x;
        if(Math.abs(determinant)<1.e-11)continue;
        facets.push({x:a.x,y:a.y,z:a.z,ux:b.x,uy:b.y,uz:b.z,vx:c.x,vy:c.y,vz:c.z,inv:1./determinant});
      }
    }
    for(const child of o.children)visit(child);
  }
  visit(member);
  return (x:number,z:number)=>{
    let height=-Infinity;
    for(const a of facets){
      const dx=x-a.x,dz=z-a.z;
      const u=(dx*a.vz-dz*a.vx)*a.inv;
      const v=(dz*a.ux-dx*a.uz)*a.inv;
      if(u>=-1.e-6 && v>=-1.e-6 && u+v<=1.000001)
        height=Math.max(height,sign*(a.y+u*a.uy+v*a.vy));
    }
    if(!Number.isFinite(height))throw new Error("Missing gun support near "+[x,z]+" in "+member.name);
    return height*sign;
  };
}

function install(root:T.Group,member:T.Group,layout:Installation,center:V){
  const [x,y,z]=center;
  const {width,run,fairing:shape}=layout;
  if(!width || !run)throw new Error("Missing port dimensions");
  const paired=shape==="paired",ventral=shape==="ventral",eagle=shape==="shoulder";
  const sign=ventral?-1:1;
  const toBody=root.matrixWorld.clone().invert();
  const height=skinOver(member,toBody,center,width+.025,run+.025,sign);
  const parent=group(member,"cannon fairing");
  parent.applyMatrix4(member.matrixWorld.clone().invert().multiply(root.matrixWorld));
  const guard=color(paired?0x242932:ventral?0x79858c:eagle?0x818b94:0x707b87,.56,.34);
  const lip=color(0x494f54,.365,.72),steel=color(0x888e90,.38,.73);
  const dark=color(0x191d23,.58,.35),shadow=color(0x080b0d,.87,.04);
  const offset=layout.halfSpacing??[0,0,0];
  const base=paired?.077:ventral?.056:eagle?.012:.028;
  const radius=layout.bore*.0005;
  const outer=paired?.0185:ventral?.0225:eagle?.032:.026;
  const rise=Math.max(.01,sign*(y-height(x,z+base)))+outer*(ventral?1.68:1.26);
  const flank=(t:number)=>width*(.75+.25*smooth(t*3.))*(1.-.89*t**4);
  const top=(u:number,t:number,lift=0):V=>{
    const a=x+flank(t)*u,b=z+lerp(base,run,t);
    const profile=Math.pow(Math.max(0.,1.-u*u),ventral?.48:.72);
    const reduction=1.-smooth((t-(paired?.03:.19))/(paired?.97:.81));
    const thickness=rise*profile*reduction+.00045+lift;
    return [a,height(a,b)+sign*thickness,b];
  };
  // Split the actual skin along the recess boundary. The old wide,
  // flat overlay cut through the curved cover, leaving just its edge.
  // The trough, bevel and guard share every seam vertex. No decal is
  // suspended above the cover, even on the strongly curved underside.
  const slots=Array.from({length:ventral?3:shape==="louvres"?4:0},(_,j)=>{
    const a=.32+j*(ventral?.174:.125),b=a+(ventral?.064:.072);
    return {a,b,lo:lerp(a,b,.17),hi:lerp(a,b,.78)};
  });
  const end=.69;
  const stations=Array.from({length:16},(_,k)=>k/15)
    .filter(t=>!slots.some(s=>t>s.a-.015 && t<s.b+.015) && (!eagle || t>end+.025));
  if(eagle)for(let k=0;k<=12;k++)stations.push(end*Math.sin(k*Math.PI/24));
  for(const s of slots)stations.push(s.a,s.lo,s.hi,s.b);
  stations.sort((a,b)=>a-b);
  const m=18,left=5,right=m-left;
  const lateral=(j:number,t:number)=>{
    if(paired)return -Math.cos(Math.PI*j/m);
    const a=clamp(t/end),fade=smooth((t-end)/(1.-end));
    const mid=eagle?(.21+.12*a)*(1.-fade):0.;
    const r=eagle?lerp(.63*Math.sqrt(1.-a*a)+.012,.57,fade):.57;
    if(j<left)return -1.+(1.+mid-r)*(1.-Math.cos(.5*Math.PI*j/left));
    if(j>right)return 1.-(1.-mid-r)*(1.-Math.cos(.5*Math.PI*(m-j)/left));
    return mid+r*((j-left)*2/(right-left)-1);
  };
  const points:number[]=[],uv:number[]=[],layers:number[][]=[[],[],[]];
  for(let k=0;k<stations.length;k++){
    const t=stations[k],previous=k?stations[k-1]:t;
    const slot=slots.find(s=>t>=s.a && t<=s.b);
    const along=slot?smooth((t-slot.a)/(slot.lo-slot.a))*smooth((slot.b-t)/(slot.b-slot.hi)):
      eagle?smooth(t/.085)*smooth((end-t)/.12):0.;
    for(let j=0;j<=m;j++){
      const u=lateral(j,t);
      const inset=j>left && j<right?along:0.;
      const p=top(u,t);
      if(inset>0.){
        // Depth is an appearance fit bounded by the space to the
        // underlying skin, not a measured internal dimension.
        const gap=sign*(p[1]-height(p[0],p[2]));
        p[1]-=sign*inset*Math.min(outer*.54,gap*.45);
      }
      points.push(...p);uv.push(j/m,t);
      if(!k || !j)continue;
      const cut=j>left && j<=right && (eagle?t<=end:slot && previous>=slot.a);
      const bevel=cut && (j===left+1 || j===right || (slot && t>slot.hi));
      const triangles=layers[cut?(bevel?2:1):0];
      const a=k*(m+1)+j,b=a-m-1;
      if(sign>0)triangles.push(b-1,a-1,a,b-1,a,b);
      else triangles.push(b-1,b,a,b-1,a,a-1);
    }
  }
  const finishes=[guard,shadow,lip];
  layers.forEach((indices,i)=>{
    if(indices.length)mesh(parent,surface(points,uv,indices),finishes[i]);
  });
  const sill=(u:number):V=>[x+flank(0)*u,height(x+flank(0)*u,z+base),z+base];
  for(let j=0;j<m;j++){
    const a=lateral(j,0),b=lateral(j+1,0);
    quad(parent,dark,[sill(a),sill(b),top(b,0),top(a,0)]);
  }

  const lips:V[]=[];
  for(const side of ventral?[-1,1]:[0]){
    const p:V=[x+side*offset[0],y+side*offset[1],z+side*offset[2]];
    const [a,b,c]=p;
    const depth=z+base-c;
    const local=sign*(b-height(a,c));
    if(local<=radius || depth<=.007 || top((a-x)/flank(0),0)[1]*sign<b*sign+radius)
      throw new Error("Unsupported gun aperture "+p);
    // Black recessed bore, a bevel and a narrow brushed inner ring.
    // The forward edge of the open bore is the C++ departure datum.
    const rear:V=[a,b,z+base+.0002];
    rod(parent,dark,p,rear,outer,outer*1.035,24,true);
    const throat=eagle?outer*.7:radius;
    const inside:V=[a,b,c+depth*.82];
    rod(parent,shadow,p,inside,throat,throat*.97,24,true);
    disc(parent,shadow,inside,throat,24).rotation.y=Math.PI;
    mesh(parent,new T.RingGeometry(throat,outer,24),lip,p).rotation.y=Math.PI;
    rod(parent,steel,[a,b,c+.0007],[a,b,c+Math.min(.004,depth*.35)],outer*1.012,outer*1.02,24,true);
    lips.push(p);
  }
  if(!paired){
    for(const side of [-1,1])for(const t of [.12,.45,.74]){
      const lane=side>0 && eagle?.948:side*.84;
      const p=top(lane,t,.00045);
      const bolt=disc(parent,lip,p,.0037,8);
      const tangent=(u:number,v:number)=>new T.Vector3(...top(lane+u,t+v));
      const normal=tangent(0,.004).sub(tangent(0,-.004)).cross(tangent(.004,0).sub(tangent(-.004,0)));
      bolt.quaternion.setFromUnitVectors(new T.Vector3(0,0,1),normal.normalize().multiplyScalar(sign));
    }
  }
  batch(parent);
  return lips;
}

export function installGunPorts(key:string,root:T.Group,parts:T.Group[]){
  const layout:Installation|undefined=(layouts as Record<string,Installation>)[key];
  if(!layout || layout.fairing==="existing")return;
  const index=["Keel","Nose","Tail","RootL","RootR"].indexOf(layout.support);
  const member=parts[index];
  if(!member)throw new Error(key+" missing muzzle support");
  root.updateMatrixWorld(true);
  const [x,y,z]=layout.center;
  const lips:V[]=[];
  for(const side of layout.fairing==="paired"?[-1,1]:[1])
    lips.push(...install(root,member,layout,[side*x,y,z]));
  root.updateMatrixWorld(true);
  // Verify the opening along the visible axis after batching. The
  // cavity must be clear up to the lip, then meet the recessed cap.
  const axis=new T.Vector3(0,0,1).transformDirection(root.matrixWorld);
  for(const p of lips){
    const front=new T.Vector3(...p).applyMatrix4(root.matrixWorld).addScaledVector(axis,-.41);
    const ray=new T.Raycaster(front,axis,0.,.55);
    const hit=ray.intersectObject(member,true)[0];
    if(!hit || hit.distance<.41 || hit.distance>.505)
      throw new Error(key+" blocked or open-ended bore at "+p+" distance "+hit?.distance);
  }
}
