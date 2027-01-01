// SPDX-License-Identifier: GPL-3.0-or-later
// Su-15TM late, Kyiv red 16. Body axes: right / up / aft, in metres.
import * as T from "three";
import shell from "../../data/shells/Su-15TM.json";
import fleet from "../../data/fleet.json";
import kit from "../../data/installations.json";
import {batch,box,bulb,clamp,deg,disc,foil,group,hoop,lerp,line,loft,quad,ring,rod,sectionPoint,
  smooth,station,tau,vec,verticalHinge,type Rib,type Station,type V,halfDepth,ribsBetween,slotGap} from "./geometry";
import {beside,RUDDER,socket,tongue} from "./travel";
import {smoothLoft} from "./sections";
import {backed,openWell} from "./bays";
import type {Animate,JetPose} from "./mechanics";
import {FlagonFinish,finUV,hullUV,wingDepth} from "./flagon_finish";
import {propulsion} from "./flagon_drive";
import {landingGear,profile} from "./flagon_gear";
import {eye,glasswork,occupant} from "./flagon_canopy";

const spec=fleet["Su-15TM"],plan=spec.plan;
const ribs=plan.ribs as Rib[];
const skin=smoothLoft(shell.barrel as Station[],5);
const names=["keel","nose","tail","left root","right root","left wing","right wing",
  "left R-13-300","right R-13-300","left stabilator","right stabilator",
  "fin","reserve fin","nose gear","left gear","right gear"];

function wing(parts:T.Group[],p:FlagonFinish,s:number,actions:Animate[]):T.Mesh{
  const k=s<0?0:1;
  const material=p.wing[k];
  const inner=parts[k+3],outer=parts[k+5];
  const uv={uvScale:4.67,depthUV:wingDepth};
  const hinge=plan.hinge;
  const first=ribs.slice(0,plan.division+1),second=ribs.slice(plan.division);
  // A structural boundary passes through the wheel fairing. Both panels
  // must end on exactly the same section, without two opposing end caps.
  const shell={...uv,underside:profile};
  const fixed=foil(inner,material,first,s,{...shell,...socket("Su-15TM","flap",hinge),openSpan:[false,true]});
  const tip=foil(outer,material,second,s,{...shell,...socket("Su-15TM","aileron",hinge),openSpan:[true,false]});
  // Drooped outer leading edge beyond the crank. The chord remains
  // continuous through the fixed fence, well ahead of either actuator.
  const r=ribs.find(v=>v[0]===plan.fence_m)!;
  const pos=tip.geometry.attributes.position;
  for(let j=0;j<pos.count;j++){
    const span=Math.abs(pos.getX(j));
    const lead=span<r[0]?lerp(second[0][1],r[1],(span-second[0][0])/(r[0]-second[0][0])):r[1]+span-r[0];
    const scale=smooth((span-second[0][0])/(r[0]-second[0][0]));
    const arm=Math.max(0.,.266*(r[2]-lead)+lead-pos.getZ(j));
    pos.setY(j,pos.getY(j)-arm*Math.sin(7*deg)*scale);
  }
  tip.geometry.computeVertexNormals();
  for(const [side,rows] of [[inner,first],[outer,second]] as const){
    const inside=side===inner;
    const end=rows.findIndex(v=>v[0]===(inside?plan.flap_start_m:plan.aileron_end_m));
    const still=(inside?rows.slice(0,end+1):rows.slice(end)).map(row=>[...row] as Rib);
    still[inside?still.length-1:0][0]+=inside?-.005:.005;
    foil(side,material,still,s,{...uv,...tongue("Su-15TM",inside?"flap":"aileron",hinge)});
    const free=(inside?rows.slice(end):rows.slice(0,end+1)).map(row=>[...row] as Rib);
    const root=free[0],last=free.at(-1)!;
    const bearing=(r:Rib):V=>[s*r[0],r[3],lerp(r[1],r[2],hinge)];
    const pin=bearing(root),endPin=bearing(last);
    const axis=vec(endPin).sub(vec(pin)).multiplyScalar(s).normalize();
    const moving=group(side,inside?"flap":"aileron",pin);
    moving.userData.hinge=hinge;moving.userData.side=s;moving.userData.axis=axis.toArray();
    moving.userData.bearing=vec(endPin).sub(vec(pin)).toArray();
    free[0][0]+=.006;free.at(-1)![0]-=.006;
    foil(moving,material,free,s,{...uv,...tongue("Su-15TM",inside?"flap":"aileron",hinge),free:beside("Su-15TM",inside?"flap":"aileron"),pivot:pin});
    // One length of pin to each bay: the hinge line bends with the ribs.
    const line=(inside?rows.slice(end):rows.slice(0,end+1)).map(bearing),wide=inside?[.017,.012]:[.013,.009];
    for(let k=1;k<line.length;k++)rod(side,p.steel,line[k-1],line[k],
      lerp(wide[0],wide[1],(k-1)/(line.length-1)),lerp(wide[0],wide[1],k/(line.length-1)),16);
    for(let i=0;i<3;i++){
      const a=vec(pin).lerp(vec(endPin),.147+i*.353);
      // The hinge line bends with the ribs.
      const [r]=ribsBetween(rows,Math.abs(a.x));
      a.set(a.x,r[3],lerp(r[1],r[2],hinge));
      const b=a.clone().addScaledVector(axis,.037*s);
      const radius=.55*halfDepth(r,hinge);
      // The lugs are bolted to the panel and turn on the pin with it.
      rod(moving,p.steel,a.sub(vec(pin)).toArray(),b.sub(vec(pin)).toArray(),radius,radius,14);
    }
    if(inside){
      // Continuous supply manifold alongside a row of narrow slots. They lie
      // in the wall of the cove, under the lip, and blow along the round nose
      // of the flap when it turns away.
      const plenum=group(side,"flap plenum"),slope=Math.atan(axis.z/axis.x),lift=40*deg;
      for(let i=0;i<24;i++){
        const point=vec(pin).lerp(vec(endPin),.021+.958*i/23);
        const [r]=ribsBetween(rows,Math.abs(point.x)),h=halfDepth(r,hinge),out=h+slotGap(h)+.0048;
        const vent=box(plenum,p.trim,[point.x,r[3]+out*Math.cos(lift),
          lerp(r[1],r[2],hinge)-out*Math.sin(lift)/Math.cos(slope)],[.049,.007,.012],.0008);
        vent.rotation.set(Math.PI/2-lift,-slope,0,"YXZ");
      }
    }
    const spars=group(side,"wing ribs");spars.userData.internals=true;
    for(const row of rows){
      if(row[0]<1.17||row[0]>4.56)continue;
      const q=(t:number):V=>[s*(row[0]-.013),row[3],lerp(row[1],row[2],t)];
      if(inside){
        rod(spars,p.steel,q(.658),q(.802),.016,.013,10);
        if(row[1]<-.81)rod(spars,p.steel,q(.178),q(.262),.016,.017,10);
      }else rod(spars,p.steel,q(.322),q(.771),.014,.009,8);
    }
    actions.push(state=>moving.setRotationFromAxisAngle(axis,inside?state.flap*45.*deg:s*state.roll*18.5*deg));
  }
  const fence=group(outer,"wing fence");
  const level=(u:number):V=>{
    const height=r[4]*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012);
    const droop=Math.max(.266-u,0)*(r[2]-r[1])*Math.sin(7*deg);
    return [s*r[0],r[3]+height-droop-.003,lerp(r[1],r[2],u)];
  };
  for(const [a,b] of [[.018,.261],[.264,.528],[.531,.746]]){
    const edge:V[]=[];
    for(let j=0;j<=18;j++){
      const u=lerp(a,b,j/18),q=level(u);
      const rise=.098*clamp((u-.012)/.096)*clamp((.774-u)/.103);
      const upper:V=[q[0],q[1]+rise,q[2]];
      if(j){
        const last=level(lerp(a,b,(j-1)/18));
        for(const face of [-1,1]){
          const offset=([x,y,z]:V):V=>[x+.0028*face,y,z];
          const wall=face>0?[q,last,edge[j-1],upper]:[last,q,upper,edge[j-1]];
          quad(fence,p.skin,wall.map(offset) as [V,V,V,V]);
        }
      }
      edge.push(upper);
    }
    line(fence,p.nickel,edge,.0043,6,1);
  }
  // Secondary flight reference boom and the outboard navigation lamp.
  if(s<0){
    const at:V=[-3.604,-.167,1.733];
    rod(outer,p.skin,at,[-3.604,-.167,.843],.036,.023,16);
    rod(outer,p.steel,[-3.604,-.167,.842],[-3.604,-.167,-.263],.016,.009,14);
  }
  const light=group(outer,"tip",[s*4.642,-.149,3.429]);
  light.userData.followsWing=true;
  bulb(light,p.nickel,[0,0,-.053],[.026,.024,.138],14);
  const lamp=group(light,"lamp");lamp.userData.side=s;
  bulb(lamp,s<0?p.port:p.starboard,[s*.016,.006,-.063],[.012,.023,.045],14).userData.live=true;
  return fixed;
}

function brakeBays(tail:T.Group,p:FlagonFinish,actions:Animate[]){
  // Four independent plates from a single cylindrical band. Return the
  // surrounding skin to the fixed liner at every edge, including the hinge.
  const z0=4.04,z1=5.157;
  const band:Station[]=[station(skin,z0),...skin.filter(r=>r[0]>z0&&r[0]<z1),station(skin,z1)];
  const span=.343;
  const mark=(z:number,t:number,depth=0.):V=>{
    const row=station(skin,z),v=sectionPoint(row,t);
    return [v[0]*(1-depth),v[1]*(1-depth),z];
  };
  const shellPart=(a:number,b:number)=>{
    if(b>a)loft(tail,p.body,band,Math.max(4,Math.ceil((b-a)*22)),[a,b],undefined,hullUV);
  };
  loft(tail,p.body,[...skin.filter(r=>r[0]>=shell.seams[1]&&r[0]<z0),band[0]],102,undefined,undefined,hullUV);
  loft(tail,p.body,[band.at(-1)!,...skin.filter(r=>r[0]>z1&&r[0]<=6.54)],112,undefined,undefined,hullUV);
  let from=-Math.PI;
  for(const angle of [-2.246,-.896,.896,2.246]){
    const a=angle-span*.5,b=angle+span*.5;
    shellPart(from,a);from=b;
    const base=mark(z0,a),end=mark(z0,b);
    const axis=vec(end).sub(vec(base)).normalize();
    const mid=vec(base).lerp(vec(end),.5);
    const carrier=group(tail,"brake bay",mid.toArray());
    const brake=group(carrier,"dorsal brake");
    const stroke=50*deg;
    brake.userData.side=1;brake.userData.axis=axis.toArray();brake.userData.extension=stroke;
    const reduced:Station[]=band.map(([z,w,l,h,x,u])=>[z,w*.858,l*.858,h*.858,x,u]);
    // A return flange continues just beneath the trim line. The
    // pressure shell is continuous past both ends of the brake recess.
    reduced[0][0]-=.016;reduced.at(-1)![0]+=.016;
    loft(tail,p.wall,reduced,14,[a-.021,b+.021]);
    const plate=band.map(r=>[...r] as Station);
    plate[0][0]+=.012;plate.at(-1)![0]-=.006;
    backed(loft(brake,p.body,plate,18,[a+.004,b-.004],mid.toArray(),hullUV),p.nickel,.012);
    for(const z of [z0,z1]){
      for(let i=0;i<15;i++){
        const f=lerp(a,b,i/15),g=lerp(a,b,(i+1)/15);
        quad(tail,p.nickel,[mark(z,f),mark(z,g),mark(z,g,.143),mark(z,f,.143)]);
      }
    }
    for(const t of [a,b])for(let k=1;k<band.length;k++){
      const v=band[k-1][0],w=band[k][0];
      quad(tail,p.nickel,[mark(v,t),mark(w,t),mark(w,t,.143),mark(v,t,.143)]);
    }
    const q=(z:number,t:number,d:number)=>vec(mark(z,t,d)).sub(mid);
    rod(tail,p.steel,base,end,.009,.009,13);
    for(let j=0;j<4;j++){
      const t=lerp(a,b,j/4+.121);
      rod(brake,p.nickel,q(z0+.048,t,.018).toArray(),q(z1-.038,t,.018).toArray(),.009,.009,10);
    }
    const foot=q(z0+.058,angle,.113),eye=q(z0+.777,angle,.035);
    const sleeve=group(carrier,"brake cylinder",foot.toArray());
    const rodEnd=group(carrier,"brake piston",eye.toArray());
    for(const segment of [sleeve,rodEnd]){
      segment.userData.axis=axis.toArray();
      // The first eye clears a 486 mm barrel and a 478 mm piston.
      // Require 56 mm of engagement at the most extended position.
      segment.userData.motion={base:foot.toArray(),eye:eye.toArray(),stroke,minLength:.524,maxLength:.908};
      segment.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),eye.clone().sub(foot).normalize());
    }
    rod(sleeve,p.gear,[0,0,0],[0,.486,0],.028,.027,14);
    rod(rodEnd,p.piston,[0,-.478,0],[0,0,0],.018,.018,14);
    bulb(rodEnd,p.steel,[0,0,0],[.022,.03,.022],12);
    actions.push(state=>{
      brake.setRotationFromAxisAngle(axis,-stroke*state.speedBrake);
      const tip=eye.clone().applyQuaternion(brake.quaternion);
      rodEnd.position.copy(tip);
      for(const segment of [sleeve,rodEnd])
        segment.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),tip.clone().sub(foot).normalize());
    });
  }
  shellPart(from,Math.PI);
}

function tailgroup(parts:T.Group[],p:FlagonFinish,actions:Animate[]){
  const aft=parts[2],fin=parts[11];
  const [fraction,lo,hi]=shell.rudder;
  const flap=verticalHinge(fin,p.fin,p.steel,shell.fin as Rib[],1,fraction,lo,hi,finUV,undefined,RUDDER);
  const journal=vec(flap.userData.axis as V).normalize();
  actions.push(state=>flap.setRotationFromAxisAngle(journal,.417*state.yaw));
  const chute:Station[]=[[3.671,.153,.681,1.215],[4.387,.168,.657,1.115],[5.902,.173,.665,1.055],
    [6.644,.172,.723,1.056],[7.377,.168,.733,1.047],[7.711,.129,.763,1.014],[7.978,.018,.871,.914]];
  loft(fin,p.skin,smoothLoft(chute,4),38);
  for(const z of [6.183,6.57,7.313,7.754])hoop(fin,p.nickel,station(chute,z),.004);
  const rwr:Station[]=[[6.844,.03,1.067,1.144],[7.03,.108,1.013,1.197],
    [7.436,.127,1.004,1.184],[7.828,.015,1.097,1.13]];
  loft(fin,p.nickel,smoothLoft(rwr,4),28);
  const beacon=group(fin,"lamp",[0,1.115,7.811]);
  bulb(beacon,p.lamp,[0,0,0],[.014,.022,.025],12).userData.live=true;
  for(const [idx,s] of [-1,1].entries()){
    const pin:V=[s*shell.tailPin[0],shell.tailPin[1],shell.tailPin[2]];
    const axis=vec([1,s*shell.tailSlope,0]).normalize();
    const unit=parts[9+idx];unit.name="stabilator";
    unit.position.set(...pin);unit.userData.axis=axis.toArray();unit.userData.side=s;
    const profile=(shell.tailplane as Rib[]).map(r=>[...r] as Rib);
    profile[0][0]=1.074;
    profile[1][0]=1.114;
    const leaf=foil(unit,p.skin,profile,s,{pivot:pin,uvScale:2.535,chordUV:true});
    const pos=leaf.geometry.attributes.position;
    // The neutral setting is down at the leading edge.
    for(let j=0;j<pos.count;j++)pos.setY(j,pos.getY(j)+Math.tan(4.167*deg)*pos.getZ(j));
    leaf.geometry.computeVertexNormals();
    const mount=7.741;
    const h=shell.tailSlope*(2.483-shell.tailPin[0])+(mount-pin[2])*Math.tan(4.167*deg);
    const a:V=[s*2.483-pin[0],h+(mount-6.434)*Math.tan(15*deg),6.434-pin[2]];
    const b:V=[a[0],h,mount-pin[2]];
    rod(unit,p.nickel,a,b,.023,.033,17);
    bulb(unit,p.skin,b,[.036,.036,.139],16);
    rod(aft,p.steel,[s*.924,pin[1],pin[2]],[s*1.126,pin[1],pin[2]],.069,.062,24);
    const socket:Station[]=[[4.986,.034,-.233,-.173,1.024*s],[5.711,.101,-.243,.004,1.025*s],
      [6.409,.109,-.216,.011,1.016*s],[7.112,.042,-.117,-.031,1.004*s]];
    loft(aft,p.nickel,smoothLoft(socket,4),21);
    actions.push(state=>unit.setRotationFromAxisAngle(axis,.406*state.pitch));
  }
}

function structure(parts:T.Group[],p:FlagonFinish){
  // Internal frames meet at the two structural seams.
  for(const [idx,a,b] of [[1,-8.17,shell.seams[0]],[0,...shell.seams],[2,shell.seams[1],6.499]]){
    const zone=group(parts[idx],"fuselage frame");zone.userData.internals=true;
    for(let j=0;j<8;j++){
      const z=lerp(a,b,j/7);
      const [,w,l,h,,q]=station(skin,z);
      // The intake bores and the speed-brake pockets interrupt the
      // outer hoop. Keep the secondary frames behind their liners.
      const width=idx===2 && z<5.18?w*.814:w-.057;
      const db=idx===2 && z<5.18?.182:.061;
      const rib:Station=[z,width,l+db,h-db,0,q];
      if(idx===0 && z<-.9){
        // The opposite shoulders tie into the upper and lower duct
        // collars. No full hoop can cross either air passage.
        hoop(zone,p.nickel,rib,.009,-.833,.833,24);
        hoop(zone,p.nickel,rib,.009,2.448,tau-2.448,23);
      }else if(idx===1){
        hoop(zone,p.nickel,rib,.009,1.163,2.443,30);
        hoop(zone,p.nickel,rib,.009,-2.443,-1.163,30);
      }else hoop(zone,p.nickel,rib,.009,-Math.PI,Math.PI,40);
    }
  }
  for(const [type,id,position,extents] of kit["Su-15TM"]){
    if(String(type).startsWith("tank"))continue;
    const element=group(parts[id as number],type as string,position as V);
    element.userData.internals=true;
    const [x,y,z]=extents as V;
    if(type==="radar"){
      const dish=group(element,"antenna");
      rod(dish,p.nickel,[0,0,.18],[0,0,.064],.047,.072,20);
      bulb(dish,p.brass,[0,0,.018],[x,y,.075],24);
      ring(dish,p.steel,[0,0,.017],y,.009,36);
    }else{
      box(element,p.blue,[0,0,0],[x*2,y*2,z*2],Math.min(.026,x*.25));
      for(const d of [-.6,.6]){
        box(element,p.nickel,[0,0,z*d],[x*2+.009,y*2+.009,.016],.003);
      }
    }
  }
}
function pylons(parts:T.Group[],p:FlagonFinish){
  for(const [k,pos] of spec.stations.entries()){
    const s=k%2?1:-1,belly=k>=4;
    const parent=parts[belly?0:k<2?3+k%2:5+k%2];
    const shelf=group(parent,"station",pos as V);
    shelf.userData.pylon=k;shelf.userData.side=s;shelf.userData.followsWing=!belly;
    const top=belly?.39:k<2?.409:.351;
    const forward=k>=2&&k<4?-.598:-.533;
    const outline:Rib[]=[[.078,forward,.529,0,.088],[.146,forward+.119,.457,0,.08],
      [top-.03,forward+.304,.354,0,.076],[top,forward+.328,.344,0,.046]];
    foil(shelf,p.skin,outline,1,{vertical:true,uvScale:top});
    box(shelf,p.nickel,[0,.066,0],[.105,.079,1.196],.008);
    for(const d of [-1,1]){
      box(shelf,p.steel,[.045*d,.071,0],[.021,.061,1.223],.004);
      for(const z of [-.282,.282])rod(shelf,p.steel,[.028*d,.076,z],[.082*d,.015,z],.011,.013,11);
    }
    group(shelf,"store").userData.slot=k;
  }
}

export class Flagon{
  readonly root=new T.Group();
  readonly parts=names.map(name=>group(this.root,name));
  readonly eye=eye;
  readonly finish=new FlagonFinish();
  private readonly actions:Animate[]=[];
  constructor(){
    const p=this.finish,[mid,nose,tail]=this.parts;
    this.root.name="Su-15TM";
    const [a,b]=shell.seams;
    const front=loft(nose,p.body,skin.filter(r=>r[0]<=a),112,undefined,undefined,hullUV);
    openWell(front,[[-.326,.491,-6.578],[.326,.891,-4.705]]);
    const body=loft(mid,p.body,skin.filter(r=>r[0]>=a&&r[0]<=b),112,undefined,undefined,hullUV);
    brakeBays(tail,p,this.actions);
    for(const [owner,lo,hi] of [[nose,-4.08,a],[mid,a,b]] as const){
      const rows=smoothLoft(shell.spine as Station[],3).filter(r=>r[0]>=lo&&r[0]<=hi);
      loft(owner,p.skin,rows,36);
    }
    const pressure=group(nose,"pressure head");
    loft(pressure,p.nickel,shell.receiver as Station[],28);
    disc(pressure,p.night,[0,-.386,-13.592],.007,12).rotation.y=Math.PI;
    for(const z of [-12.812,-12.142,-12.009]){
      const row=station(shell.receiver as Station[],z);
      const y=(row[2]+row[3])*.5;
      for(let i=0;i<4;i++){
        const ray=(r:number,h:number):V=>[r*Math.sin(i*tau*.25),y+r*Math.cos(i*tau*.25),z+h];
        quad(pressure,p.nickel,[ray(.014,-.044),ray(.091,.031),ray(.094,.081),ray(.014,.016)]);
      }
    }
    for(const z of [-8.272,-8.231,-7.995,3.745])hoop(z<0?nose:tail,p.nickel,station(skin,z),.0046);
    for(const s of [-1,1]){
      const v=sectionPoint(station(skin,-7.968),s*2.613);
      const end:V=[v[0]+.029*s,v[1]-.183,v[2]+.319];
      line(nose,p.nickel,[v,[v[0],v[1]-.116,v[2]+.056],end],.021,10,4);
      rod(nose,p.steel,[s*.194,-.693,-8.159],[s*.194,-.834,-8.169],.006,.004,9);
      rod(nose,p.steel,[s*.237,-.689,-8.165],[s*.237,-.811,-8.169],.006,.004,9);
    }
    const panels=[-1,1].map(s=>wing(this.parts,p,s,this.actions));
    this.actions.push(glasswork(nose,p,false));
    occupant(nose,p);
    propulsion(this.parts,p,this.actions,[front,body]);
    landingGear(this.parts,front,body,panels,p,this.actions);
    structure(this.parts,p);tailgroup(this.parts,p,this.actions);
    pylons(this.parts,p);
    batch(this.root);
  }
  pose(state:JetPose){for(const fn of this.actions)fn(state);}
}
