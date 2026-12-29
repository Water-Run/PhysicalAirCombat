// SPDX-License-Identifier: GPL-3.0-or-later
// Fitted visual internals for buried engines. A cut through the airframe
// exposes different components at different longitudinal stations.
import * as T from "three";
import {box,color,disc,group,lerp,line,quad,ring,rod,tau,type V} from "./geometry";
import type {LinerMaterials} from "./liner_parts";

interface EnginePaint extends LinerMaterials{
  readonly exhaust:T.MeshStandardMaterial;
  readonly hot:T.MeshStandardMaterial;
}
const radial=(a:number,r:number,z:number):V=>[Math.cos(a)*r,Math.sin(a)*r,z];

export function axialCore(owner:T.Group,p:EnginePaint,index:number,x:number,y:number,fit:number[],bypass=false,twin=false){
  const [f,a,r]=fit;
  const engine=group(owner,"engine module",[x,y,f]);engine.userData.internals=true;
  const len=a-f;
  const stations=[0,.048,.204,.362,.436,.522,.649,.752,.899,1];
  const radii=bypass?[.998,.985,.901,.871,.864,.817,.853,.843,.905,.939]:
    [.944,.997,.916,.801,.849,.949,.988,.915,.894,.926];
  const skin=[p.alloy,p.wall,p.steel,p.trim,p.brass,p.hot,p.exhaust,p.trim,p.steel];
  for(let i=0;i<stations.length-1;i++){
    const z0=stations[i]*len,z1=stations[i+1]*len;
    const r0=r*radii[i],r1=r*radii[i+1];
    const label=i<3?"compressor":i<6?"combustor":"turbine";
    const module=group(engine,label);
    rod(module,skin[i],[0,0,z0],[0,0,z1],r0,r1,48,true);
    for(const t of [.041,.127,.903]){
      if(t===.127&&i%2===0)continue;
      ring(module,t<.1?p.silver:p.alloy,[0,0,lerp(z0,z1,t)],lerp(r0,r1,t),.0088,44);
    }
    if(i===5||i===2)for(let j=0;j<26;j++){
      const phi=tau*j/26;
      rod(module,p.trim,radial(phi,r0-.004,z0+.013),radial(phi,r0-.004,z0+.033),.015,.012,8);
    }
  }
  for(let k=0;k<8;k++){
    const a=tau*(k+.166)/8;
    const path=stations.slice(0,-1).map((z,j)=>radial(a+.119*Math.sin(j*1.32),radii[j]*r+.013,z*len+.096));
    line(engine,k%3?p.trim:p.brass,path,.008,6,3);
    if(k%2===1){
      const tab=box(engine,p.wall,radial(a,.986*r,.277*len),[.082,.116,.266],.014);
      tab.rotation.z=a;
    }
  }
  const shaft=group(engine,"drive shaft");
  rod(shaft,p.trim,[0,0,.001],[0,0,len],.194*r,.144*r,20);
  const rotors=twin?[0,.054,.114,.172,.223,.277,.328,.378,.723,.817]:[0,.091,.164,.33,.712,.829,.989];
  for(const [j,station]of rotors.entries()){
    const fwd=station<.41?1:-1;
    const tip=r*(j===0?.939:.731);
    // Face zero is visible down the open intake. Later stages belong
    // to the internal assembly, hidden by the compressor shroud.
    const fan=j===0?group(owner,"front fan",[x,y,f]):group(engine,"front fan",[0,0,station*len]);
    fan.userData.engine=index;fan.userData.side=1;
    if(twin)fan.userData.motion={shaft:j>=3&&j<=8?2:1};
    if(j===0)disc(fan,p.dark,[0,0,.052],r*.963,42).rotation.y=Math.PI;
    const count=j===0&&bypass?24:32;
    for(let k=0;k<count;k++){
      const a=tau*k/count,s=tau/count;
      quad(fan,k%3?p.steel:p.light,[radial(a,.293*tip,0),radial(a+.95*s,.291*tip,.021*fwd),
        radial(a+s*1.86,tip,.045*fwd),radial(a+s*.947,tip,.006*fwd)]);
    }
    rod(fan,j?p.wall:p.silver,[0,0,-.007],[0,0,(j?.056:-.158)],.341*tip,j?.29*tip:.051,24);
    ring(fan,p.alloy,[0,0,0],tip,.007,40);
  }
  return engine;
}

export function jetPipe(owner:T.Group,p:EnginePaint,index:number,exit:V,r:number,depth:number,petals:number){
  const pipe=group(owner,"jet pipe",[exit[0],exit[1],exit[2]-depth]);
  pipe.userData.engine=index;
  const hinge=depth*.18;
  const liner=group(pipe,"flameholder");
  rod(liner,p.cavity,[0,0,-1.72*r],[0,0,hinge],.846*r,.88*r,60,true);
  const glow=color("#241e1e",.64,.163);glow.name="exhaust";
  const hot=color("#776257",.365,.611);hot.name="hot ring";
  glow.userData.dynamic=true;hot.userData.dynamic=true;
  const radiance=disc(liner,glow,[0,0,-1.716*r],.864*r,64);
  radiance.userData.engine=index;
  for(let k=0;k<39;k++){
    const a=tau*k/39,s=tau/39;
    quad(liner,p.hot,[radial(a,.137*r,-1.677*r),radial(a+s,.134*r,-1.674*r),
      radial(a+s*1.69,.852*r,-1.49*r),radial(a+s*.71,.852*r,-1.64*r)]);
  }
  for(const a of [.18,.433,.671,.871]){
    const guide=ring(liner,a===.671?hot:p.exhaust,[0,0,-.831*r],r*a,.007,56);
    guide.userData.engine=index;
  }
  for(let j=0;j<12;j++){
    const phi=tau*j/12;
    rod(liner,p.alloy,radial(phi,.166*r,-.827*r),radial(phi,.861*r,-.833*r),.007,.008,8);
  }
  rod(liner,p.exhaust,[0,0,-.78*r],[0,0,hinge],.966*r,r,64,true);
  for(const t of [.038,.122,.172])ring(liner,t<.1?p.hot:p.steel,[0,0,t*depth],r*.994,.006,60);
  for(let j=0;j<72;j++){
    const a=tau*j/72,b=tau*(j+1)/72;
    quad(liner,p.steel,[radial(a,.874*r,hinge),radial(b,.874*r,hinge),
      radial(b,r,hinge),radial(a,r,hinge)]);
  }
  const nozzle=group(pipe,"variable nozzle");
  nozzle.userData.engine=index;nozzle.userData.extension=depth;
  rod(nozzle,p.cavity,[0,0,depth],[0,0,hinge],.784*r,.881*r,64,true);
  rod(nozzle,p.exhaust,[0,0,depth-.023],[0,0,depth],.861*r,.784*r,64,true);
  rod(nozzle,p.trim,[0,0,hinge],[0,0,depth-.023],.964*r,.853*r,64,true);
  for(let i=0;i<petals;i++){
    const a=tau*i/petals,b=a+.972*tau/petals;
    quad(nozzle,i%4===2?p.hot:p.exhaust,[radial(a,r,hinge),radial(b,r,hinge),
      radial(b-.013,.869*r,depth-.021),radial(a+.013,.869*r,depth-.021)]);
    quad(nozzle,p.steel,[radial(a-.019,1.008*r,hinge),radial(a+.019,1.008*r,hinge),
      radial(a+.022,.875*r,depth-.02),radial(a-.022,.875*r,depth-.02)]);
  }
  const plume=group(pipe,"plume",[0,0,depth*.92]);plume.userData.engine=index;
  plume.userData.extension=.771*r;
  return pipe;
}
