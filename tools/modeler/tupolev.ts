// SPDX-License-Identifier: GPL-3.0-or-later
// Tupolev Tu-154M, RA-85684. Metres, aircraft right/up/aft.
import * as T from "three";
import shape from "../../data/shells/Tu-154.json";
import landing from "../../data/gear/Tu-154.json";
import fleet from "../../data/fleet.json";
import {batch,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,quad,ring,rod,
  station,vec,type Face,type Rib,type Station,type V} from "./geometry";
import {beside,besidePod,socket,tongue,trackFairing} from "./travel";
import {contourPanel,handed,openWell,stationBottomY,wingBottomY} from "./bays";
import {glaze,type Window} from "./glazing";
import {smoothLoft} from "./sections";
import {fitElevators,fitRudder} from "./liner_parts";
import {TupolevPaint,finUV,range,sections} from "./tupolev_finish";
import {tupolevLeg} from "./tupolev_gear";
import {tupolevPower} from "./tupolev_power";
import {tupolevInterior} from "./tupolev_interior";
import type {Animate,JetPose} from "./mechanics";

const spec=fleet["Tu-154"],plan=spec.plan;
const wing=plan.ribs as Rib[];
const hull=smoothLoft(shape.barrel as Station[],4);
const pod=smoothLoft(shape.gearPod as Station[],4);
const [noseBreak,tailBreak]=shape.seams;
const names=["centre barrel","nose","tail","port root","starboard root","port wing","starboard wing",
  "D-30KU port","D-30KU starboard","left stabilizer","right stabilizer","vertical tail","reserve fin",
  "nose strut","left strut","right strut","D-30KU centre"];

function bottom(x:number,z:number){
  const y=z< -9.?stationBottomY(hull,x,z):stationBottomY(pod,Math.abs(x)-spec.contact_m[3],z);
  if(y===null)throw Error("Wheel fairing outside its station "+x+","+z);
  return y;
}
function panes(z0:number,z1:number){
  const cuts:Window[]=[];
  if(z0<noseBreak){
    for(const side of [-1,1]){
      const wind=(points:[number,number][],rim=.023)=>{
        cuts.push({outline:points.map(([z,angle])=>[z,angle*side]),rim});
      };
      wind([[-21.908,.017],[-21.354,.026],[-21.311,.494],[-21.785,.681]]);
      wind([[-21.755,.714],[-21.294,.525],[-20.967,.754],[-21.128,1.052]]);
      wind([[-21.056,1.072],[-20.901,.788],[-20.269,.922],[-20.124,1.153]]);
      wind([[-20.751,.628],[-20.597,.529],[-20.301,.719],[-20.319,.855]],.018);
    }
  }
  for(const z of sections)if(z>z0&&z<z1)for(const side of [-1,1]){
    const outline:[number,number][]=[];
    const rounded=(v:number)=>Math.sign(v)*Math.pow(Math.abs(v),.671);
    for(let j=0;j<14;j++){
      const t=j*Math.PI/7;
      outline.push([z+.112*rounded(Math.cos(t)),side*(1.409+.098*rounded(Math.sin(t)))]);
    }
    cuts.push({outline,rim:.012});
  }
  return cuts;
}

function ribAt(x:number):Rib{
  let j=1;
  while(j<wing.length-1&&wing[j][0]<x)j++;
  const a=wing[j-1],b=wing[j];
  return a.map((v,i)=>lerp(v,b[i],clamp((x-a[0])/(b[0]-a[0])))) as Rib;
}
function strip(a:number,b:number):Rib[]{
  return [ribAt(a),...wing.filter(r=>r[0]>a&&r[0]<b),ribAt(b)];
}
function edges(index:number){
  const {door,leaves}=landing.legs[index];
  const leaf=leaves[0];
  const a=door.hinge[2]-.5*door.length;
  const b=door.hinge[2]+.5*door.length;
  const c=leaf.hinge[2]-.5*leaf.length;
  const d=leaf.hinge[2]+.5*leaf.length;
  return [a-.009,(b+c)*.5,d+.009] as V;
}
function well(sheet:T.Mesh,index:number,wingPanel=false){
  const [a,,b]=edges(index);
  const leg=landing.legs[index],x=leg.axle[0],w=Math.abs(leg.door.hinge[0]-x)+.012;
  if(!index)openWell(sheet,[[-w,-2.24,a],[w,-.759,b]]);
  else if(wingPanel)openWell(sheet,handed(index===1?-1:1,[Math.abs(x)-w,-2.883,a],[Math.abs(x)+w,-.084,b]));
  else openWell(sheet,[[x-w,-2.19,a],[x+w,-1.125,b]]);
}

export class Tupolev {
  readonly root=new T.Group();
  readonly parts=names.map(s=>group(this.root,s));
  readonly p=new TupolevPaint();
  readonly motions:Animate[]=[];
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  constructor(){
    this.root.name="Tu-154";
    if(spec.engine_count!==3 || this.eye.some((v,i)=>Math.abs(v-shape.eye[i])>.0001))
      throw Error("Regenerate Tu-154M installation");
    this.airframe();
    this.wings();
    this.tail();
    tupolevPower(this.parts,this.p);
    tupolevInterior(this.parts,this.p,hull,wing,plan.division);
    for(let i=0;i<3;i++){
      this.wellWalls(i);
      this.motions.push(tupolevLeg(this.parts[13+i],this.p,i,bottom));
    }
    batch(this.root);
  }
  pose(s:JetPose){for(const motion of this.motions)motion(s);}

  private airframe(){
    const [middle,nose,tail]=this.parts,p=this.p;
    const segment=(group_:T.Group,a:number,b:number)=>{
      const sheet=loft(group_,p.body,hull.filter(r=>r[0]>=a&&r[0]<=b),80,
        [-Math.PI,Math.PI],[0,0,0],range);
      const cut=panes(a,b);
      if(cut.length)glaze(sheet,group(group_,"glazing"),range,cut,p.glass,p.trim);
      return sheet;
    };
    loft(nose,p.light,hull.filter(r=>r[0]<=-22.457),80);
    hoop(nose,p.trim,station(hull,-22.457),.008);
    disc(nose,p.light,[0,-.683,range[0]],.018,18).rotation.y=Math.PI;
    const front=segment(nose,-22.457,noseBreak);
    well(front,0);
    segment(middle,noseBreak,tailBreak);
    const stern=segment(tail,tailBreak,range[1]);
    openWell(stern,[[-.763,.713,shape.dorsalLoft[0][0]+.001],[.763,2.172,13.55]]);
    for(const side of [-1,1]){
      const probe=group(nose,"air probe");
      rod(probe,p.silver,[side*1.247,.065,-22.076],[side*1.474,.011,-22.366],.037,.022,12);
      rod(probe,p.alloy,[side*1.474,.011,-22.366],[side*1.474,.011,-22.771],.022,.012,10);
      bulb(probe,p.bare,[side*1.621,.116,-20.989],[.058,.059,.157]);
      const lamp=group(nose,"taxi fixture",[side*1.51,-.732,-20.115]);
      rod(lamp,p.trim,[0,0,.096],[side*.053,0,-.079],.092,.114,20);
      const glass=disc(lamp,p.glass,[side*.053,0,-.085],.098,24);
      glass.rotation.y=Math.PI;
    }
    for(const z of [-19.44,-10.183,3.614]){
      const part=z<noseBreak?nose:middle;
      foil(part,p.ivory,[[1.788,z-.161,z+.269,0,.068],[2.209,z-.057,z+.201,0,.018]],1,{vertical:true});
    }
    const beacon=bulb(middle,p.beacon,[0,1.928,-2.42],[.086,.069,.127]);
    beacon.userData.live=true;
    const keel=smoothLoft([[-5.131,.542,-1.858,-1.423],[-3.215,1.724,-2.021,-1.079,0,.762],
      [1.198,2.183,-2.068,-.917,0,.724],[3.882,1.994,-2.013,-.947,0,.804],
      [6.479,.617,-1.821,-1.248]],4);
    loft(middle,p.midnight,keel,54);
  }

  private wings(){
    const p=this.p,root=wing[0][0],divide=wing[plan.division][0],span=spec.span_m*.5;
    const [low,high]=plan.flap_gap_m;
    const le=.115,te=plan.hinge,near=(edge:number)=>besidePod(pod,spec.contact_m[3],edge);
    for(const [index,side] of [-1,1].entries()){
      const inner=this.parts[3+index],outer=this.parts[5+index];
      const skins:T.Mesh[]=[];
      for(const [parent,a,b] of [[inner,root,divide],[outer,divide,span]] as const){
        const add=(lo:number,hi:number,joints:Parameters<typeof foil>[4],label="",hinge=0.)=>{
          const carrier=label?group(parent,label):parent;
          if(label){carrier.userData.hinge=hinge;carrier.userData.side=side;}
          const sheet=foil(carrier,p.wing[index],strip(lo,hi),side,{...joints,free:label?joints?.free??beside("Tu-154",label):undefined,uvScale:span,chordUV:true});
          if(parent===inner&&!label){well(sheet,1+index,true);skins.push(sheet);}
        };
        const fore=tongue("Tu-154","leading edge",le),aft=tongue("Tu-154",parent===inner?"flap":"aileron",te);
        add(a,b,{...socket("Tu-154","leading edge",le),...socket("Tu-154",parent===inner?"flap":"aileron",te)});
        if(parent===inner){
          add(a,plan.slat_start_m-.008,fore);
          add(plan.slat_start_m+.008,b,fore,"leading edge",le);
          add(a,plan.flap_start_m-.008,aft);
          add(plan.flap_start_m+.008,low-.009,{...aft,free:[true,near(low-.009)]},"flap",te);
          add(low,high,aft);
          add(high+.009,b,{...aft,free:[near(high+.009),beside("Tu-154","flap")[1]]},"flap",te);
        }else{
          add(a,b,fore,"leading edge",le);
          add(a,b,aft,"aileron",te);
        }
      }
      const podOwner=group(inner,"wheel fairing",[side*spec.contact_m[3],0,0]);
      const plate=loft(podOwner,p.bare,pod,60);
      // The general cutter operates in body coordinates. Translate the
      // fairing temporarily, then leave its rest mesh in its owner frame.
      plate.position.x=side*spec.contact_m[3];
      well(plate,index+1);
      plate.position.x=0.;
      // The rounded tail of each landing-gear canoe has a real end cap.
      const cap=pod.at(-1)!;
      disc(podOwner,p.bare,[0,.5*(cap[2]+cap[3]),cap[0]],cap[1],32);
      for(const stationZ of [.68,1.392,6.343,7.312])hoop(podOwner,p.wall,station(pod,stationZ),.007);
      for(const radius of [3.584,7.132,10.772,13.34]){
        const r=ribAt(radius),pivot=lerp(r[1],r[2],te);
        const y=wingBottomY(wing,radius,pivot)??r[3]-.22;
        const at:V=[side*radius,y-.039,pivot];
        const support=group(inner,"fixed flap track",at),flap=group(inner,"flap",at);
        flap.userData.hinge=te;flap.userData.side=side;
        trackFairing(support,flap,[p.bare,p.silver],{id:"Tu-154",ribs:wing,hinge:te,side,at,skins,
          front:.864,tail:.344,depth:.205,width:.138});
      }
      for(const [u,v] of [[2.452,4.713],[6.935,9.241],[9.327,11.462],[11.515,13.982]])
        this.spoiler(inner,side,u,v);
      const tip=group(outer,"tip",[side*(span-.037),wing.at(-1)![3],7.991]);
      tip.userData.followsWing=true;
      const nav=bulb(tip,index?p.starboard:p.port,[0,0,.063],[.034,.059,.166]);
      nav.userData.live=true;
      // The lamp sits in the fixed root of the leading edge. The slats begin
      // outboard of it (RA-85684, from the right front; stations fitted to
      // the wheelbase and track in the same picture).
      const cone=group(inner,"wing landing lamps",[side*2.0,-.84,-5.125]);
      cone.userData.followsWing=true;
      bulb(cone,p.glass,[0,0,0],[.196,.138,.161]);
      ring(cone,p.bare,[0,0,-.116],.093,.013,24);
    }
  }

  private spoiler(owner:T.Group,side:number,x0:number,x1:number){
    const from=ribAt(x0),to=ribAt(x1),p=this.p;
    const point=(r:Rib,t:number,d=0.):V=>[
      side*r[0],r[3]+r[4]*(1.49*Math.sqrt(t)-.63*t-1.758*t*t+1.421*t**3-.5075*t**4+.012)+d,
      lerp(r[1],r[2],t)];
    const a=.533,b=.687;
    const pin=point(from,a,.021),axis=vec(point(to,a,.021)).sub(vec(pin)).multiplyScalar(side).normalize();
    const plate=group(owner,"dorsal brake",pin);
    plate.userData.axis=axis.toArray();plate.userData.extension=.765;plate.userData.side=1;
    const at=(r:Rib,t:number,d:number)=>vec(point(r,t,d)).sub(vec(pin)).toArray() as V;
    for(let k=0;k<8;k++){
      const u=lerp(a,b,k/8),v=lerp(a,b,(k+1)/8);
      for(const d of [.021,.008]){
        const face:Face=[at(from,u,d),at(from,v,d),at(to,v,d),at(to,u,d)];
        if((d<.01)!==(side<0))face.reverse();
        quad(plate,d>.01?p.bare:p.wall,face);
      }
      for(const r of [from,to]){
        const face:Face=[at(r,u,.021),at(r,u,.008),at(r,v,.008),at(r,v,.021)];
        if((r===to)!==(side<0))face.reverse();
        quad(plate,p.steel,face);
      }
    }
    for(const t of [a,b]){
      const face:Face=[at(from,t,.021),at(to,t,.021),at(to,t,.008),at(from,t,.008)];
      if((t===b)!==(side<0))face.reverse();
      quad(plate,p.trim,face);
    }
    this.motions.push(s=>plate.setRotationFromAxisAngle(axis,-.765*clamp(s.speedBrake)));
  }

  private tail(){
    const p=this.p,fin=this.parts[11];
    fitRudder(fin,p,shape,this.motions,finUV);
    const span=shape.tailplane.at(-1)![0];
    const shaft=(span-shape.tailPin[0])*Math.hypot(1,shape.tailSlope,shape.elevatorSweep);
    fitElevators(this.parts,p,shape,this.motions,span,shaft,.088);
    const crest=smoothLoft([[15.027,.051,6.896,7.015],[15.241,.212,6.723,7.118],
      [16.468,.359,6.574,7.24],[17.395,.386,6.483,7.181],[18.712,.308,6.521,7.106],
      [20.051,.126,6.693,6.947],[20.673,.025,6.749,6.799]],4);
    loft(fin,p.midnight,crest,32);
    const flash=bulb(fin,p.beacon,[0,7.124,17.212],[.089,.069,.153]);
    flash.userData.live=true;
    for(const side of [-1,1]){
      const aerial=group(fin,"VHF vane");
      rod(aerial,p.bare,[side*.112,6.849,17.204],[side*.346,7.036,17.893],.011,.008,10);
    }
  }

  private wellWalls(i:number){
    const p=this.p,leg=landing.legs[i],nose=i===0;
    const [a,b,c]=edges(i),x=leg.axle[0];
    const w=Math.abs(leg.door.hinge[0]-x);
    const ceiling=(u:number,z:number)=>{
      if(nose)return -.639;
      const [,,lo,hi]=station(pod,z);
      return Math.min(-.55,lo+hi-bottom(u,z)-.058);
    };
    const boxFrame=group(this.parts[13+i],"wheel well");
    const h=group(this.parts[nose?1:2+i],"door stop");
    const rim=(l:number,r:number,z0:number,z1:number,inset=.063)=>{
      contourPanel(h,p.wall,p.trim,[0,0,0],l,r,z0,z1,(q,z)=>bottom(q,z)+inset,.009,
        Math.max(3,Math.ceil((r-l)*23)),Math.max(3,Math.ceil((z1-z0)*8)));
    };
    for(const edge of [a,c]){
      rim(x-w-.032,x+w+.032,edge-.061,edge+.061);
      const z=edge+(edge===a?-.016:.016);
      for(let j=0;j<32;j++){
        const q=lerp(x-w,x+w,j/32),r=lerp(x-w,x+w,(j+1)/32);
        quad(boxFrame,p.wall,[[q,ceiling(q,z),z],[r,ceiling(r,z),z],
          [r,bottom(r,z)+.103,z],[q,bottom(q,z)+.103,z]]);
      }
    }
    for(const d of [-1,1]){
      const y=x+d*w;
      rim(y-.022,y+.022,a-.012,c+.012);
      // The transverse seal ends short of the hinge axis to allow both
      // leaves to move separately. Return the fixed stop into that corner.
      const tab=y-d*.073;
      rim(Math.min(tab,y),Math.max(tab,y),b-.032,b+.032,.085);
      for(let j=0;j<42;j++){
        const u=lerp(a,c,j/42),v=lerp(a,c,(j+1)/42);
        quad(boxFrame,p.wall,[[y,ceiling(y,u),u],[y,ceiling(y,v),v],
          [y,bottom(y,v)+.084,v],[y,bottom(y,u)+.084,u]]);
      }
    }
    const top=group(boxFrame,"ceiling");
    contourPanel(top,p.wall,p.wall,[0,0,0],x-w,x+w,a-.016,c+.016,ceiling,.012,36,62);
    for(const t of [.06,.26,.46,.67,.916]){
      const z=lerp(a,c,t);
      line(boxFrame,p.gear,Array.from({length:17},(_,k)=>{
        const u=lerp(x-w+.016,x+w-.016,k/16);return [u,ceiling(u,z)-.016,z] as V;
      }),.011,7,1);
    }
  }
}
