// SPDX-License-Identifier: GPL-3.0-or-later
// Shoulder straps and lap belt of the transport and bomber crews. Every point
// is found on the body that is really there, so the webbing follows when a
// seat or a torso moves.
import * as T from "three";
import {box,group,lerp,line,type Paint,type V} from "./geometry";

/** `torso` is the trunk and `body` whatever else the webbing may lie on, such
 * as thighs. All of them are already in `person`. `back` is the front face of
 * the backrest, `pan` the top of the cushion, in the frame of `person`. */
export function harness(person:T.Group,torso:T.Mesh,body:T.Mesh[],paint:{webbing:Paint;metal:Paint},
                        at:{back:number;pan:number;half?:number}):T.Group{
  person.updateWorldMatrix(true,true);
  const belts=group(person,"harness"),r=at.half??.013,inverse=person.matrixWorld.clone().invert();
  const size=new T.Box3();
  torso.geometry.computeBoundingBox();
  size.copy(torso.geometry.boundingBox!).applyMatrix4(torso.matrixWorld.clone().premultiply(inverse));
  const c=size.getCenter(new T.Vector3()),h=size.getSize(new T.Vector3()).multiplyScalar(.5);
  const ray=new T.Raycaster();
  // The outermost surface seen from `way`, looking at `to`.
  const touch=(to:V,way:V,on:T.Mesh[]):V|undefined=>{
    const out=new T.Vector3(...way).normalize(),from=new T.Vector3(...to).addScaledVector(out,1);
    ray.set(from.applyMatrix4(person.matrixWorld),out.clone().negate().transformDirection(person.matrixWorld));
    const hit=ray.intersectObjects(on,false)[0];
    if(!hit)return undefined;
    const p=hit.point.clone().applyMatrix4(inverse).addScaledVector(out,r*.5);
    return [p.x,p.y,p.z];
  };
  // The buckle lies over the thighs, or low on the trunk where there are none.
  let low=Math.max(at.pan+.05,c.y-.62*h.y);
  for(const m of body){
    m.geometry.computeBoundingBox();
    const top=m.geometry.boundingBox!.clone().applyMatrix4(m.matrixWorld.clone().premultiply(inverse)).max.y;
    low=Math.max(low,top-.004);
  }
  const buckle=touch([0,low,c.z],[0,0,-1],[torso])!;
  if(!buckle)throw Error("harness: the buckle misses the trunk");
  for(const s of [-1,1]){
    // From the slot in the backrest over the shoulder and down to the buckle.
    const shoulder:V[]=[];
    for(const a of [112,96,80,64,48,32,16,0,-16]){
      const t=(112-a)/128,x=s*h.x*(.5-.3*t**1.5),q=a*Math.PI/180;
      const p=touch([x,c.y,c.z],[0,Math.sin(q),-Math.cos(q)],[torso]);
      if(p&&p[2]<at.back-r&&p[1]>buckle[1]+.02)shoulder.push(p);
    }
    line(belts,paint.webbing,[[shoulder[0][0],shoulder[0][1],at.back+.02],...shoulder,[s*.02,buckle[1]+.012,buckle[2]]],r,28,4);
    // In the crease between trunk and thigh, seen from above and ahead,
    // then over the hip to the side of the seat pan.
    const lap:V[]=[[s*.02,buckle[1],buckle[2]]];
    for(const a of [18,36,54,72,90]){
      const q=a*Math.PI/180,level=lerp(low,Math.min(low,at.pan+.1),a/90);
      const p=touch([s*.1*Math.sin(q),level,c.z],[s*Math.sin(q),.45*Math.cos(q)+.1,-.85*Math.cos(q)],[torso,...body]);
      if(p)lap.push(p);
    }
    const hip=lap.at(-1)!;
    line(belts,paint.webbing,[...lap,[hip[0],at.pan-.02,hip[2]+.02]],r,22,4);
  }
  box(belts,paint.metal,[buckle[0],buckle[1],buckle[2]-r*.4],[.058,.05,.02],.006);
  return belts;
}
