// SPDX-License-Identifier: GPL-3.0-or-later
// Independently fitted single-seat J-10A. Body axes are right/up/aft in
// metres. The shell, front wing bearings and wheel paths also feed contact.
import * as T from "three";
import fleet from "../../data/fleet.json";
import planforms from "../../data/planforms.json";
import shell from "../../data/shells/J-10A.json";
import gear from "../../data/gear/J-10A.json";
import {batch,box,bulb,clamp,disc,foil,clearEnds,group,hoop,lerp,line,loft,mesh,quad,ring,rod,smooth,vec,
  station,verticalHinge,type Rib,type Station,type V,ribsBetween} from "./geometry";
import {beside,RUDDER,socket,tongue} from "./travel";
import {handed,openSlot,openWell,profilePanel,sectionY,loftSection,stationBottomY,wingBottomY,type PanelRow} from "./bays";
import {smoothLoft} from "./sections";
import type {Animate,JetPose} from "./mechanics";
import {DragonFinish} from "./firebird_finish";
import {lineBay,type Plan} from "./skew_bay";
import {dragonGear,dragonSill,noseSill,wheelSlot} from "./firebird_gear";
import {dragonCanopy,dragonSeat} from "./firebird_cockpit";
import {dragonInterior,dragonNozzle} from "./firebird_interior";

const spec=fleet["J-10A"],wing=planforms["J-10A"];
const plan=wing.ribs as Rib[];
const shells=shell.barrel as Station[];
const seam=shell.seams;
const limits:[number,number]=[-8.43,5.57];
const steps=80;
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","AL-31FN","unused port","left foreplane","right foreplane","vertical tail",
  "unused fin","nose strut","left strut","right strut"];

// The canopy, dorsal spine and inlet are independent skins. Their combined
// section is recorded in the contact envelope. Cut the pressure cell in the
// upper barrel instead of allowing the instrument panel to pierce the shell.
const hull=smoothLoft(shells.slice(2,-1).map(row=>{
  const [z,w,b,t,x=0,k=1]=row;
  let top=t,lo=b;
  if(z>=-6.45 && z<1.82)top=Math.min(t,.735+.043*Math.exp(-((z+1.8)**2)*.21));
  if(z>=-5.572 && z< -2.15){
    const t=clamp((z+4.802)/2.63);
    lo=lerp(-.124,-.758,t*t*(3.-2.*t));
  }
  return [z,w,lo,top,x,k] as Station;
}),4);
const intake=smoothLoft(shell.intake as Station[],4);
// The passage carries 112 kg/s below choking, 0.46 m2 square to the flow.
// It stays under the pressure tub, then climbs over the nose wheel bay.
const inner:Station[]=[[-5.441,.579,-.701,-.269,0,.356],
  [-5.215,.562,-.689,-.246,0,.375],[-4.802,.556,-.664,-.205,0,.40],
  [-4.5,.560,-.610,-.108,0,.45],[-4.28,.565,-.575,-.035,0,.48],
  [-4.13,.568,-.555,.065,0,.50],[-3.95,.572,-.400,.225,0,.50],[-3.8,.574,-.360,.240,0,.51],
  [-3.5,.575,-.275,.275,0,.54],[-3.22,.578,-.182,.352,0,.58],
  [-2.661,.572,-.158,.365,0,.67],[-1.876,.553,-.162,.385,0,.77],
  [-1.241,.529,-.178,.412,0,.87],[-.26,.495,-.190,.448,0,.93],
  [.747,.482,-.265,.480,0,.98],[1.584,.483,-.393,.565],[2.091,.486,-.4,.572]];
const channel=smoothLoft(inner,4);
/** Negative inside the inlet passage. */
function inPassage(x:number,z:number,y:number){
  const [,w,lo,hi,,k=1]=station(channel,z-lipLag(z,y));
  return Math.pow(Math.abs(x)/(w+.003),2/k)+Math.pow(Math.abs(y-(lo+hi)*.5)/((hi-lo)*.5+.003),2/k)-1;
}
// The lower lip sits behind the upper one. The offset fades within a metre.
function lipLag(z:number,y:number){
  return clamp((-y-.217)/.514)*.466*clamp(1.-(z+5.444)/1.04);
}
// Crown of the body between the hood and the fin, from the side outlines of
// three aircraft of the display team. The skin swells into it on both sides.
const crest=smoothLoft([[-3.95,0,0,1.06],[-3.5,0,0,1.066],[-3.22,0,0,1.064],[-2.72,0,0,1.056],[-2.15,0,0,1.032],
  [-1.73,0,0,1.004],[-1.19,0,0,.947],[-.77,0,0,.906],[-.16,0,0,.852],[.65,0,0,.795],
  [1.28,0,0,.773],[1.82,0,0,.779]],4);
const glass=smoothLoft(shell.hood as Station[],4);
const flank=(z:number)=>lerp(.63,.42,smooth((z+1.2)/2.8));
function swell(x:number,z:number){
  const u=Math.abs(x)/flank(z);
  if(u>=1||z<=-3.95||z>=1.82)return 0.;
  const rise=Math.max(0.,station(crest,z)[3]-station(hull,z)[3]);
  // Beside the hood only the shoulders rise, clear of the moving frame.
  const beside=z< -3.44?smooth((Math.abs(x)-station(glass,Math.min(z,-3.52))[1]-.03)/.13):1.;
  const free=lerp(beside,1.,smooth((z+3.5)/.4));
  return rise*free*smooth((z+3.95)/1.07)*smooth((1.82-z)/.7)*Math.cos(u*Math.PI*.5)**2;
}
const ridge=(x:number,z:number)=>sectionY(loftSection(hull,steps,z,x<0?-1:1),x,true)+swell(x,z);
function saddle(skin:T.Mesh){
  const pos=skin.geometry.attributes.position,normal=skin.geometry.attributes.normal;
  const n=new T.Vector3();
  for(let i=0;i<pos.count;i++){
    const x=pos.getX(i),z=pos.getZ(i),y=pos.getY(i);
    if(y<.3)continue;
    const fx=(swell(x+.002,z)-swell(x-.002,z))/.004,fz=(swell(x,z+.002)-swell(x,z-.002))/.004;
    pos.setY(i,y+swell(x,z));
    n.fromBufferAttribute(normal,i);
    n.set(n.x-fx*n.y,n.y,n.z-fz*n.y).normalize();
    normal.setXYZ(i,n.x,n.y,n.z);
  }
}
function ventral(x:number,z:number){
  const values=[stationBottomY(hull,x,z),stationBottomY(intake,x,z),wingBottomY(plan,Math.abs(x),z)]
    .filter((q):q is number=>q!==null);
  if(!values.length)throw new Error("Unbounded J-10A door at "+x+","+z);
  return Math.min(...values);
}

// The normal to both mating end faces is the inclined rotation axis.
// Without this compensation a chordwise tip of the root face can travel
// across the fixed shoulder even if the neutral pose shows a clear gap.
function squareToPin(panel:T.Mesh,pivot:V,side:number,span:number,pin:V,p:DragonFinish,moving:boolean){
  const pos=panel.geometry.attributes.position;
  const section:T.Vector2[]=[];
  const slope=shell.tailSlope;
  const h=pin[1]+(span-Math.abs(pin[0]))*slope;
  for(let i=0;i<pos.count;i++){
    const x=pos.getX(i)+pivot[0],y=pos.getY(i)+pivot[1];
    const blend=smooth(1-Math.abs(Math.abs(x)-span)/.156);
    pos.setX(i,x-pivot[0]-side*slope*(y-h)*blend);
    if(Math.abs(Math.abs(x)-span)<1e-5)section.push(new T.Vector2(pos.getZ(i)+pivot[2],y));
  }
  panel.geometry.computeVertexNormals();
  // Trace the generated upper profile forward-to-aft, then return on
  // the lower one. Cut a circular bore normal to the shaft.
  const half=section.length/2;
  const boundary=new T.Shape([...section.slice(0,half),...section.slice(half).reverse()]);
  const bore=new T.Path();
  bore.absellipse(pin[2],h,.022,.022/Math.hypot(1,slope),0,Math.PI*2,false,0);
  boundary.holes.push(bore);
  const cap=new T.ShapeGeometry(boundary,12);
  const corners=cap.attributes.position;
  for(let i=0;i<corners.count;i++){
    const y=corners.getY(i),z=corners.getX(i);
    corners.setXYZ(i,side*(span-slope*(y-h))-pivot[0],y-pivot[1],z-pivot[2]);
  }
  if((side>0)!==moving)cap.index!.array.reverse();
  cap.computeVertexNormals();
  mesh(panel.parent!,cap,moving?p.steel:p.slate);
}

function fanBearing(p:DragonFinish,parent:T.Group,leaf:T.Group,pin:V,side:number){
  const bearing=group(parent,"foreplane journal",pin);
  const along=(d:number):V=>[side*d,d*shell.tailSlope,0];
  const sleeve=group(bearing,"bearing housing");
  sleeve.userData.internals=true;
  rod(sleeve,p.steel,along(-.224),along(-.032),.046,.032,24,true);
  rod(sleeve,p.dark,along(-.033),along(.005),.031,.028,24,true);
  // An inset race and a coaxial shaft finish within the two local skins.
  // The shaft is part of the rotating assembly, the race stays on its seat.
  rod(leaf,p.steel,along(-.015),along(.053),.019,.021,22);
  for(const d of [.006,.012]){
    const race=ring(bearing,p.dark,along(d),.024,.0024,24);
    race.quaternion.setFromUnitVectors(new T.Vector3(0,0,1),vec(along(1)).normalize());
  }
  const fairing=foil(parent,p.slate,[[.495,-4.382,-2.118,.377,.168],
      [.648,-4.358,-2.135,.401,.145],[.754,-4.302,-2.157,.413,.129],
      [.804,-4.257,-2.186,.419,.121]],side,{openSpan:[false,true]});
  squareToPin(fairing,[0,0,0],side,.804,pin,p,false);
}

function brake(parent:T.Group,p:DragonFinish,skin:T.Mesh,side:number,upper:boolean):Animate {
  const fore=upper?4.046:4.012,aft=upper?5.128:5.052;
  const lo=upper?.196:.065,hi=upper?.543:.489;
  const sense=upper?1:-1;
  const opening=handed(side,[lo-.006,upper?.19:-.97,fore-.005],[hi+.006,upper?1.055:-.18,aft+.005]);
  openWell(skin,opening);
  const profile=(extra:number)=>{
    const grid:PanelRow[]=[];
    for(let j=0;j<=28;j++){
      const z=lerp(fore-extra,aft+extra,j/28),section=loftSection(hull,steps,z,side);
      const row:PanelRow={z,pts:[],nrm:[]};
      for(let i=0;i<=14;i++){
        const x=side*lerp(lo-extra,hi+extra,i/14);
        const y=sectionY(section,x,upper);
        const slope=(sectionY(section,x+.001,upper)-sectionY(section,x-.001,upper))/.002;
        const length=Math.hypot(1.,slope);
        row.pts.push([x,y]);
        row.nrm.push([-sense*slope/length,sense/length]);
      }
      grid.push(row);
    }
    return grid;
  };
  const rows=profile(0);
  // A straight hinge tangent to the leading contour seats both bearings
  // outside the convex shell. A horizontal hinge through the middle of
  // this curved skin drives its inboard corner through the fuselage.
  const edge=rows[0].pts;
  const slope=(edge[14][1]-edge[0][1])/(edge[14][0]-edge[0][0]);
  const y=sense*Math.max(...edge.map(([x,h])=>sense*(h-slope*(x-edge[7][0]))));
  const pivot:V=[edge[7][0],y+sense*.004,fore];
  const axis=new T.Vector3(1,slope,0).normalize();
  const panel=group(parent,"dorsal brake",pivot);
  panel.userData.side=sense;
  panel.userData.extension=upper?.884:.721;
  panel.userData.axis=axis.toArray();
  profilePanel(panel,p.slate,p.wall,pivot,rows,.013,.0018);
  // Carry the return flanges under the full rim of the opening, including
  // the relief for the rotating panel. Keep the actuator well closed.
  const seat=group(parent,"brake saddle",pivot);
  const frame=profile(.009);
  const ribs=frame.map(r=>({z:r.z,nrm:r.nrm,pts:r.pts.map(([x,y])=>[x,y-.081*sense] as [number,number])}));
  profilePanel(seat,p.cavity,p.wall,pivot,ribs,.007,0.);
  for(const edge of [0,14]){
    for(let j=1;j<frame.length;j++){
      const a=frame[j-1],b=frame[j];
      const [x,y]=a.pts[edge],v=b.pts[edge][1];
      quad(parent,p.wall,[[x,y,a.z],[x,v,b.z],[x,v-.081*sense,b.z],[x,y-.081*sense,a.z]]);
    }
  }
  for(const end of [0,frame.length-1]){
    const r=frame[end];
    for(let k=0;k<14;k++){
      const [x,y]=r.pts[k],[u,v]=r.pts[k+1];
      quad(parent,p.wall,[[x,y,r.z],[u,v,r.z],[u,v-.081*sense,r.z],[x,y-.081*sense,r.z]]);
    }
  }
  for(const k of [3,11]){
    const point=(x:number):V=>[x,pivot[1]+slope*(x-pivot[0]),fore];
    const x=edge[k][0];
    rod(parent,p.steel,point(x-.021),point(x+.021),.009,.009,10);
    const path=rows.slice(2,-2).map(r=>[r.pts[k][0]-pivot[0],r.pts[k][1]-pivot[1]-.022*sense,r.z-fore] as V);
    line(panel,p.dark,path,.006,6,1);
  }
  const mount=(i:number,depth:number):V=>[
    0,rows[i].pts[7][1]-pivot[1]-sense*depth,rows[i].z-fore];
  const base=mount(24,.053),eye=mount(10,.039);
  const stroke=sense*panel.userData.extension;
  const barrel=group(seat,"brake cylinder",base),piston=group(seat,"brake piston",eye);
  const sleeve=.414,shaft=.399;
  for(const joint of [barrel,piston]){
    joint.userData.motion={base,eye,stroke,minLength:sleeve+.014,maxLength:sleeve+shaft-.024};
    joint.userData.axis=axis.toArray();
  }
  for(const [at,point] of [[seat,base],[panel,eye]] as const){
    const a=vec(point).addScaledVector(axis,-.043),b=vec(point).addScaledVector(axis,.043);
    rod(at,p.steel,a.toArray(),b.toArray(),.013,.013,12);
    for(const x of [-.038,.038]){
      const loc=vec(point).addScaledVector(axis,x);
      rod(at,p.frame,loc.toArray(),loc.add(new T.Vector3(0,(at===panel?1:-1)*sense*.031,0)).toArray(),.009,.012,9);
    }
  }
  rod(barrel,p.steel,[0,0,0],[0,sleeve,0],.021,.018,14);
  rod(barrel,p.dark,[0,sleeve-.016,0],[0,sleeve,0],.022,.022,14);
  rod(piston,p.chrome,[0,-shaft,0],[0,0,0],.011,.011,14);
  return s=>{
    panel.setRotationFromAxisAngle(axis,-stroke*s.speedBrake);
    piston.position.copy(vec(eye).applyQuaternion(panel.quaternion));
    barrel.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),piston.position.clone().sub(barrel.position).normalize());
    piston.quaternion.copy(barrel.quaternion);
  };
}

export class Firebird {
  readonly root=new T.Group();
  readonly parts=names.map(n=>group(this.root,n));
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  readonly finish=new DragonFinish();
  readonly motions:Animate[]=[];
  constructor(){
    this.root.name="J-10A";
    if(this.eye.some((v,i)=>Math.abs(v-shell.eye[i])>.0001))throw Error("Regenerate the J-10A pilot reference");
    this.barrel();
    this.inlet();
    this.surfaces();
    this.tail();
    this.motions.push(dragonCanopy(this.parts[1],this.finish,[0,0,0],false,hull,ridge));
    dragonSeat(this.parts[1],this.finish,this.eye);
    dragonNozzle(this.parts[7],this.finish);
    dragonInterior(this.parts,this.finish,hull,plan);
    for(let i=0;i<3;i++)this.motions.push(dragonGear(this.parts[13+i],this.finish,i,ventral));
    batch(this.root);
  }
  pose(state:JetPose){for(const fn of this.motions)fn(state);}

  private barrel(){
    const [body,nose,aft]=this.parts,p=this.finish;
    const arc:[number,number]=[-Math.PI,Math.PI];
    const segment=(part:T.Group,start:number,end:number,coat=p.body)=>
      loft(part,coat,hull.filter(r=>r[0]>=start&&r[0]<=end),steps,arc,[0,0,0],limits);
    segment(nose,hull[0][0],-6.91,p.radome);
    const front=segment(nose,-6.91,seam[0]);
    const centre=segment(body,seam[0],seam[1]);
    // Paint ends .4 m ahead of the hinge ring. The bare engine casing behind
    // it has the same contour (landing photographs of 01, 04 and 05).
    const bare=hull.find(r=>r[0]>5.2)![0];
    const tail=segment(aft,seam[1],bare);
    segment(aft,bare,hull.at(-1)![0],p.casing);
    // The skin turns in onto the exhaust collar, 1 mm clear of it.
    const end=hull.at(-1)!,[cx,cy]=shell.nozzle;
    loft(aft,p.casing,[end,[end[0]+.012,.5885,cy-.5885,cy+.5885,cx]],steps);
    hoop(aft,p.dark,station(hull,bare),.006);
    saddle(front);saddle(centre);
    openWell(front,[[-.315,.526,-5.971],[.315,.936,-3.923]]);
    // The curved intake starts below the pressure cell. Trim the lower
    // return of the barrel where it would otherwise cross the flow path.
    openWell(front,[[-.65,-.70,-4.785],[.65,.40,seam[0]]],false,undefined,undefined,[inPassage]);
    for(const skin of [front,centre])
      openWell(skin,[[-.244,-.955,-4.1475],[.244,-.183,-2.4945]],true);
    for(const s of [-1,1]){
      openWell(centre,handed(s,[.025,-.955,-.662],[1.089,-.215,1.018]),true);
      this.motions.push(brake(aft,p,tail,s,true),brake(aft,p,tail,s,false));
    }
    // Pitot base and pressure vanes are separate from the grey radome.
    rod(nose,p.radome,[0,.054,-8.429],[0,.054,-8.522],.046,.024,24);
    rod(nose,p.steel,[0,.054,-8.515],[0,.054,-8.826],.025,.017,20);
    rod(nose,p.chrome,[0,.054,-8.822],[0,.054,spec.nose_m],.017,.0043,16);
    hoop(nose,p.dark,station(hull,-6.91),.0054);
    for(const s of [-1,1]){
      rod(nose,p.dark,[s*.427,.009,-6.917],[s*.564,.003,-6.872],.017,.007);
      const fair=group(nose,"angle vane",[s*.551,.017,-6.748]);
      bulb(fair,p.light,[0,0,0],[.024,.029,.086]);
      rod(fair,p.steel,[0,0,0],[s*.047,0,-.074],.006,.003,8);
      bulb(nose,p.light,[s*.647,.284,-3.973],[.068,.053,.189]);
    }
    // Pressure frame under the rear edge of the hood. It dives into the
    // rising skin of the body a metre further aft.
    loft(nose,p.slate,smoothLoft([[-3.498,.235,.545,1.066],[-3.22,.243,.547,1.062],
      [-2.96,.244,.549,1.045],[-2.7,.231,.553,1.005],[-2.4,.19,.56,.93]],4),32);
    for(const s of [-1,1]){
      line(body,p.light,Array.from({length:41},(_,i)=>{
        const z=lerp(-2.35,1.1,i/40),x=s*lerp(.17,.11,i/40);
        return [x,ridge(x,z)-.001,z] as V;
      }),.0045,6,1);
      rod(nose,p.steel,[.278*s,.615,-3.473],[.279*s,.895,-3.60],.015,.012);
    }
    // Aerials along the crown in the order of the side photographs: satellite
    // patch, small hook, tall swept blade and a stub.
    bulb(nose,p.light,[0,1.066,-3.17],[.115,.024,.18],20);
    foil(group(body,"dorsal hook"),p.dark,[[1.035,-2.93,-2.80,0,.10],[1.17,-2.86,-2.78,0,.08]],1,{vertical:true,uvScale:1.1});
    const aerial=group(body,"dorsal blade");
    foil(aerial,p.light,[[.945,-1.335,-1.125,0,.13],[1.306,-1.165,-1.062,0,.09]],1,{vertical:true,uvScale:1.1});
    rod(body,p.light,[0,ridge(0,-.44)-.01,-.44],[0,ridge(0,-.44)+.05,-.43],.028,.012,14);
    for(const z of [seam[0],seam[1],5.465]){
      // The forward joint stops at the walls of the nose-wheel well.
      // A full hoop would saw through the strut as the leg moved aft.
      const end=z<0?Math.PI-.274:Math.PI;
      hoop(z<0?nose:aft,p.dark,station(hull,z),.004,-end,end,steps);
    }
  }

  private inlet(){
    const [core,nose]=this.parts,p=this.finish;
    const duct=group(nose,"intake duct");
    const flare=(surface:T.Mesh)=>{
      const geo=surface.geometry;
      const pos=geo.attributes.position;
      for(let i=0;i<pos.count;i++){
        const z=pos.getZ(i),y=pos.getY(i);
        pos.setZ(i,z+lipLag(z,y));
      }
      geo.computeVertexNormals();
    };
    const arc:[number,number]=[-Math.PI,Math.PI];
    for(const [part,rows] of [[duct,intake.filter(r=>r[0]<=seam[0])],
          [core,intake.filter(r=>r[0]>=seam[0])]] as const){
      const lower=loft(part,p.belly,rows,64,arc,[0,0,0],limits);
      flare(lower);
      openWell(lower,[[-.244,-.956,-4.1475],[.244,-.331,-2.4945]],true);
      // Inside the fuselage the passage rises through the roof of the cowl.
      openWell(lower,[[-.65,-.60,-4.785],[.65,.50,-2.10]],false,undefined,undefined,[inPassage]);
    }
    const lip=intake[0];
    flare(loft(duct,p.steel,[lip,inner[0]],64));
    flare(loft(duct,p.wall,channel.slice(0,5),64));
    const joint=channel.findIndex(q=>q[0]>=seam[0]-1e-6);
    flare(loft(duct,p.cavity,channel.slice(4,joint+1),64));
    loft(group(core,"intake duct"),p.cavity,channel.slice(joint),64);
    // The passage closes the rear of the diverter slot, between cowl and belly.
    // Its outer face is painted there. The skins are cut 3 mm outside the wall.
    flare(loft(group(duct,"intake shoulder"),p.belly,channel.filter(q=>q[0]>-4.85&&q[0]< -3.4)
      .map(([z,w,lo,hi,x=0,k=1]):Station=>[z,w+.0025,lo-.0025,hi+.0025,x,k]),64));
    // Fixed separator and six supporting struts precede the movable
    // internal ramp. They do not rotate through the cowl lip.
    box(duct,p.dark,[0,-.21,-5.321],[1.134,.018,.427],.008);
    rod(duct,p.steel,[-.559,-.205,-5.529],[.559,-.205,-5.529],.006,.006,12);
    const ramp=group(duct,"inlet cowl",[0,-.311,-5.303]);
    ramp.userData.engine=0;
    ramp.userData.extension=-.11;
    box(ramp,p.wall,[0,0,.273],[.977,.019,.546],.008);
    rod(ramp,p.steel,[-.503,0,0],[.503,0,0],.012,.012,16);
    for(const side of [-1,1]){
      for(let j=0;j<3;j++){
        const x=(.128+j*.194)*side;
        const y=stationBottomY(hull,x,-5.251)??0.;
        rod(duct,p.light,[x,-.209,-5.354],[x,y+.016,-5.329],.011,.009,9);
        rod(duct,p.frame,[x,-.209,-5.353],[x,y+.009,-5.223],.006,.008,7);
      }
      const cheek=group(duct,"intake shoulder");
      loft(cheek,p.slate,[[-5.128,.012,-.25,-.222,.582*side,.778],
        [-4.714,.050,-.160,.094,.575*side,.77],[-4.50,.028,-.080,.110,.596*side,.75]],21);
    }
    const n=gear.legs[0].door;
    noseSill(nose,p,ventral);
    const tub=group(this.parts[13],"forward wheel bay");
    const z=n.hinge[2];
    // The roof steps down ahead of the trunnion, under the climbing duct.
    const front=z-n.length*.5+.005,back=z+n.length*.5-.005;
    const roof:[number,number][]=[[front,-.590],[-3.95,-.425],[-3.80,-.385],[-3.15,-.190],[back,-.185]];
    const top=(at:number)=>{
      const k=Math.max(1,roof.findIndex(q=>q[0]>=at-1e-9)),[a,b]=[roof[k-1],roof[k]];
      return lerp(a[1],b[1],clamp((at-a[0])/(b[0]-a[0])));
    };
    for(let k=1;k<roof.length;k++){
      const [a,b]=[roof[k-1],roof[k]];
      quad(tub,p.cavity,[[-.2345,a[1],a[0]],[.2345,a[1],a[0]],[.2345,b[1],b[0]],[-.2345,b[1],b[0]]]);
      quad(tub,p.cavity,[[-.2345,b[1]+.012,b[0]],[.2345,b[1]+.012,b[0]],[.2345,a[1]+.012,a[0]],[-.2345,a[1]+.012,a[0]]]);
      for(const s of [-1,1])for(const [x,inward] of [[.232,true],[.242,false]] as const){
        const f:[V,V,V,V]=[[s*x,-.676,a[0]],[s*x,-.676,b[0]],[s*x,b[1],b[0]],[s*x,a[1],a[0]]];
        if((s>0)===inward)f.reverse();
        quad(tub,p.wall,f);
      }
    }
    for(const s of [-1,1])for(const f of [-.35,-.17,.03,.22,.37]){
      const at=z+n.length*f;
      rod(tub,p.strut,[s*.228,top(at)-.008,at],[s*.228,-.676,at],.006,.006,8);
    }
    for(const at of [front,back])
      box(tub,p.wall,[0,(top(at)-.70)*.5,at],[.47,top(at)+.70,.012]);
  }

  private surfaces(){
    const p=this.finish;
    // Hinge of the leading edge, as a share of the chord. The front of the
    // wing tanks sets how far back it may lie (fit).
    const slat=.108;
    for(const [i,side] of [-1,1].entries()){
      const inner=this.parts[3+i],outer=this.parts[5+i];
      const material=p.planes[i],cut=wing.division;
      const slices=[plan.slice(0,cut+1),plan.slice(cut)];
      for(const [part,rows] of [[inner,slices[0]],[outer,slices[1]]] as const){
        const fixed=foil(part,material,rows,side,{front:slat+.001,rear:wing.hinge-.0014,...socket("J-10A","leading edge",slat),
          ...socket("J-10A",part===inner?"flap":"aileron",wing.hinge),uvScale:4.875,chordUV:true});
        if(part===inner){
          // The bay is lined up to the upper skin; its outer edge runs aft and out.
          const [x0,x1,z0,z1]=[rows[0][0]+.004,1.674,-.662,1.018];
          lineBay(part,fixed,([[x0,z0],[wheelSlot(z0),z0],[x1,(x1-1.059)*1.084-.762],[x1,z1],[x0,z1]] as Plan)
            .map(([x,z])=>[side*x,z]),[0,1,2,3],p.strut);
          openSlot(fixed,handed(side,[.024,-.955,-.662],[1.674,-.285,1.018]),side,wheelSlot);
        }
        const mov=(label:string,hinge:number)=>{
          // The body side is the inner end of the two root panels. The
          // stub that runs on inside it stays with the wing.
          const from=part!==inner?rows[0][0]:label==="flap"?wing.flap_start_m:wing.slat_start_m;
          const strip=part===inner?ribsBetween(rows,from):rows;
          if(part===inner)foil(part,material,ribsBetween(rows,rows[0][0],from),side,{...tongue("J-10A",label,hinge),uvScale:4.875,chordUV:true});
          const a=strip[0],b=strip.at(-1)!;
          const at:V=[side*a[0],a[3],lerp(a[1],a[2],hinge)];
          const panel=group(part,label,at);
          panel.userData.hinge=hinge;
          panel.userData.side=side;
          panel.userData.axis=new T.Vector3(b[0]-a[0],side*(b[3]-a[3]),
            side*(lerp(b[1],b[2],hinge)-at[2])).normalize().toArray();
          foil(panel,material,clearEnds(strip),side,{pivot:at,
            ...tongue("J-10A",label,hinge),free:beside("J-10A",label),uvScale:4.875,chordUV:true});
        };
        mov("leading edge",slat);
        mov(part===inner?"flap":"aileron",wing.hinge);
      }
      const edge=plan.at(-1)!;
      const cap=group(outer,"tip",[side*edge[0],edge[3],(edge[1]+edge[2])*.5]);
      cap.userData.followsWing=true;
      bulb(cap,p.slate,[0,0,0],[.036,.023,.296],24);
      const lamp=bulb(cap,i?p.starboard:p.port,[side*.017,.009,-.133],[.018,.012,.041]);
      lamp.userData.live=true;
      const pin:V=[side*shell.tailPin[0],shell.tailPin[1],shell.tailPin[2]];
      const plane=this.parts[9+i],bearing=group(plane,"stabilator",pin);
      bearing.userData.side=side;
      bearing.userData.axis=[1.,side*shell.tailSlope,0];
      const blade=foil(bearing,p.canard,shell.tailplane as Rib[],side,{pivot:pin,uvScale:2.207,openSpan:[true,false]});
      squareToPin(blade,pin,side,shell.tailplane[0][0],pin,p,true);
      fanBearing(p,plane,bearing,pin,side);
      const axis=new T.Vector3(...bearing.userData.axis as V).normalize();
      this.motions.push(s=>{bearing.setRotationFromAxisAngle(axis,s.pitch*.32);});
      for(let k=i;k<spec.stations.length;k+=2){
        const point=spec.stations[k] as V;
        const carrier=side*point[0]<plan[cut][0]?inner:outer;
        const bracket=group(carrier,"station",point);
        bracket.userData.pylon=k;
        bracket.userData.followsWing=true;
        const hook=group(bracket,"store");hook.userData.slot=k;
        const y=wingBottomY(plan,Math.abs(point[0]),point[2])??-.38;
        const h=Math.max(.1,y-point[1]);
        box(bracket,p.slate,[0,h*.5+.037,0],[.068,h-.039,.894],.015);
        box(bracket,p.dark,[0,.038,0],[.085,.046,1.014],.009);
      }
    }
    for(const [i,leg] of gear.legs.entries()){
      if(!i)continue;
      const side=i===1?-1:1;
      dragonSill(this.parts[2+i],p,side,ventral);
      const cell=group(this.parts[13+i],"main wheel well");
      const z=leg.door.hinge[2];
      box(cell,p.wall,[side*.452,-.181,z],[.799,.016,1.649]);
      for(const edge of [-1,1]){
        const end=z+edge*(leg.door.length*.5-.01);
        for(let j=0;j<24;j++){
          const a=side*(.057+j*.032),b=a+side*.032;
          quad(cell,p.wall,[[a,-.184,end],[b,-.184,end],
            [b,ventral(b,end)+.042,end],[a,ventral(a,end)+.042,end]]);
        }
      }
      box(cell,p.wall,[side*.016,-.435,z],[.011,.498,1.659]);
      for(let j=0;j<7;j++)rod(cell,p.steel,[side*.07,-.196,z-.712+j*.237],[side*.737,-.196,z-.712+j*.237],.008,.008,8);
    }
  }

  private tail(){
    const p=this.finish,base=this.parts[11],aft=this.parts[2];
    const [fraction,bottom,top]=shell.rudder;
    const control=verticalHinge(base,p.fin,p.dark,shell.fin as Rib[],1,fraction,bottom,top,[1.53,11.54],undefined,RUDDER);
    const axis=new T.Vector3(...control.userData.axis as V).normalize();
    this.motions.push(s=>{control.setRotationFromAxisAngle(axis,s.yaw*.33);});
    // A rounded drag-chute housing ends above the nozzle, leaving the
    // separate fin tip swept behind it. The fairing is on the rear deck.
    const housing=group(aft,"chute fairing");
    const fair=smoothLoft([[1.645,.013,.781,.795],[2.298,.174,.717,.96],[2.941,.213,.709,1.137],
      [3.419,.196,.713,1.225],[5.109,.174,.684,1.242],[5.573,.168,.771,1.251],
      [5.973,.162,.839,1.262],[6.268,.158,.866,1.258],[6.468,.153,.879,1.249],
      [6.573,.151,.886,1.243],[6.616,.144,.894,1.234]],5);
    loft(housing,p.slate,fair,52);
    for(const z of [5.277,5.63,6.033,6.447,6.602])hoop(housing,p.steel,station(fair,z),.0039,-Math.PI,Math.PI,52);
    const cover=disc(housing,p.frame,[0,1.064,6.616],1.,52);
    cover.scale.set(.144,.17,1.);
    const hatch=disc(housing,p.slate,[0,1.064,6.621],1.,52);
    hatch.scale.set(.131,.155,1.);
    box(housing,p.steel,[0,1.061,6.623],[.003,.299,.006]);
    for(const s of [-1,1]){
      box(housing,p.slate,[s*.145,1.085,6.297],[.038,.083,.262],.016);
      for(const v of [-.104,.104])
        rod(housing,p.steel,[s*.054,1.064+v,6.620],[s*.054,1.064+v,6.628],.006,.005,12);
    }
    box(base,p.slate,[0,3.34,6.578],[.126,.286,1.186],.048);
    box(base,p.dark,[0,3.322,7.144],[.109,.248,.079],.029);
    const lamp=bulb(base,p.port,[0,3.477,6.572],[.022,.013,.037],12);
    lamp.userData.live=true;lamp.userData.beacon=true;
    for(const side of [-1,1]){
      const web=group(aft,"tail fillet");
      // Each strake sits on a tapered, curved shoulder. The chord of its
      // root sets the useful length of the shoulder, not the nozzle lip.
      const shoulder=smoothLoft([
        [3.409,.064,-.37,-.224,.643*side,.74],
        [3.65,.124,-.399,-.197,.663*side,.728],
        [3.832,.188,-.424,-.189,.677*side,.716],
        [4.122,.207,-.45,-.202,.668*side,.683],
        [4.823,.221,-.459,-.247,.655*side,.678],
        [5.311,.232,-.445,-.279,.643*side,.691],
        [5.568,.219,-.419,-.312,.644*side,.759],
        [5.633,.204,-.392,-.339,.645*side,.86],
        [5.683,.153,-.382,-.348,.676*side,.929],
        [5.742,.059,-.372,-.355,.716*side,.97],
        [5.774,.005,-.368,-.36,.733*side]
      ] as Station[],4);
      loft(web,p.slate,shoulder,38);
      for(const z of [3.944,4.583,5.245,5.586])
        hoop(web,p.frame,station(shoulder,z),.0024,-Math.PI,Math.PI,38);
      bulb(web,p.slate,[side*.733,-.364,5.773],[.006,.005,.009],12);
      const blade=group(aft,"ventral fin");
      foil(blade,p.light,shell.ventral as Rib[],side,{vertical:true,uvScale:1.15});
      line(blade,p.slate,[[side*.837,-.373,3.879],[side*.846,-.376,4.648],[side*.837,-.373,5.619]],.017);
    }
  }
}
