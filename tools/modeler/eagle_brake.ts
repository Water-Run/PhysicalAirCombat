// SPDX-License-Identifier: GPL-3.0-or-later
// Original mesh. Reference photographs and approximations in docs/geometry.md.
import * as T from "three";
import {box,bulb,clamp,color,group,lerp,line,mesh,rod,surface,vec,type V,type Paint} from "./geometry";
import {openWell} from "./bays";
import type {Paints} from "./livery";
import shape from "../../data/shells/F-15C.json";
import type {Animate} from "./mechanics";

// Local X runs across the brake. The x-axis through the knuckles is the
// real pivot, rather than the centre of the chord or of the actuator.
export function eagleBrake(root:T.Group,body:T.Mesh,p:Paints<"F-15C">,uvRange:[number,number]):Animate {
  const {hinge,length,travel:stroke,fall,sag}=shape.dorsal;
  const pivot=hinge as V;
  const panel=group(root,"dorsal brake",pivot);
  panel.userData.side=1;
  panel.userData.extension=stroke;
  const seat=group(root,"brake saddle",pivot);
  const liner=color("#85929d",.58,.29), rib=color("#a3afba",.49,.34);
  const gauge=color("#475360",.53,.38);
  const crown=(x:number,z:number)=>{
    const t=z/length;
    return .052-fall*t-sag*Math.sin(Math.PI*t)-(.445-.096*t)*x*x;
  };
  const width=(z:number)=>{
    const t=clamp(z/length);
    const corner=(d:number,r:number)=>r-Math.sqrt(Math.max(0,r*r-Math.max(0,r-d)**2));
    return .58+.066*Math.sin(Math.PI*t)-.029*t-corner(z,.113)-corner(length-z,.129);
  };
  const outer=(u:number,z:number):V=>{
    const x=u*width(z);
    return [x,crown(x,z),z];
  };
  const inner=(u:number,z:number):V=>{
    const [x,y]=outer(u,z);
    const bevel=clamp((length-z)/.115)*clamp((1.-Math.abs(u))/.14);
    return [x,y-.021-.041*bevel,z];
  };
  // A regular surface grid gives the plate a continuous normal across its
  // crown but keeps the rolled perimeter and return flanges sharp.
  function patch(parent:T.Object3D,coat:Paint,cols:number,rows:number,at:(u:number,v:number)=>V,reverse=false){
    const pos:number[]=[],uv:number[]=[],idx:number[]=[];
    for(let j=0;j<=rows;++j)for(let i=0;i<=cols;++i){
      const q=at(i/cols,j/rows);
      pos.push(...q);
      uv.push((q[2]+pivot[2]-uvRange[0])/(uvRange[1]-uvRange[0]),.5-q[0]*.197);
      const k=j*(cols+1)+i,a=k-cols-2;
      if(i&&j)idx.push(...(reverse?[a,a+1,k,a,k,k-1]:[a,k-1,k,a,k,a+1]));
    }
    return mesh(parent,surface(pos,uv,idx),coat);
  }
  const distance=(v:number)=>length*(.5-.5*Math.cos(v*Math.PI));
  patch(panel,p.body,36,46,(u,v)=>outer(2*u-1,distance(v)));
  patch(panel,liner,36,46,(u,v)=>inner(2*u-1,distance(v)),true);
  const depth=(u:number,z:number,t:number):V=>[u*width(z),lerp(outer(u,z)[1],inner(u,z)[1],t),z];
  for(const s of [-1,1]){
    patch(panel,p.steel,1,46,(u,v)=>depth(s,distance(v),u),s<0);
    patch(panel,rib,36,1,(u,v)=>depth(2*u-1,s<0?0:length,v),s<0);
  }

  // Recess the centre of the original loft. The saddle is continuous
  // across the spine except for the piston slot, which has walls and a floor.
  openWell(body,[[-.563,pivot[1]-.662,pivot[2]],[.563,pivot[1]+.258,pivot[2]+length]]);
  const bed=(x:number,z:number):V=>[x,crown(x,z)-.143,z];
  // The floor stops just behind the side walls. A wider one came out
  // through the shoulder where that sweeps down in front.
  const deck=patch(seat,p.plain,32,46,(u,v)=>bed((u*2-1)*(width(v*length)+.02),v*length));
  openWell(deck,[[-.123,-.72,.54],[.123,.02,2.346]]);
  for(const s of [-1,1]){
    // Sweep the shoulder forward into the narrowing turtledeck. The
    // pressure shell at the front of the recess is much narrower than
    // the brake. A flat end wall here left two open triangular corners.
    const shoulder=(u:number,v:number):V=>{
      const t=v*v*(3-2*v),x=s*(width(0)+.011+u*(.866-width(0)));
      const y=crown(x,0)-.03-.236*u;
      return [x*(1-.45*t),lerp(y,-.55-.15*u,t),-.48*v];
    };
    patch(seat,p.body,10,18,shoulder,s>0);
    // The front wall ends on the inner edge of the shoulder. A flat wall
    // of full width came out through it at the corner of the recess.
    patch(seat,p.body,18,18,(u,v)=>{
      const [x,y,z]=shoulder(0,v),mid=crown(0,0)-.03-.295*v;
      return [x*u,lerp(mid,y,u*u),lerp(-.15*v,z,u*u)];
    },s>0);
    patch(seat,p.body,10,46,(u,v)=>{
      const z=distance(v),x=s*(width(z)+.011+u*(.866-.071*v-width(z)));
      return [x,crown(x,z)-.03-.236*u,z];
    },s<0);
    patch(seat,liner,1,46,(u,v)=>{
      const z=distance(v),x=s*(width(z)+.011);
      return [x,crown(x,z)-.028-.16*u,z];
    },s>0);
    patch(seat,gauge,1,12,(u,v)=>{
      const z=.54+1.806*v,x=s*.123;
      return [x,lerp(bed(x,z)[1],-.701,u),z];
    },s<0);
    const seal=Array.from({length:47},(_,i):V=>{
      const z=distance(i/46),x=s*(width(z)+.006);
      return [x,crown(x,z)-.029,z];
    });
    line(seat,p.darkMetal,seal,.006,7,1);
    for(const z of [.215,.64,1.255,1.912,2.295]){
      const x=s*.422;
      const at=bed(x,z);
      rod(seat,p.steel,at,[x,at[1]+.015,z],.035,.031,16);
    }
    patch(seat,p.body,18,5,(u,v)=>{
      const x=s*(.86*u),y=crown(x,length);
      const edge=clamp((Math.abs(x)-width(length)+.05)/.27);
      return [x,y-.036-.295*v-.23*edge,length+v*.15];
    },s>0);
  }
  box(seat,p.cavity,[0,-.711,1.443],[.248,.021,1.822]);
  // End walls of the actuator trough.
  for(const [z,back] of [[.54,true],[2.346,false]] as const)
    patch(seat,gauge,8,1,(u,v)=>{
      const x=.123*(2*u-1);
      return [x,lerp(bed(x,z)[1],-.701,v),z];
    },back);
  // Hat-section stringers and transverse webs share the inner contour.
  // No painted-on depth or copy of the outer face.
  function web(n:number,curve:(t:number)=>V,height:number,half:number){
    for(const s of [-1,1]){
      patch(panel,rib,1,n,(u,v)=>{
        const [x,y,z]=curve(v),d=vec(curve(clamp(v+.002))).sub(vec(curve(clamp(v-.002)))).normalize();
        return [x+d.z*s*half,y+.002-u*height,z-d.x*s*half];
      },s<0);
    }
    patch(panel,rib,1,n,(u,v)=>{
      const [x,y,z]=curve(v),d=vec(curve(clamp(v+.002))).sub(vec(curve(clamp(v-.002)))).normalize();
      return [x+d.z*(2*u-1)*half,y-height+.002,z-d.x*(2*u-1)*half];
    },true);
  }
  for(const sign of [-1,1]){
    web(36,t=>inner(sign*.895,.066+t*(length-.127)),.035,.016);
    web(28,t=>inner(sign*(.14+.455*Math.abs(t-.426)),.08+t*(length-.172)),.058,.023);
    for(let j=0;j<18;j++){
      const z=.14+.134*j,x=width(z)*sign*.931;
      const y=crown(x,z);
      rod(panel,gauge,[x,y-.003,z],[x,y+.001,z],.007,.006,8);
    }
  }
  for(const z of [.126,.496,.896,1.283,1.762,2.143,2.456]){
    for(const s of [-1,1])web(13,t=>inner(s*lerp(z<1.33?.164:0.,.9,t),z),.033,.017);
  }
  for(const sign of [-1,1]){
    const x=sign*.348;
    rod(seat,p.steel,[x-.098,0.,0.],[x+.098,0.,0.],.041,.041,20);
    for(const side of [-1,1]){
      box(seat,p.frame,[x+side*.086,-.053,0.],[.036,.13,.1],.014);
    }
    box(panel,rib,[x,-.043,.128],[.115,.061,.26],.015);
  }
  const base:V=[0,-.622,2.129],eye:V=[0,-.251,1.053];
  const barrel=group(seat,"brake cylinder",base);
  const piston=group(seat,"brake piston",eye);
  for(const joint of [barrel,piston])joint.userData.motion={base,eye,stroke};
  for(const side of [-1,1]){
    box(panel,rib,[side*.065,eye[1]+.041,eye[2]],[.032,.157,.143],.015);
    box(seat,p.frame,[side*.085,-.663,base[2]],[.028,.108,.152],.012);
    line(seat,p.darkMetal,[[side*.117,-.522,2.21],[side*.106,-.541,2.16],[side*.097,-.593,2.133],[side*.084,-.625,2.12]],.011);
  }
  rod(panel,p.darkMetal,[-.109,eye[1],eye[2]],[.109,eye[1],eye[2]],.032,.032,20);
  rod(seat,p.steel,[-.107,base[1],base[2]],[.107,base[1],base[2]],.033,.033,20);
  rod(barrel,p.frame,[0,0,0],[0,1.037,0],.074,.063,20);
  for(const y of [.082,.181,.91,1.005])rod(barrel,p.steel,[0,y,0],[0,y+.028,0],.079,.079,20);
  rod(piston,p.strut,[0,-.973,0],[0,0,0],.036,.036,18);
  bulb(piston,p.steel,[0,0,0],[.056,.057,.056],16);
  function align(t:number){
    panel.rotation.x=-stroke*t;
    piston.position.copy(vec(eye).applyQuaternion(panel.quaternion));
    const axis=piston.position.clone().sub(barrel.position).normalize();
    barrel.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),axis);
    piston.quaternion.copy(barrel.quaternion);
  }
  align(0.);
  return state=>align(state.speedBrake);
}
