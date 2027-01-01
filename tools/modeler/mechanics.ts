// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import eagleLegs from "../../data/gear/F-15C.json";
import sharkLegs from "../../data/gear/F-20.json";
import freedomLegs from "../../data/gear/F-5A.json";
import tigerLegs from "../../data/gear/F-5E.json";
import {bayForward} from "./fulcrum";
import {fulcrumMain,fulcrumNose,fulcrumWheel} from "./fulcrum_gear";
import {nozzleOf,shroud,sleeveOf,tones} from "./nozzle";
import fulcrumLegs from "../../data/gear/MiG-29A.json";
import {wellFront,wellBack,tigerFrames,tigerSeal} from "./tigershark_well";
import {bayBearings,noseAxis,contourPanel} from "./bays";
import {seatedFighter} from "./flight_crew";
import {batch,box,bulb,clamp,color,disc,group,lerp,line,mesh,quad,ring,rod,smooth,tau,type V} from "./geometry";
import type {Paints as Finish,ExteriorId} from "./livery";
type Paints=Finish<ExteriorId>;

// The inner flap begins at z=1.107 m on the first wing rib. End the
// waist, duct and lower skin cuts together, just behind the folded tyre.
export const freedomBayEnd=1.102;

// Four corners in side view, from the forward root to the aft root
// and back along the tip. Each face has its own outward normals.
export function ventralStrake(parent:T.Group,paint:T.Material,a:V,b:V,c:V,d:V){
  const part=group(parent,"ventral strake");
  const point=(p:V,side:number,h:number):V=>[p[0]+side*h,p[1],p[2]];
  const face=(s:number):[V,V,V,V]=>[
    point(a,s,.009),point(b,s,.009),point(c,s,.0035),point(d,s,.0035)];
  const u=face(1),v=face(-1);
  quad(part,paint,u);
  quad(part,paint,[v[0],v[3],v[2],v[1]]);
  for(let k=0;k<4;k++){
    const j=(k+1)%4;
    quad(part,paint,[u[k],v[k],v[j],u[j]]);
  }
}

export interface JetPose {
  gear:number;
  wheel:[number,number,number];
  compression:[number,number,number];
  steer:number;
  noseSteer?:number;
  roll:number;
  pitch:number;
  yaw:number;
  flap:number;
  speedBrake:number;
  inlet?:number[];
  power:[number,number];
  nozzle:[number,number];
  burner:[number,number];
  stores:[number,number];
  canopy:number;
  lamps:boolean;
  time:number;
  // Per-wing bending modes and torsion from the C++ elastic model.
  flex:[V,V];
  tailFlex:number;
  tailIncidence?:number;
  mounts?:V[];
}
export function parked():JetPose {
  return {gear:1,wheel:[0,0,0],compression:[.1,.1,.1],steer:0,
    roll:0,pitch:0,yaw:0,flap:0,speedBrake:0,power:[0,0],nozzle:[1,1],burner:[0,0],
    stores:[3,3],canopy:0,lamps:false,time:0,flex:[[0,0,0],[0,0,0]],tailFlex:0};
}
export type Animate = (s:JetPose)=>void;
type Parent=T.Object3D;

export function wheel(parent:Parent,p:Paints,r:number,t:number,x:number) {
  const m=group(parent,"hub",[x,0,0]);
  // A toroidal tyre with square shoulders and a recessed, vented rim.
  const path=[[-.51,.62],[-.51,.78],[-.44,.908],[-.33,.98],[-.21,.995],
              [-.19,.98],[-.16,.999],[-.03,1],[0,.985],[.03,1],[.16,.999],
              [.19,.98],[.21,.995],[.33,.98],[.44,.908],[.51,.78],[.51,.62]];
  const geo=new T.LatheGeometry(path.map(([z,y])=>new T.Vector2(y*r,z*t)),72);
  geo.rotateZ(-Math.PI/2);
  mesh(m,geo,p.rubber);
  rod(m,p.darkMetal,[-.47*t,0,0],[.47*t,0,0],.66*r,.66*r,28);
  for(const s of [-1,1]) {
    rod(m,p.strut,[s*t*.47,0,0],[s*t*.49,0,0],.58*r,.55*r,28);
    ring(m,p.steel,[s*t*.49,0,0],.575*r,r*.036,28).rotation.y=Math.PI*.5;
    rod(m,p.steel,[s*t*.49,0,0],[s*t*.61,0,0],.256*r,.21*r,16);
    rod(m,p.darkMetal,[s*t*.61,0,0],[s*t*.635,0,0],.105*r);
    for(let i=0;i<10;++i) {
      const a=i*tau/10;
      const y=r*.41*Math.cos(a),z=r*.41*Math.sin(a);
      disc(m,p.black,[s*t*.5,y,z],.074*r,8).rotation.y=s*Math.PI*.5;
      const b=a+.314;
      rod(m,p.chrome,[s*t*.49,.32*r*Math.cos(b),.32*r*Math.sin(b)],
        [s*t*.517,.32*r*Math.cos(b),.32*r*Math.sin(b)],.026*r,.026*r,6);
    }
  }
  batch(m);
}

export function landingGear(parent:Parent,p:Paints,mig:boolean,index:number,
                            pos:V, height:number, skinY?:(wx:number,wz:number)=>number):Animate {
  const side=[0,-1,1][index], nose=index===0;
  const f20=p.id==="F-20",eagle=p.id==="F-15C",tiger=p.id==="F-5E",freedom=p.id==="F-5A"||tiger,compact=f20||freedom;
  const link=(mig?fulcrumLegs:eagle?eagleLegs:f20?sharkLegs:tiger?tigerLegs:freedomLegs).legs[index];
  const r=link.wheel.radius,t=link.wheel.width;
  const pivot:V=[link.pivot[0],link.pivot[1],link.pivot[2]];
  const main=group(parent,"gear swing",pivot);
  // `height` is the plane of the hanging main tyres. A leg with less or more
  // static travel hangs above or below it.
  const raised=(link as {clearance_m?:number}).clearance_m??0;
  const cx=pos[0]-pivot[0],cz=pos[2]-pivot[2],l=height-raised+pivot[1]-r;
  // An upright strut carries the wheel on a stub axle outboard of it.
  const swing=side*((link.retract as {swing_m?:number}).swing_m??0),sx=cx-swing;
  const slider=group(main,"oleo",[sx,-l,cz]);
  slider.userData.extension=l;
  // Rotate the complete lower fork about the axle centre. Its chrome
  // piston is coaxial with the sleeve even when folded through 90 deg.
  if(mig&&!nose)slider.userData.origin=[0,0,0];
  const discSet=group(slider,"wheel",[swing,0,0]);
  if(mig){
    const seat={side,length:l,x:cx,z:cz,radius:r,width:t,shorten:link.retract.shorten_m,pivot};
    for(const x of nose?[-t*.82,t*.82]:[0])fulcrumWheel(discSet,p,r,t,x,nose);
    if(nose)fulcrumNose(main,slider,p,seat);
    else fulcrumMain(main,slider,p,seat,[pivot[0]-side*.16,pivot[1]-.052,link.door.hinge[2]+link.door.length*.46]);
  }else{
    const fat=nose?.044:compact?.042:.058;
    const stroke=Math.max(link.retract.shorten_m,Math.min(.345,.328*l));
    const crown=r+fat*1.39;
    const cuff=l-stroke-crown-.018;
    const axis=(f:number):V=>[sx*clamp(f/.63),-cuff*f,cz*clamp(f/.63)];
    rod(main,p.strut,axis(0),axis(.63),fat*1.19,fat,20);
    rod(main,p.strut,axis(.60),axis(1.),fat,fat*1.05,20);
    rod(main,p.darkMetal,axis(.915),axis(1.),fat*1.15,fat*1.15,21);
    for(const f of [.087,.524,.741,.942])rod(main,p.steel,axis(f-.018),axis(f+.018),fat*1.19,fat*1.19,20);
    // The fork rises clear of the shoulder before returning to the
    // piston. A post drawn to the axle directly would pierce the tread.
    const neck:V=[0,crown,0];
    rod(slider,p.chrome,neck,[0,l-cuff+.055,0],fat*.71,fat*.71,22);
    rod(slider,p.strut,neck,[0,crown+.054,0],fat*.92,fat*.96,21);
    wheel(discSet,p,r,t,0);
    const arm=nose?.018:compact?.023:.033;
    if(swing){
      // Lower leg, stub axle and brake housing beside the tyre, with the
      // torque links ahead of the piston.
      rod(slider,p.strut,neck,[0,-.035,0],fat*.86,fat*.78,22);
      rod(slider,p.strut,[-.3*swing,0,0],[swing,0,0],fat*.74,fat*.66,22);
      rod(slider,p.darkMetal,[.31*swing,0,0],[.62*swing,0,0],r*.2,r*.31,26);
      for(const x of [-.021,.021]){
        rod(slider,p.steel,[x,crown+.03,-fat*.8],[x,crown+.135,-.142],.013,.012,10);
        rod(slider,p.steel,[x,crown+.135,-.142],[x,crown+.235,-fat*.95],.012,.013,10);
      }
      line(slider,p.black,[[-.3*swing,.05,.03],[-.34*swing,crown*.5,.05],[-.3*swing,crown+.04,.052]],.0054,7,3);
    }
    else for(const sign of nose?[-1,1]:[-side]){
      const x=sign*(t*.513+arm+.009);
      const bend:V=[x,crown-arm*.76,.017],end:V=[x,.083,.014];
      rod(slider,p.strut,neck,bend,arm*1.11,arm,18);
      rod(slider,p.strut,bend,end,arm,arm*1.04,18);
      rod(slider,p.strut,end,[x,0,0],arm*1.04,arm*1.18,16);
      rod(slider,p.steel,[x,0,0],[0.,0.,0.],arm*1.37,arm*1.12,22);
      line(slider,p.black,[[x,.052,.044],[x,crown*.54,.054],[x,crown,.066],[0,crown+.03,.034]],.0054,7,3);
    }
    const pin=nose?.14:compact?.053:.074;
    rod(main,p.darkMetal,[-pin,0,-.015],[pin,0,-.015],fat*.94,fat*.94,20);
    const aft=nose?-.185:compact?.158:swing?-.226:.226;
    for(const sign of [-1,1]){
      const x=sign*fat*.84;
      const brace:V=[sx*.62+x,-cuff*.48,cz+aft*.54];
      rod(main,p.strut,[sign*pin*.79,0,aft*.27],brace,fat*.29,fat*.38,13);
      rod(main,p.chrome,brace,[sx+x,-cuff*.78,cz],fat*.37,fat*.31,13);
      rod(main,p.steel,[brace[0]-.018,brace[1],brace[2]],[brace[0]+.018,brace[1],brace[2]],.017,.017,12);
    }
    const hose:V[]=[.083,.39,.63,.83,.968].map(f=>{
      const [x,y,z]=axis(f);
      return [x+(side||1)*fat*.87,y,z+fat*.83];
    });
    line(main,p.black,hose,.006,7,3);
  }
  // Shock strut / wheel yoke. The wheel bearings swivel with the
  // bogie, independently of rotation about the axle.
  // On a cover the lamp hangs from two arms riveted to the inner face, given
  // by `sheet` in the same axes as `where`.
  function fixture(parent:Parent,where:V,taxi=false,sheet?:(x:number,z:number)=>number){
    const body=group(parent,taxi?"taxi fixture":"landing fixture",where);
    const r=taxi?.059:.079;
    if(sheet){
      // Rest the lowest point of the housing and its pins above the sheet.
      let y=-Infinity;
      for(let i=-6;i<=6;i++)for(const dz of [-.067,-.041,0,.046]){
        const dx=i/6*r*1.21,drum=r*1.13;
        const depth=Math.abs(dx)<drum?Math.max(.013,Math.sqrt(drum*drum-dx*dx)):.013;
        y=Math.max(y,sheet(where[0]+dx,where[2]+dz)+depth+.004);
      }
      body.position.y=y;
    }
    rod(body,p.frame,[0,0,.046],[0,0,-.041],r*.89,r*1.13,28);
    ring(body,p.darkMetal,[0,0,-.041],r*1.03,.009,28);
    ring(body,p.chrome,[0,0,-.05],r*.92,.004,28);
    disc(body,p.chrome,[0,0,-.049],r*.93).rotation.y=Math.PI;
    bulb(body,p.glass,[0,0,-.05],[r*.92,r*.92,.015],18);
    const source=group(body,"runway lens",[0,0,-.067]);
    disc(source,p.light,[0,0,0],r*.835,32).rotation.y=Math.PI;
    source.visible=false;
    for(const dir of [-1,1]){
      const x=dir*r*1.17,z=.085;
      if(sheet){
        const foot=sheet(where[0]+x,where[2]+z)-body.position.y;
        rod(body,p.steel,[x,0,0],[x,foot+.004,z],.008);
        box(body,p.steel,[x,foot+.004,z],[.034,.008,.052],.002);
      }else rod(body,p.steel,[dir*r*1.08,0,0],[dir*r*1.08,.067,.085],.008);
      rod(body,p.black,[dir*r*1.08,0,0],[dir*r*1.21,0,0],.013);
    }
    return source;
  }
  const panel=group(parent,"hinged door",pivot);
  const w=link.door.width;
  // The plate lies on the side that a positive turn about +z lifts.
  const doorSide=-Math.sign(link.door.angle_deg);
  let lamp:T.Group|undefined;
  const doorLength=link.door.length;
  const [hx,hy,hz]=link.door.hinge;
  const freedomMain=freedom&&!nose;
  const bayAft=freedomMain?hz+freedomBayEnd-.748:hz+doorLength*.5;
  // Both leaves meet on the same cross section. Blend the wheel bulge and
  // the torque-link fairing into the actual wing/duct surface at the lip.
  function envelope(wx:number,wz:number):number{
    const skin=skinY?skinY(wx,wz):hy;
    if(nose||mig||eagle)return skin;
    const x=Math.abs(wx),z=Math.abs(wz-hz);
    // Wheel and folding link share the same door outline, but sit at
    // different depths. Follow the strut line into the outer bearing and
    // preserve the continuous rolled lip around the two moving leaves.
    const middle=f20?.786:.669,tyreDepth=f20?-.555:tiger?-.432:-.485;
    const rim=Math.hypot((x-middle)/.554,z/.532);
    const tyre=tyreDepth+.102*rim**2+.10*rim**4;
    const along=clamp((x-middle)/(Math.abs(hx)-middle));
    // Roll the cover around the support at the trunnion. Its outer
    // margin returns to the undisturbed contour at the door hinge.
    const dz=wz-hz-.076;
    const brace=f20?-.472+.097*along+1.32*dz*dz-.073*Math.exp(-((x-1.742)**2/.026+(dz-.247)**2/.015)):
      (tiger?-.397:-.438)+.093*along+1.52*dz*dz-.085*Math.exp(-((x-Math.abs(pivot[0])+.044)**2/.025+(dz-.228)**2/.015));
    const crown=(a:number,b:number)=>.5*(a+b-Math.hypot(a-b,.039));
    const pocket=crown(tyre,brace);
    const outboard=smooth((Math.abs(hx)-x)/.177);
    const inboard=smooth((x-(f20?.319:.264))/.085);
    const edge=smooth((doorLength*.5-z)/.171)*(freedomMain?smooth((bayAft-wz)/.032):1);
    return lerp(skin,crown(skin,pocket),outboard*inboard*edge);
  }
  if(!nose&&!mig&&!eagle){
    // The wing and intake openings have different rim heights. Build
    // a fixed return around the centre keel and both end frames.
    const u=f20?.326:.269;
    const lip=group(parent,"bay return");
    const y0=f20?-.567:-.365, y1=f20?-.122:-.152;
    const half=doorLength*.5;
    const front=hz-half;
    // The lower edge follows the skin. A straight edge hung below the
    // belly where the intake rises away from it.
    const spans=48,ring=(i:number):V[]=>{
      const z=lerp(front,bayAft,i/spans),a=side*u-.008,b=side*u+.008;
      const low=(x:number)=>Math.max(y0,envelope(x,z)+.005);
      return [[a,low(a),z],[a,y1,z],[b,y1,z],[b,low(b),z]];
    };
    for(let i=0;i<spans;i++){
      const a=ring(i),b=ring(i+1);
      for(let j=0;j<4;j++){const k=(j+1)%4;quad(lip,p.frame,[a[j],b[j],b[k],a[k]]);}
    }
    const nearEnd=ring(0),farEnd=ring(spans);
    quad(lip,p.frame,[nearEnd[0],nearEnd[1],nearEnd[2],nearEnd[3]]);
    quad(lip,p.frame,[farEnd[3],farEnd[2],farEnd[1],farEnd[0]]);
    if(f20)tigerFrames(lip,side,envelope,p.frame,p.strut);
    else {
      // Continue both end frames to the outer shoulder. A short
      // inboard tab left a view of the tyre from the opposite quarter.
      for(const end of [-1,1]){
        const point=(i:number,k:number):V=>{
          const x=side*lerp(.268,Math.abs(hx)-.008,i/54);
          const z=end<0?front+.0115:bayAft-.006;
          if(k===0)return [x,-.171,z];
          if(k===1)return [x,envelope(x,z-end*.005)+.002,z];
          return [x,envelope(x,z+end*.008)+.001,z+end*.008];
        };
        for(let i=0;i<54;i++)for(const j of [0,1]){
          const [a,b]=side===end?[i,i+1]:[i+1,i];
          quad(lip,j?p.strut:p.frame,[point(a,j),point(b,j),point(b,j+1),point(a,j+1)]);
        }
      }
    }
  }
  // A straight pin sits below the lowest point of its curved sill.
  // Otherwise a corner sweeps outwards through the fixed cheek.
  const axisHeight=(x:number,start:number,end:number)=>Math.min(...Array.from(
      {length:41},(_,i)=>envelope(x,lerp(start,end,i/40))));
  const pinLevel=freedomMain?axisHeight(hx,hz-doorLength*.5,bayAft)-.009:
    nose&&compact?Math.min(...Array.from({length:33},(_,i)=>
    envelope(hx,hz+doorLength*(i/32-.5))))-.004:envelope(hx,hz);
  const bearing=nose&&f20?noseAxis(hx,hz,doorLength,envelope):{y:pinLevel,slope:0};
  panel.position.set(hx,bearing.y,hz);
  if(f20)bayBearings(parent,panel,p.belly,p.strut,envelope,doorLength,doorSide,bearing.slope,
                     nose?[.106,.449,.841]:[.42,.78],nose?.008:.0035);
  for(const entry of link.leaves){
    const [lx,,lz]=entry.hinge;
    const ly=freedomMain?axisHeight(lx,lz-entry.length*.5,bayAft)-.015:envelope(lx,lz);
    const leaf=group(parent,entry.label,[lx,ly,lz]);
    const dir=entry.label==="inner leaf"?1:-1;
    // The two forward Fulcrum covers need their butt line near the
    // middle of the curved rise, not at the outer edge of the duct.
    // This lets the inner leaf turn inward clear of the rotating tyre.
    const xB=lx+side*dir*entry.width;
    const seam=compact?.016:mig?.010:.003,meeting=eagle?.002:.006;
    const endGap=compact?.016:mig?.012:.003;
    contourPanel(leaf,p.covers[1],p.strut,[lx,ly,lz],lx+side*dir*seam,xB-side*dir*meeting,
                 lz-entry.length*.5+endGap,freedomMain?bayAft-.010:lz+entry.length*.5-endGap,
                 envelope,.014,28,34,mig?(x=>bayForward(x)+.018):undefined);
    if(f20&&!nose)tigerSeal(leaf,[lx,ly,lz],side,envelope,p.strut,"inner");
    if(freedomMain){
      const flange=group(leaf,"meeting strip",[-lx,-ly,-lz]);
      for(let j=0;j<32;j++){
        const edge=(k:number,upper:boolean):V=>{
          const z=lerp(lz-entry.length*.5+.022,bayAft-.016,k/32);
          const x=upper?1.043:.993;
          return [side*x,envelope(x,z)+(upper?.047:.0155),z];
        };
        quad(flange,p.strut,[edge(j,false),edge(j,true),edge(j+1,true),edge(j+1,false)]);
      }
    }
    if(mig&&entry.label==="inner leaf"){
      // Seal along the butt line of the two forward covers, on the narrow one.
      // Its edge moves less than that of the wide cover, so it never catches.
      const seal=group(leaf,"meeting strip",[-lx,-ly,-lz]);
      const row=(j:number):V[]=>[[.036,.015],[.010,.020],[-.019,.020]].map(([d,rise])=>{
        const x=xB-side*dir*d,z=lerp(Math.max(lz-entry.length*.5+endGap,bayForward(x)+.018)+.004,lz+entry.length*.5-endGap-.004,j/40);
        return [x,envelope(x,z)+rise,z];
      });
      for(let j=0;j<40;j++)for(const k of [0,1]){
        const a=row(j),b=row(j+1),q:[V,V,V,V]=[a[k],a[k+1],b[k+1],b[k]];
        if(side*dir<0)q.reverse();
        quad(seal,p.strut,q);
      }
    }
    if(mig)for(const z of (entry.label==="forward leaf"?[-.126,.086,.53]:[-.53,0,.53])){
      // The outer hinge barrels follow the curved perimeter. Their
      // knuckles stay inside the skin, clear of the aerodynamic face.
      const pin=(s:number):V=>[side*dir*.018,envelope(lx+side*dir*.018,lz+s)-ly+.023,s];
      rod(leaf,p.darkMetal,pin(z-.048),pin(z+.048),.010);
    }
  }
  if(mig&&!nose)lamp=fixture(panel,[-side*.159,0,.172],false,
    (x,z)=>envelope(hx+x,hz+z)-panel.position.y+.016);
  if(nose){
    // Mount to the strut below the fuselage, so it retracts with the leg.
    const y=mig?-.615:-.46;
    rod(main,p.darkMetal,[.01,y,.108],[.01,y,-.143],.041);
    lamp=fixture(main,[.01,y,-.174],mig);
  }
  const door=group(panel,"door plate");
  const px=panel.position.x,py=panel.position.y,pz=panel.position.z;
  // The forward outside corner of the F-20 door follows the sweep of
  // the leading edge. Keep a strip of fixed skin ahead of the cut.
  const leading=f20&&!nose?wellFront:undefined;
  const gap=f20&&!nose?.008:compact&&!nose?.015:.006;
  const endGap=nose?(freedom?.008:f20?.006:.004):freedom?.016:compact?.036:mig?.012:.003;
  const cut=nose&&freedom?.046:0.;
  // Leave 9 mm between the Eagle's meeting edges when stowed.
  const freeEdge=eagle&&!nose?.003:mig&&!nose?.039:compact&&!nose?.018:.007;
  contourPanel(door,p.covers[nose?0:1],p.strut,[px,py,pz],px+doorSide*gap,px+doorSide*(w-freeEdge),
               pz-doorLength*.5+endGap-cut,f20&&!nose?wellBack:freedomMain?bayAft-.010:pz+doorLength*.5-endGap,
               envelope,.016,32,40,leading);
  if(f20&&!nose)tigerSeal(door,[px,py,pz],side,envelope,p.strut,"outer");
  return s=>{
    const lift=1-smooth((s.gear-.105)/.796);
    const r=link.retract as typeof link.retract & {pitch_sine_deg?:number,roll_start?:number,draw_lead?:number,swivel_start?:number,swivel_end?:number};
    const tuck=r.roll_start?smooth((lift-r.roll_start)/(1-r.roll_start)):lift;
    main.rotation.z=T.MathUtils.degToRad(r.roll_sine_deg*Math.sin(lift*Math.PI)+r.roll_deg*tuck);
    main.rotation.x=T.MathUtils.degToRad(r.pitch_deg*lift+(r.pitch_sine_deg??0)*Math.sin(lift*Math.PI));
    panel.setRotationFromAxisAngle(new T.Vector3(0,bearing.slope,1).normalize(),T.MathUtils.degToRad(link.door.angle_deg)*smooth(s.gear/.104));
    slider.position.y=-l+clamp(s.compression[index]+link.retract.shorten_m*smooth((lift-.055)/(.82-(r.draw_lead??0))),0,l*.54);
    slider.rotation.y=nose?-(s.noseSteer??s.steer*.52*(1-lift)):T.MathUtils.degToRad(link.retract.swivel_deg)*smooth((lift-(r.swivel_start??.08))/((r.swivel_end??.82)-(r.swivel_start??.08)));
    discSet.rotation.x=-s.wheel[index];
    if(lamp)lamp.visible=s.lamps&&s.gear>.995;
  };
}

// `rise` lifts the front of the fixed sleeve at a station and radius, for a
// casing that slopes into a nozzle whose own axis is level.
export function jetPipe(parent:Parent,p:Paints,side:number,pos:V,rise?:(z:number,r:number)=>number):Animate {
  const eagle=p.id==="F-15C",form=nozzleOf(p.id);
  const i=side<0?0:1, {radius:r,depth}=form;
  const base=group(parent,"jet pipe",pos);
  const outside=group(base,"variable nozzle");
  let lift=(_z:number)=>0;
  const pt=(a:number,rad:number,z:number):V=>[Math.cos(a)*r*rad,Math.sin(a)*r*rad,z*depth];
  if(form.shroud){
    // Seat the fixed sleeve inside the nacelle, with a rolled outer lip.
    const collar=group(base,"exhaust collar"),hinge=depth*.18;
    const front=-depth*.19,seat=hinge-.055;
    // Straight generators from the seat clear the casing at every station.
    let slope=0;
    for(let k=1;rise&&k<=24;k++){
      const z=lerp(seat,front,k/24);
      slope=Math.max(slope,rise(z,z>=-.12?r*.961:r*.89)/(seat-z+.02));
    }
    lift=(z:number)=>slope*Math.max(0,seat-z);
    rod(collar,p.darkMetal,[0,lift(-.12),-.12],[0,0,seat],r*.946,r*.961,72,true);
    rod(collar,p.steel,[0,0,hinge-.055],[0,0,hinge-.041],r*.961,r*1.004,72,true);
    rod(collar,p.darkMetal,[0,0,hinge-.041],[0,0,hinge+.012],r*1.004,r*.99,72,true);
    // Firewall ring between the liner and the collar.
    rod(collar,p.darkMetal,[0,0,hinge-.004],[0,0,hinge],r*.842,r*.99,72,true);
    const liner=group(base,"nozzle liner");
    rod(liner,p.cavity,[0,lift(front),front],[0,0,seat],r*.89,r*.85,72,true);
    rod(liner,p.cavity,[0,0,seat],[0,0,hinge],r*.85,r*.842,72,true);
    outside.userData.extension=depth;
    shroud(base,outside,form,tones(),p.darkMetal,p.cavity);
  }else{
    if(p.id==="J-7G"||p.id==="J-12"){
      rod(base,p.darkMetal,[0,0,-depth*.22],[0,0,depth*.205],r,r*.985,64,true);
      ring(base,p.steel,[0,0,.115],r,.007,64);
      rod(base,p.heat,[0,0,.115],[0,0,.135],r*.985,r*.957,64,true);
    }else rod(base,p.darkMetal,[0,0,-depth*.22],[0,0,depth*.155],
      sleeveOf(form,-depth*.22),sleeveOf(form,depth*.155),72,true);
    // Close the annular gap all the way around the hinge. The moving
    // liner starts at the same 18% station as the fixed duct, with
    // identical segmentation. The rear return seals liner to petals.
    const liner=group(base,"nozzle liner");
    rod(liner,p.cavity,[0,0,-depth*.19],[0,0,depth*.18],r*.89,r*.837,72,true);
    rod(outside,p.cavity,[0,0,depth*.18],[0,0,depth*.942],r*.837,r*.779,72,true);
    rod(outside,p.darkMetal,[0,0,depth*.942],[0,0,depth*.994],r*.779,r*.797,72,true);
    rod(outside,p.heat,[0,0,depth*.994],[0,0,depth],r*.797,r*.912,72,true);
    rod(outside,p.darkMetal,[0,0,depth],[0,0,depth*.18],r*.90,r*.981,72,true);
    outside.userData.extension=depth;
    for(let j=0;j<5;++j) ring(base,p.darkMetal,[0,0,j*depth*.075-depth*.17],r*(.845-j*.005),.011);
    const count=form.petals;
    // Circumferentially interleaved petals and darker inner liner.
    for(let j=0;j<count;++j) {
      const a=tau*j/count, d=tau/count;
      quad(outside,j%3?p.steel:p.heat,[pt(a,.997,.18),pt(a+d*.956,.997,.18),
        pt(a+d*.88,.923,1),pt(a+d*.07,.923,1)]);
      quad(outside,p.darkMetal,[pt(a,.94,.25),pt(a+d,.94,.25),pt(a+d,.87,1),pt(a,.87,1)]);
      if(eagle){
        // Exposed actuator links over the hot outer petals.
        const angle=a+d*.49;
        rod(outside,p.darkMetal,pt(angle,1.082,.187),pt(angle,1.047,.448),.027,.024,10);
        rod(outside,p.chrome,pt(angle,1.049,.425),pt(angle,.97,.818),.015,.013,10);
        for(const s of [-1,1])rod(outside,p.steel,pt(angle+s*d*.28,1.014,.614),pt(angle,.978,.828),.011,.016,8);
        rod(outside,p.darkMetal,pt(a+.32*d,1.052,.442),pt(a+.68*d,1.052,.442),.025,.023,10);
      }else rod(outside,p.darkMetal,pt(a+d*.46,.983,.34),pt(a+d*.46,.955,.64),.0065,.005,8);
      quad(base,p.heat,[pt(a,.03,-.045),pt(a+.3,.74,-.038),pt(a+.35,.745,.033),pt(a+d,.06,-.05)]);
    }
    ring(outside,p.darkMetal,[0,0,depth*.992],r*.9,.014);
  }
  const core=color("#211f1d",.65,.38);
  core.userData.dynamic=true;
  core.name="exhaust";
  disc(base,core,[0,lift(-depth*.091),-depth*.091],r*.888,72);
  if(eagle){
    for(let j=0;j<36;j++){
      const a=tau*j/36,s=tau/36;
      quad(base,j%2?p.darkMetal:p.heat,[pt(a,.198,-.087),pt(a+s*.75,.198,-.087),
        pt(a+s*1.3,.791,-.071),pt(a+s*.46,.791,-.061)]);
    }
    for(const radius of [.24,.49,.81])ring(base,p.frame,[0,0,-depth*.056],r*radius,.0063,64);
  }
  if(!form.shroud){
    for(const q of [.411,.623,.78])ring(base,p.darkMetal,[0,0,depth*.03],r*q,.009);
    for(let j=0;j<9;j++){
      const a=tau*j/9;
      rod(base,p.darkMetal,pt(a,.091,.04),pt(a,.853,.04),.009,.011,6);
    }
  }
  const plume=group(base,"plume",[0,0,depth*.84]);
  // Axial optical depth, shock cells and turbulent edges. A soft profile
  // prevents the afterburner from appearing as an opaque triangular mesh.
  const exhaust = new T.ShaderMaterial({
    uniforms:{wet:{value:0},time:{value:0}},
    depthWrite:false,transparent:true,blending:T.AdditiveBlending,
    vertexShader:`
      varying vec3 N,V;
      varying vec2 st;
      void main(){
        vec4 eye=modelViewMatrix*vec4(position,1.);
        V=-eye.xyz; N=normalMatrix*normal; st=uv;
        gl_Position=projectionMatrix*eye;
      }`,
    fragmentShader:`
      varying vec3 N,V;
      varying vec2 st;
      uniform float time,wet;
      void main(){
        float v=st.y, phase=st.x*6.2831853;
        float facing=abs(dot(normalize(N),normalize(V)));
        float r=sqrt(max(0.,1.-facing*facing));
        float wave=sin(phase*11.+sin(phase*5.+time*17.)-v*63.+time*56.);
        float breakup=wave*.056+sin(v*110.-time*69.)*.03;
        float cell=cos(v*34.+.55*wave);
        float shape=1.-smoothstep(.18,.9,r+v*.22+breakup+.116*cell);
        float core=1.-smoothstep(.12,.74,r+.21*cell);
        vec3 base=mix(vec3(.39,.53,.98),vec3(1.,.483,.139),core);
        base+=vec3(.47,.392,.37)*pow(max(0.,-cell),3.)*core;
        float alpha=wet*shape*pow(1.-v,1.62)*(.46+core*.37);
        gl_FragColor=vec4(base,alpha);
        #include <colorspace_fragment>
      }`
  });
  const trail=new T.CylinderGeometry(.701*r,1.14*r,4.7*depth,32,1,true);
  trail.rotateX(Math.PI/2);
  mesh(plume,trail,exhaust,[0,0,2.35*depth]);
  const glow=color("#35251a",.51,.7);
  glow.userData.dynamic=true;
  glow.name="hot ring";
  ring(base,glow,[0,0,depth*.16],.68*r,.018);
  if(!form.shroud)rod(base,p.steel,[0,0,0],[0,0,depth*.224],.13*r,.025*r);
  return s=>{
    const wet=s.burner[i], hot=s.power[i];
    const open=.89+.13*clamp(s.nozzle[i]);
    outside.scale.set(open,open,1);
    const pulse=.936+.036*Math.sin(s.time*101+i)+.028*Math.cos(s.time*52);
    core.color.setRGB(.016+hot*.135+wet*1.3,.009+hot*.022+wet*.485,.004+wet*.158);
    glow.emissive.setRGB(hot*hot*.92+wet,.095*hot*hot+wet*.62,.002*hot*hot+wet*.12);
    plume.visible=wet>.01;
    plume.scale.z=wet*pulse;
    exhaust.uniforms.time.value=s.time+i;
    exhaust.uniforms.wet.value=wet;
  };
}

export function stores(parent:Parent,p:Paints,side:number,index:number,pos:V,tip=false,lift=.34):Animate {
  const main=group(parent,"station",pos);
  main.userData.pylon=(side<0?0:1)+index*2;
  main.userData.followsWing=true;
  const part=group(main,"store");
  part.userData.slot=(side<0?0:1)+index*2;
  if(!tip) {
    const bottom=.115,front=index===0?-.635:-.48,back=index===0?.73:.492;
    const top=Math.max(lift,.18);
    const swept=p.id==="F-20";
    const forward=swept?(index===0?-.286:-.149):front+.241;
    const rear=swept?(index===0?.423:.266):back;
    for (const s of [-1,1]){
      const x=s*.042;
      const face:[V,V,V,V]=[[x,top,forward],[x,top,rear],[x,bottom,back-.148],[x,bottom,front]];
      if(s<0)face.reverse();
      quad(main,p.plain,face);
      box(main,p.steel,[s*.051,.126,.02],[.019,.025,1.321],.006);
      rod(main,p.darkMetal,[x,bottom,front],[x,top,forward],.012,.02,6);
      for(const z of [-.324,.277])rod(main,p.darkMetal,[x,.154,z],[s*.055,.154,z],.017,.017,8);
    }
    quad(main,p.plain,[[-.042,top,forward],[.042,top,forward],[.042,bottom,front],[-.042,bottom,front]]);
    quad(main,p.plain,[[-.042,bottom,back-.148],[.042,bottom,back-.148],[.042,top,rear],[-.042,top,rear]]);
    quad(main,p.plain,[[-.042,top,rear],[.042,top,rear],[.042,top,forward],[-.042,top,forward]]);
    const length=index===0?1.84:1.507;
    box(main,p.darkMetal,[0,.122,.028],[.086,.035,length],.009);
    // Registration pads stay with the support after separation. Their
    // length follows the actual inboard rail rather than a global scale.
    for(const s of [-1,1]){
      const x=s*.044;
      box(main,p.frame,[x,.132,.018],[.009,.021,length-.084],.003);
      for(const z of [front+.281,back-.298]){
        const mid=lerp(top,bottom,.51);
        box(main,p.strut,[x,mid,z],[.006,(top-bottom)*.596,.134],.002);
        for(const v of [-1,1])for(const u of [-1,1]){
          const y=mid+v*(top-bottom)*.218;
          rod(main,p.steel,[x,y,z+.052*u],[x+s*.006,y,z+.052*u],.005,.005,6);
        }
        box(main,p.darkMetal,[x+.003*s,mid,z],[.006,.018,.063],.003);
      }
      for(let j=-3;j<=3;j++){
        const z=length*.114*j;
        rod(main,p.chrome,[x,.131,z],[x+s*.007,.131,z],.0047,.004,6);
      }
    }
  } else {
    box(main,p.darkMetal,[-side*.105,0,.186],[.092,.087,1.64],.018);
    for(const y of [-.046,.046])box(main,p.steel,[-side*.097,y,.187],[.068,.012,1.6],.004);
  }
  return s=>{
    const i=side<0?0:1;
    const state=s.mounts?.[2*index+i];
    part.visible=!!(s.stores[i]&(1<<index));
    part.position.z=state?.[1]===1?-.083*state[2]:0;
  };
}

// Visible beneath the exterior canopy. The pilot and seat stay in their own
// frame so head tracking does not move the cockpit or instrument panel.
export function ejectionSeat(parent:Parent,p:Paints,eye:V,mig:boolean,crew:boolean) {
  const drop=mig?.053:.047;
  const base=group(parent,"ejection seat",[eye[0],eye[1]-drop,eye[2]]);
  const mechanism=group(base,"headrest");
  // A tall slab through the Nanchang seat pan fouled the forward
  // trunnion. Terminate its backplate at the underside of the frame.
  const shallow=p.id==="J-12"||p.id==="J-7G";
  const back=shallow?.708:1.08;
  box(base,p.black,[0,.005-back*.5,.205],[.545,back,.21],.051).rotation.x=.167;
  box(base,p.seat,[0,shallow?-.42:-.495,.105],[.454,shallow?.563:.754,.097],.043).rotation.x=.167;
  box(mechanism,p.black,[0,-.018,.293],[.388,.381,.202],.052);
  box(base,p.seat,[0,.01,.191],[mig?.319:.368,.315,.064],.029);
  if(mig){
    // Rounded head pad with two low, dark side returns. Keep empty
    // space above the visor rather than two generic yellow arches.
    for(let i=-4;i<=4;i++){
      const x=i*.032;
      line(mechanism,p.harness,[[x,-.122,.158],[x,.016,.158],[x*.937,.128,.164]],.0018,6,2);
    }
    for(const d of [-1,1]){
      bulb(mechanism,p.black,[d*.179,-.112,.165],[.043,.066,.076],16);
      rod(mechanism,p.frame,[d*.177,-.111,.175],[d*.193,-.117,.105],.032,.037,18);
    }
  }
  // The short forward tubs sit over the nose wheel well. Keep the pan
  // and back cushion above its roof, leaving the side rails outboard.
  box(base,p.frame,[0,shallow?-.7:-.826,-.13],[.56,shallow?.048:.167,.573],shallow?.013:.045);
  box(base,p.seat,[0,shallow?-.661:-.718,-.132],[.51,shallow?.063:.132,.525],shallow?.019:.044);
  for(const s of [-1,1]) {
    rod(base,p.steel,[.209*s,shallow?-.708:-.935,shallow?.228:.192],[.209*s,.117,.361],.031);
    box(base,p.darkMetal,[.197*s,.026,.266],[.051,.193,.116],.021);
    if(!mig){
      const grip=[[s*.063,.129,.203],[s*.104,.188,.201],[s*.158,.163,.186],
                  [s*.165,.111,.15],[s*.145,.079,.199]] as V[];
      const arc=new T.CatmullRomCurve3(grip.map(v=>new T.Vector3(...v)));
      line(base,p.yellow,grip,.012,10,5);
      for(let i=1;i<7;++i){
        const t=i/7;
        rod(base,p.black,arc.getPoint(t-.032).toArray(),arc.getPoint(t+.032).toArray(),.0127,.0127,12);
      }
    }
    if(p.id==="J-12" && !crew){
      // Keep the shoulder webbing on the tilted backrest instead of
      // hanging a flat strap between the camera and the side console.
      const strap=group(base,"shoulder webbing",[.141*s,-.39,.067]);
      strap.rotation.x=.167;
      box(strap,p.harness,[0,0,0],[.046,.605,.012],.002);
      for(const edge of [-1,1])box(strap,p.darkMetal,[edge*.021,0,-.006],[.001,.596,.001]);
      for(const y of [.252,.014,-.221]){
        for(const edge of [-1,1]){
          box(strap,p.steel,[.026*edge,y,-.006],[.004,.038,.009],.001);
          box(strap,p.steel,[0,y+.017*edge,-.006],[.054,.005,.01],.001);
        }
      }
      box(strap,p.darkMetal,[0,-.283,-.007],[.053,.038,.017],.003);
      rod(strap,p.steel,[0,-.283,-.014],[0,-.283,-.022],.011,.009,12);
    }else if(!crew)box(base,p.harness,[.146*s,-.39,.013],[.064,.63,.026]).rotation.x=.16;
  }
  // Rail carriage, lower pack, headrest pack and seat pan firing handle.
  box(base,p.seat,[0,shallow?-.554:-.608,.316],[.397,shallow?.292:.349,.128],.044);
  box(base,p.darkMetal,[0,.056,.395],[.348,.247,.072],.024);
  line(base,p.yellow,[[-.076,-.714,-.381],[-.074,-.611,-.399],[0,-.589,-.403],
    [.074,-.611,-.399],[.076,-.714,-.381]],.012,8,5);
  for(const dir of [-1,1]){
    const x=dir*.215;
    rod(base,p.steel,[x,shallow?-.708:-.914,shallow?.293:.259],[x,.117,.432],.018);
    rod(base,p.black,[x,shallow?-.69:-.779,shallow?.295:.28],[x,-.425,.342],.031);
    box(base,p.darkMetal,[x,-.682,-.148],[.055,.106,.38],.015);
    for(let j=0;j<4;j++)
      box(base,p.black,[dir*.071,-.715+j*.028,-.394],[.026,.012,.024]).rotation.z=dir*.43;
  }
  if(crew)seatedFighter(group(base,"crew member",[0,drop,0]),p.id,drop);
  return base;
}
