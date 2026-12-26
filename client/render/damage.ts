// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import type {Pose} from "../simulation";
import {clamp} from "./geometry";

type Cell=Pose["damage"][0];
interface LatticeBinding {
  position:T.BufferAttribute;
  rest:Float32Array;
  weights:Float32Array;
  direction:T.Matrix3;
}

// Skin vertices are bound to the eight corners of a damaged section in
// *airframe* coordinates even when a mesh is local to a flap pivot. Render
// interpolation never modifies the physical node positions.
export class DentedSkin {
  private bindings=new Map<number,LatticeBinding[]>();
  private pristine=new Map<number,Map<T.Material,T.Material>>();
  private last=new Map<number,string>();
  constructor(private parts:T.Group[]){}

  private bind(cell:Cell) {
    const list:LatticeBinding[]=[];
    const part=this.parts[cell.id];
    part.updateWorldMatrix(true,true);
    const base=part.matrixWorld.clone().invert();
    const point=new T.Vector3();
    const center=new T.Vector3(...cell.center!);
    const half=new T.Vector3(...cell.half!);
    part.traverse(m=>{
      if(!(m instanceof T.Mesh) || m instanceof T.InstancedMesh || m.material.transparent)return;
      const position=m.geometry.getAttribute("position") as T.BufferAttribute;
      const rest=new Float32Array(position.array);
      const weights=new Float32Array(position.count*8);
      const matrix=base.clone().multiply(m.matrixWorld);
      for(let i=0;i<position.count;++i) {
        point.fromBufferAttribute(position,i).applyMatrix4(matrix).sub(center).divide(half);
        const x=clamp(point.x*.5+.5), y=clamp(point.y*.5+.5),z=clamp(point.z*.5+.5);
        for(let j=0;j<8;++j)weights[i*8+j]=(j&1?x:1-x)*(j&2?y:1-y)*(j&4?z:1-z);
      }
      list.push({position,rest,weights,direction:new T.Matrix3().setFromMatrix4(matrix).invert()});
    });
    this.bindings.set(cell.id,list);
    return list;
  }

  private distort(section:Cell){
    const key=section.offsets!.flat().join(",");
    if(this.last.get(section.id)===key)return;
    this.last.set(section.id,key);
    const list=this.bindings.get(section.id) ?? this.bind(section);
    const p=new T.Vector3();
    for(const b of list) {
      const corners=section.offsets!.map(d=>new T.Vector3(...d).applyMatrix3(b.direction));
      for(let i=0;i<b.position.count;++i){
        p.fromArray(b.rest,3*i);
        for(let j=0;j<8;++j)p.addScaledVector(corners[j],b.weights[8*i+j]);
        b.position.setXYZ(i,p.x,p.y,p.z);
      }
      b.position.needsUpdate=true;
    }
  }
  update(components:Cell[]) {
    const active=new Set<number>();
    for(const c of components){
      const part=this.parts[c.id];if(!part)continue;
      active.add(c.id);
      part.visible=!c.detached;
      if(c.detached)continue;
      if(c.offsets)this.distort(c);
      if (c.health<.992) {
        let paints=this.pristine.get(c.id);
        if(!paints) {
          paints=new Map();
          part.traverse(m=>{
            if(!(m instanceof T.Mesh) || !(m.material instanceof T.MeshStandardMaterial) || m.material.transparent)return;
            let copy=paints!.get(m.material);
            if(!copy){copy=m.material.clone();paints!.set(m.material,copy!);}
            m.material=copy;
          });
          this.pristine.set(c.id,paints);
        }
        for (const [original,copy] of paints) {
          const p=copy as T.MeshStandardMaterial;
          p.color.copy((original as T.MeshStandardMaterial).color).multiplyScalar(.17+.83*c.health);
          p.emissive.setRGB(.42*c.fire,.064*c.fire,.012*c.fire);
        }
      }
    }
    for(const [id,list] of this.bindings) if(!active.has(id)) {
      for(const b of list){b.position.copyArray(b.rest);b.position.needsUpdate=true;}
      this.last.delete(id);
      this.bindings.delete(id);
    }
    for(const [i,paints] of this.pristine) if(!active.has(i)){
      for (const [k,p] of paints) {
        (p as T.MeshStandardMaterial).copy(k as T.MeshStandardMaterial);
      }
    }
  }
}
