// SPDX-License-Identifier: GPL-3.0-or-later
// A longitudinal carrier turns over on a separate loading pin. Both
// two-axle and three-axle trucks use the same animation and contact data.
import * as T from "three";
import {contourPanel} from "./bays";
import {box,clamp,deg,disc,group,line,ring,rod,smooth,type V} from "./geometry";
import {tyreRow,type LinerMaterials} from "./liner_parts";
import type {Animate} from "./mechanics";

type Door={hinge:number[];width:number;length:number;angle_deg:number};
export type FoldLeg={
  wheel:{spacing:number;axles:number;axle_spacing:number;radius:number;width:number;count:number};
  bogie?:{pitch_start:number;pitch_end:number;pitch_deg:number;journal_height_m:number};
  pivot:number[];axle:number[];
  retract:{shorten_m:number;pitch_deg:number;leaf_start:number};
  door:Door;leaves:Door[];
};
type Skin=(x:number,z:number)=>number;

function wheelSet(oleo:T.Group,p:LinerMaterials,leg:FoldLeg){
  const w=leg.wheel;
  const seats:T.Group[]=[];
  const middle=.5*(w.axles-1);
  const carrier=leg.bogie?group(oleo,"bogie hinge"):oleo;
  const rise=leg.bogie?.journal_height_m??0.;
  const half=w.spacing*.5;
  for(let j=0;j<w.axles;j++){
    const z=(j-middle)*w.axle_spacing;
    const axle=group(carrier,"wheel",[0,-rise,z]);
    tyreRow(axle,p,w);
    seats.push(axle);
    if(!leg.bogie){
      rod(carrier,p.alloy,[-half,0,0],[half,0,0],.071,.071,16);
      continue;
    }
    // The lateral half-shafts attach to a pair of longitudinal carriers
    // on either side of the oleo. Preserve the central path of the piston.
    for(const sign of [-1,1]){
      const x=sign*.158;
      rod(carrier,p.alloy,[x,-rise,z],[sign*half,-rise,z],.052,.061,20);
      rod(carrier,p.steel,[x,-rise-.01,z-.087],[x,-rise-.01,z+.087],.029,.029,16);
      rod(carrier,p.gear,[x,-rise+.116,z],[x,-rise,z],.027,.031,12);
      rod(carrier,p.trim,[x,-rise+.084,z-.068],[x,-rise+.084,z+.068],.031,.032,10);
    }
  }
  if(leg.bogie){
    rod(oleo,p.gear,[-.174,0,0],[.174,0,0],.092,.092,22);
    for(const sign of [-1,1]){
      const x=sign*.158,length=middle*w.axle_spacing;
      const truss=group(carrier,"balance beam",[x,-rise,0]);
      box(truss,p.gear,[0,.067,0],[.058,.118,length*2+.086],.014);
      for(const direction of [-1,1]){
        rod(truss,p.gear,[0,.054,direction*length],[0,rise,0],.027,.035,12);
        rod(truss,p.steel,[0,.069,direction*length*.56],[0,rise-.065,direction*.115],.024,.032,12);
        rod(truss,p.alloy,[0,.079,direction*length*.29],[0,rise-.04,0],.034,.041,10);
      }
      if(w.axles===3){
        // The vertical web must clear the centre wheel's brake disc.
        box(truss,p.gear,[0,.5*(rise+.04),0],[.061,rise-.036,.123],.012);
      }else{
        // There is no centre axle on the four-wheel truck. Use two webs
        // either side of an open inspection slot at the journal.
        for(const z of [-.073,.073])
          box(truss,p.gear,[0,.5*(rise+.04),z],[.059,rise-.036,.045],.008);
      }
      ring(truss,p.piston,[sign*.023,rise,0],.073,.008,20).rotation.y=Math.PI/2;
      const slack=w.axles===3?1.:.58;
      line(truss,p.rubber,[[sign*.019,.153,-length],[sign*.021,.1,-.438*slack],[sign*.019,.114,.024],
        [sign*.023,.108,.657*slack],[sign*.018,.136,length]],.008,7,1);
    }
  }else{
    rod(oleo,p.gear,[0,0,0],[0,.556,0],.092,.076,18);
    for(const sign of [-1,1]){
      rod(oleo,p.steel,[sign*.067,.285,-.045],[sign*.067,.081,.045],.027,.038,12);
    }
  }
  return {carrier,seats};
}

export function foldingLeg(parent:T.Group,p:LinerMaterials,leg:FoldLeg,index:number,skin:Skin,
                           finish:(leaf:number,side:number)=>T.Material,torqueLinks=false):Animate{
  const nose=index===0;
  const {wheel:w,pivot,axle,retract:t,bogie}=leg;
  const swing=group(parent,"gear swing",pivot as V);
  const delta=axle[2]+w.axle_spacing*(w.axles-1)*.5-pivot[2];
  const length=pivot[1]-axle[1]-(bogie?.journal_height_m??0.);
  const oleo=group(swing,"oleo",[0,-length,delta]);
  oleo.userData.extension=length;
  const {carrier,seats}=wheelSet(oleo,p,leg);
  const mount=group(parent,"trunnion mount",pivot as V);
  const radius=nose?.079:.102;
  const bridge=nose?.286:.417;
  rod(mount,p.wall,[-bridge,0,0],[bridge,0,0],radius,radius,22);
  const k=nose?.563:.462;
  const chest:V=[0,-length*k,delta];
  rod(swing,p.gear,[0,0,0],chest,radius*1.248,radius*1.121,24);
  rod(swing,p.gear,chest,[0,-length*(k+.126),delta],radius*1.12,radius,20);
  for(const h of [k,k+.107])rod(swing,p.steel,[0,-length*h,delta],[0,-length*h-.046,delta],
      radius*1.217,radius*1.217,20);
  for(const side of [-1,1]){
    rod(mount,p.alloy,[side*(bridge-.044),0,0],[side*bridge,0,0],radius*1.26,radius*1.26,20);
    rod(swing,p.gear,[side*(bridge-.073),0,0],[side*.078,-length*k*.739,delta*.817],.061,.047,14);
    rod(swing,p.steel,[side*.078,-length*k*.739,delta*.817],chest,.047,.048,14);
    line(swing,p.rubber,[[side*.153,-.182,-.068],[side*.106,-.627,delta*.52],
      [side*.119,-.994,delta],[side*radius,-length*(k+.102),delta-.052]],.013,6,1);
  }
  const crown=nose?.53:.085;
  rod(oleo,p.piston,[0,crown,0],[0,length*(1.-k-.021),0],radius*.731,radius*.731,18);
  rod(oleo,p.trim,[0,crown-.046,0],[0,crown+.063,0],radius*.949,radius*.967,20);
  const scissors:((stroke:number)=>void)[]=[];
  if(torqueLinks&&!nose){
    // Opposing torque links meet on a single pin. Both lengths are
    // constant, only the measured piston stroke changes the angle.
    const y0=-length*(k+.119),y1=crown+.094;
    const gap=y0+length-y1,arm=gap*.559;
    for(const role of [-1,1]){
      const fixed=role<0,owner=fixed?swing:oleo;
      const y=fixed?y0:y1,z=fixed?delta:0;
      rod(owner,p.trim,[0,y,z],[0,y,z+.13],.041,.035,16);
      rod(owner,p.steel,[-.101,y,z+.13],[.101,y,z+.13],.029,.029,16);
      const link=group(owner,"torque link",[0,y,z+.13]);
      link.userData.motion={gap,role};
      link.userData.extension=arm;
      for(const side of [-1,1]){
        const x=side*(fixed?.086:.037);
        rod(link,p.gear,[x,0,0],[x,role*arm,0],.019,.021,14);
        rod(link,p.trim,[x,role*arm*.15,0],[x*.45,role*arm*.77,0],.009,.012,12);
      }
      if(fixed)rod(link,p.piston,[-.114,-arm,0],[.114,-arm,0],.029,.029,16);
      scissors.push(stroke=>link.rotation.x=role*Math.acos(clamp((gap-stroke)/(2*arm),-1.,1.)));
    }
  }
  if(nose){
    const light=group(swing,"nose light",[0,-1.259,delta-.152]);
    rod(light,p.wall,[0,0,.078],[0,0,-.047],.081,.091,24);
    const lens=group(light,"runway lens",[0,0,-.049]);
    disc(lens,p.lamp,[0,0,0],.079,28).rotation.y=Math.PI;
    ring(light,p.gear,[0,0,-.043],.086,.007,22);
  }
  const doors:T.Group[]=[],leaves:T.Group[]=[];
  for(const [j,leaf] of [leg.door,leg.leaves[0]].entries()){
    const [x,y,z]=leaf.hinge;
    for(const side of [-1,1]){
      const h=axle[0]+side*Math.abs(x-axle[0]);
      const pin:V=[h,y,z],end=h-side*leaf.width;
      const node=group(parent,j?"forward leaf":"hinged door",pin);
      node.userData.side=side;
      if(j)leaves.push(node);
      else{
        node.userData.motion={door_sign:side*Math.sign(leg.door.angle_deg)};
        doors.push(node);
      }
      const outer=finish(j,side);
      contourPanel(node,outer,p.wall,pin,h,end,z-leaf.length*.5,z+leaf.length*.5,skin,.019,28,34);
      // A submillimetre overlap between staggered seals closes the
      // centre seam even after the two hinge transforms are quantized.
      const seam=axle[0]+(side<0?.0008:0.);
      contourPanel(node,p.trim,p.wall,pin,end+side*.003,seam,z-leaf.length*.5,
        z+leaf.length*.5,(u,v)=>skin(u,v)+(side<0?.011:.002),.004,3,28);
      if(j)contourPanel(node,p.trim,p.wall,pin,h-side*.062,seam,z-leaf.length*.5-.046,
        z-leaf.length*.5+.007,(u,v)=>skin(u,v)+(side<0?.053:.041),.007,26,3);
      for(const ratio of [-.38,.38]){
        const a=-side*.056,b=leaf.length*ratio,c=skin(h+a,z+b)-y+.022;
        box(node,p.alloy,[a,c,b],[.043,.031,.13],.009);
        rod(node,p.gear,[a,c,b-.075],[a,c,b+.075],.019,.019,10);
      }
    }
  }
  return state=>{
    const f=1.-smooth((state.gear-.105)/.796),open=smooth(state.gear/.104);
    const lift=t.shorten_m*smooth((f-.055)/.82);
    swing.rotation.x=f*t.pitch_deg*deg;
    oleo.position.y=-length+clamp(state.compression[index]+lift,0,length*.54);
    for(const solve of scissors)solve(oleo.position.y+length);
    if(nose)oleo.rotation.y=-(state.noseSteer??state.steer*.52*(1.-f));
    if(bogie)carrier.rotation.x=bogie.pitch_deg*deg*smooth((f-bogie.pitch_start)/(bogie.pitch_end-bogie.pitch_start));
    for(const wheel of seats)wheel.rotation.x=-state.wheel[index];
    for(const door of doors)door.rotation.z=door.userData.side*Math.abs(leg.door.angle_deg)*deg*open;
    const lag=smooth((state.gear-t.leaf_start)/(.104-t.leaf_start))*smooth((1.-state.gear)/.143);
    for(const leaf of leaves)leaf.rotation.z=leaf.userData.side*Math.abs(leg.leaves[0].angle_deg)*deg*lag;
  };
}
