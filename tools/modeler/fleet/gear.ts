// SPDX-License-Identifier: GPL-3.0-or-later
// Landing gear from data/gear/<ID>.json, the file tools/gear.py turns into
// the C++ table. Node labels and pivots follow native/rig.gd: "gear swing"
// pitches about +X then rolls about +Z at the trunnion, "oleo" slides along
// the strut and swivels about +Y, "wheel" spins about +X, and the doors
// rotate about +Z. gearPose() mirrors gear_pose() in aircombat/gear.hpp.
import * as T from "three";
import {batch,box,bulb,clamp,disc,group,line,mesh,ring,rod,tau,type V} from "../geometry";
import type {ExteriorId,Paints} from "../livery";
import type {Animate} from "../mechanics";

export interface GearWheel { radius:number; width:number; count:number; spacing:number; axles:number; axle_spacing:number }
export interface GearDoor { hinge:V; width:number; length:number; angle_deg:number }
export interface GearLeaf extends GearDoor { label:"inner leaf"|"forward leaf" }
export interface GearLeg {
  wheel:GearWheel;
  pivot:V;
  axle:V;
  oleo?:{stroke_m:number;tyre_bar:number};
  bogie?:{journal_height_m:number;pitch_deg:number;pitch_start:number;pitch_end:number;trail_deg?:number};
  upright_link?:V;
  retract:{pitch_deg:number;roll_deg:number;roll_sine_deg:number;swivel_deg:number;shorten_m:number;swivel_start?:number;swivel_end?:number};
  door?:GearDoor;
  leaves?:GearLeaf[];
  // Modeler-only shaping, never written to data/gear: stay scales the fore-aft
  // offset of the braces (default: the strut length), links the lateral offset
  // of the folding side links (default 1.1 for mains, .7 for the nose leg).
  stay?:number;
  links?:number;
  // lineSide mirrors the brake line across the strut (default +1); braceTop is the
  // height of the drag-brace head as a fraction of the strut length (default .085).
  lineSide?:number;
  braceTop?:number;
}
export interface GearSet { id:string; legs:[GearLeg,GearLeg,GearLeg,GearLeg?,GearLeg?,GearLeg?,GearLeg?] }

const rad=(deg:number)=>deg*(Math.PI/180);
const ramp=(t:number)=>{const u=clamp(t);return u*u*(3-2*u);};
const foldedAt=(travel:number)=>1-ramp((travel-.105)/.796);

export function gearPose(set:GearSet,leg:number,travel:number,compression=0){
  const g=set.legs[leg];
  if(!g)throw new Error(`${set.id}: no gear leg ${leg}`);
  const folded=foldedAt(travel);
  const doors=ramp(travel/.104);
  const leaves=doors*ramp((1-travel)/.143);
  const r=g.retract,b=g.bogie;
  const trail=rad(b?.trail_deg??0);
  const clearance=.5*(g.wheel.axles-1)*g.wheel.axle_spacing*Math.abs(Math.sin(trail));
  const hanging=clearance>0?trail*ramp((travel-.8)/.105)*(1-ramp(compression/clearance)):0;
  return {
    beam:hanging+(b?rad(b.pitch_deg)*ramp((folded-b.pitch_start)/(b.pitch_end-b.pitch_start)):0),
    pitch:rad(r.pitch_deg)*folded,
    roll:rad(r.roll_deg)*folded+rad(r.roll_sine_deg)*Math.sin(folded*Math.PI),
    swivel:rad(r.swivel_deg)*ramp((folded-(r.swivel_start??.08))/((r.swivel_end??.82)-(r.swivel_start??.08))),
    shorten:r.shorten_m*ramp((folded-.055)/.82),
    door:rad(g.door?.angle_deg??0)*doors,
    leaves:rad(g.leaves?.[0]?.angle_deg??0)*leaves,
    exposed:Math.cos(folded*Math.PI*.5),
  };
}

// Legs 0-2 hang under parts 13-15. Additional supports have their own
// rigid parent and an explicit telemetry index independent of their part id.
export function buildGear(parts:T.Group[],paint:Paints<ExteriorId>,set:GearSet,animate:Animate[],
                          options:{lamp?:boolean;auxParent?:T.Group}={}):void {
  const legs=set.legs as GearLeg[];
  if(legs.length<3||legs.length>7)throw new Error(`${set.id}: a gear set needs 3 to 7 legs`);
  for(let i=0;i<legs.length;++i){
    const aux=i>2;
    const parent=aux?(options.auxParent??parts[0]):parts[13+i];
    const side=aux?(legs[i].pivot[0]<0?-1:1):i===1?-1:1;
    buildLeg(parent,paint,set,i,side,aux,animate,options.lamp===true);
  }
}

function buildLeg(part:T.Group,p:Paints<ExteriorId>,set:GearSet,index:number,side:number,aux:boolean,
                  animate:Animate[],lamp:boolean){
  const g=set.legs[index]!,w=g.wheel;
  const link:V=g.upright_link??[0,0,0];
  const upright=link.some(v=>v!==0);
  const rise=g.bogie?.journal_height_m??0;
  const l=g.pivot[1]-g.axle[1]+link[1]-rise;
  if(!(l>0))throw new Error(`${set.id} leg ${index}: the axle must sit below the trunnion`);
  if(w.count!==1&&w.count!==2)throw new Error(`${set.id} leg ${index}: wheel count must be 1 or 2`);
  if(!Number.isInteger(w.axles)||w.axles<1||w.axles>3)throw new Error(`${set.id} leg ${index}: axles must be 1 to 3`);
  if(g.door&&g.door.angle_deg===0)throw new Error(`${set.id} leg ${index}: door angle must not be 0`);
  if(upright&&(g.retract.pitch_deg||g.retract.swivel_deg))
    throw new Error(`${set.id} leg ${index}: upright fork needs a pure roll hinge`);
  if(w.axles>1&&w.axle_spacing<=2*w.radius)
    throw new Error(`${set.id} leg ${index}: adjacent tyres overlap`);
  // The data specifies the first axle, not the midpoint of the beam.
  const reach=(w.axles-1)*w.axle_spacing;
  const sx=g.axle[0]-g.pivot[0]-link[0],sz=g.axle[2]-g.pivot[2]-link[2]+reach*.5;
  // Leave room for the inner tyre shoulders, the gland and the brake line.
  const clearance=w.spacing*.5-w.width*.51;
  if(w.count===2&&clearance<=0)throw new Error(`${set.id} leg ${index}: twin tyres overlap`);
  // The bogie beam carries the paired wheel loads. Its cylinder and
  // side links fit between the door liner and the lower spar cap.
  const fat=g.bogie?w.radius*.179:w.count===2&&w.axles===1?
    Math.min(w.radius*.245,(clearance-.002)/1.65):w.radius*.245;
  if(!(fat>0))throw new Error(`${set.id} leg ${index}: no space for strut`);
  const tag=(node:T.Group)=>{
    if(aux){node.userData.leg=index;node.userData.side=side;}
    return node;
  };
  const swing=tag(group(part,"gear swing",g.pivot));
  const oleo=tag(group(swing,"oleo",[sx,-l,sz]));
  oleo.userData.extension=l;
  const carrier=upright?tag(group(oleo,"upright fork")):g.bogie?tag(group(oleo,"bogie hinge")):oleo;
  if(g.bogie){
    // The journal is above both axle lines. Keep its pin on the piston,
    // and rotate the saddles and load beam with the two axle carriers.
    rod(oleo,p.steel,[-1.27*fat,0,0],[1.27*fat,0,0],fat*.67,fat*.67,20);
    for(const sign of [-1,1]){
      const x=sign*.89*fat;
      rod(carrier,p.strut,[x,0,0],[x,-rise,-reach*.36],fat*.34,fat*.4,14);
      rod(carrier,p.strut,[x,0,0],[x,-rise,reach*.36],fat*.34,fat*.4,14);
      rod(carrier,p.darkMetal,[x,0,0],[x+sign*fat*.27,0,0],fat*.81,fat*.81,20);
    }
  }
  if(upright)rod(carrier,p.strut,[0,0,0],link,fat*.55);
  const wheels:T.Group[]=[];
  // Outer cylinder, gland, collars and trunnion shaft stay with the swing.
  rod(swing,p.strut,[0,0,0],[sx*.86,-l*.56,sz*.86],fat*1.19,fat,16);
  rod(swing,p.strut,[sx*.86,-l*.56,sz*.86],[sx*.97,-l*.76,sz*.97],fat,fat*1.05,16);
  const shoulder=.045*l;
  const lip=g.oleo?l-shoulder-g.oleo.stroke_m:.775*l;
  rod(swing,p.darkMetal,[sx*.955,-lip+.06*l,sz*.955],[sx*.975,-lip,sz*.975],fat*1.15);
  for(const f of [.3,.62,.94])
    rod(swing,p.steel,[sx*.86*f,-l*.56*f,sz*.86*f],[sx*.86*f,-l*.56*f-fat*.35,sz*.86*f],fat*1.23);
  // The cross pin lies along the trunnion axis, so it stays put when the leg retracts.
  if(Math.abs(g.retract.pitch_deg)>Math.abs(g.retract.roll_deg)){
    // End the centre pin at the two fixed clevis faces. Offsetting
    // the pin from the axis made it orbit inside a solid journal.
    const reach=aux?.186:fat*2;
    rod(swing,p.darkMetal,[-reach,0,0],[reach,0,0],fat*.83);
  }else rod(swing,p.darkMetal,[0,0,-fat*2],[0,0,fat*2],fat*.83);
  // Chrome piston and its collar ride on the oleo.
  rod(oleo,p.chrome,[0,0,0],[0,l*.46,0],fat*.71,fat*.71,16);
  rod(oleo,p.strut,[0,l*.012,0],[0,shoulder,0],fat*1.1);
  // Drag brace, folding side links and the aft stay.
  const k=g.stay??l,spread=g.links??(index===0?.7:1.1);
  const aft=(index===0?-.29:.33)*k,ls=g.lineSide??1,head=g.braceTop??.085;
  rod(swing,p.strut,[sx*.74,-l*.51,sz],[sx*.28,l*head,sz+aft],fat*.5,fat*.64,12);
  rod(swing,p.darkMetal,[sx*.49,-l*.25,sz+aft*.56],[sx*.469,-l*.21,sz+aft*.63],fat*.74);
  for(const j of [-1,1]){
    const link=j*fat*spread;
    rod(swing,p.strut,[sx*.878+link,-l*.61,sz],[sx*.82+link,-l*.398,sz+k*.25],fat*.25,fat*.3,9);
    rod(swing,p.chrome,[sx*.82+link,-l*.398,sz+k*.25],[link,0,sz+k*.48],fat*.17,fat*.22,9);
    rod(swing,p.steel,[sx*.82+link-fat*.37,-l*.398,sz+k*.25],[sx*.82+link+fat*.37,-l*.398,sz+k*.25],fat*.3);
  }
  rod(swing,p.strut,[sx*.93,-l*.55,sz],[sx*.38,-l*.31,sz+k*.37],fat*.49);
  rod(swing,p.steel,[sx*.38,-l*.31,sz+k*.37],[0,0,sz+k*.34],fat*.42);
  rod(swing,p.strut,[0,0,sz+k*.34],[sx*.2,-l*.196,sz+k*.3],fat*.56);
  // Route the hydraulic connection to the fixed cylinder. There is no
  // brake pipe across the unbraked centre and nose tyres.
  line(swing,p.black,[[ls*fat*.84,0,0],[sx+ls*fat*1.46,-l*.505,sz],[sx+ls*fat*1.13,-lip+fat*.6,sz+fat*.7],
    [sx+ls*fat*.96,-lip+fat*.25,sz]],fat*.13,6,4);
  // Torque links on the piston.
  for(const s of [-1,1]){
    const x=s*fat*.68;
    rod(oleo,p.darkMetal,[x,l*.12,fat*.75],[x,l*.28,fat*2],fat*.23);
    rod(oleo,p.strut,[x,l*.28,fat*2],[x,l*.41,fat*.63],fat*.28);
    rod(oleo,p.chrome,[x-fat*.2,l*.28,fat*2],[x+fat*.2,l*.28,fat*2],fat*.3);
  }
  // Each axle has its own spin origin. A single rotating node at the beam
  // centre would lift one wheel pair and lower the other as the tyres roll.
  const half=w.count===2?w.spacing*.5:0;
  for(let k=0;k<w.axles;++k){
    const z=link[2]-reach*.5+k*w.axle_spacing;
    const wheel=tag(group(carrier,"wheel",[link[0],link[1]-rise,z]));
    wheels.push(wheel);
    for(const s of w.count===2?[-1,1]:[0])wheelUnit(wheel,p,w.radius,w.width,s*half);
    // Leave the axial bearing clearance between the non-rotating pin and the hub cap.
    const pin=w.count===2?half-w.width*.637:w.width*.6;
    rod(carrier,p.steel,[-pin,link[1]-rise,z],[pin,link[1]-rise,z],fat*.77,fat*.77,12);
  }
  if(w.axles>1){
    rod(carrier,p.strut,[link[0],link[1]-rise,link[2]-reach*.5],[link[0],link[1]-rise,link[2]+reach*.5],fat*.8,fat*.8,12);
    for(const {position:{x,y,z}} of wheels)rod(carrier,p.darkMetal,[x-fat*1.2,y,z],[x+fat*1.2,y,z],fat*1.05);
  }
  let lens:T.Group|undefined;
  if(lamp&&index===0){
    const lr=fat*1.25;
    const body=group(swing,"landing fixture",[sx*.553,-l*.36,sz*.553-fat-lr*.6]);
    rod(body,p.frame,[0,0,lr*.58],[0,0,-lr*.52],lr*.89,lr*1.13,24);
    ring(body,p.darkMetal,[0,0,-lr*.52],lr*1.03,lr*.11,24);
    bulb(body,p.glass,[0,0,-lr*.63],[lr*.92,lr*.92,lr*.19],16);
    lens=group(body,"runway lens",[0,0,-lr*.85]);
    disc(lens,p.light,[0,0,0],lr*.835,28).rotation.y=Math.PI;
    lens.visible=false;
  }
  // Doors hang on the part, not on the leg. The hinged plate extends toward
  // -sign(angle_deg); a leaf extends toward its side, or away for "forward".
  let panel:T.Group|undefined;
  if(g.door){
    panel=tag(group(part,"hinged door",g.door.hinge));
    plate(panel,p,-Math.sign(g.door.angle_deg),g.door.width,g.door.length);
  }
  const leaves:T.Group[]=[];
  for(const leaf of g.leaves??[]){
    const node=group(part,leaf.label,leaf.hinge);
    node.userData.side=side;
    tag(node);
    plate(node,p,leaf.label==="inner leaf"?side:-side,leaf.width,leaf.length);
    leaves.push(node);
  }
  animate.push(s=>{
    const k=gearPose(set,index,s.gear,s.compression[index]??0);
    swing.rotation.set(k.pitch,0,k.roll);
    oleo.position.y=-l+clamp((s.compression[index]??0)+k.shorten,0,l*.54);
    // Right steering rotates -Z toward +X. noseSteer already includes
    // centring during retraction. Only legacy poses need the travel ramp.
    const steer="noseSteer" in s && typeof s.noseSteer==="number"
      ?s.noseSteer:s.steer*.52*(1-foldedAt(s.gear));
    oleo.rotation.y=index===0?-steer:k.swivel;
    if(upright)carrier.rotation.z=-k.roll;
    if(g.bogie)carrier.rotation.x=k.beam;
    for(const wheel of wheels)wheel.rotation.x=-(s.wheel[index]??0);
    if(panel)panel.rotation.z=k.door;
    for(const leaf of leaves)leaf.rotation.z=k.leaves*side*(leaf.name==="inner leaf"?-1:1);
    if(lens)lens.visible=s.lamps&&s.gear>.995;
  });
}

function plate(parent:T.Group,p:Paints<ExteriorId>,dir:number,width:number,length:number){
  const k=Math.max(1,width*.9);
  box(parent,p.belly,[dir*width*.5,0,0],[width*.98,.024*k,length],.010*k);
  box(parent,p.strut,[dir*width*.5,.016*k,0],[width*.8,.015*k,length*.907]);
  for(let i=-1;i<=1;++i)box(parent,p.steel,[dir*width*.5,.024*k,i*length*.3],[width*.72,.026*k,.023*k]);
  rod(parent,p.darkMetal,[0,0,-length*.5],[0,0,length*.5],.014*k);
}

function wheelUnit(parent:T.Object3D,p:Paints<ExteriorId>,r:number,t:number,x:number){
  const m=group(parent,"hub",[x,0,0]);
  // A toroidal tyre with square shoulders and a recessed, vented rim.
  const path=[[-.51,.62],[-.51,.78],[-.44,.908],[-.33,.98],[-.21,.995],
              [-.19,.98],[-.16,.999],[-.03,1],[0,.985],[.03,1],[.16,.999],
              [.19,.98],[.21,.995],[.33,.98],[.44,.908],[.51,.78],[.51,.62]];
  const geo=new T.LatheGeometry(path.map(([a,b])=>new T.Vector2(b*r,a*t)),72);
  geo.rotateZ(-Math.PI/2);
  mesh(m,geo,p.rubber);
  rod(m,p.darkMetal,[-.47*t,0,0],[.47*t,0,0],.66*r,.66*r,28);
  for(const s of [-1,1]){
    rod(m,p.strut,[s*t*.47,0,0],[s*t*.49,0,0],.58*r,.55*r,28);
    ring(m,p.steel,[s*t*.49,0,0],.575*r,r*.036,28).rotation.y=Math.PI*.5;
    rod(m,p.steel,[s*t*.49,0,0],[s*t*.61,0,0],.256*r,.21*r,16);
    rod(m,p.darkMetal,[s*t*.61,0,0],[s*t*.635,0,0],.105*r);
    for(let i=0;i<10;++i){
      const a=i*tau/10;
      disc(m,p.black,[s*t*.5,r*.41*Math.cos(a),r*.41*Math.sin(a)],.074*r,8).rotation.y=s*Math.PI*.5;
      const b=a+.314;
      rod(m,p.chrome,[s*t*.49,.32*r*Math.cos(b),.32*r*Math.sin(b)],
        [s*t*.517,.32*r*Math.cos(b),.32*r*Math.sin(b)],.026*r,.026*r,6);
    }
  }
  batch(m);
}
