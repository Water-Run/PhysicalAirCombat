// SPDX-License-Identifier: GPL-3.0-or-later
// J-8I tricycle gear. The axle, link offsets and bearings are shared by
// the FDM and the model. Door and yoke details are visual approximations.
import * as T from "three";
import truck from "../../data/gear/J-8I.json";
import {box,bulb,clamp,disc,group,line,mesh,quad,ring,rod,tau,type V} from "./geometry";
import {contourPanel} from "./bays";
import {BODY_RANGE,type ShenyangFinish} from "./shenyang_finish";
import type {Animate} from "./mechanics";

type Skin=(x:number,z:number)=>number;

function hub(node:T.Group,p:ShenyangFinish,r:number,b:number,nose:boolean){
  const contour=[[-.496,.58],[-.508,.737],[-.477,.878],[-.406,.954],[-.357,.972],[-.278,.989],
    [-.231,.991],[-.215,.975],[-.206,.993],[-.08,.999],[-.071,.984],[-.059,1.],
    [.059,1.],[.071,.984],[.08,.999],[.206,.993],[.215,.975],[.231,.991],
    [.278,.989],[.357,.972],[.406,.954],[.477,.878],[.508,.737],[.496,.58]];
  const tire=new T.LatheGeometry(contour.map(([u,v])=>new T.Vector2(r*v,b*u)),64);
  tire.rotateZ(-Math.PI*.5);
  mesh(node,tire,p.tire);
  rod(node,p.hub,[-b*.467,0,0],[b*.467,0,0],r*.616,r*.616,40);
  for(const s of [-1,1]){
    const at=(d:number,y=0.,z=0.):V=>[b*d*s,y,z];
    for(const scale of [.575,.514,.232])ring(node,p.hub,at(.482),r*scale,.0075,48).rotation.y=Math.PI/2;
    rod(node,p.hub,at(.452),at(.529),r*.49,r*.212,38);
    rod(node,p.steel,at(.5),at(.591),r*.168,r*.151,24);
    rod(node,p.bright,at(.589),at(.602),r*.106,r*.088,21);
    const n=nose?8:14;
    for(let j=0;j<n;j++){
      const a=tau*j/n,v=Math.cos(a)*r*.392,w=Math.sin(a)*r*.392;
      disc(node,p.dark,at(.491,v,w),r*.071,14).rotation.y=s*Math.PI*.5;
      rod(node,p.bright,at(.508,v*.718,w*.718),at(.536,v*.718,w*.718),r*.018,r*.016,7);
    }
  }
}

function throat(parent:T.Group,p:ShenyangFinish,left:number,right:number,fore:number,aft:number,
                lower:Skin,roof:(x:number)=>number){
  const lip=group(parent,"bay lining");
  const xAt=(i:number)=>left+(right-left)*i/42;
  for(const z of [fore,aft]){
    for(let i=0;i<42;i++){
      const a=xAt(i),b=xAt(i+1);
      const lo=lower((a+b)*.5,z)+.032,hi=roof((a+b)*.5);
      if(hi<=lo)continue;
      box(lip,p.cover,[(a+b)*.5,(hi+lo)*.5,z],[Math.abs(b-a)*1.014,hi-lo,.007]);
    }
  }
  for(const x of [left,right]){
    const steps=16;
    for(let j=0;j<steps;j++){
      const step=(aft-fore)/steps;
      const z=fore+(j+.5)*step;
      const lo=lower(x,z)+.032,hi=roof(x);
      if(hi>lo)box(lip,p.cover,[x,(hi+lo)*.5,z],[.011,hi-lo,step*1.012]);
    }
  }
  const limits=Array.from({length:43},(_,i)=>xAt(i));
  for(const [i,m] of limits.slice(1).entries()){
    const a=limits[i],b=m;
    const piece=box(lip,p.steel,[(a+b)*.5,(roof(a)+roof(b))*.5,(aft+fore)*.5],
      [Math.hypot(b-a,roof(b)-roof(a))+.002,.015,aft-fore+.006]);
    piece.rotation.z=Math.atan2(roof(b)-roof(a),b-a);
  }
  for(const t of [.21,.51,.79]){
    const z=fore+t*(aft-fore);
    line(lip,p.strut,limits.map(x=>[x,roof(x)-.014,z]),.009,6,1);
  }
}
export function shenyangGear(parent:T.Group,p:ShenyangFinish,index:number,lower:Skin):Animate{
  const leg=truck.legs[index],nose=index===0,s=index===1?-1:1;
  const [x,y,z]=leg.axle,pivot=leg.pivot as V;
  const offset=(leg.upright_link??[0,0,0]) as V;
  const l=pivot[1]-y+offset[1],dx=x-pivot[0]-offset[0],dz=z-pivot[2]-offset[2];
  const swing=group(parent,"gear swing",pivot);
  const oleo=group(swing,"oleo",[dx,-l,dz]);
  oleo.userData.extension=l;
  const fork=nose?oleo:group(oleo,"upright fork");
  const wheel=group(fork,"wheel",offset);
  hub(wheel,p,leg.wheel.radius,leg.wheel.width,nose);
  const pin=(a:number):V=>nose?[a,0.,0.]:[0.,0.,a];
  const at=(d:number):V=>[dx,-d,dz];
  const fat=nose?.041:.042;
  rod(swing,p.strut,pin(-.115),pin(.115),fat*1.14,fat*1.14,24);
  for(const side of [-1,1]){
    rod(swing,p.steel,pin(side*.088),pin(side*.099),fat*1.3,fat*1.3,24);
    rod(swing,p.bright,pin(side*.113),pin(side*.122),fat*.8,fat*.8,14);
  }
  rod(swing,p.strut,[0,0,0],at(.364),fat*1.38,fat,22);
  // The upper cylinder ends above the fork at full compression.
  // A central post through the tyre would bind at the first turn.
  const end=nose?.66:.842;
  rod(swing,p.strut,at(.337),at(end),fat,fat,23);
  for(const d of [.341,.415,end-.116,end-.056,end-.012])
    rod(swing,p.blueSteel,at(d-.011),at(d+.011),fat*1.096,fat*1.096,24);
  const foot=nose?.376:.024;
  rod(oleo,p.bright,[0,foot,0],[0,.835,0],fat*.737,fat*.737,28);
  rod(oleo,p.steel,[0,foot,0],[0,foot+.104,0],fat*.932,fat*.973,17);
  for(const sign of [-1,1]){
    const stay:V=nose?[sign*.088,-.073,.019]:[s*.011,-.045,sign*.109];
    rod(swing,p.strut,stay,[dx+sign*.021,-.547,dz],.015,.021);
    if(nose){
      const off=sign*.116;
      rod(fork,p.strut,[0,.406,0],[off,.324,.021],.032,.027);
      rod(fork,p.strut,[off,.324,.021],[off,.093,.018],.027,.022);
      rod(fork,p.strut,[off,.093,.018],[off,.002,0],.022,.025);
      rod(fork,p.steel,[off,0,0],[.078*sign,0,0],.033,.032);
    }
  }
  if(!nose){
    // A fork link holds the main wheel upright as the strut rotates inward.
    const knuckle:V=[0,offset[1],offset[2]];
    rod(fork,p.strut,[0,0,0],knuckle,.041,.047,24);
    rod(fork,p.steel,knuckle,offset,.037,.034,24);
    rod(fork,p.blueSteel,[-.037*s,offset[1],0],[.017*s,offset[1],0],.069,.068,24);
    // The rotating eye is centred on the end pin. Its ears stop
    // short of the sliding sleeve as the wheel stays upright.
    for(const d of [.041,.067])rod(fork,p.strut,[0,d,0],[.030*s,d,0],.023,.023,16);
    line(oleo,p.dark,[[0,.236,.016],[-s*.047,.139,.035],[-s*.047,.077,.037],[0,.055,.021]],.0065,7,3);
  }
  const wire:V[]=[.248,.371,.51,end-.087,end-.017].map(d=>[dx+fat*.746*s,-d,dz+fat*.706]);
  line(swing,p.dark,wire,.0063,8,2);
  // Mount the main lamp ahead of the strut, in the chordwise
  // space available in the well, not below the folded door.
  const seat:V=nose?[dx+fat*1.69*s,-.521,dz-.023]:[dx+.01*s,-.521,dz-.127];
  if(!nose)rod(swing,p.strut,[dx,-.521,dz-.029],[seat[0],seat[1],seat[2]+.044],.016,.013,14);
  const light=group(swing,"landing fixture",seat);
  rod(light,p.cover,[0,0,.057],[0,0,-.048],.049,.059,20);
  ring(light,p.bright,[0,0,-.049],.054,.006,28);
  bulb(light,p.glass,[0,0,-.054],[.051,.051,.014]);
  const lens=group(light,"runway lens",[0,0,-.068]);
  disc(lens,p.white,[0,0,0],.049,26).rotation.y=Math.PI;
  const plate=leg.door,len=plate.length,front=plate.hinge[2]-len*.5,back=front+len;
  // The curved door seats at |x|=.279. Recess the inner wall to
  // accommodate the counter-rotating axle end behind that seat.
  const inner=nose?-.204:.251*s,outer=nose?.204:plate.hinge[0];
  const ceiling=(u:number)=>nose?.192:.507-.514*clamp((Math.abs(u)-.67)/.345)-.011*clamp((Math.abs(u)-1.89)/.2);
  throat(parent,p,Math.min(inner,outer),Math.max(inner,outer),front,back,lower,ceiling);
  const doors:T.Group[]=[];
  // The ventral aperture is the full width of both leaves. Model the
  // visible near and far returns separately; the split is a visual fit.
  const leaves=nose?[plate,plate]:[plate,...leg.leaves];
  for(const [number,leaf] of leaves.entries()){
    const sign=nose&&number===1?-1:1;
    const u=leaf.hinge[0]*sign,v=leaf.hinge[2];
    const edge=nose?0:u+(leaf===plate?-s:s)*leaf.width;
    // Cant both nose hinges with the tapered sill. A horizontal axis
    // below the forward lip sweeps the two leaves through each other.
    const slope=nose?(lower(u,back)-lower(u,front))/len:0;
    const floor=nose?.5*(lower(u,front)+lower(u,back))-.003:
      Math.min(...Array.from({length:48},(_,j)=>lower(u,front+j*len/47)))-.002;
    const axisY=(z:number)=>floor+slope*(z-v);
    const root:V=[u,floor,v];
    const moving=group(parent,leaf===plate?"hinged door":"inner leaf",root);
    if(nose){
      moving.userData.motion={door_sign:sign,sill_slope:slope};
      // A straight hinge on a tapered barrel needs a fixed cheek.
      // The short lug on each moving rib rotates about the same pin.
      const cheek=group(parent,"bay lining");
      const outer=u-sign*.009;
      for(let n=0;n<32;n++){
        const a=front+len*n/32,b=front+len*(n+1)/32;
        const lip=(z:number):V=>[outer,lower(outer,z)+.013,z];
        const sill=(z:number):V=>[outer,axisY(z)+.003,z];
        const face:[V,V,V,V]=[lip(a),lip(b),sill(b),sill(a)];
        quad(cheek,p.plain,sign>0?face:[face[3],face[2],face[1],face[0]]);
        quad(cheek,p.cover,[sill(a),sill(b),[u,axisY(b)+.003,b],[u,axisY(a)+.003,a]]);
      }
      rod(cheek,p.steel,[u,axisY(front+.016),front+.016],[u,axisY(back-.016),back-.016],.003,.003,12);
      for(const t of [-.367,0,.34]){
        const zeta=t*len;
        const rise=lower(u+.019*sign,zeta+v)-floor+.015;
        rod(moving,p.strut,[0,slope*zeta,zeta],[.019*sign,rise,zeta],.009,.009,12);
        rod(moving,p.steel,[0,slope*(zeta-.047),zeta-.047],[0,slope*(zeta+.047),zeta+.047],.011,.011,16);
      }
    }
    const slab=group(moving,"door plate");
    const begin=u+Math.sign(edge-u)*(nose?.006:.004),end=edge-Math.sign(edge-u)*(nose?.0015:.004);
    // Map the closed wing door in airframe coordinates, so rivets and
    // service panels continue across the perimeter through a full cycle.
    if(!nose && Math.abs(u)>.8){
      contourPanel(slab,p.wing[s<0?0:1],p.cover,root,begin,end,front+.005,back-.005,
        lower,.013,36,44,undefined,(x,z)=>[Math.abs(x)/4.672,.5-z/8.5]);
    }else contourPanel(slab,p.body,p.cover,root,begin,end,front+.005,back-.005,lower,.013,36,44,
      undefined,(x,z)=>[(z-BODY_RANGE[0])/(BODY_RANGE[1]-BODY_RANGE[0]),(x<0?1:0)+Math.asin(clamp(Math.abs(x)/.945))*Math.sign(x)/tau]);
    const samples=Array.from({length:22},(_,i)=>u+(edge-u)*(.08+i*.84/21));
    for(const zeta of [-.367,.34]){
      const rib:V[]=samples.map(a=>[a-u,lower(a,v+zeta*len)-floor+.017,zeta*len]);
      line(slab,p.strut,rib,.0085,7,2);
    }
    doors.push(moving);
  }
  return state=>{
    const travel=clamp(state.gear);
    const t=1-T.MathUtils.smoothstep(travel,.105,.901);
    const angle=t*leg.retract.roll_deg*Math.PI/180;
    swing.rotation.set(t*leg.retract.pitch_deg*Math.PI/180,0,angle,"XYZ");
    if(!nose)fork.rotation.z=-angle;
    oleo.position.y=-l+clamp(state.compression[index],0,.54*l);
    if(nose)oleo.rotation.y=-state.steer*.52*state.gear;
    wheel.rotation.x=-state.wheel[index];
    const down=T.MathUtils.smoothstep(state.gear,0,.104);
    doors[0].rotation.z=plate.angle_deg*Math.PI/180*down;
    if(nose)for(const door of doors){
      const guide=door.userData.motion;
      door.setRotationFromAxisAngle(new T.Vector3(0,guide.sill_slope,1).normalize(),guide.door_sign*plate.angle_deg*Math.PI/180*down);
    }
    else if(doors.length>1){
      const lead=leg.retract.leaf_start??0;
      const inner=T.MathUtils.smoothstep(travel,lead,.104)*T.MathUtils.smoothstep(1-travel,0,.143);
      doors[1].rotation.z=-s*leg.leaves[0].angle_deg*Math.PI/180*inner;
    }
    lens.visible=state.lamps&&state.gear>.995;
  };
}
