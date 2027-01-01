// SPDX-License-Identifier: GPL-3.0-or-later
// Two copies, one set of glazing stations. The pilot view lives in eye
// space, the exterior in body space. Both use the same sliding guide.
import * as T from "three";
import shell from "../../data/shells/Su-15TM.json";
import {box,bulb,clamp,disc,group,lerp,line,loft,quad,ring,rod,sectionPoint,station,vec,
    type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import {flightCrew} from "./flight_crew";
import type {Animate} from "./mechanics";
import type {FlagonPalette} from "./flagon_finish";
import {cautions,consoleZ,gauges,gyros,tube} from "./flagon_dials";

export const eye=shell.eye as V;
const heights=smoothLoft(shell.hood.map(([z,w,b,t])=>[z,w,2*b-t,t] as Station),6);
const cut=-6.215,rear=-4.924;
const barrel=smoothLoft(shell.barrel as Station[],5),spine=smoothLoft(shell.spine as Station[],3);
function crest(rows:Station[],x:number,z:number){
  if(z<rows[0][0] || z>rows.at(-1)![0])return -2.;
  const [,width,lo,hi,center,power]=station(rows,z);
  const u=Math.abs((x-center)/width);
  if(u>1.)return -2.;
  return .5*(lo+hi+(hi-lo)*Math.pow(1.-u**(2./power),.5*power));
}
function minimum(z:number,x:number){
  let floor=-2.;
  const [,rise,travel]=shell.slide_m;
  for(let j=0;j<=26;j++){
    const t=j/26,progress=z+t*travel;
    const value=Math.max(crest(barrel,x,progress),crest(spine,x,progress));
    floor=Math.max(floor,value-rise*t);
  }
  return floor;
}
function sealDepth(z:number){return lerp(.014,.051,clamp((-4.174-z)/.793));}
function point(z:number,a:number):V{
  const p=sectionPoint(station(heights,z),a);
  // The side rails sit above a cut-out, widening before the seat.
  const rise=clamp((z+6.804)/.523)*clamp((-4.182-z)/.732);
  const v=p[1]+rise*.022*Math.sin(a)**2;
  // Clear the complete sliding envelope, including the taper over the
  // fixed spine. The upper surface still follows the measured profile.
  const lateral=Math.max(0.,Math.abs(p[0])-.018);
  const y=z>cut+.004 && z>rear-.09?Math.max(v,minimum(z,lateral)+sealDepth(z)+.036):v;
  // The greenhouse narrows above the shoulder, leaving the bearing
  // width and the two weather strips unchanged at the sill.
  const riseAbove=clamp((y-.671)/.329);
  return [p[0]*(1-.104*riseAbove),y-.021*riseAbove,p[2]];
}
function arch(z:number,a=-1.538,b=1.538):V[]{
  return Array.from({length:41},(_,j)=>point(z,lerp(a,b,j/40)));
}
function edge(z0:number,z1:number,angle:number):V[]{
  return Array.from({length:25},(_,j)=>point(lerp(z0,z1,j/24),angle));
}
export function glasswork(parent:T.Group,p:FlagonPalette,inside:boolean):Animate{
  const zero:V=inside?[0,-eye[1],-eye[2]]:[0,0,0];
  const sill=group(parent,"canopy sill",zero);
  const fixed=group(sill,"fixed windshield");
  const moving=group(sill,inside?"canopy arch":"canopy hinge",[0,.616,cut]);
  const hood=group(moving,"hood frame",[0,-.616,-cut]);
  moving.userData.motion={release_guide:shell.slide_m,tilt:0.};
  const clear=p.lens.clone();
  if(inside){clear.side=T.BackSide;clear.opacity=.072;}
  const frame=inside?p.night:p.skin;
  const sections=(owner:T.Group,from:number,to:number,glazed:boolean)=>{
    const rows=[station(heights,from),...heights.filter(r=>r[0]>from+1.e-6&&r[0]<to-1.e-6),
      station(heights,to)];
    const glass=loft(owner,glazed?clear:frame,rows,56,[-Math.PI/2,Math.PI/2]);
    glass.castShadow=!glazed;
    const xyz=glass.geometry.attributes.position;
    for(let j=0;j<xyz.count;j++){
      const q=point(xyz.getZ(j),Math.PI*((j%57)/56-.5));
      xyz.setXYZ(j,...q);
    }
    glass.geometry.computeVertexNormals();
  };
  sections(fixed,heights[0][0],cut-.018,true);
  sections(hood,cut+.009,rear,true);
  sections(hood,rear,heights.at(-1)![0],false);
  for(const z of [cut-.031,cut+.026,rear]){
    const owner=z<cut?fixed:hood;
    line(owner,p.night,arch(z),.022,12,2);
    line(owner,frame,arch(z-.002).map(([x,y,w])=>[x*1.017,y+.009,w]),.019,12,2);
    for(let j=0;j<=20;j+=2){
      const v=point(z+.006,-1.448+j*.1448);
      bulb(owner,p.piston,[v[0]*1.027,v[1]+.022,v[2]],[.0037,.004,.004],6);
    }
  }
  for(const s of [-1,1]){
    // Elliptical clear opening and two curved side panes. The central
    // windscreen is bounded by rails tapering toward the forward arch.
    const brace:V[]=[];
    for(let j=0;j<=24;j++){
      const t=j/24;
      brace.push(point(lerp(-6.948,cut-.034,t),s*lerp(1.382,.661,t*t)));
    }
    line(fixed,p.night,brace,.018,10,2);
    line(fixed,frame,brace.map(([x,y,z])=>[x*1.021,y+.007,z]),.013,10,2);
    for(const [owner,a,b] of [[fixed,-7.087,cut-.034],[hood,cut+.029,-4.069]] as const){
      const rail=edge(a,b,s*1.563);
      line(owner,p.night,rail,.024,9,2);
      line(owner,frame,rail.map(([x,y,z])=>[x+s*.009,y-.006,z]),.023,10,2);
      for(let i=1;i<rail.length;i++){
        const v=rail[i-1],w=rail[i];
        const toe=(q:V):V=>[q[0]+.008*s,q[1]-(owner===hood?sealDepth(q[2]):.052),q[2]];
        quad(owner,frame,[v,w,toe(w),toe(v)]);
      }
    }
    const guide=edge(cut+.023,-4.739,s*1.533);
    for(let i=0;i<guide.length;i+=4){
      const x=guide[i][0]+.027*s;
      bulb(hood,p.nickel,[x,guide[i][1]-.031,guide[i][2]],[.0039,.0039,.0039],7);
    }
    // Join the sill to the pressure shell. The canopy can move clear
    // of this fixed return even with both shoes on their guide.
    const rim=(z:number)=>{
      const q=point(z,s*1.55);
      const [,w,b,t,,power]=station(barrel,z);
      const lo=Math.min(q[1]-.104,t-.062);
      const edge=w*(1-Math.abs((lo*2-b-t)/(t-b))**(2/power))**(.5*power);
      const high:V=[q[0]+s*.007,q[1]-(z<cut-.035?.012:.062),z];
      const low:V=[s*(edge-.004),lo,z];
      return [low,high] as const;
    };
    for(let k=0;k<44;k++){
      const [a,b]=rim(lerp(-7.087,-4.875,k/44));
      const [c,d]=rim(lerp(-7.087,-4.875,(k+1)/44));
      quad(sill,frame,s>0?[a,b,d,c]:[c,d,b,a]);
    }
    // Both shoes move on one straight track. Its pitch follows the
    // actual actuator, not the taper of the canopy or of the fuselage.
    const track=group(sill,"slide track");
    const [,dy,dz]=shell.slide_m;
    const front=-5.927,aft=-4.914,railX=.497;
    const centre=(z:number):V=>[s*railX,.428+(z-front)*dy/dz,z];
    const begin=front-.034,end=aft+dz+.036;
    const profile=(z:number):V[]=>{
      const h=centre(z)[1];
      const k=clamp((z-begin+.183)/.183)*clamp((end+.277-z)/.277);
      const base=crest(barrel,.464,z)-.025;
      const cover=lerp(base,h-.009,k*k*(3.-2.*k));
      const knee=Math.min(.424,cover-.021);
      return [[s*.414,base-.024,z],[s*.498,knee,z],[s*.505,cover-.016,z],
              [s*.502,cover,z],[s*.489,cover,z],[s*.485,knee,z],[s*.415,base-.033,z]];
    };
    const segments=Array.from({length:56},(_,j)=>lerp(begin-.183,end+.277,j/55));
    for(let k=1;k<segments.length;k++){
      const a=profile(segments[k-1]),b=profile(segments[k]);
      for(let j=0;j<a.length-1;j++){
        const path:[V,V,V,V]=[a[j],a[j+1],b[j+1],b[j]];
        if(s<0)path.reverse();
        quad(track,frame,path);
      }
    }
    rod(track,p.steel,centre(begin),centre(end),.007,.007,12);
    for(const z of [begin,end])bulb(track,p.nickel,centre(z),[.008,.009,.014],8);
    for(const z of [front,aft]){
      const seat=point(z,s*1.558);
      const q=centre(z);
      const bearing:V=[s*(railX-.023),q[1],z];
      const bracket:V=[bearing[0],Math.max(q[1]+.022,seat[1]-.023),z];
      rod(hood,p.steel,seat,bracket,.009,.011,13);
      rod(hood,p.nickel,bracket,bearing,.011,.011,12);
      rod(hood,p.steel,[s*.472,q[1],z],[s*.486,q[1],z],.016,.016,16);
    }
  }
  const visor=group(hood,"rear-view periscope",[0,1.114,-5.973]);
  const outline:Station[]=[[-.16,.029,-.058,-.013],[-.13,.081,-.038,.022],
    [-.068,.086,-.039,.056],[.019,.084,-.039,.071],[.108,.064,-.037,.038],[.154,.027,-.034,.014]];
  loft(visor,frame,smoothLoft(outline,4),24);
  box(visor,p.trim,[0,.037,.095],[.112,.039,.023],.006).rotation.x=.441;
  box(visor,p.lens,[0,.037,.11],[.092,.026,.004],.002).rotation.x=.441;
  for(const y of [1.071,1.037]){
    rod(hood,p.nickel,[-.064,y,-6.011],[.064,y,-6.011],.008,.008,12);
  }
  const mirror=group(hood,"centre mirror",[0,1.003,-6.011]);
  mirror.rotation.x=.071;
  // The external objective sits above the pilot helmet. Shift the
  // virtual eye by the measured separation of the two optical centres.
  const prism=visor.position.clone().add(vec([0,.037,.11])).sub(mirror.position)
    .sub(vec([0,0,.0105]).applyEuler(mirror.rotation));
  mirror.userData.motion={aperture:[.131,.056],surface_z:.0105,hinge:[0,.034,0],relay_m:prism.toArray()};
  box(mirror,p.night,[0,0,0],[.146,.068,.017],.007);
  box(mirror,p.trim,[0,0,.009],[.132,.057,.002],.001);
  for(const s of [-1,1]){
    rod(hood,p.steel,[s*.066,1.037,-6.011],[s*.066,1.092,-5.991],.006,.005,10);
    bulb(hood,p.alloy,[s*.066,1.037,-6.011],[.008,.007,.008],9);
  }
  const origin=moving.position.clone(),slide=vec(shell.slide_m as V);
  return state=>{moving.position.copy(origin).addScaledVector(slide,state.canopy);};
}

export function occupant(owner:T.Group,p:FlagonPalette){
  const tub=group(owner,"cockpit sill",eye);
  box(tub,p.deck,[0,-.797,-.151],[.754,.044,1.644],.019);
  box(tub,p.blue,[0,-.492,.372],[.714,.574,.074],.029);
  for(const s of [-1,1]){
    box(tub,p.deck,[s*.291,-.537,-.105],[.088,.297,1.209],.013);
    box(tub,p.night,[s*.292,-.388,-.089],[.082,.023,1.041],.009);
    for(let j=0;j<11;j++)rod(tub,p.nickel,[s*.291,-.382,-.534+j*.063],[s*.291,-.353,-.542+j*.063],.008,.007,7);
  }
  const main=group(tub,"instrument panel",[0,0,consoleZ]);
  box(main,p.face,[0,-.372,-.048],[.718,.317,.089],.012);
  box(main,p.night,[0,-.223,-.119],[.697,.039,.238],.009);
  rod(main,p.face,[tube.x,tube.y,-.061],[tube.x,tube.y,.171],tube.r+.013,tube.r,28,true);
  ring(main,p.rubber,[tube.x,tube.y,.172],tube.r,.008,32);
  disc(main,p.dark,[tube.x,tube.y,.045],tube.r,32);
  for(const q of gyros){
    ring(main,p.steel,[q.x,q.y,.017],q.r,.003,20);
    disc(main,p.dark,[q.x,q.y,.017],q.r,24);
  }
  for(const d of gauges){
    const v:V=[d.x,d.y,.017];
    const r=d.radius;
    disc(main,p.night,v,r,24);
    ring(main,p.steel,v,r,.0026,19);
    for(let j=0;j<10;j++){
      const t=(j/9-.5)*d.sweep*Math.PI/180.;
      box(main,p.cream,[v[0]+Math.sin(t)*r*.825,v[1]+Math.cos(t)*r*.825,.018],
         [.0013,r*.13,.001]).rotation.z=-t;
    }
    if(!["ias","alt","rpm0","rpm1","egtPair","flaps","cabinAlt"].includes(d.key))continue;
    for(const minor of d.dual?[false,true]:[false]){
      const hand=group(main,"engine gauge",v);
      hand.userData.engine=d.key==="rpm1"||(d.key==="egtPair"&&minor)?1:0;
      hand.userData.motion={kind:10,reading:d.key,minor,full:d.hi,sweep:d.sweep,cyclic:d.cycles};
      const length=(minor?.54:.84)*r;
      // The pointers sweep over the raised scale marks, which end at .0015.
      box(hand,minor?p.brasspaint:p.cream,[0,length*.45,minor?.0038:.0025],[.0017,length,.0011]);
    }
  }
  const strip=group(main,"warning strip",[cautions.x,cautions.y,.007]);
  box(strip,p.night,[0,0,-.019],[cautions.width,.196,.039],.009);
  for(let j=0;j<20;j++){
    const [x,y]=cautions.at(j);
    box(strip,j%3?p.dark:p.wall,[x,y,.0045],[cautions.tile,.013,.007]);
  }
  for(const s of [-1,1]){
    rod(main,p.nickel,[s*.04,.055,.086],[s*.067,.04,.11],.006,.005,9);
    rod(main,p.night,[s*.069,.061,.103],[s*.069,-.058,.121],.004,.005,9);
  }
  const sight=box(main,p.lens,[0,-.004,.112],[.136,.099,.002]);
  sight.rotation.x=-.207;
  flightCrew(tub,"Su-15TM");
}
