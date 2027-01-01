// SPDX-License-Identifier: GPL-3.0-or-later
// Production IDF: forward-folding nose fork and close-track main axles.
// Dimensions below the trunnions are game fits to independent photographs.
import * as T from "three";
import landing from "../../data/gear/F-CK-1A.json";
import {bulb,clamp,disc,group,line,mesh,quad,ring,rod,smooth,tau,type V} from "./geometry";
import {contourPanel,stationBottomY} from "./bays";
import type {Station} from "./geometry";
import type {Animate} from "./mechanics";
import type {ChingKuoFinish} from "./chingkuo_finish";

function rim(pivot:T.Group,p:ChingKuoFinish,r:number,w:number,nose:boolean){
  // Tread and hub use a common rim seat, with open recesses between spokes.
  const path=[[-.491,.615],[-.523,.739],[-.51,.821],[-.468,.875],[-.395,.93],[-.282,.969],
    [-.193,.991],[-.164,.971],[-.142,.994],[-.034,.997],[-.017,.978],[.017,.978],
    [.034,.997],[.142,.994],[.164,.971],[.193,.991],[.282,.969],[.395,.93],
    [.468,.875],[.51,.821],[.523,.739],[.491,.615],[-.491,.615]];
  const tire=new T.LatheGeometry(path.map(([u,v])=>new T.Vector2(r*v,w*u)),56);
  tire.rotateZ(-Math.PI*.5);mesh(pivot,tire,p.tire);
  const finish=nose?p.strut:p.hub;
  rod(pivot,finish,[-.459*w,0,0],[.459*w,0,0],r*.621,r*.621,38);
  for(const s of [-1,1]){
    const pt=(x:number,y=0,z=0):V=>[w*x*s,r*y,r*z];
    for(const rho of [.576,.512,.23])ring(pivot,finish,pt(.476),r*rho,.0058,38).rotation.y=Math.PI*.5;
    rod(pivot,finish,pt(.465),pt(.543),r*.29,r*.204,32);
    rod(pivot,p.steel,pt(.534),pt(.579),r*.153,r*.131,20);
    const n=nose?8:12;
    for(let i=0;i<n;i++){
      const a=tau*i/n;
      const hole=pt(.46,.396*Math.cos(a),.396*Math.sin(a));
      disc(pivot,p.cavity,hole,r*.077,14).rotation.y=Math.PI*.5*s;
      const pin=pt(.532,.233*Math.cos(a),.233*Math.sin(a));
      rod(pivot,p.chrome,pin,[pin[0]+s*.006,pin[1],pin[2]],.004,.0035,7);
    }
  }
}

function liner(parent:T.Group,p:ChingKuoFinish,from:number,to:number,lo:number,hi:number,
               floor:(x:number,z:number)=>number,ceiling:number){
  const wall=group(parent,"bay lining");
  // Only the forward pocket needs the full tyre height. Behind the
  // folded wheel the curved roof drops below the cockpit footrests.
  const roof=(z:number)=>lo< -2?.076-.244*smooth((z+5.235)/.294):ceiling;
  const inside=p.well.clone();
  inside.side=T.DoubleSide;
  for(let i=0;i<2;i++){
    for(let k=0;k<36;k++){
      const a=k/36,b=(k+1)/36;
      const x=from+(to-from)*i,z=lo+(hi-lo)*i;
      const along=(u:number)=>lo+(hi-lo)*u,across=(u:number)=>from+(to-from)*u;
      const profile=(x_:number,z_:number):V=>[x_,floor(x_,z_)+.025,z_];
      // Every plate faces into the bay.
      const plate=(v:V,h:V,turn:boolean)=>{
        const f:[V,V,V,V]=[v,h,[h[0],roof(h[2]),h[2]],[v[0],roof(v[2]),v[2]]];
        quad(wall,inside,turn?[f[3],f[2],f[1],f[0]]:f);
      };
      plate(profile(x,along(a)),profile(x,along(b)),i===0);
      plate(profile(across(a),z),profile(across(b),z),i===1);
    }
  }
  for(let j=0;j<36;j++){
    const a=lo+(hi-lo)*j/36,b=lo+(hi-lo)*(j+1)/36;
    quad(wall,inside,[[from,roof(a),a],[to,roof(a),a],[to,roof(b),b],[from,roof(b),b]]);
  }
  for(const t of [.1,.35,.68,.916]){
    const z=lo+t*(hi-lo);
    rod(wall,p.strut,[from,roof(z)-.011,z],[to,roof(z)-.011,z],.011,.011,8);
  }
  for(const u of [.096,.124,.897]){
    const x=from+(to-from)*u;
    line(wall,p.blueMetal,Array.from({length:37},(_,j)=>{
      const z=lo+(hi-lo)*j/36;
      return [x,roof(z)-.014,z] as V;
    }),.004,7,1);
  }
}

export function idfGear(parent:T.Group,p:ChingKuoFinish,i:number,skin:Station[]):Animate{
  const leg=landing.legs[i],nose=i===0,s=i===1?-1:1;
  const axle=leg.axle,pin=leg.pivot as V;
  const dx=axle[0]-pin[0],dz=axle[2]-pin[2],l=pin[1]-axle[1];
  const swing=group(parent,"gear swing",pin);
  const oleo=group(swing,"oleo",[dx,-l,dz]);
  oleo.userData.extension=l;
  const wheel=group(oleo,"wheel");
  rim(wheel,p,leg.wheel.radius,leg.wheel.width,nose);
  const axis=(a:number):V=>[dx*a,-l*a,dz*a];
  const lineX=(a:number):V=>[a,0,0];
  const span=nose?.105:.127,fat=nose?.035:.046;
  rod(swing,p.strut,lineX(-span),lineX(span),fat*1.41,fat*1.41,23);
  rod(swing,p.strut,axis(0),axis(.25),fat*1.51,fat,23);
  // At full compression the main tyre rises past the old sleeve end.
  // Keep the fixed collar above the fork crown while the chrome tube
  // remains engaged at maximum extension.
  const cuff=nose?.547:.396;
  rod(swing,p.strut,axis(.249),axis(cuff),fat,fat,22);
  for(const t of [.061,.212,.253,.316,cuff-.036,cuff-.011])rod(swing,p.steel,axis(t-.01),axis(t+.009),fat*1.085,fat*1.085,21);
  const tubeY=nose?.292:.406;
  // The piston stays above the tyre. The main fork is cantilevered,
  // while the short nose yoke encloses both faces of the wheel.
  const upper:V=[-dx*tubeY/l,tubeY,-dz*tubeY/l];
  const chrome:V=[-dx*.875/l,.875,-dz*.875/l];
  rod(oleo,p.chrome,upper,chrome,fat*.711,fat*.71,22);
  for(const k of [1,1.22]){
    const a=tubeY*k;
    rod(oleo,p.strut,[-dx*a/l,a,-dz*a/l],[-dx*(a+.063)/l,a+.063,-dz*(a+.063)/l],fat,fat,22);
  }
  for(const sign of (nose?[-1,1]:[-s])){
    const off=sign*(nose?.102:.149),knee:V=[off,tubeY-.057,.038];
    const ankle:V=[off,.057,.029];
    rod(oleo,p.strut,upper,knee,nose?.024:.032,nose?.023:.034,14);
    rod(oleo,p.strut,knee,ankle,nose?.021:.033,nose?.018:.032,14);
    rod(oleo,p.strut,ankle,[off,0,0],nose?.018:.032,nose?.022:.039,17);
    rod(oleo,p.steel,[off,0,0],[sign*leg.wheel.width*.57,0,0],nose?.024:.038,nose?.023:.033,17);
    const lead:V[]=[[off,.046,.006],[off-.009*sign,.063,.124],[off-.004*sign,tubeY-.091,.167],
      [off-.021*sign,tubeY+.025,.164],[upper[0],tubeY+.05,upper[2]]];
    line(oleo,p.hose,lead,.006,7,4);
  }
  for(const t of [-1,1]){
    const stay:V=[span*t,-.012,.022];
    rod(swing,p.strut,stay,axis(.298),.014,.019,11);
    rod(swing,p.blueMetal,[span*t,-.042,0],[span*t,.013,0],.015,.015,8);
  }
  const pipe:V[]=[.035,.211,.306,cuff-.05,cuff-.009].map(t=>[dx*t+.69*fat*s,-l*t,dz*t+fat*.832]);
  line(swing,p.hose,pipe,.005,7,2);
  const d=leg.door;
  const [a,,z]=d.hinge,b=a-s*d.width;
  const from=Math.min(a,b),to=Math.max(a,b),lo=z-d.length*.5,hi=z+d.length*.5;
  const floor=(x:number,u:number)=>{
    const y=stationBottomY(skin,x,u);
    if(y===null)throw Error("F-CK-1A: missing landing bay surface");
    return y;
  };
  liner(parent,p,from,to,lo,hi,floor,nose?.195:.222);
  const doorPin=d.hinge as V;
  const seat=Math.min(...Array.from({length:65},(_,n)=>floor(a,lo+d.length*n/64)))-.002;
  if(Math.abs(seat-doorPin[1])>.00002)throw Error("F-CK-1A: revise hinge height against the actual bay lip");
  const door=group(parent,"hinged door",doorPin);
  door.userData.side=s;
  const plate=group(door,"door plate");
  contourPanel(plate,p.belly,p.well,doorPin,from+.004,to-.004,lo+.005,hi-.005,floor,.012,28,44);
  // The inner face is one pressed sheet with a row of racetrack recesses
  // ("IDF F-CK-1A 1407 Front Landing Gear", nose door seen from the left).
  const cells=nose?[[.20,.15],[.42,.10],[.63,.13],[.85,.11]]:[[.27,.17],[.52,.12],[.77,.17]];
  for(const [middle,half] of cells){
    const [ax,az]=[.27*Math.abs(to-from),half*d.length*.74],r=Math.min(ax,az)*.72;
    const loop=(shrink:number,rise:number):V[]=>Array.from({length:57},(_,j)=>{
      const t=j*Math.PI/28,c=Math.cos(t),q=Math.sin(t);
      const dx_=Math.sign(c)*(ax-r)+c*(r-shrink),dz_=Math.sign(q)*(az-r)+q*(r-shrink);
      const x=(from+to)*.5+dx_,w=lo+d.length*middle+dz_;
      return [x-a,floor(x,w)-doorPin[1]+rise,w-z];
    });
    line(plate,p.well,loop(0,.014),.0075,8,2);
    line(plate,p.strut,loop(.021,.013),.0035,6,2);
  }
  const x=a-s*d.width*(nose?.49:.792),u=lo+.078;
  const fixture=group(door,"landing fixture",[x-a,floor(x,u)-doorPin[1]+.113,u-z]);
  rod(fixture,p.steel,[0,0,.041],[0,0,-.038],.063,.083,26);
  ring(fixture,p.chrome,[0,0,-.039],.078,.006,26);
  bulb(fixture,p.canopy,[0,0,-.044],[.073,.072,.016],17);
  const lamp=group(fixture,"runway lens",[0,0,-.062]);
  disc(lamp,p.white,[0,0,0],.066,25).rotation.y=Math.PI;
  return state=>{
    const folded=1-smooth((state.gear-.105)/.796);
    const rotation=Math.PI/180;
    swing.rotation.set(leg.retract.pitch_deg*rotation*folded,0,leg.retract.roll_deg*rotation*folded,"XYZ");
    oleo.position.y=-l+clamp(state.compression[i],0,l*.54);
    if(nose)oleo.rotation.y=-(state.noseSteer??state.steer*.52)*(1-folded);
    wheel.rotation.x=-state.wheel[i];
    door.rotation.z=d.angle_deg*rotation*smooth(state.gear/.104);
    lamp.visible=state.lamps&&state.gear>.994;
  };
}
