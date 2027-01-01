// SPDX-License-Identifier: GPL-3.0-or-later
// Xian H-6N 55334. Metres in the renderer's right/up/aft frame. This
// exterior contains the airframe and flight systems only.
import * as T from "three";
import {wiper} from "./wipers";
import {sectionPoint} from "./geometry";
import fleet from "../../data/fleet.json";
import shape from "../../data/shells/H-6N.json";
import gear from "../../data/gear/H-6N.json";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,ring,rod,station,
  type Rib,type Station,type V} from "./geometry";
import {beside,besidePod,socket,tongue,trackFairing} from "./travel";
import {stationBottomY,wingBottomY} from "./bays";
import {smoothLoft} from "./sections";
import {glaze,type Window} from "./glazing";
import {fitElevators,fitRudder} from "./liner_parts";
import {foldingLeg} from "./folding_gear";
import {aperture,closeBay,wingBearing} from "./pod_bays";
import {BadgerPaint,finUV,hullRange} from "./badger_finish";
import {badgerPower,badgerInterior} from "./badger_internal";
import {flightCrew} from "./badger_cockpit";
import type {Animate,JetPose} from "./mechanics";

const spec=fleet["H-6N"];
const wing=spec.plan.ribs as Rib[],plan=spec.plan;
const hull=smoothLoft(shape.barrel as Station[],5);
const pod=smoothLoft(shape.gearPod as Station[],5);
const [noseBreak,tailBreak]=shape.seams;
const names=["centre barrel","nose","tail","port root","starboard root","port wing","starboard wing",
  "D-30KP port","D-30KP starboard","left stabilizer","right stabilizer","vertical tail","reserve fin",
  "nose strut","left strut","right strut"];

function lower(x:number,z:number){
  const y=z<-5.?stationBottomY(hull,x,z):stationBottomY(pod,Math.abs(x)-spec.contact_m[3],z);
  if(y===null)throw Error("H-6N bay outside the skin "+[x,z]);
  return y;
}
function atRib(x:number):Rib{
  let k=1;while(k<wing.length-1&&wing[k][0]<x)k++;
  const a=wing[k-1],b=wing[k];
  return a.map((v,i)=>lerp(v,b[i],clamp((x-a[0])/(b[0]-a[0])))) as Rib;
}
function strip(a:number,b:number){
  return [atRib(a),...wing.filter(r=>r[0]>a&&r[0]<b),atRib(b)];
}

function continuousSeam(sheet:T.Mesh,side:number){
  // The pressure shell is closed at the material break for detached
  // pieces. Its narrow end cap must not bend the outer skin's normals.
  const split=wing[plan.division],x=split[0];
  const {position:v,normal:n}=sheet.geometry.attributes;
  function point(radius:number,t:number,face:number){
    const r=atRib(radius);
    const f=1.49*Math.sqrt(t)-.63*t-1.758*t*t+1.421*t**3-.5075*t**4+.012;
    return new T.Vector3(side*radius,r[3]+face*r[4]*f,lerp(r[1],r[2],t));
  }
  for(let i=0;i<v.count;i++){
    if(Math.abs(v.getX(i)-side*x)>.00001)continue;
    const t=clamp((v.getZ(i)-split[1])/(split[2]-split[1]));
    const f=Math.sign(v.getY(i)-split[3])||1;
    const dx=point(x+.006,t,f).sub(point(x-.006,t,f));
    const dz=point(x,clamp(t+.002),f).sub(point(x,clamp(t-.002),f));
    const normal=dz.cross(dx).normalize().multiplyScalar(f*side);
    if(normal.dot(new T.Vector3().fromBufferAttribute(n,i))<.5)continue; // the round end at a hinge
    n.setXYZ(i,normal.x,normal.y,normal.z);
  }
}

function windows(){
  const cuts:Window[]=[];
  for(const sign of [-1,1]){
    const pane=(pairs:[number,number][],radius=.021)=>{
      cuts.push({outline:pairs.map(([z,v])=>[z,sign*v]),rim:radius});
    };
    pane([[-14.24,.022],[-13.584,.029],[-13.477,.562],[-14.037,.744]]);
    pane([[-13.999,.789],[-13.404,.613],[-13.093,.779],[-13.683,1.103]]);
    pane([[-13.614,1.14],[-13.014,.813],[-12.63,.911],[-12.816,1.198]]);
    pane([[-12.754,1.203],[-12.56,.928],[-12.191,.958],[-12.224,1.214]]);
    pane([[-11.718,.998],[-11.29,1.012],[-11.318,1.218],[-11.742,1.212]],.018);
  }
  return cuts;
}

// The pilot sees the same transparent panes and probe in the exterior and
// the deck scene. Rig swaps them at the camera, without a solid duplicate.
export function badgerNose(root:T.Group,p:BadgerPaint,inside:boolean){
  const radome=group(root,"radome");
  loft(radome,p.black,hull.filter(r=>r[0]<=-15.048),76);
  disc(radome,p.black,[0,-.274,hull[0][0]],.017,18).rotation.y=Math.PI;
  hoop(radome,p.carbon,station(hull,-15.048),.009);
  const stop=inside?-10.755:noseBreak;
  const skin=loft(root,inside?p.console:p.body,hull.filter(r=>r[0]>=-15.048&&r[0]<=stop),88,
    [-Math.PI,Math.PI],[0,0,0],hullRange);
  const pane=p.glass.clone();
  pane.opacity=inside?.122:.589;
  pane.roughness=inside?.094:.168;
  glaze(skin,group(root,"glazing"),hullRange,windows(),pane,p.rubberSeal);
  // Retain the precise loft UVs on the removable hatch. In a release,
  // the same rendered part follows the detached body over the left seat.
  const [x,y,z]=shape.eye;
  // The perimeter gasket sits on the roof. Its round section used to
  // straddle both sides of the cut edge even with the hatch closed.
  const sealHeight=.0038;
  const hatch=group(root,"canopy hinge",[x,y+.42+sealHeight,z+.121]);
  // The hatch unseats above the roof on guides before it tilts.
  // Rotating around the centre alone pushed the aft lip into the skin.
  hatch.userData.motion={release_guide:[0,.49,0],tilt:.64};
  const cap=group(hatch,"curved escape hatch",[-x,-y-.42,-z-.121]);
  const outline:[number,number][]=[[-13.086,-.24],[-12.998,-.184],[-12.16,-.174],
    [-12.056,-.236],[-12.064,-.588],[-12.161,-.665],[-12.987,-.669],[-13.086,-.61]];
  glaze(skin,cap,hullRange,[{outline,rim:.0017}],inside?p.console:p.body,p.rubberSeal);
  for(const s of [-1,1]){
    const pin:V=[x+.22*s,y+.315,z-.271];
    rod(cap,p.rim,pin,[pin[0],pin[1]-.033,pin[2]],.013,.009,10);
    line(cap,p.trim,[[pin[0],pin[1],pin[2]],[pin[0],pin[1]-.034,pin[2]+.032],
      [pin[0],pin[1]-.034,pin[2]+.127],[pin[0],pin[1],pin[2]+.158]],.007,10,3);
  }
  if(!inside)aperture(skin,gear.legs[0],-1.705,-.201);
  const probe=group(root,"fixed refuelling probe");
  const rows=shape.receiver as Station[];
  loft(probe,p.bare,rows.slice(0,5),32);
  loft(probe,p.carbon,rows.slice(4,7),28);
  loft(probe,p.black,rows.slice(6),32);
  disc(probe,p.cavity,[0,.896,rows[0][0]],.041,24).rotation.y=Math.PI;
  for(const row of [1,3,5,7])hoop(probe,p.trim,rows[row],.006);
  for(const sign of [-1,1]){
    const pad=group(root,"air data fitting",[sign*1.152,-.272,-14.497]);
    pad.rotation.y=sign*.36;
    bulb(pad,p.bare,[0,0,0],[.067,.074,.121]);
    rod(pad,p.alloy,[0,0,0],[sign*.138,0,-.158],.018,.012,12);
    const atGlass=(z:number,u:number):V=>{
      const [xx,yy,zz]=sectionPoint(station(hull,z),sign*u);
      return [xx,yy+.023,zz-.024];
    };
    wiper(root,sign,atGlass(-14.145,.088),atGlass(-14.013,.605),
      atGlass(-13.664,.122),.914);
  }
  const blister=group(root,"chin fairing",[0,-1.123,-13.619]);
  bulb(blister,p.grey,[0,0,0],[.317,.369,.339]);
  bulb(blister,p.trim,[0,-.205,-.211],[.197,.161,.152]);
  ring(blister,p.alloy,[0,-.221,-.295],.113,.009,24);
}

export class BadgerCockpit{
  readonly root=new T.Group();
  constructor(p=new BadgerPaint()){
    this.root.name="H-6N.pit";
    const [x,y,z]=shape.eye;
    const deck=group(this.root,"cockpit structure",[-x,-y,-z]);
    badgerNose(deck,p,true);
    flightCrew(deck,p,true);
    batch(this.root);
  }
}

export class Badger{
  readonly root=new T.Group();
  readonly parts=names.map(s=>group(this.root,s));
  readonly motions:Animate[]=[];
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  constructor(readonly p=new BadgerPaint()){
    this.root.name="H-6N";
    if(spec.engine_count!==2||this.eye.some((x,i)=>Math.abs(x-shape.eye[i])>.0001))
      throw Error("Regenerate H-6N data and engine installation");
    this.fuselage();
    this.planes();
    this.tail();
    badgerPower(this.parts,p);
    badgerInterior(this.parts,p,hull,wing,plan.division);
    flightCrew(this.parts[1],p,false);
    for(const [i,leg] of gear.legs.entries()){
      closeBay(this.parts,p,pod,leg,i,lower,-.147,.079,i?.103:.063);
      this.motions.push(foldingLeg(this.parts[13+i],p,leg,i,lower,()=>p.belly,true));
    }
    batch(this.root);
  }
  pose(s:JetPose){for(const move of this.motions)move(s);}

  private fuselage(){
    const p=this.p,[middle,fore,tail]=this.parts;
    badgerNose(fore,p,false);
    const shell=(root:T.Group,a:number,b:number)=>
      loft(root,p.body,hull.filter(r=>r[0]>=a&&r[0]<=b),88,[-Math.PI,Math.PI],[0,0,0],hullRange);
    shell(middle,noseBreak,tailBreak);shell(tail,tailBreak,18.444);
    disc(tail,p.carbon,[0,.1345,18.444],.064,88).scale.y=.0695/.064;
    const skid=group(tail,"ventral skid cover");
    loft(skid,p.belly,[[13.845,.036,-.975,-.931],[14.082,.188,-1.038,-.864],
      [14.546,.157,-1.016,-.818],[14.978,.028,-.889,-.838]],24);
    for(const z of [-11.93,-9.845,-5.781,3.914,4.341,6.336]){
      const h=station(hull,z)[3]-.043;
      foil(z<noseBreak?fore:middle,p.bare,[[h,z-.129,z+.194,0,.084],[h+.304,z-.027,z+.123,0,.025]],1,{vertical:true});
    }
    for(const [z,h,s] of [[-7.217,.043,.372],[2.148,.05,.601],[9.085,-.041,.427]]){
      const y=station(hull,z)[3]+h;
      bulb(z>tailBreak?tail:middle,p.grey,[0,y,z],[s*.77,s*.49,s]);
    }
    for(const side of [-1,1]){
      const window=group(tail,"inspection pane",[side*1.208,.232,11.813]);
      box(window,p.trim,[0,0,0],[.026,.205,.432],.009);
      box(window,p.glass,[side*.017,0,0],[.012,.155,.383],.005);
    }
    const upper=bulb(fore,p.beacon,[0,1.644,-10.94],[.074,.069,.114]);
    const lowerLamp=bulb(tail,p.beacon,[0,-1.307,7.681],[.087,.066,.142]);
    upper.userData.live=lowerLamp.userData.live=true;
  }

  private planes(){
    const p=this.p,split=wing[plan.division][0],end=spec.span_m*.5;
    const [startGap,stopGap]=plan.flap_gap_m;
    for(const [n,side] of [-1,1].entries()){
      const inner=this.parts[3+n],outer=this.parts[5+n],leg=gear.legs[n+1];
      const hinge=plan.hinge;
      const skins:T.Mesh[]=[];
      const sheet=(root:T.Group,a:number,b:number,joints:Parameters<typeof foil>[4],tag="")=>{
        const support=tag?group(root,tag):root;
        if(tag){support.userData.hinge=hinge;support.userData.side=side;}
        const part=foil(support,p.wing[n],strip(a,b),side,{...joints,free:tag?joints?.free??beside("H-6N",tag):undefined,uvScale:end,chordUV:true});
        if(!tag)skins.push(part);
        if(root===inner&&!tag)aperture(part,leg,-1.991,.072);
        if(a===split||b===split)continuousSeam(part,side);
      };
      // Both intake ducts occupy the inboard volume. The fixed shoulder
      // starts at their outside wall, without a plate across the airstream.
      for(const [owner,x0,x1] of [[inner,3.013,split],[outer,split,end]] as const){
        sheet(owner,x0,x1,{...socket("H-6N",owner===inner?"flap":"aileron",hinge)});
      }
      const aft=tongue("H-6N","flap",hinge);
      // 8 mm between the flap and the fixed root, on top of what the flap gives way.
      sheet(inner,3.013,plan.flap_start_m-.004,aft);
      const near=(edge:number)=>besidePod(pod,spec.contact_m[3],edge);
      sheet(inner,plan.flap_start_m+.004,startGap-.011,{...aft,free:[true,near(startGap-.011)]},"flap");
      sheet(inner,startGap,stopGap,aft);
      sheet(inner,stopGap+.011,split,{...aft,free:[near(stopGap+.011),beside("H-6N","flap")[1]]},"flap");
      sheet(outer,split,end,tongue("H-6N","aileron",hinge),"aileron");
      const nacelle=group(inner,"wheel fairing",[side*spec.contact_m[3],0,0]);
      wingBearing(nacelle,leg);
      const cover=loft(nacelle,p.grey,pod,68);
      cover.position.x=side*spec.contact_m[3];
      aperture(cover,leg,-1.901,-.987);
      cover.position.x=0;
      const back=pod.at(-1)!;
      disc(nacelle,p.rim,[0,.5*(back[2]+back[3]),back[0]],back[1],28);
      for(const z of [1.162,2.474,4.783,5.324,5.973]){
        const section=station(pod,z);
        if(z<4.84)hoop(nacelle,p.wall,section,.006,-1.69,1.69,36);
        else hoop(nacelle,p.wall,section,.006);
      }
      for(const x of [3.73,6.328,8.438,10.912]){
        const rib=atRib(x),z=lerp(rib[1],rib[2],hinge);
        const h=wingBottomY(wing,x,z)??rib[3]-.122;
        const at:V=[side*x,h-.052,z],fixed=group(inner,"flap guide",at),slide=group(inner,"flap",at);
        slide.userData.side=side;slide.userData.hinge=hinge;
        trackFairing(fixed,slide,[p.grey,p.grey],{id:"H-6N",ribs:wing,hinge,side,at,skins,
          front:.689,tail:.02,depth:.135,width:.095});
      }
      const tip=group(outer,"wingtip nav light",[side*(end-.043),-.818,7.052]);
      tip.userData.followsWing=true;
      const lens=bulb(tip,n?p.starboard:p.port,[0,0,0],[.041,.089,.177]);
      lens.userData.live=true;
    }
  }

  private tail(){
    const p=this.p,fin=this.parts[11];
    fitRudder(fin,p,shape,this.motions,finUV);
    const span=shape.tailplane.at(-1)![0];
    fitElevators(this.parts,p,shape,this.motions,span,
      (span-shape.tailPin[0])*Math.hypot(1,shape.tailSlope,shape.elevatorSweep),.126);
    const cap=group(fin,"fin tip");
    for(const side of [-1,1]){
      const q:V=[side*.113,6.367,16.972];
      rod(cap,p.trim,q,[side*.169,6.388,17.376],.032,.026,12);
      line(cap,p.dark,[[side*.136,5.91,14.009],[side*.172,5.926,14.227],
        [side*.182,5.932,14.791]],.012,8,1);
    }
  }
}
