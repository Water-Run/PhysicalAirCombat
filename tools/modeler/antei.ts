// SPDX-License-Identifier: GPL-3.0-or-later
// Antonov Airlines UR-09307. The millimetre references and fitted areas
// are documented separately from the sim's editable control curves.
import * as T from "three";
import shape from "../../data/shells/An-22.json";
import fleet from "../../data/fleet.json";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,mesh,ring,rod,sectionPoint,
  station,tau,vec,type Rib,type Station,type V,cove,halfDepth,roundNose} from "./geometry";
import {RUDDER,socket,tongue} from "./travel";
import {smoothLoft} from "./sections";
import {glaze,type Window} from "./glazing";
import {makeParts} from "./fleet/kit";
import {fitElevators} from "./liner_parts";
import {wingBottomY} from "./bays";
import type {Animate,JetPose} from "./mechanics";
import {AnteiFinish,bodyUV,finUV} from "./antei_finish";
import {powerGroup} from "./antei_power";
import {undercarriage} from "./antei_gear";
import {interior} from "./antei_interior";

const spec=fleet["An-22"],plan=spec.plan;
const hull=smoothLoft(shape.barrel as Station[],5);
const ribs=plan.ribs as Rib[];
const seam=ribs[plan.division][0],end=ribs.at(-1)![0];

function ribAt(stack:Rib[],x:number):Rib{
  let i=1;while(i<stack.length-1&&stack[i][0]<x)i++;
  const a=stack[i-1],b=stack[i],u=clamp((x-a[0])/(b[0]-a[0]));
  return a.map((t,k)=>lerp(t,b[k],u)) as Rib;
}
const piece=(stack:Rib[],a:number,b:number)=>[ribAt(stack,a),...stack.filter(r=>r[0]>a&&r[0]<b),ribAt(stack,b)];
const onHull=(z:number,t:number)=>sectionPoint(station(hull,z),t);

function cockpitGlass(){
  const panes:Window[]=[];
  const add=(points:[number,number][],rim=.022)=>panes.push({outline:points,rim});
  // One central windscreen with two pairs on either side. Leave a
  // continuous load-bearing web between upper and navigator glazing.
  add([[-20.19,-.161],[-19.397,-.143],[-19.397,.143],[-20.19,.161]]);
  for(const s of [-1,1]){
    const mirror=(points:[number,number][],rim=.022)=>add(points.map(([z,t])=>[z,t*s]),rim);
    mirror([[-20.177,.203],[-19.379,.18],[-19.184,.532],[-19.909,.581]]);
    mirror([[-19.802,.611],[-19.13,.572],[-18.962,.871],[-19.437,.794]]);
    mirror([[-18.994,.564],[-18.343,.692],[-18.347,.958],[-18.881,.904]]);
    mirror([[-18.278,.709],[-17.808,.812],[-17.725,1.016],[-18.292,.965]]);
    mirror([[-19.258,.219],[-18.891,.268],[-18.499,.591],[-19.085,.485]],.019);
    const t=Math.PI;
    // The port and starboard lower panes meet underneath, separated
    // by a narrow centre rail across the unwrapped UV seam.
    mirror([[-22.821,t-.036],[-22.535,2.316],[-22.166,2.489],[-22.245,t-.034]],.019);
    mirror([[-22.512,2.243],[-22.441,1.764],[-22.029,1.909],[-22.129,2.407]],.019);
    mirror([[-22.156,t-.034],[-22.086,2.534],[-21.609,2.732],[-21.631,t-.038]],.018);
    mirror([[-22.045,2.461],[-21.939,1.927],[-21.535,2.034],[-21.581,2.67]],.018);
    mirror([[-22.42,1.684],[-22.188,1.391],[-21.855,1.561],[-21.986,1.853]],.018);
    mirror([[-21.887,1.867],[-21.778,1.595],[-21.475,1.65],[-21.512,1.976]],.02);
  }
  return panes;
}
function roundWindows(lo:number,hi:number){
  const holes:Window[]=[];
  for(const [z,y,r] of [[-15.156,1.756,.133],[-14.918,-.306,.178],[-12.302,-.348,.179],
      [-10.627,-.384,.184],[-8.936,-.404,.184],[6.381,-.547,.179],[7.867,-.481,.177],[9.437,-.376,.177]]){
    if(z<lo||z>hi)continue;
    const [, ,b,h]=station(hull,z);
    const angle=Math.acos((2*y-b-h)/(h-b)),da=r*2/(h-b);
    for(const s of [-1,1]){
      const polygon=Array.from({length:18},(_,k):[number,number]=>[z+r*Math.cos(k*tau/18),
        s*(angle+da*Math.sin(k*tau/18))]);
      holes.push({outline:polygon,rim:.016});
    }
  }
  return holes;
}
function fuselage(parts:T.Group[],p:AnteiFinish){
  const [mid,nose,tail]=parts,[a,b]=shape.seams;
  const panel=(g:T.Group,lo:number,hi:number)=>loft(g,p.body,hull.filter(r=>r[0]>=lo&&r[0]<=hi),
    92,[-Math.PI,Math.PI],[0,0,0],bodyUV);
  const front=panel(nose,bodyUV[0],a),centre=panel(mid,a,b);
  panel(tail,b,bodyUV[1]);
  const dark=p.glass.clone();dark.opacity=.74;
  glaze(front,group(nose,"flight deck glazing"),bodyUV,cockpitGlass(),p.glass,p.trim);
  glaze(front,group(nose,"crew ports"),bodyUV,roundWindows(bodyUV[0],a),dark,p.rim);
  glaze(centre,group(mid,"cabin ports"),bodyUV,roundWindows(a,b),dark,p.rim);
  const noseCap=disc(nose,p.offwhite,[0,-.164,bodyUV[0]],.034,18);noseCap.rotation.y=Math.PI;
  const tailEnd=hull.at(-1)!;
  const tailCap=disc(tail,p.offwhite,[0,.5*(tailEnd[2]+tailEnd[3]),bodyUV[1]],.073,18);tailCap.scale.y=.561;
  const fair=group(nose,"navigation fairing");
  loft(fair,p.offwhite,smoothLoft([[-21.954,.017,-1.153,-1.108],[-21.805,.318,-1.477,-1.143],
    [-21.519,.523,-1.719,-1.224],[-21.168,.612,-1.82,-1.363],[-20.774,.603,-1.838,-1.485],
    [-20.292,.448,-1.814,-1.617],[-19.717,.061,-1.925,-1.789]],4),44);
  for(const s of [-1,1]){
    for(const [z,t] of [[-20.812,.554],[-21.763,1.145],[-19.11,1.603]]){
      const q=onHull(z,s*t);
      rod(nose,p.bare,q,[q[0]+s*.048,q[1]+.065,q[2]-.164],.037,.019,10);
      rod(nose,p.steel,[q[0]+s*.048,q[1]+.065,q[2]-.164],[q[0]+s*.048,q[1]+.065,q[2]-.251],.018,.011,9);
    }
    const wiper=[onHull(-20.186,s*.266),onHull(-19.985,s*.373),onHull(-19.623,s*.422)];
    line(nose,p.trim,wiper.map(([x,y,z]):V=>[x,y+.026,z]),.014,7,3);
    const walk=[onHull(-20.044,s*.396),onHull(-19.706,s*.414),onHull(-19.273,s*.453)];
    line(nose,p.dark,walk.map(([x,y,z]):V=>[x,y+.025,z]),.018,7,3);
    for(const z of [11.292,14.462,16.437]){
      const row=station(hull,z);
      hoop(tail,p.well,row,.008,s>0?1.77:-Math.PI,s>0?Math.PI:-1.77,18);
    }
    const blip=group(tail,"ramp actuator fairing",[s*1.166,-.584,18.79]);
    loft(blip,p.well,smoothLoft([[-1.475,.079,-.774,-.582],[-.897,.291,-1.022,-.249],
      [0,.354,-.964,.059],[1.239,.311,-.557,.426],[1.726,.058,-.137,.237]],3),28);
  }
  for(const [z,d,L] of [[-16.557,1,.285],[-8.108,1,.257],[-3.128,1,.28],
      [-18.296,-1,.274],[-8.826,-1,.262],[6.041,-1,.206],[19.674,1,.174]]){
    const pt=onHull(z,d>0?0:Math.PI);
    const holder=z<a?nose:z>b?tail:mid;
    box(holder,p.bare,[0,pt[1]+d*.021,z],[.106,.058,.381],.021);
    box(holder,p.offwhite,[0,pt[1]+d*L*.5,z+.018],[.037,L,.152],.012).rotation.x=.336*d;
  }
  for(const [z,t] of [[-5.296,0],[-4.467,Math.PI]]){
    const pin=onHull(z,t);
    const light=group(mid,"beacon",pin);
    ring(light,p.steel,[0,0,0],.106,.014,21).rotation.x=Math.PI*.5;
    bulb(light,p.beacon,[0,0,0],[.093,.113,.093],15).userData.live=true;
  }
  return [front,centre];
}

const RAILS=[3.472,6.102,8.688,10.62,12.198,15.238,18.741,21.442];

function mainplane(parts:T.Group[],p:AnteiFinish){
  const h=plan.hinge,q=plan.double_slot;
  for(const [i,s] of [-1,1].entries()){
    const inner=parts[3+i],tip=parts[5+i],coat=p.wing[i];
    const section=(parent:T.Group,a:number,b:number,ends:Parameters<typeof foil>[4])=>{
      const mesh=foil(parent,coat,piece(ribs,a,b),s,{...ends,uvScale:end,chordUV:true});
      return mesh;
    };
    const cap=[...ribs[0]] as Rib;cap[0]=.017;
    foil(inner,coat,[cap,ribs[0]],s,{uvScale:end,chordUV:true});
    // Cell boundaries track the folding stations in the native skin.
    for(const [parent,a,b] of [[inner,ribs[0][0],seam],[tip,seam,end]] as const){
      section(parent,a,b,{...socket("An-22",parent===inner?"flap":"aileron",h)});
    }
    const aft=tongue("An-22","flap",h);
    section(inner,ribs[0][0],plan.flap_start_m-.008,aft);
    section(inner,plan.flap_gap_m[0]+.006,plan.flap_gap_m[1]-.006,aft);
    for(const [a,b] of [[plan.flap_start_m,plan.flap_gap_m[0]],[plan.flap_gap_m[1],seam-.014]]){
      for(const [element,u,v] of [[1,h,q.split-.0012],[2,q.split+.0012,1]]){
        const moving=group(inner,"flap");
        moving.userData.hinge=h;moving.userData.side=s;moving.userData.slot=element;
        if(element===1){
          const cuts=[a,...RAILS.filter(x=>x>a&&x<b).flatMap(x=>[x-.034,x+.034]),b];
          for(let k=0;k<cuts.length;k+=2)section(moving,cuts[k],cuts[k+1],{...aft,rear:v});
          continue;
        }
        const leaf=section(moving,a,b,{front:u});
        const {position}=leaf.geometry.attributes;
        for(let k=0;k<position.count;k++){
          const r=ribAt(ribs,Math.abs(position.getX(k)));
          const chord=r[2]-r[1],local=(position.getZ(k)-r[1])/chord;
          const taper=clamp((local-u)/(.096*(v-u)));
          position.setY(k,r[3]+(position.getY(k)-r[3])*(.469+.531*Math.sqrt(taper)));
        }
        leaf.geometry.computeVertexNormals();
      }
    }
    for(const [a,b] of [[seam+.014,26.542],[26.57,plan.aileron_end_m]]){
      const wing=group(tip,"aileron");
      wing.userData.hinge=h;wing.userData.side=s;
      section(wing,a,b,tongue("An-22","aileron",h));
      for(const t of [.113,.506,.894]){
        const x=lerp(a,b,t),r=ribAt(ribs,x);
        const y=wingBottomY(ribs,x,lerp(r[1],r[2],h))??r[3]-.11;
        bulb(tip,p.bare,[s*x,y+.018,lerp(r[1],r[2],h)-.5*halfDepth(r,h)-.117],[.044,.051,.103],10);
      }
    }
    section(tip,plan.aileron_end_m+.008,end,tongue("An-22","aileron",h));
    // The flaps run on rails inside the slot. Nothing hangs below the closed
    // wing (UR-09307 with the flaps down, from the left front). A plate fixed to
    // the wing and an arm of the main flap pass side by side through a gap in
    // the vane. Number and width are fitted.
    for(const x of RAILS){
      const r=ribAt(ribs,x),chord=r[2]-r[1],z=lerp(r[1],r[2],h),H=halfDepth(r,h);
      const plate=(owner:T.Object3D,at:number,paint:T.Material,outline:[number,number][])=>{
        const shape=new T.Shape(outline.map(([a,y])=>new T.Vector2(a,y)));
        const body=new T.ExtrudeGeometry(shape,{depth:.018,bevelEnabled:false});
        // Shape x runs aft, shape y up, the thickness across the wing.
        body.applyMatrix4(new T.Matrix4().makeBasis(vec([0,0,1]),vec([0,1,0]),vec([-1,0,0])));
        body.translate(s*(x+at)+.009,r[3],z);
        mesh(owner,body,paint);
      };
      const rail=group(inner,"flap rail");rail.userData.followsWing=true;rail.userData.side=s;
      const fore=-.95*H,back=(q.split-h)*chord-.02;
      plate(rail,-.014,p.steel,[[fore,-.28*H],[fore,.45*H],[.3*back,.5*H],[back,.3*H],[back,-.1*H],[.3*back,-.3*H]]);
      const arm=group(inner,"flap");
      arm.userData.hinge=h;arm.userData.side=s;arm.userData.slot=2;
      plate(arm,.014,p.bare,[[-.7*H,-.2*H],[-.7*H,.2*H],[back+.06,.3*H],[back+.06,-.3*H]]);
    }
    const light=group(tip,"lamp",[s*32.145,1.91,1.771]);
    light.userData.followsWing=true;light.userData.side=s;
    bulb(light,s<0?p.port:p.starboard,[0,0,0],[.055,.056,.122],15).userData.live=true;
    for(const x of [17.154,17.673]){
      const r=ribAt(ribs,x);
      const face=group(inner,"landing light bezel",[s*x,r[3]-.019,r[1]-.059]);
      face.userData.followsWing=true;face.userData.side=s;
      rod(face,p.bare,[0,0,0],[0,0,.144],.081,.096,19);
      const landing=group(inner,"fixed landing light",[s*x,r[3]-.019,r[1]-.074]);
      landing.userData.side=s;landing.userData.followsWing=true;
      ring(landing,p.rim,[0,0,0],.083,.012,24);
      disc(landing,p.lamp,[0,0,-.005],.078,24).rotation.y=Math.PI;
    }
  }
}

function twinFins(parts:T.Group[],p:AnteiFinish,actions:Animate[]){
  const rows=shape.fin as Rib[];
  const [fraction,lo,hi]=shape.rudder;
  const foot=ribAt(rows,lo),top=ribAt(rows,hi);
  const z0=lerp(foot[1],foot[2],fraction),z1=lerp(top[1],top[2],fraction);
  for(const [i,s] of [-1,1].entries()){
    const fin=parts[11+i];
    fin.userData.motion={tail_mount:shape.tailplaneFins};
    const x=foot[3]*s;
    const base:V=[x,lo,z0],crest:V=[x,hi,z1];
    const axis=vec(crest).sub(vec(base)).normalize();
    const uv={vertical:true,uvScale:rows.at(-1)![0],uvMid:finUV[0],uvSpan:finUV[1]};
    for(const [a,b] of [[rows[0][0],lo],[hi,rows.at(-1)![0]]])
      foil(fin,p.fin,piece(rows,a,b),s,uv);
    foil(fin,p.fin,piece(rows,lo,hi),s,{...uv,axis:[base,crest],rearJoint:cove(fraction,RUDDER,RUDDER)});
    rod(fin,p.trim,base,crest,.039,.035,16);
    // A common shaft carries the sections above and below the horizontal
    // stabilizer. Break the skin at the tailplane instead of intersecting it.
    const mounting=shape.tailplane.find(r=>r[0]===foot[3])!;
    for(const [a,b] of [[lo+.024,mounting[3]-shape.rudderClearance[0]],[mounting[3]+shape.rudderClearance[1],hi-.024]]){
      const pivot=vec(base).addScaledVector(axis,(a-lo)/axis.y);
      const u=group(fin,"rudder",pivot.toArray());
      u.userData.axis=axis.toArray();u.userData.bearing=axis.clone().multiplyScalar((b-a)/axis.y).toArray();
      u.userData.side=s;
      foil(u,p.fin,piece(rows,a,b),s,{...uv,axis:[base,crest],moving:true,pivot:pivot.toArray(),frontJoint:roundNose(fraction,RUDDER)});
      actions.push(t=>u.setRotationFromAxisAngle(axis,t.yaw*.417));
    }
    const tip=group(fin,"fin cap",[x,7.539,0]);
    const cap=smoothLoft([[24.691,.015,-.008,.015],[24.847,.124,-.075,.111],[25.343,.171,-.162,.224],
      [26.259,.248,-.171,.286],[28.437,.218,-.148,.284],[30.352,.163,-.119,.137],
      [30.844,.021,-.011,.033]],4);
    loft(tip,p.offwhite,cap,30);
    for(const r of [cap[5],cap[17]])hoop(tip,p.rim,r,.009);
    bulb(tip,p.trim,[0,.02,24.774],[.09,.06,.113],14);
    const lamp=group(fin,"lamp",[x,7.553,30.807]);lamp.userData.side=s;
    bulb(lamp,p.lamp,[0,0,0],[.034,.034,.082],11).userData.live=true;
  }
}

export class Antei{
  readonly root=new T.Group();
  readonly parts=makeParts(this.root);
  readonly eye:V=shape.eye as V;
  readonly paint=new AnteiFinish();
  readonly actions:Animate[]=[];
  constructor(){
    this.root.name="An-22";
    const p=this.paint;
    const front=fuselage(this.parts,p);
    mainplane(this.parts,p);
    const span=shape.tailplane.at(-1)![0];
    const tailPaint=Object.assign(Object.create(p),{silver:p.horizontal,bare:p.elevator});
    fitElevators(this.parts,tailPaint,shape,this.actions,span,
      (span-shape.tailPin[0])*Math.hypot(1,shape.tailSlope,shape.elevatorSweep),.066);
    twinFins(this.parts,p,this.actions);
    powerGroup(this.parts,p);
    undercarriage(this.parts,front,hull,p,this.actions);
    interior(this.parts,hull,p);
    batch(this.root);
  }
  pose(state:JetPose){for(const fn of this.actions)fn(state);}
}
