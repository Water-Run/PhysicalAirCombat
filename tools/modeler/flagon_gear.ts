// SPDX-License-Identifier: GPL-3.0-or-later
// KN-9 twin front wheels fold forward. The two main axles turn inboard
// about the wing trunnions and stow flat in the underside of the roots.
import * as T from "three";
import gear from "../../data/gear/Su-15TM.json";
import shell from "../../data/shells/Su-15TM.json";
import fleet from "../../data/fleet.json";
import {box,bulb,clamp,deg,disc,group,lerp,line,quad,ring,rod,smooth,tau,
  type Rib,type Station,type V} from "./geometry";
import {handed,contourPanel,openWell,stationBottomY,wingBottomY,wingTopY} from "./bays";
import {tyreRow} from "./liner_parts";
import {gearPose,type GearSet} from "./fleet/gear";
import type {Animate} from "./mechanics";
import {smoothLoft} from "./sections";
import {FlagonFinish,hullUV,wingDepth} from "./flagon_finish";

const plan=fleet["Su-15TM"].plan;
const ribs=plan.ribs as Rib[],skin=smoothLoft(shell.barrel as Station[],5);
const truck=gear as unknown as GearSet;
const edge=gear.legs[2].door.hinge[0];
const inner=.493,step=1.594;

export function profile(x:number,z:number,y:number){
  // Run out the pocket *past* the structural division at x=2.585. At the
  // swept leading edge the lower lip rejoins the uninterrupted upper lip.
  const a=ribs[plan.division-1],b=ribs[plan.division];
  const leading=a[1]+(b[1]-a[1])*(x-a[0])/(b[0]-a[0]);
  const fade=smooth((2.887-x)/.314)*smooth((.895-Math.abs(z-.877))/.311)*smooth((z-leading)/.343);
  const clearance=-.383+.114*smooth((x-1.57)/.616);
  return lerp(y,Math.min(y,clearance),fade);
}
function bottom(x:number,z:number){
  const hull=stationBottomY(skin,x,z);
  const f=wingBottomY(ribs,Math.abs(x),z);
  if(f===null)return hull??-.149;
  return Math.min(hull??0.,profile(Math.abs(x),z,f));
}
function helpers(parent:T.Group,name:string,i:number,v:V){
  const node=group(parent,name,v);
  node.userData.side=i===1?-1:1;node.userData.leg=i;
  return node;
}

function pocket(parent:T.Group,p:FlagonFinish,a:number,b:number,front:number,back:number,nose:boolean){
  const insert=group(parent,"bay lining");
  // The well is as deep as the wing allows: near the swept leading edge the
  // roof follows the upper skin down instead of coming out through it.
  const roof=(x:number,z:number)=>{
    if(nose)return .029;
    const y=.079-.113*smooth((Math.abs(x)-1.49)/.989),top=wingTopY(ribs,Math.abs(x),z);
    return top===null?y:Math.max(bottom(x,z)+.018,Math.min(y,top-.016));
  };
  const at=(x:number,z:number,high:boolean):V=>[x,high?roof(x,z):bottom(x,z)+.016,z];
  const nx=nose?16:45,nz=15;
  for(let u=0;u<nx;u++){
    const l=lerp(a,b,u/nx),r=lerp(a,b,(u+1)/nx);
    for(const z of [front,back]){
      const cut=nose?false:Math.abs(l)>1.593&&Math.abs(l)<1.613;
      if(!cut)quad(insert,p.gear,[at(l,z,false),at(r,z,false),at(r,z,true),at(l,z,true)]);
    }
    for(let k=0;k<(nose?1:nz);k++){
      const n=nose?1:nz,lo=lerp(front,back,k/n),hi=lerp(front,back,(k+1)/n);
      quad(insert,p.wall,[at(l,lo,true),at(l,hi,true),at(r,hi,true),at(r,lo,true)]);
    }
  }
  for(const x of [a,b]){
    if(!nose && Math.abs(x)>.938 && Math.abs(x)<1.656)continue;
    for(let k=0;k<nz;k++){
      const lo=lerp(front,back,k/nz),hi=lerp(front,back,(k+1)/nz);
      quad(insert,p.gear,[at(x,lo,false),at(x,hi,false),at(x,hi,true),at(x,lo,true)]);
    }
  }
  for(const u of [.095,.874]){
    const x=lerp(a,b,u);
    const run=(k:number):V=>{const z=lerp(front+.008,back-.008,k/8);return [x,roof(x,z)-.004,z];};
    for(let k=0;k<8;k++)rod(insert,p.strut,run(k),run(k+1),.007,.007,7);
    for(let k=1;k<5;k++){
      const z=lerp(front,back,k/5);
      box(insert,p.brass,[x,roof(x,z)-.004,z],[.028,.011,.009]);
    }
  }
}

function suspension(part:T.Group,p:FlagonFinish,i:number,actions:Animate[]){
  const leg=gear.legs[i],s=i===1?-1:1,nose=i===0;
  const pivot=leg.pivot as V,axle=leg.axle as V,shape=leg.wheel;
  const dx=axle[0]-pivot[0],length=pivot[1]-axle[1],dz=axle[2]-pivot[2];
  const link=helpers(part,"gear swing",i,pivot);
  const slide=helpers(link,"oleo",i,[dx,-length,dz]);
  slide.userData.extension=length;
  const tire=helpers(slide,"wheel",i,[0,0,0]);
  tyreRow(tire,p,shape);
  for(const w of tire.children){
    if(w.name!=="hub"||!(w instanceof T.Group))continue;
    const half=shape.width/2,r=shape.radius;
    for(const d of [-1,1]){
      disc(w,p.jade,[d*half*1.024,0,0],.484*r,34).rotation.y=d*Math.PI/2;
      ring(w,p.jade,[d*half*1.056,0,0],.377*r,.009,37).rotation.y=Math.PI/2;
      rod(w,p.jade,[d*half*1.046,0,0],[d*half*1.083,0,0],.236*r,.192*r,28);
      for(let k=0;k<12;k++){
        const phi=(k+.5)*tau/12;
        const y=r*.327*Math.cos(phi),z=r*.327*Math.sin(phi);
        rod(w,p.dark,[d*half*1.015,y,z],[d*half*1.039,y,z],.012,.014,11);
      }
    }
  }
  const trunnion=(v:number):V=>nose?[v,0,0]:[0,0,v];
  const offset=nose?0:-.031*s;
  const attach:V=[dx+offset,0,dz-(nose?.184:.201)];
  const a=(y:number):V=>[attach[0],-y,attach[2]];
  const b=(y:number):V=>[offset,y,nose?-.184:-.201];
  const radius=nose?.048:.053,stop=nose?.947:.595;
  rod(link,p.steel,trunnion(-.141),trunnion(.141),radius*1.02,radius,24);
  for(const side of [-1,1]){
    rod(link,p.nickel,trunnion(.101*side),trunnion(.123*side),radius*1.27,radius*1.27,21);
    rod(link,p.strut,trunnion(.113*side),a(.358),radius*.659,radius*.612,14);
  }
  rod(link,p.strut,[0,0,0],a(.297),radius*1.04,radius*1.286,21);
  rod(link,p.strut,a(.268),a(stop),radius,radius*.974,26);
  for(const t of [.277,.327,.493,.577,stop-.126,stop-.037,stop-.018]){
    rod(link,p.alloy,a(t),a(t+.016),radius*1.11,radius*1.124,18);
  }
  const tip=nose?.369:.47;
  rod(slide,p.piston,b(tip),b(nose?.829:.937),radius*.723,radius*.721,22);
  rod(slide,p.strut,b(tip-.043),b(tip+.012),radius*.891,radius*.921,22);
  // The fork is on the inboard face of a main tyre. The KN-9 axle has
  // a central fork in the gap between the two non-braked tyres.
  const hub:V=[nose?0:-.182*s,0,0];
  const knee:V=[hub[0],nose?.238:.412,nose?-.207:-.216];
  rod(slide,p.strut,b(tip-.018),knee,nose?.039:.046,nose?.036:.042,18);
  rod(slide,p.strut,knee,hub,nose?.032:.041,nose?.031:.045,18);
  rod(slide,p.nickel,knee,[hub[0],.146,-.086],.016,.019,12);
  rod(slide,p.steel,hub,[nose?.079:0.,0,0],nose?.034:.043,nose?.034:.043,18);
  if(nose){
    rod(slide,p.steel,hub,[-.079,0,0],.034,.034,18);
    for(const d of [-1,1]){
      const a:V=[d*.061,.449,-.184],e:V=[d*.064,.391,-.301],f:V=[d*.031,.284,-.226];
      rod(slide,p.strut,a,e,.014,.014,12);
      rod(slide,p.strut,e,f,.014,.014,12);
      for(const [x,y,z] of [a,e,f])rod(slide,p.steel,[x-.013,y,z],[x+.013,y,z],.019,.019,11);
    }
    for(let j=0;j<4;j++){
      const n=lerp(.368,.476,j/3);
      rod(slide,p.nickel,b(n),b(n+.012),.047,.047,16);
    }
  }
  const wire:V[]=[.093,.24,.358,.578,stop-.026].map(y=>[attach[0]+radius*.914,-y,attach[2]-radius*.681]);
  line(link,p.night,wire,.008,6,4);
  line(slide,p.dark,[b(tip-.02),[hub[0],knee[1],-.256],[hub[0],.182,-.247],hub],.007,7,3);
  for(const v of [.243,.344,.407]){
    const h=a(v);
    rod(link,p.brass,[h[0]+.042,h[1],h[2]-.021],[h[0]+.042,h[1]-.026,h[2]-.021],.012,.012,8);
  }
  if(!nose){
    // The secondary fixed-to-strut fairing rotates with its attachment.
    const support=group(link,"strut plate stay");
    rod(support,p.steel,a(.378),[s*.037,-.384,.072],.012,.014,10);
    rod(support,p.steel,a(.523),[s*.036,-.527,.072],.012,.014,10);
    box(support,p.skin,[s*.034,-.489,.076],[.012,.305,.154],.005);
    // A tapered lower guard is fixed to the sliding axle carrier. It
    // must clear both the rolling tyre and the independently hinged door.
    const guard=group(slide,"axle fairing");
    const profiles:V[]=[[.053,-.103,.084],[.158,-.156,.133],[.254,-.202,.154],[.351,-.212,.126]];
    const face=(index:number,d:number,depth:number):V=>{
      const [y,a,b]=profiles[index];
      return [s*(.134+depth-.003*y),y,d<0?a:b];
    };
    for(let j=1;j<profiles.length;j++){
      for(const layer of [-.003,.003]){
        const exterior:[V,V,V,V]=[face(j-1,-1,layer),face(j,-1,layer),face(j,1,layer),face(j-1,1,layer)];
        if(s*layer<0)exterior.reverse();
        quad(guard,layer>0?p.skin:p.gear,exterior);
      }
      for(const d of [-1,1])rod(guard,p.nickel,face(j-1,d,0),face(j,d,0),.004,.004,9);
    }
    for(const d of [-1,1]){
      const q:V=[s*.131,.136,d*.075];
      rod(guard,p.strut,[s*.121,.002,d*.031],q,.009,.01,10);
      rod(guard,p.nickel,[s*.129,.124,d*.074],[s*.128,.332,d*.084],.007,.009,10);
    }
  }
  actions.push(q=>{
    const pos=gearPose(truck,i,q.gear);
    link.rotation.set(pos.pitch,0,pos.roll,"XYZ");slide.position.y=-length+q.compression[i]+pos.shorten;
    slide.rotation.y=nose?-(q.noseSteer??0):0.;tire.rotation.x=-q.wheel[i];
  });
}

function door(parent:T.Group,p:FlagonFinish,i:number,s:number,leaf:boolean,actions:Animate[]){
  const leg=gear.legs[i],nose=i===0;
  const boxFit=leaf?leg.leaves[0]:leg.door;
  const left=nose?s*.288:leaf?s*inner:s*edge;
  const right=nose?0:s*step;
  const z=boxFit.hinge[2],len=boxFit.length,front=z-.5*len,aft=z+.5*len;
  const crown=Math.min(...Array.from({length:31},(_,j)=>bottom(left,lerp(front,aft,j/30))))-.002;
  const pin:V=[left,crown,z];
  const hinge=helpers(parent,leaf?"inner leaf":"hinged door",i,pin);
  hinge.userData.side=s;
  const sign=nose?-s:1;
  if(nose)hinge.userData.motion={door_sign:sign};
  // Wheel doors nest back into the belly at downlock. Only the
  // outboard leg door remains open against the shock strut.
  if(!nose)hinge.userData.motion={unseat_m:leaf?.064:0,closed_y:crown,open_rad:Math.abs(boxFit.angle_deg)*deg,
    door_axis:[0,0,1],spans_root:leaf};
  const inset=Math.sign(right-left)*(nose?.0032:.0026);
  const plate=hinge;
  const finish=nose?p.body:p.wing[i-1];
  const floor=(x:number,z:number)=>{
    const base=bottom(x,z);
    if(!nose)return base;
    return base-.034*smooth((.269-Math.abs(x))/.082)*smooth((.574-Math.abs(z+7.015))/.236);
  };
  contourPanel(plate,finish,p.gear,pin,left+inset,right-inset,front+.005,aft-.005,floor,.012,36,32,
    undefined,(x,z)=>nose?[(z-hullUV[0])/(hullUV[1]-hullUV[0]),(s>0?0:1)+s*Math.asin(Math.abs(x)/.59)/tau]:
      [.501+.498*Math.abs(x)/4.67,.5-z/wingDepth]);
  if(!nose&&!leaf){
    // The outer leaf moves clear first. An overlapping metal edge
    // protects the centre seam over the stowed hydraulic strut.
    contourPanel(plate,p.skin,p.gear,pin,right+s*.021,right-s*.013,front+.009,aft-.009,
      (x,v)=>floor(x,v)-.010,.003,4,23);
  }
  for(const j of [.078,.327,.707,.932]){
    const v=lerp(front+.022,aft-.022,j);
    const span:V[]=Array.from({length:16},(_,k)=>{
      const x=lerp(left+inset*6,right-inset*6,k/15);
      return [x-left,floor(x,v)-pin[1]+.017,v-z];
    });
    line(plate,p.strut,span,.0064,6,2);
  }
  for(const m of [-.269,.261]){
    rod(plate,p.steel,[0,0,m*len-.043],[0,0,m*len+.043],.012,.012,13);
  }
  actions.push(q=>{
    const k=gearPose(truck,i,q.gear);
    if(leaf){
      const rate=clamp(Math.abs(k.leaves)/(Math.abs(boxFit.angle_deg)*deg));
      hinge.position.y=crown-.064*clamp(rate/.14);
      hinge.rotation.z=-s*boxFit.angle_deg*deg*clamp((rate-.14)/.86);
    }else hinge.rotation.z=sign*k.door;
  });
}
export function landingGear(parts:T.Group[],front:T.Mesh,body:T.Mesh,panels:T.Mesh[],p:FlagonFinish,actions:Animate[]){
  openWell(front,[[-.288,-.978,-7.536],[.288,-.225,-4.942]],true);
  pocket(parts[1],p,-.288,.288,-7.536,-4.942,true);
  for(const s of [-1,1])door(parts[13],p,0,s,false,actions);
  for(const [i,s] of [-1,1].entries()){
    const carrier=parts[3+i];
    for(const [a,b,lo,hi] of [[inner,step,.303,1.451],[step,edge,.442,1.25]]){
      const cut=handed(s,[a,-1.01,lo],[b,-.044,hi]);
      openWell(body,cut,true);openWell(panels[i],cut,true);
      pocket(carrier,p,s*a,s*b,lo,hi,false);
    }
    // A carry-through aperture through the inboard web. Keep the
    // upper wing and pressure-chamber roof continuous.
    // The telescoping arm sweeps past the through-web on extension.
    // Its pocket extends to the same liner roof used for the tyre.
    openWell(body,handed(s,[.798,-.482,.303],[1.166,.075,1.451]));
    openWell(panels[i],handed(s,[.914,-.47,.303],[1.024,.075,1.451]));
    // Liner closes across the step between the tyre recess and the arm.
    for(const [a,b] of [[.303,.442],[1.25,1.451]]){
      const x=s*step;
      quad(carrier,p.gear,[[x,bottom(x,a)+.014,a],[x,.014,a],[x,.014,b],[x,bottom(x,b)+.014,b]]);
    }
    const part=parts[14+i];
    door(part,p,i+1,s,false,actions);door(part,p,i+1,s,true,actions);
    const px=s*1.317,pz=-1.189;
    const base=bottom(px,pz)+.037;
    const seat=group(carrier,"lamp recess",[px,base,pz]);
    seat.userData.followsWing=true;seat.userData.side=s;
    const frontZ=-.052,rear=.171,half=.079;
    openWell(panels[i],handed(s,[1.317-half,-.362,pz+frontZ],[1.317+half,-.048,pz+rear]),true);
    box(seat,p.dark,[0,.052,(rear+frontZ)*.5],[half*2,.012,rear-frontZ+.004]);
    for(const x of [-half,half]){
      for(let j=0;j<9;j++){
        const a=lerp(frontZ,rear,j/9),b=lerp(frontZ,rear,(j+1)/9);
        const y=(q:number)=>bottom(px+x,pz+q)-base+.002;
        quad(seat,p.steel,[[x,y(a),a],[x,y(b),b],[x,.052,b],[x,.052,a]]);
      }
      rod(seat,p.steel,[x,.036,.0],[x*.844,.0,.0],.005,.005,8);
    }
    for(const z of [frontZ,rear]){
      const y=(x:number)=>bottom(px+x,pz+z)-base+.002;
      quad(seat,p.steel,[[-half,y(-half),z],[half,y(half),z],[half,.052,z],[-half,.052,z]]);
    }
    rod(seat,p.trim,[-half,.0,0],[half,.0,0],.007,.007,12);
    const lamp=group(seat,"landing lamp");
    lamp.userData.leg=i+1;lamp.userData.side=s;
    lamp.userData.extension=84*deg;
    const shade=group(lamp,"landing lamp shell",[0,-.003,.078]);
    for(const d of [-1,1])rod(lamp,p.wall,[d*.04,0,0],[d*.039,-.006,.071],.007,.007,10);
    shade.rotation.x=-Math.PI/2;
    rod(shade,p.nickel,[0,0,-.015],[0,0,.009],.057,.063,22);
    ring(shade,p.steel,[0,0,-.017],.057,.0047,25);
    bulb(shade,p.glass,[0,0,-.02],[.051,.051,.008],14);
    const lens=group(shade,"runway lens",[0,0,-.029]);
    lens.userData.leg=i+1;lens.userData.side=s;
    // The filament/reflector is visible through the optical cover,
    // never proud of it. The projector origin stays on the outer side.
    disc(lens,p.lamp,[0,0,.0086],.047,26).rotation.y=Math.PI;
    actions.push(q=>lamp.rotation.x=q.lamps?84*deg:0.);
  }
  for(let i=0;i<3;i++)suspension(parts[13+i],p,i,actions);
}
