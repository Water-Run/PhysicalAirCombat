// SPDX-License-Identifier: GPL-3.0-or-later
// Body references and rates are compiled from the same J-10A gear file as
// GearPose. The nose pair rotates about one axle; steering precedes spin.
import * as T from "three";
import {box,disc,group,mesh,quad,ring,rod,line,deg,tau,clamp,smooth,type V,type Face} from "./geometry";
import {contourPanel} from "./bays";
import type {Animate} from "./mechanics";
import type {DragonFinish} from "./firebird_finish";
import gear from "../../data/gear/J-10A.json";

type Leg=(typeof gear.legs)[number];
type Skin=(x:number,z:number)=>number;
export const wheelSlot=(z:number)=>1.059+(z+.762)/1.084;
// Six millimetres of skin clearance normal to the swept leading cut.
const slotFront=(x:number)=>(Math.abs(x)-1.059)*1.084-.753;

export function dragonSill(parent:T.Group,p:DragonFinish,side:number,skin:Skin){
  // Recessed stops around the cutout carry the closed door. Follow the
  // kink in the forward edge and the rising skin at the wing shoulder.
  const rim=group(parent,"bay door seat");
  const point=(x:number,z:number):V=>[side*x,skin(x,z)+.025,z];
  const face=(points:Face)=>quad(rim,p.frame,side>0?[points[3],points[2],points[1],points[0]]:points);
  for(const z of [(x:number)=>Math.max(-.659,slotFront(x)-.005),()=>1.016]){
    for(let j=0;j<114;j++){
      const a=.021+j*.0146,b=a+.0146;
      const pad=z(a)>.8?.064:.026;
      face([point(a,z(a)-.022),point(a,z(a)+pad),point(b,z(b)+pad),point(b,z(b)-.022)]);
    }
  }
  for(const [a,b,start] of [[.017,.043,-.67],[1.649,1.771,-.142]]){
    const step=(1.03-start)/36;
    for(let i=0;i<36;i++){
      const z=start+i*step;
      face([point(a,z),point(a,z+step),point(b,z+step),point(b,z)]);
    }
  }
}

export function noseSill(parent:T.Group,p:DragonFinish,skin:Skin){
  const rim=group(parent,"forward door seat");
  const seat=(x:number,z:number)=>skin(x,z)+.026;
  for(const [lo,hi,z0,z1] of [[-.262,-.215,-4.157,-2.485],[.229,.262,-4.157,-2.485],
                            [-.262,.262,-4.164,-4.132],[-.262,.262,-2.514,-2.483]]){
    contourPanel(rim,p.frame,p.wall,[0,0,0],lo,hi,z0,z1,seat,.004,hi-lo>.1?36:3,z1-z0>.1?32:3);
  }
}

function tyre(parent:T.Group,finish:DragonFinish,t:Leg["wheel"],offset:number){
  const hub=group(parent,"hub",[offset,0,0]);
  const r=t.radius,b=t.width;
  const profile=[[-.5,.602],[-.52,.735],[-.492,.825],[-.41,.936],[-.31,.985],[-.231,.998],
    [-.186,.979],[-.157,.999],[-.044,1.],[-.018,.983],[.018,.983],[.044,1.],[.157,.999],
    [.186,.979],[.231,.998],[.31,.985],[.41,.936],[.492,.825],[.52,.735],[.50,.602]];
  const casing=new T.LatheGeometry(profile.map(([x,y])=>new T.Vector2(y*r,x*b)),56);
  casing.rotateZ(-Math.PI/2);
  mesh(hub,casing,finish.tire);
  rod(hub,finish.hub,[-b*.485,0,0],[b*.485,0,0],.647*r,.647*r,36);
  for(const side of [-1,1]){
    const free=b*.511*side;
    ring(hub,finish.chrome,[free,0,0],r*.57,b*.032,40).rotation.y=Math.PI/2;
    ring(hub,finish.steel,[free,0,0],r*.502,b*.028,36).rotation.y=Math.PI/2;
    rod(hub,finish.hub,[free,0,0],[free*1.147,0,0],r*.309,r*.216,24);
    rod(hub,finish.dark,[free*1.146,0,0],[free*1.21,0,0],r*.133,r*.136,18);
    for(let j=0;j<12;j++){
      const a=tau*j/12;
      const x=r*.419*Math.sin(a),z=r*.419*Math.cos(a);
      rod(hub,finish.dark,[free*.942,x,z],[free*1.025,x,z],r*.047,r*.058,8);
      rod(hub,finish.chrome,[free*1.03,x*.654,z*.654],[free*1.12,x*.654,z*.654],.007,.007,6);
    }
  }
}

export function dragonGear(parent:T.Group,p:DragonFinish,index:number,skin:Skin):Animate {
  const leg=gear.legs[index],nose=!index,side=index===1?-1:1;
  const pivot=leg.pivot as V;
  const sway=group(parent,"gear swing",pivot);
  const cx=leg.axle[0]-pivot[0],l=pivot[1]-leg.axle[1],cz=leg.axle[2]-pivot[2];
  const slider=group(sway,"oleo",[cx,-l,cz]);
  slider.userData.extension=l;
  const axle=group(slider,"wheel");
  const w=leg.wheel;
  for(const x of (w.count>1?[-w.spacing*.5,w.spacing*.5]:[0]))tyre(axle,p,w,x);
  const r=nose?.047:.052;
  const fork=nose?0:-side*(w.width*.5+.057);
  // The static shell must clear the tread at full measured landing
  // compression, and the folded wheel. The rest belongs to the sliding tube,
  // so the shell is sized by the length of the leg when drawn up.
  const socket=(nose?.499:.343)*(l-leg.retract.shorten_m)/l;
  const axis:V=[cx,-l*socket,cz];
  rod(sway,p.strut,[0,0,0],axis,r*1.32,r,18);
  rod(sway,p.strut,axis,[cx,-l*(socket+.092),cz],r*1.01,r*1.104,18);
  rod(sway,p.steel,[cx,-l*(socket+.081),cz],[cx,-l*(socket+.112),cz],r*1.177,r*1.164,16);
  // The trunnion is fixed to the spar. A fore/aft bar rotating with the
  // oleo would project through the closed main panel at full pitch.
  const support=group(parent,"trunnion mount",pivot);
  rod(support,p.dark,[-.089,0,0],[.089,0,0],r*.835,r*.835,18);
  // A short trailing stay and the two outer trunnion shoes are attached
  // to the fixed tube. The polished piston belongs to the sliding fork.
  rod(sway,p.steel,[0,.01,.019],[axis[0],axis[1]+.055,cz+.021],r*.456,r*.388,12);
  rod(sway,p.chrome,[0,.01,-.071],[axis[0],axis[1]+.078,cz-.029],r*.338,r*.293,12);
  const crown=nose?.217:w.radius+.094;
  rod(slider,p.chrome,[0,crown,0],[0,l*(1.-socket-.01),0],r*.734,r*.734,18);
  rod(slider,p.strut,[fork,0,0],[fork,crown,0],r*.786,r*.886,18);
  rod(slider,p.steel,[nose?-.133:fork,0,0],[nose?.133:0,0,0],r*.79,r*.81,16);
  rod(slider,p.dark,[0,crown-.012,0],[0,crown+.031,0],r*.972,r*.972,18);
  if(!nose){
    rod(slider,p.strut,[fork,crown,0],[0,crown,0],r*.88,r*.98,16);
    const caliper=group(slider,"disc brake",[fork,0.,0.]);
    // Stops short of the rim ring, which closes in on it as the tyre flattens.
    rod(caliper,p.steel,[0,0,0],[side*.046,0,0],w.radius*.346,w.radius*.405,28);
    for(const t of [-1,1]){
      const a:V=[0,.206,0],b:V=[0,.052,.091*t];
      rod(caliper,p.strut,a,b,.023,.034,12);
      rod(caliper,p.dark,b,[0,0,0],.031,.036,10);
    }
    line(slider,p.black,[[fork-side*.043,.241,-.009],[fork-side*.053,.153,-.074],
      [fork-side*.035,.035,-.132],[fork,.029,-.114]],.009,7);
  }else{
    box(slider,p.strut,[0,.126,.011],[.089,.197,.083],.013);
    rod(slider,p.hub,[0,.057,-.024],[0,.221,.031],.032,.037,10);
    const bracket=group(sway,"nose lamp frame",[0,-.531,-.073]);
    rod(bracket,p.frame,[0,0,.071],[0,0,-.032],.053,.069,28);
    const lens=group(bracket,"runway lens",[0,0,-.036]);
    disc(lens,p.white,[0,0,0],.052,28).rotation.y=Math.PI;
    ring(bracket,p.steel,[0,0,-.033],.06,.005,28);
  }
  // Both panels follow the actual ventral section, including the curved
  // shoulder of the forward-retracting main wheels.
  const plate=(label:string,h:number,z:number,span:number,depth:number)=>{
    const pin:V=[h,skin(h,z),z];
    const bay=group(parent,label,pin);
    bay.userData.side=side;
    const x=h+span;
    contourPanel(bay,p.door,p.wall,pin,h,x,z-depth*.5,z+depth*.5,skin,.014,42,36,nose?undefined:slotFront);
    if(!nose&&label=="hinged door"){
      // The outer leaf opens more slowly at the meeting edge. Its recessed
      // lip covers the gap at full closure and clears the faster inner leaf.
      contourPanel(bay,p.wall,p.wall,pin,x,x-side*.024,z-depth*.5+.006,z+depth*.5-.006,
        (wx,wz)=>skin(wx,wz)+.021,.002,4,36);
    }
    for(const v of [-.32,.32]){
      const dz=nose?depth*v:depth*(v*.52+.128);
      const off=.028*Math.sign(span);
      const y=skin(h+off,z+dz)-pin[1]+.011;
      rod(bay,p.steel,[off,y,dz-.046],[off,y,dz+.046],.009,.009,8);
    }
    return bay;
  };
  const d=leg.door;
  const door=plate("hinged door",d.hinge[0],d.hinge[2],-Math.sign(d.angle_deg)*d.width,d.length);
  const leaves=leg.leaves.map(t=>plate(t.label,t.hinge[0],t.hinge[2],side*t.width,t.length));
  const travel=leg.retract;
  return s=>{
    const f=1.-smooth((s.gear-.105)/.796);
    const open=smooth(s.gear/.104);
    sway.rotation.set(f*travel.pitch_deg*deg,0,(f*travel.roll_deg+Math.sin(Math.PI*f)*travel.roll_sine_deg)*deg);
    slider.position.y=-l+clamp(s.compression[index]+travel.shorten_m*smooth((f-.055)/.82),0,l*.54);
    slider.rotation.y=nose?-(s.noseSteer??s.steer*.52*(1.-f)):travel.swivel_deg*deg*smooth((f-.08)/.74);
    axle.rotation.x=-s.wheel[index];
    door.rotation.z=d.angle_deg*deg*open;
    leaves.forEach((node,j)=>node.rotation.z=-side*leg.leaves[j].angle_deg*deg*open*smooth((1.-s.gear)/.143));
  };
}
