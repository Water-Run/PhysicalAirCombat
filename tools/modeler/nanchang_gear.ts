// SPDX-License-Identifier: GPL-3.0-or-later
// Fitted trunnion and fork geometry for the Nanchang prototype.
// Hinge, stroke and tyre centres come from the same SI data as the
// contact solver. The hydraulic details are indicative.
import * as T from "three";
import {box,bulb,clamp,disc,group,line,ring,rod,smooth,type V} from "./geometry";
import {bayBearings,noseAxis,contourPanel} from "./bays";
import {wheel,type Animate} from "./mechanics";
import type {Paints} from "./livery";
import truck from "../../data/gear/J-12.json";

export function prototypeLeg(parent:T.Group,p:Paints<"J-12">,i:number,
                             lower:(x:number,z:number)=>number):Animate{
  const leg=truck.legs[i],nose=i===0,side=i===1?-1:1;
  const pivot=leg.pivot as V,[wx,wy,wz]=leg.axle;
  const [cx,l,cz]=[wx-pivot[0],pivot[1]-wy,wz-pivot[2]];
  const {radius:r,width:t}=leg.wheel;
  const moving=group(parent,"gear swing",pivot);
  const slider=group(moving,"oleo",[cx,-l,cz]);
  slider.userData.extension=l;
  const axle=group(slider,"wheel");
  wheel(axle,p,r,t,0);
  // The trunnion yoke places the shock slider over the axle. Do not
  // extend a centre rod through the tyres. The nose fork straddles
  // the wheel, the main leg carries a stub axle on its inboard side.
  const knuckle=nose?.037:.029;
  const pin=nose?.113:.067;
  // Nose bearing is transverse, mains swing about longitudinal pins.
  const trunnion=(span:number):V=>nose?[span,0,0]:[0,0,span];
  rod(moving,p.strut,trunnion(-pin),trunnion(pin),knuckle,knuckle,18);
  for(const end of [-1,1]){
    rod(moving,p.darkMetal,trunnion(end*pin*.78),trunnion(end*pin*.95),knuckle*1.07,knuckle*1.07,20);
    rod(moving,p.chrome,trunnion(end*pin*.98),trunnion(end*pin*1.041),knuckle*.69,knuckle*.69,14);
  }
  const base=nose?.235:.104;
  // Leave room for the tyre and lower collar at the measured maximum
  // compression. A longer polished rod retains engagement at full droop.
  // The lower lip still holds 60 mm of the piston with no load on the wheel.
  const strokeEnd=nose?.44:.33;
  const fat=nose?.035:.032;
  const strut=(y:number,d=0.):V=>[cx,-y,cz+d];
  const fork=(y:number,z=0.):V=>[0,y,z];
  rod(moving,p.strut,[0,0,0],strut(base),knuckle,fat*1.15,20);
  rod(moving,p.strut,strut(base*.96),strut(strokeEnd),fat,fat,24);
  for(const y of [base,strokeEnd-.039,strokeEnd-.012]){
    rod(moving,p.darkMetal,strut(y-.007),strut(y+.007),fat*1.13,fat*1.13,20);
  }
  if(nose){
    for(const j of [-1,1]){
      const dx=.063*j;
      rod(moving,p.strut,[dx,.001,.01],[dx,-.203,.216],.016,.013);
      rod(moving,p.strut,[dx,-.203,.216],strut(.247),.018,.016);
      rod(moving,p.steel,[dx,-.11,.121],[.035*j,-.246,.247],.009,.014);
    }
    const cup=group(moving,"landing fixture",[.091,-.169,.124]);
    rod(cup,p.frame,[0,0,.04],[0,0,-.045],.044,.053,26);
    ring(cup,p.steel,[0,0,-.046],.05,.004,28);
    disc(cup,p.chrome,[0,0,-.046],.043,26).rotation.y=Math.PI;
    bulb(cup,p.glass,[0,0,-.047],[.041,.041,.011],18);
    const lamp=group(cup,"runway lens",[0,0,-.059]);
    disc(lamp,p.light,[0,0,0],.035,24).rotation.y=Math.PI;
    lamp.visible=false;
  }else{
    const boss:V=[cx,-.177,.046];
    rod(moving,p.steel,boss,[.01*side,-.037,.192],.016,.021);
    rod(moving,p.strut,[.01*side,-.037,.192],[0,0,.015],.019,.019);
    rod(moving,p.chrome,[cx,-.136,.082],boss,.012,.012);
  }
  const bridge=r+.052;
  // Telescopic travel and steering are inherited by the lower fork.
  rod(slider,p.chrome,fork(bridge+.01),fork(nose?.634:.683),.022,.022,20);
  rod(slider,p.strut,fork(bridge-.018),fork(bridge+.023),.036,.031,18);
  const sides=nose?[-1,1]:[-side];
  for(const sign of sides){
    const off=sign*(.5*t+(nose?.027:.042));
    const at=(y:number,z:number):V=>[off,y,z];
    rod(slider,p.strut,fork(bridge),at(bridge-.012,.009),.025,.021);
    rod(slider,p.strut,at(bridge-.012,.009),at(.081,.017),.023,.017,15);
    rod(slider,p.frame,at(.086,.018),at(.002,0),.017,.018,15);
    // Only the bearing touches the hub. The sidewall rotates freely.
    rod(slider,p.steel,[sign*t*.51,0,0],[off+sign*.012,0,0],r*.121,r*.109,20);
    rod(slider,p.chrome,[off+sign*.012,0,0],[off+sign*.017,0,0],.014,.014,14);
    line(slider,p.black,[[sign*.027,bridge+.012,.0],at(bridge-.021,.03),at(.091,.038),at(.009,.023)],.005,6,3);
  }
  const pipe=(y:number,d:number):V=>[cx+side*.028,-y,cz+d];
  line(moving,p.darkMetal,[pipe(base,.025),pipe(base+.036,.047),pipe(strokeEnd-.06,.041),pipe(strokeEnd,.02)],.0046,7,3);
  const hinge=leg.door;
  // A straight hinge must clear the deepest skin station over its
  // entire length. A centre sample alone sweeps the ends into the hull.
  const tangent=(x:number,z:number,len:number)=>Math.min(...Array.from(
    {length:73},(_,j)=>lower(x,z+len*(j/72-.5))))-.014;
  const [x,,z]=hinge.hinge,len=hinge.length;
  const doorPin=nose?noseAxis(x,z,len,lower):{y:tangent(x,z,len),slope:0};
  const h=doorPin.y-(nose?.003:0);
  const door=group(parent,"hinged door",[x,h,z]);
  const finish=p.covers[nose?0:1],far=x+(nose?1:-side)*hinge.width;
  const dir=nose?1:-side;
  contourPanel(door,finish,p.strut,[x,h,z],x+dir*.008,far-dir*(nose?.0055:.009),z-len*.5+(nose?.004:.009),z+len*.5-(nose?.004:.009),lower,.009,34,72);
  bayBearings(parent,door,p.belly,p.strut,lower,len,dir,doorPin.slope,nose?[.115,.51,.9]:[.18,.78],nose?.0033:.008);
  if(!nose)door.userData.motion={closed_y:h,door_axis:[0,0,1],
    unseat_m:0.,open_rad:Math.abs(hinge.angle_deg)*Math.PI/180};
  const leaves:T.Group[]=[];
  for(const entry of leg.leaves){
    const [u,,v]=entry.hinge,hy=tangent(u,v,entry.length);
    const leaf=group(parent,entry.label,[u,hy,v]);
    leaves.push(leaf);
    leaf.userData.motion={closed_y:hy,door_axis:[0,0,1],spans_root:true,
      unseat_m:.036,open_rad:Math.abs(entry.angle_deg)*Math.PI/180};
    // The return on the inboard leaf covers the wheel shoulder when
    // closed. Leave a working gap to the outboard leaf through reversal.
    contourPanel(leaf,finish,p.strut,[u,hy,v],u+side*.004,u+side*(entry.width-.0015),
      v-.5*entry.length+.01,v+.5*entry.length-.01,lower,.009,48,49);
  }
  const fix=group(parent,"trunnion support",pivot);
  fix.userData.internals=true;
  for(const j of [-1,1]){
    const end=trunnion(j*(pin+.017));
    end[1]+=.029;
    box(fix,p.frame,end,nose?[.024,.082,.1]:[.072,.079,.024],.005);
  }
  return state=>{
    const f=1-smooth((state.gear-.105)/.796);
    moving.rotation.x=T.MathUtils.degToRad(leg.retract.pitch_deg*f);
    moving.rotation.z=T.MathUtils.degToRad(leg.retract.roll_deg*f+leg.retract.roll_sine_deg*Math.sin(f*Math.PI));
    slider.position.y=-l+clamp(state.compression[i]+leg.retract.shorten_m*smooth((f-.055)/.82),0,l*.54);
    slider.rotation.y=nose?-(state.noseSteer??state.steer*.52*(1-f)):0;
    axle.rotation.x=-state.wheel[i];
    const open=smooth(state.gear/.104);
    door.setRotationFromAxisAngle(new T.Vector3(0,doorPin.slope,1).normalize(),T.MathUtils.degToRad(hinge.angle_deg*open));
    const delay=leg.retract.leaf_start??0;
    const inner=smooth((state.gear-delay)/(.104-delay))*smooth((1-state.gear)/.143);
    leaves.forEach((leaf,k)=>{
      leaf.position.y=leaf.userData.motion.closed_y-.036*Math.min(1,inner/.14);
      leaf.rotation.z=-side*T.MathUtils.degToRad(leg.leaves[k].angle_deg)*Math.max(0,(inner-.14)/.86);
    });
  };
}
