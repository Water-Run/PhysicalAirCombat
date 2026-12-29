// SPDX-License-Identifier: GPL-3.0-or-later
// Shared tyre profiles and bearing construction. Each liner supplies its
// own reference sections, swept hinge, wheel centres and articulation.
import * as T from "three";
import {clamp,color,foil,group,lerp,mesh,ring,rod,tau,unlit,vec,verticalHinge,type Paint,type Rib,type V} from "./geometry";
import type {Animate} from "./mechanics";

interface WheelRow {radius:number;width:number;spacing:number;count:number;centre_spacing?:number;}
interface Empennage {
  rudder:number[];fin:number[][];tailPin:number[];tailSlope:number;elevatorSweep:number;tailplane:number[][];
}

export class LinerMaterials {
  readonly white=color("#e7e6df",.396,.152);
  readonly light=color("#b9c4c8",.434,.269);
  readonly bare=color("#aaafb1",.375,.62);
  readonly silver=color("#d0d6d4",.337,.599);
  readonly steel=color("#777f83",.381,.664);
  readonly wall=color("#546068",.613,.34);
  readonly cream=color("#c6c3a9",.745,.064);
  readonly gear=color("#b4b4ab",.469,.381);
  readonly alloy=color("#777f82",.391,.76);
  readonly tire=color("#222427",.785,.055);
  readonly piston=color("#d6d7d2",.217,.902);
  readonly rubber=color("#323538",.715,.147);
  readonly seat=color("#597580",.758,.061);
  readonly dark=color("#20272b",.546,.227);
  readonly trim=color("#3e4a51",.467,.593);
  readonly brass=color("#9f825c",.415,.55);
  readonly cavity=color("#1a1c1d",.763,.12);
  readonly glass=new T.MeshStandardMaterial({transparent:true,opacity:.556,color:"#294353",side:T.DoubleSide,
    depthWrite:false,metalness:.21,roughness:.174});
  readonly port=unlit("#ff4425");
  readonly starboard=unlit("#56eb87");
  readonly beacon=unlit("#ff4639");
  readonly lamp=unlit("#fff9e6");
}

export function tyreRow(axle:T.Group,p:LinerMaterials,w:WheelRow){
  const r=w.radius,b=w.width;
  const section=[[-.494,.532],[-.514,.65],[-.496,.789],[-.413,.916],[-.331,.968],[-.268,.986],
    [-.247,.958],[-.226,.989],[-.102,.996],[-.082,.971],[-.066,1.],[.066,1.],[.082,.971],
    [.102,.996],[.226,.989],[.247,.958],[.268,.986],[.331,.968],[.413,.916],
    [.496,.789],[.514,.65],[.494,.532]];
  const tyre=new T.LatheGeometry(section.map(([x,y])=>new T.Vector2(y*r,x*b)),48);
  tyre.rotateZ(-Math.PI*.5);
  const inner=.5*(w.centre_spacing??w.spacing);
  const centres=w.count===4?[-inner-w.spacing,-inner,inner,inner+w.spacing]:w.count===2?[-inner,inner]:[0.];
  for(const x of centres){
    const wheel=group(axle,"hub",[x,0,0]);
    mesh(wheel,tyre,p.tire);
    rod(wheel,p.alloy,[-b*.498,0,0],[b*.498,0,0],r*.564,r*.564,36);
    for(const side of [-1,1]){
      const d=b*.502*side;
      ring(wheel,p.silver,[d,0,0],r*.496,r*.026,36).rotation.y=Math.PI*.5;
      ring(wheel,p.wall,[d,0,0],r*.386,r*.023,36).rotation.y=Math.PI*.5;
      rod(wheel,p.bare,[d*.971,0,0],[d*1.086,0,0],r*.306,r*.266,24);
      rod(wheel,p.trim,[d*1.075,0,0],[d*1.097,0,0],r*.158,r*.13,18);
      for(let j=0;j<12;j++){
        const a=j*tau/12,y=r*.426*Math.cos(a),z=r*.426*Math.sin(a);
        rod(wheel,p.dark,[d*.969,y,z],[d*1.019,y,z],.043*r,.034*r,8);
        rod(wheel,p.piston,[d*1.079,y*.51,z*.51],[d*1.093,y*.51,z*.51],.022*r,.025*r,6);
      }
    }
  }
}


export function fitRudder(fin:T.Group,p:LinerMaterials&{fin:T.Material},shape:Empennage,
                          motions:Animate[],uv:[number,number]){
  const [fraction,lo,hi]=shape.rudder;
  const rudder=verticalHinge(fin,p.fin,p.trim,shape.fin as Rib[],1,fraction,lo,hi,uv);
  const axis=vec(rudder.userData.axis as V).normalize();
  // Round the leading face around its swept shaft. A blunt planar
  // face would drive its corner into the fin during yaw.
  for(const leaf of rudder.children)if(leaf instanceof T.Mesh){
    const pos=leaf.geometry.attributes.position;
    for(let i=0;i<pos.count;i++){
      const x=Math.abs(pos.getX(i)),y=pos.getY(i),z=pos.getZ(i);
      const relief=(1.-2.*y/(hi-lo))*(.019+.218*x);
      const gap=(.013+.486*x)*clamp(1.-(z-y*axis.z/axis.y)/.88);
      pos.setY(i,y+relief);
      pos.setZ(i,z+relief*axis.z/axis.y+gap);
    }
    leaf.geometry.computeVertexNormals();
  }
  motions.push(s=>rudder.setRotationFromAxisAngle(axis,s.yaw*.361));
  // Narrow fixed return flanges behind the rudder end clearances.
  for(const h of [lo,hi]){
    const row=shape.fin.find(r=>r[0]===h)!;
    const skirt=[-.008,.008].map(d=>[h+d,row[1],row[2]-.014,0,row[4]*.53] as Rib);
    foil(fin,p.trim,skirt,1,{vertical:true,front:fraction-.04});
  }
}

export function fitElevators(parts:T.Group[],p:{silver:Paint,bare:Paint,trim:Paint},
                             shape:Pick<Empennage,"tailPin"|"tailSlope"|"elevatorSweep"|"tailplane"> & {trimPivot?:number[]},motions:Animate[],
                             span:number,shaftLength:number,rootClearance=.028){
  for(const [i,side] of [-1,1].entries()){
    const tail=parts[9+i];
    const chordUV=!!shape.trimPivot;
    // The trimmable carrier rotates the hinge line and the elevator with it.
    // The elevator's own axis lives in that carrier, not in world space.
    if(shape.trimPivot){
      tail.userData.motion={...tail.userData.motion,trim_pivot:shape.trimPivot};
      const pivot=new T.Vector3(...shape.trimPivot);
      motions.push(s=>{
        tail.rotation.x=s.tailIncidence??0;
        tail.position.copy(pivot).sub(pivot.clone().applyQuaternion(tail.quaternion));
      });
    }
    const [x,y,z]=shape.tailPin;
    const pin:V=[side*x,y,z],axis=new T.Vector3(1.,side*shape.tailSlope,side*shape.elevatorSweep).normalize();
    const elevator=group(tail,"stabilator",pin);
    elevator.userData.axis=axis.toArray();elevator.userData.side=side;
    const split=.716;
    const stock=shape.tailplane as Rib[];
    const root=stock[1];
    const cap=[...root] as Rib;
    cap[0]-=rootClearance;
    foil(tail,p.silver,[stock[0],cap],side,{uvScale:span,chordUV});
    foil(tail,p.silver,[cap,root],side,{rear:.703,uvScale:span,chordUV});
    for(const moving of [false,true]){
      const pivot:V=moving?pin:[0,0,0];
      const mesh=foil(moving?elevator:tail,moving?p.bare:p.silver,stock.slice(1),side,
        {front:moving?split+.004:0,rear:moving?1.:split-.004,pivot,uvScale:span,chordUV});
      // Use one straight spar through both bearings. Correct a curved
      // constant-chord cut without shifting the leading or trailing edge.
      const pos=mesh.geometry.attributes.position;
      for(let j=0;j<pos.count;j++){
        const radius=Math.abs(pos.getX(j)+pivot[0]);
        let k=1;while(k<shape.tailplane.length-1&&shape.tailplane[k][0]<radius)k++;
        const a=shape.tailplane[k-1],b=shape.tailplane[k],u=(radius-a[0])/(b[0]-a[0]);
        const front=lerp(a[1],b[1],u),rear=lerp(a[2],b[2],u),q=pos.getZ(j)+pivot[2];
        const nominal=lerp(front,rear,split);
        const exact=z+(radius-x)*shape.elevatorSweep;
        const weight=moving?(rear-q)/(rear-nominal):(q-front)/(nominal-front);
        const corrected=q+clamp(weight)*(exact-nominal);
        const dy=pos.getY(j)+pivot[1]-y-(radius-x)*shape.tailSlope;
        const z0=moving?corrected+clamp(weight)*(.009+.481*Math.abs(dy)):corrected;
        pos.setZ(j,z0-pivot[2]);
      }
      mesh.geometry.computeVertexNormals();
    }
    const shaft=group(tail,"elevator journal");
    rod(shaft,p.trim,pin,vec(pin).addScaledVector(axis,side*shaftLength).toArray(),.029,.022,14);
    motions.push(s=>elevator.setRotationFromAxisAngle(axis,s.pitch*(chordUV?-.406:-.338)));
  }
}
