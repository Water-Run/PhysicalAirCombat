// SPDX-License-Identifier: GPL-3.0-or-later
// Struts and wheels of the 9.12, proportioned from photographs. Stations come
// from data/gear, so the legs follow when the wheel positions are revised.
import * as T from "three";
import type {Paints as Finish,ExteriorId} from "./livery";
import {batch,box,bulb,color,group,lerp,line,mesh,rod,smooth,surface,tau,type V} from "./geometry";
type Paints=Finish<ExteriorId>;

const green=()=>color("#55745a",.6,.08),copper=()=>color("#7d6048",.4,.62);

const turned=(profile:number[][],dir:number)=>{
  const geometry=new T.LatheGeometry(profile.map(([x,y])=>new T.Vector2(y,x*dir)),56);
  geometry.rotateZ(-Math.PI/2);
  return geometry;
};

// Solid dished discs without lightening holes. The outer face carries a bolted
// flange and a black grease cap.
export function fulcrumWheel(parent:T.Object3D,p:Paints,r:number,t:number,x:number,nose:boolean){
  const hub=group(parent,"hub",[x,0,0]),disc=green();
  const tread=[[-.51,.60],[-.51,.78],[-.44,.908],[-.33,.98],[-.21,.995],
    [-.19,.98],[-.16,.999],[-.03,1],[0,.985],[.03,1],[.16,.999],
    [.19,.98],[.21,.995],[.33,.98],[.44,.908],[.51,.78],[.51,.60]];
  mesh(hub,turned(tread.map(([z,y])=>[z*t,y*r]),1),p.rubber);
  rod(hub,p.darkMetal,[-.44*t,0,0],[.44*t,0,0],.62*r,.62*r,40);
  const rim=nose?.63:.60;
  for(const s of [-1,1]){
    const face=[[.50,rim],[.525,rim-.012],[.525,rim-.045],[.485,rim-.07],[.455,rim-.15],
      [.45,.30],[.475,.24],[.52,.215],[.52,0]].map(([z,y])=>[z*t,y*r]);
    const plate=mesh(hub,turned(face,s),disc);
    if(plate.material instanceof T.MeshStandardMaterial)plate.material.side=T.DoubleSide;
    rod(hub,p.steel,[s*t*.52,0,0],[s*t*.545,0,0],.165*r,.155*r,28);
    rod(hub,p.black,[s*t*.545,0,0],[s*t*.585,0,0],.115*r,.095*r,24);
    for(let j=0;j<8;j++){
      const a=(j+.5)*tau/8,y=.375*r*Math.cos(a),z=.375*r*Math.sin(a);
      rod(hub,p.steel,[s*t*.45,y,z],[s*t*.468,y,z],.02*r,.02*r,8);
    }
  }
  batch(hub);
}

export type Seat={side:number;length:number;x:number;z:number;radius:number;width:number;
  shorten:number;pivot:V};

/** Main leg. The casing stands on the axis along which the wheel slides.
 *  The lower arm sweeps round the tyre and runs down beside its inner face. */
export function fulcrumMain(main:T.Object3D,slider:T.Object3D,p:Paints,seat:Seat,foot:V){
  const {side,length:l,x:cx,z:cz,radius:r,width:t}=seat;
  const at=(y:number,x=0,z=0):V=>[cx+x,y,cz+z];
  // Leave the whole shortening stroke clear above the arm.
  // The casing is 142 mm across against about 155 on the aircraft. A larger or
  // longer one would touch the cut edge of the wing skin on its way up.
  const shoulder=r+.18,cuff=Math.min(.548,l-seat.shorten-shoulder-.012);
  const collar=-.24,out=side;
  // Trunnion head. It joins the offset pivot pin to the casing. The pin
  // reaches outboard only, as the folded side stay runs past its inner end.
  rod(main,p.strut,[-out*.018,0,0],[out*.15,0,0],.060,.060,28);
  rod(main,p.steel,[0,0,0],[out*.165,0,0],.034,.034,20);
  rod(main,p.strut,[0,-.004,0],at(-.03),.056,.068,24);
  rod(main,p.strut,at(-.01),at(collar),.071,.071,32);
  rod(main,p.strut,at(collar+.055),at(collar-.055),.088,.088,32);
  rod(main,p.strut,at(collar),at(-cuff),.071,.071,32);
  for(const y of [collar+.062,collar-.062])rod(main,p.steel,at(y-.006),at(y+.006),.0895,.0895,32);
  rod(main,p.steel,at(-cuff+.03),at(-cuff-.004),.0716,.0705,32);
  // Charging valve and hose clips on the front of the casing.
  rod(main,p.steel,at(-cuff+.16,0,-.066),at(-cuff+.24,0,-.079),.017,.014,12);
  for(const [x,q] of [[-.022,.0045],[.02,.0058]])
    line(main,p.black,[at(-.05,x,.074),at(collar+.09,x,.074),at(collar,x*1.5,.093),at(collar-.09,x,.074),at(-cuff+.05,x,.074)],q,8,4);
  // Painted sleeve with a short bright band where it enters the casing.
  const top=l-cuff+.055;
  rod(slider,p.strut,[0,shoulder,0],[0,top-.13,0],.0665,.0665,32);
  rod(slider,p.chrome,[0,top-.13,0],[0,top,0],.060,.060,32);
  // The arm is broad fore and aft and shallow across, as it must also pass
  // between the folded wheel and the closed door.
  const arm=.037,reach=t*.513+arm+.010,s=-side;
  const path=new T.CatmullRomCurve3([[0,shoulder,0],[0,shoulder-.014,0],[.042,shoulder-.055,0],
    [.112,shoulder-.11,0],[.172,shoulder-.17,0],[reach,shoulder-.245,0],[reach,.20,0],[reach,-.035,0]]
    .map(([x,y,z])=>new T.Vector3(s*x,y,z)),false,"centripetal");
  // Blend from the round sleeve to the flattened section in the first bend.
  const steps=48,sides=28,pos:number[]=[],uv:number[]=[],idx:number[]=[];
  for(let j=0;j<=steps;j++){
    const u=j/steps,c=path.getPointAt(u),d=path.getTangentAt(u),f=smooth(u/.34);
    const across=lerp(.0665,arm,f),along=lerp(.0665,arm*1.72,f);
    for(let k=0;k<=sides;k++){
      const a=k/sides*tau,h=Math.cos(a)*across;
      pos.push(c.x-d.y*h,c.y+d.x*h,Math.sin(a)*along);uv.push(k/sides,u);
      if(j&&k){const n=j*(sides+1)+k,b=n-sides-1;idx.push(b-1,n-1,n,b-1,n,b);}
    }
  }
  mesh(slider,surface(pos,uv,idx),p.strut);
  rod(slider,p.strut,[s*(reach-arm),0,0],[s*(reach+arm*1.12),0,0],.078,.074,30);
  rod(slider,p.steel,[s*(reach+arm*1.12),0,0],[s*(reach+arm*1.42),0,0],.046,.043,24);
  rod(slider,p.steel,[0,0,0],[s*reach,0,0],.043,.05,24);
  for(const z of [.052,.072])
    line(slider,p.black,[[s*.02,shoulder+.06,z],[s*.09,shoulder-.06,z+.004],[s*(reach+.012),shoulder-.21,z],[s*(reach+.012),.10,z-.006]],.0055,7,4);
  // Side stay. One end turns on the collar, the other on the bay frame, and
  // the pair telescopes as the leg folds forward. It lies inboard of the leg,
  // since the landing light on the strut door fills the outer side of the bay.
  const eye=at(collar,-out*.123,.010);
  rod(main,p.strut,at(collar,-out*.06,.010),at(collar,-out*.095,.010),.038,.024,24);
  const target=new T.Vector3(...foot).sub(new T.Vector3(...seat.pivot));
  const from=new T.Vector3(...eye),up=target.clone().sub(from).normalize();
  const sleeve_m=.36,piston_m=.38;
  for(const sleeve of [true,false]){
    const link=group(main,"hood stay",sleeve?target.toArray() as V:eye);
    link.userData.motion={foot,eye,sleeve,sleeve_m,piston_m};
    link.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),up);
    if(sleeve){
      rod(link,p.strut,[0,-sleeve_m,0],[0,-.02,0],.025,.025,24);
      rod(link,p.steel,[0,-sleeve_m,0],[0,-sleeve_m+.026,0],.0265,.0265,24);
      rod(link,p.steel,[-.03,0,0],[.03,0,0],.020,.020,18);
    }else{
      bulb(link,p.steel,[0,0,0],[.023,.023,.023],18);
      rod(link,p.chrome,[0,.012,0],[0,piston_m,0],.017,.017,20);
    }
  }
}

/** Twin nose wheels with the slatted mud guard carried on the axle ends. */
export function fulcrumNose(main:T.Object3D,slider:T.Object3D,p:Paints,seat:Seat){
  const {length:l,x:cx,z:cz,radius:r,width:t}=seat;
  const at=(y:number,x=0,z=0):V=>[cx+x,y,cz+z];
  const crown=r+.065,cuff=l-seat.shorten-crown-.045;
  rod(main,p.strut,[-.14,0,0],[.14,0,0],.048,.048,24);
  rod(main,p.strut,[0,-.01,0],at(-.16),.052,.058,24);
  rod(main,p.strut,at(-.13),at(-cuff),.061,.059,28);
  for(const y of [-.20,-.40,-cuff+.17])rod(main,p.steel,at(y-.014),at(y+.014),.067,.067,28);
  rod(main,p.strut,at(-cuff+.105),at(-cuff-.004),.070,.066,28);
  for(const x of [-.03,.03])line(main,p.black,[at(-.08,x,.055),at(-.45,x*1.3,.068),at(-cuff+.13,x,.074),at(-cuff+.02,x,.071)],.0055,7,3);
  const top=l-cuff+.05;
  rod(slider,copper(),[0,crown+.05,0],[0,top,0],.036,.036,26);
  rod(slider,p.strut,[0,crown-.02,0],[0,crown+.055,0],.052,.049,26);
  rod(slider,p.strut,[0,-.02,0],[0,.10,0],.029,.030,24);
  rod(slider,p.strut,[0,.10,0],[0,crown,0],.030,.049,24);
  const half=t*1.372;
  rod(slider,p.steel,[-half,0,0],[half,0,0],.033,.033,24);
  // Torque knuckle ahead of the piston.
  box(slider,p.strut,[0,crown+.018,-.062],[.07,.062,.05],.012);
  const reach=half+.01,guard=r+.03;
  const rim=(a:number,x:number,d=0):V=>[x,-Math.sin(a)*(guard+d),Math.cos(a)*(guard+d)];
  for(const s of [-1,1]){
    rod(slider,p.steel,[s*half,0,0],[s*(reach+.018),0,0],.041,.038,22);
    line(slider,p.strut,[[s*(reach+.006),0,.02],[s*(reach+.006),-.012,.19],rim(.22,s*(reach-.004))],.012,10,5);
    line(slider,p.strut,Array.from({length:7},(_,j)=>rim(.20+j*.084,s*(reach-.004))),.010,8,3);
    rod(slider,p.strut,[s*.022,crown+.03,.035],rim(.21,s*.028),.0065,.0055,10);
  }
  for(let j=0;j<6;j++){
    const a=.215+j*.094,c=rim(a,0);
    const slat=box(slider,p.strut,c,[2*(reach-.004),.007,.034],.002);
    slat.rotation.x=a+.35;
  }
}
