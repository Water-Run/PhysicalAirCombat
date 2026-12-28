// SPDX-License-Identifier: GPL-3.0-or-later
// A single transverse row of tyres turns fore/aft as each main leg
// retracts. The port nose gear folds across the centreline to starboard.
import * as T from "three";
import {box,clamp,deg,disc,group,line,ring,rod,smooth,type V} from "./geometry";
import {contourPanel} from "./bays";
import type {TridentPaint} from "./trident_finish";
import type {Animate} from "./mechanics";
import {tyreRow} from "./liner_parts";
import landing from "../../data/gear/Trident-1E.json";


type Skin=(x:number,z:number)=>number;

export function tridentLeg(parent:T.Group,p:TridentPaint,index:number,skin:Skin):Animate{
  const leg=landing.legs[index],nose=index===0,side=index===1?-1:1;
  const {wheel:w,pivot:pin,axle:down,retract:curve}=leg;
  const delta=down[0]-pin[0],dz=down[2]-pin[2],stroke=pin[1]-down[1];
  const swing=group(parent,"gear swing",pin as V);
  const oleo=group(swing,"oleo",[delta,-stroke,dz]);
  oleo.userData.extension=stroke;
  const axle=group(oleo,"wheel");
  tyreRow(axle,p,w);
  const r=nose?.068:.092;
  const bearing=group(parent,"trunnion mount",pin as V);
  const abutment=nose?.15:.221;
  rod(bearing,p.wall,[0,0,-abutment],[0,0,abutment],r*.95,r*.95,22);
  for(const k of [-1,1]){
    rod(bearing,p.alloy,[0,0,abutment*k],[0,0,(abutment-.046)*k],r*1.133,r*1.133,20);
    const from:V=[0,-.011,abutment*.76*k];
    rod(swing,p.gear,from,[delta,-.564,dz+.074*k],r*.58,r*.46,14);
    rod(swing,p.steel,[delta,-.564,dz+.074*k],[delta,-.771,dz],r*.443,r*.405,12);
  }
  rod(swing,p.gear,[0,0,0],[delta,-.538,dz],r*1.27,r*1.12,22);
  rod(swing,p.gear,[delta,-.46,dz],[delta,-stroke*.552,dz],r*1.112,r,20);
  for(const t of [.305,.39,.537]){
    rod(swing,p.alloy,[delta,-stroke*t,dz],[delta,-stroke*t-.044,dz],r*1.201,r*1.192,20);
  }
  const cap=w.radius+.124;
  rod(oleo,p.piston,[0,cap,0],[0,stroke*.566,0],r*.708,r*.708,20);
  const half=w.count===4?.5*(w.centre_spacing??w.spacing)+w.spacing:w.spacing*.5;
  rod(oleo,p.steel,[-half,0,0],[half,0,0],w.radius*.132,w.radius*.132,18);
  const fork=nose?.059:.081;
  rod(oleo,p.gear,[0,.018,0],[0,cap,0],fork,fork,16);
  rod(oleo,p.trim,[0,cap-.062,0],[0,cap+.044,0],r*.902,r*.879,18);
  for(const sign of [-1,1]){
    rod(oleo,p.gear,[0,cap-.056,0],[0,cap*.511,.137*sign],fork*.699,fork*.603,12);
    rod(oleo,p.alloy,[0,cap*.511,.137*sign],[0,.037,0],fork*.603,fork*.788,12);
  }
  line(swing,p.rubber,[[delta-.061,-.404,dz-.065],[delta-.09,-.648,dz-.083],
    [delta-.091,-.832,dz-.027],[delta-.073,-stroke*.537,dz-.058]],.012,8);
  if(nose){
    const bracket=group(swing,"light bracket",[delta,-.789,dz-.136]);
    // Attach to the outside of the fixed tube. A deeper rear cap
    // would enter the polished moving piston inside that tube.
    rod(bracket,p.wall,[0,0,.074],[0,0,-.052],.068,.081,20);
    const lamp=group(bracket,"runway lens",[0,0,-.056]);
    disc(lamp,p.lamp,[0,0,0],.067,24).rotation.y=Math.PI;
    ring(bracket,p.gear,[0,0,-.051],.075,.008,22);
  }
  const panel=(label:string,hinge:number[],span:number,depth:number,orientation:number)=>{
    const [h,y,z]=hinge;
    const pivot:V=[h,y,z];
    const door=group(parent,label,pivot);
    door.userData.side=orientation;
    contourPanel(door,p.light,p.wall,pivot,h,h+span,z-.5*depth,z+.5*depth,skin,.022,62,24);
    if(label==="hinged door"){
      const end=h+span;
      contourPanel(door,p.trim,p.wall,pivot,end,end+Math.sign(span)*(nose?.057:.156),z-.5*depth+.022,
        z+.5*depth-.022,(x,q)=>skin(x,q)+.039,.006,9,24);
    }
    for(const t of [-.339,.339]){
      const x=.045*Math.sign(span),y=skin(x+h,z+t*depth)-pivot[1]+.023;
      box(door,p.gear,[x,y,t*depth],[.041,.038,.081],.008);
      rod(door,p.alloy,[x,y,t*depth-.062],[x,y,t*depth+.062],.013,.013,9);
      const pts:V[]=[];
      for(let j=2;j<=16;j++){
        const a=span*j/18;
        pts.push([a,skin(a+h,z+t*depth)-pivot[1]+.024,t*depth]);
      }
      line(door,p.gear,pts,.008,6,1);
    }
    return door;
  };
  const d=leg.door,aux=leg.leaves[0];
  const door=panel("hinged door",d.hinge,-Math.sign(d.angle_deg)*d.width,d.length,side);
  const leaf=panel(aux.label,aux.hinge,(nose?-1:side)*aux.width,aux.length,side);
  return s=>{
    const f=1.-smooth((s.gear-.105)/.796),open=smooth(s.gear/.104);
    swing.rotation.set(curve.pitch_deg*deg*f,0,deg*(curve.roll_deg*f+curve.roll_sine_deg*Math.sin(Math.PI*f)));
    const shift=(curve.shorten_m-(curve.extend_m??0))*smooth((f-.055)/.82);
    oleo.position.y=-stroke+clamp(s.compression[index]+shift,Math.min(shift,0),stroke*.54);
    oleo.rotation.y=nose?-(s.noseSteer??s.steer*.52*(1.-f)):curve.swivel_deg*deg*smooth((f-.08)/.74);
    axle.rotation.x=-s.wheel[index];
    door.rotation.z=d.angle_deg*deg*open;
    leaf.rotation.z=(nose?1:-side)*aux.angle_deg*deg*open*smooth((1.-s.gear)/.143);
  };
}
