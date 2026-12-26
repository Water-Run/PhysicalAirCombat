// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {clamp,lerp,type V} from "./geometry";
import type {Animate,JetPose} from "./mechanics";

interface Modal {
  lift:number;
  slope:number;
  torsion:number;
  axis:number;
}

function modeShape(x:number,z:number,base:number,tip:number,twistAxis:number,m:V):Modal {
  const r=tip-base, t=clamp((Math.abs(x)-base)/r);
  const b1=.5*t*t*(3-t), b2=t*t*(5.6-6.6*t);
  const d1=1.5*t*(2-t), d2=t*(11.2-19.8*t);
  const axis=lerp(-.03,twistAxis,t);
  const torsion=t*t*m[2];
  return {lift:m[0]*b1+m[1]*b2-(z-axis)*torsion,
    slope:Math.sign(x)*(m[0]*d1+m[1]*d2)/r, torsion,axis};
}

// Bake a linear modal basis into each wing mesh ONCE. The shader applies the
// coefficients, including a normal correction, during both shadow and colour
// passes. Stores and lights remain rigid and follow the local bending tangent.
export function flexWing(parts:T.Group[],material:T.Material,side:number,base:number,tip:number,axis:number):Animate {
  const i=side<0?0:1;
  const surfaces:T.Mesh[]=[];
  const mounts:{point:T.Vector3,part:T.Group}[]=[];
  for(const root of parts) root.traverse(object=>{
    if(object instanceof T.Group && object.userData.followsWing) {
      mounts.push({point:object.position.clone(),part:object});
    }
    if(!(object instanceof T.Mesh) || object.material!==material)return;
    const geom=object.geometry;
    const pos=geom.attributes.position, normals=geom.attributes.normal;
    const offset=object.parent===root ? new T.Vector3() : object.parent!.position;
    geom.morphTargetsRelative=true;
    geom.morphAttributes.position=[];
    geom.morphAttributes.normal=[];
    for (let k=0;k<3;k++) {
      const basis:V=[0,0,0];basis[k]=1;
      const move=new Float32Array(pos.count*3);
      const tilt=new Float32Array(pos.count*3);
      for(let j=0;j<pos.count;++j){
        const x=pos.getX(j)+offset.x, z=pos.getZ(j)+offset.z;
        const f=modeShape(x,z,base,tip,axis,basis);
        const dx=normals.getX(j),dy=normals.getY(j),dz=normals.getZ(j);
        move[j*3+1]=f.lift;
        tilt[j*3]=-f.slope*dy;
        tilt[j*3+1]=f.slope*dx-f.torsion*dz;
        tilt[j*3+2]=f.torsion*dy;
      }
      geom.morphAttributes.position.push(new T.BufferAttribute(move,3));
      geom.morphAttributes.normal.push(new T.BufferAttribute(tilt,3));
    }
    object.updateMorphTargets();
    object.frustumCulled=false;
    surfaces.push(object);
  });
  return (pose:JetPose)=>{
    const m=pose.flex[i];
    for(const wing of surfaces){
      const w=wing.morphTargetInfluences!;
      w[0]=m[0];w[1]=m[1];w[2]=m[2];
    }
    for(const {point,part} of mounts) {
      const f=modeShape(point.x,point.z,base,tip,axis,m);
      part.position.y=point.y+f.lift;
      part.rotation.z=Math.atan(f.slope);
      part.rotation.x=f.torsion;
    }
  };
}
