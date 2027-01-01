// SPDX-License-Identifier: GPL-3.0-or-later
// The round forward inlet divides below the cockpit, inboard of the
// wing. A separate gas path and expanding exhaust belongs to each motor.
import * as T from "three";
import fleet from "../../data/fleet.json";
import equipment from "../../data/installations.json";
import hull from "../../data/shells/J-8I.json";
import plans from "../../data/tank-plans.json";
import {box,bulb,disc,group,hoop,lerp,line,loft,mesh,quad,ring,rod,sectionPoint,station,
        surface,tau,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import type {ShenyangFinish} from "./shenyang_finish";

const spec=fleet["J-8I"];
const axis=(i:number,z:number):V=>[spec.engines[i].point[1],spec.engines[i].point[2],z];

// Where the round duct ends and the two branches begin.
const FORK={z:-8.264,a:.64,b:.612,y:.016,wall:.205};
const BRANCH=48;
// A branch beside the nose wheel bay: flat on the inside, along the fuselage
// skin on the outside. Limits are [z, inner wall, half width and half height
// of the skin less its frames, centre of the skin, bottom, top].
const beside:[number,number,number,number,number,number,number][]=[
  [FORK.z,FORK.wall,FORK.a,FORK.b,FORK.y,-.62,.66],[-8.13,.219,.643,.606,.018,-.53,.545],
  [-7.87,.221,.654,.606,.02,-.455,.43],[-7.5,.221,.67,.626,.024,-.427,.367],
  // It dips below the battery and the power unit from z -5.97 to -5.49.
  [-6.84,.221,.697,.655,.027,-.411,.36],[-6.35,.219,.713,.670,.028,-.504,.27],
  [-5.97,.216,.729,.684,.03,-.555,.166],[-5.49,.19,.733,.689,.03,-.55,.157]];
const corner=([z,wall,a,b,y,lo,hi]:typeof beside[number],s:number,i:number):V=>{
  const t=lerp(-Math.PI,Math.PI,(i%BRANCH)/BRANCH),dx=s*Math.sin(t),dy=Math.cos(t);
  const cx=.5*(wall+a*.96),cy=.5*(lo+hi);
  // Distance to each limit from the middle. The eighth power rounds corners.
  const A=dx*dx/(a*a)+dy*dy/(b*b),B=cx*dx/(a*a)+(cy-y)*dy/(b*b),C=cx*cx/(a*a)+(cy-y)**2/(b*b)-1;
  const near=[A/(-B+Math.sqrt(B*B-A*C)),Math.max(0,-dx/(cx-wall)),Math.max(0,dy/(hi-cy)),Math.max(0,-dy/(cy-lo))];
  const reach=near.reduce((sum,v)=>sum+v**8,0)**(-1/8);
  return [s*(cx+reach*dx),cy+reach*dy,z];
};
// The forward branch ends on the same points as the round section behind it.
function forwardBranch(parent:T.Group,p:ShenyangFinish,s:number,end:Station){
  const rings:V[][]=beside.map(row=>Array.from({length:BRANCH+1},(_,i)=>corner(row,s,i)));
  rings.push(Array.from({length:BRANCH+1},(_,i)=>sectionPoint(end,lerp(-Math.PI,Math.PI,(i%BRANCH)/BRANCH))));
  const xyz:number[]=[],uv:number[]=[],tri:number[]=[];
  for(let k=1;k<rings.length;k++)for(let n=k===1?0:1;n<=5;n++){
    // Straight fore-and-aft fillets between the rings, eased at both ends.
    const t=n/5,u=t*t*(3-2*t);
    for(let i=0;i<=BRANCH;i++){
      const a=rings[k-1][i],b=rings[k][i];
      xyz.push(lerp(a[0],b[0],u),lerp(a[1],b[1],u),lerp(a[2],b[2],t));uv.push(0,i/BRANCH);
    }
  }
  const rows=xyz.length/3/(BRANCH+1);
  for(let r=1;r<rows;r++)for(let i=1;i<=BRANCH;i++){
    const c=r*(BRANCH+1)+i,b=c-BRANCH-1;
    tri.push(b-1,c,c-1,b-1,b,c);
  }
  mesh(parent,surface(xyz,uv,tri),p.cavity);
  forkFace(parent,p,s,rings[0]);
}
// The branches have rounded corners and the round duct does not. This web
// fills the crescents between them and the face behind the wedge.
function forkFace(parent:T.Group,p:ShenyangFinish,s:number,mouth:V[]){
  const [,,a,b,y,lo,hi]=beside[0],cx=.5*(FORK.wall+a*.96),cy=.5*(lo+hi),steps=4;
  const inside=.02,A=a+.004,B=b+.004,xyz:number[]=[],uv:number[]=[],tri:number[]=[];
  for(let i=0;i<=BRANCH*steps;i++){
    const k=Math.min(BRANCH-1,Math.floor(i/steps)),t=i/steps-k;
    const x=s*lerp(mouth[k][0],mouth[k+1][0],t)-cx,v=lerp(mouth[k][1],mouth[k+1][1],t)-cy;
    const q=x*x/(A*A)+v*v/(B*B),r=cx*x/(A*A)+(cy-y)*v/(B*B),c=cx*cx/(A*A)+(cy-y)**2/(B*B)-1;
    const rim=(-r+Math.sqrt(r*r-q*c))/q,flat=x<0?(inside-cx)/x:rim,far=Math.max(1,Math.min(rim,flat));
    xyz.push(s*(cx+x),cy+v,FORK.z,s*(cx+x*far),cy+v*far,FORK.z);uv.push(0,t,1,t);
    if(i)tri.push(2*i-2,2*i-1,2*i+1,2*i-2,2*i+1,2*i);
  }
  mesh(parent,surface(xyz,uv,tri),p.cavity);
}

function splitter(parent:T.Group,p:ShenyangFinish,sign:number){
  // Thin upper and lower braces carry the green centrebody. The exterior
  // photograph shows a sharp nose followed by a rounded sliding sleeve.
  const rake:Station[]=[[-9.287,.008,.304,.555],[-9.131,.016,.323,.563],
    [-8.766,.023,.327,.564],[-8.543,.016,.348,.566],[-8.416,.009,.358,.592]];
  const plate=group(parent,"centrebody brace");
  if(sign<0)plate.rotation.z=Math.PI;
  loft(plate,p.blueSteel,rake,28);
  rod(plate,p.steel,[0,.346,-9.272],[0,.534,-9.305],.006);
}

export function shenyangInlet(parent:T.Group,p:ShenyangFinish){
  const duct=group(parent,"intake duct");
  const lip:Station[]=[hull.barrel[0] as Station,[-9.531,.573,-.57,.576],
    [-9.539,.566,-.563,.569],[-9.537,.559,-.556,.562],[-9.526,.554,-.551,.557],
    [-9.473,.551,-.548,.554]];
  loft(duct,p.bright,lip,96);
  const liner:Station[]=[lip.at(-1)!,[-9.283,.548,-.545,.551],[-8.934,.565,-.552,.567],
    [-8.667,.561,-.529,.554],[-8.472,.602,-.576,.602],[-8.264,FORK.a,FORK.y-FORK.b,FORK.y+FORK.b]];
  loft(duct,p.blueSteel,smoothLoft(liner,5).reverse(),96);
  for(const r of liner.slice(1,-1))hoop(duct,p.steel,r,.0034,-Math.PI,Math.PI,72);
  // The round centre body grows into an upright wedge ahead of the nose
  // wheel bay, and the passage divides along its two flat sides. Its shape
  // is fitted: the photographs show only the brace and the mouth.
  loft(group(duct,"splitter fairing"),p.dark,smoothLoft([
    [-8.64,.331,-.329,.333],[-8.55,.307,-.392,.398,0,.86],[-8.43,.262,-.515,.54,0,.62],
    [-8.34,.232,-.575,.607,0,.44],[FORK.z,FORK.wall+.012,-.6,.633,0,.34]],4),72);
  for(const side of [-1,1])splitter(duct,p,side);
  const needle=group(duct,"intake cone");
  const radome:Station[]=[[-9.675,.003,-.002,.004],[-9.613,.027,-.025,.029],
    [-9.495,.076,-.074,.078],[-9.342,.158,-.156,.16],[-9.206,.242,-.24,.244],
    [-9.107,.291,-.289,.293],[-8.946,.32,-.318,.322],[-8.806,.327,-.325,.329],
    [-8.725,.329,-.327,.331]];
  loft(needle,p.nose,smoothLoft(radome,5),72);
  for(const z of [-9.108,-8.814])hoop(needle,p.jade,station(radome,z),.0035);
  rod(duct,p.dark,[0,.002,-8.999],[0,.002,-8.62],.317,.33,72,true);
  for(let j=0;j<36;j++){
    const a=tau*j/36;
    bulb(needle,p.steel,[.329*Math.sin(a),.002+.329*Math.cos(a),-8.745],[.004,.004,.006],7);
  }
  const boom=group(parent,"lower pitot");
  // Low probe carried clear of the intake by a tapered fairing.
  // Preserve the aircraft length datum. The mounting profile is fitted
  // to the ventral bracket on the SAC museum aircraft.
  loft(boom,p.plain,smoothLoft([
    [-9.54,.026,-.765,-.686,0,.83],[-9.482,.054,-.769,-.551,0,.78],
    [-9.293,.064,-.763,-.563,0,.79],[-9.063,.059,-.743,-.571,0,.83],
    [-8.874,.041,-.683,-.583,0,.88],[-8.771,.011,-.628,-.59,0,.97]
  ],4),28);
  rod(boom,p.plain,[0,-.729,-9.316],[0,-.747,-9.879],.047,.037,24);
  rod(boom,p.steel,[0,-.747,-9.86],[0,-.748,-9.919],.039,.036,24);
  rod(boom,p.plain,[0,-.748,-9.913],[0,-.764,-11.348],.035,.022,24);
  rod(boom,p.steel,[0,-.764,-11.348],[0,-.765,-11.53],.023,.014,20);
  rod(boom,p.bright,[0,-.765,-11.53],[0,-.766,spec.nose_m],.014,.0055,16);
}
function rotor(parent:T.Group,p:ShenyangFinish,i:number,z:number,r:number,forward:boolean){
  const q=group(parent,"front fan",axis(i,z));
  q.userData.engine=i;q.userData.side=i?1:-1;
  const sign=forward?-1:1;
  const polar=(a:number,d:number,k:number):V=>[Math.cos(a)*d,Math.sin(a)*d,sign*k];
  for(let j=0;j<32;j++){
    const a=j*tau/32;
    quad(q,j%2?p.steel:p.blueSteel,[polar(a,.103,.012),polar(a+.207,.105,.018),
         polar(a+.363,r,.031),polar(a+.19,r,.005)]);
  }
  rod(q,p.bright,[0,0,0],[0,0,.17*sign],.135,.015,28);
  for(const d of [.132,r])ring(q,p.steel,[0,0,0],d,.009,48);
}

// Bare steel shells around the two exhausts. The petals sit inside them.
export const EXHAUST={radius:.479,exit:7.372};

// A superellipse transitions to two round shoulders, without a cap
// cutting through either outlet. The aft halves share a centre seam.
function shoulder(parent:T.Group,p:ShenyangFinish,edge:Station,i:number){
  const s=i?1:-1;
  const x0=axis(i,0)[0];
  const start:V[]=[];
  for(let q=0;q<=48;q++)start.push(sectionPoint(edge,s*Math.PI*q/48));
  for(let q=1;q<24;q++)start.push([0,lerp(edge[2],edge[3],q/24),edge[0]]);
  const points:number[]=[],uv:number[]=[],indices:number[]=[];
  const n=start.length;
  for(let row=0;row<=18;row++){
    const t=row/18,k=t*t*(3-2*t);
    for(let j=0;j<n;j++){
      const [x,y,z]=start[j];
      const a=Math.atan2(s*(x-x0),y-.017);
      const v:V=[x0+s*EXHAUST.radius*Math.sin(a),.017+EXHAUST.radius*Math.cos(a),EXHAUST.exit];
      points.push(lerp(x,v[0],k),lerp(y,v[1],k),lerp(z,v[2],t));
      uv.push(t,j/n);
      if(!row)continue;
      const b=row*n+j,c=row*n+(j+1)%n;
      if(s>0)indices.push(b-n,b,c,c,c-n,b-n);
      else indices.push(b-n,c,b,c,b-n,c-n);
    }
  }
  mesh(parent,surface(points,uv,indices),p.casing);
  // Rolled lip and the open annulus ahead of it, down to the petal ring.
  const {radius,exit}=EXHAUST;
  ring(parent,p.steel,axis(i,exit),radius-.004,.0055,72);
  // The inner wall of that shell belongs to the exhaust, not to the hull skin.
  rod(group(parent,"exhaust"),p.dark,axis(i,exit),axis(i,6.80),radius-.009,.472,72,true);
}

function nozzle(parent:T.Group,p:ShenyangFinish,i:number){
  const base=group(parent,"jet pipe",axis(i,6.70)),depth=.657,hinge=.18*depth;
  const collar=group(base,"exhaust collar");
  const pt=(a:number,r:number,z:number):V=>[Math.sin(a)*r,Math.cos(a)*r,z];
  rod(collar,p.oxide,[0,0,.086],[0,0,hinge],.474,.468,72,true);
  ring(collar,p.blueSteel,[0,0,.097],.471,.007,72);
  for(let j=0;j<72;j++){
    const a=j*tau/72,b=(j+1)*tau/72;
    quad(collar,p.dark,[pt(a,.394,hinge),pt(a,.468,hinge),pt(b,.468,hinge),pt(b,.394,hinge)]);
  }
  const sleeve=group(base,"flameholder");
  rod(sleeve,p.cavity,[0,0,-.933],[0,0,hinge],.348,.395,72,true);
  disc(sleeve,p.core,[0,0,-.932],.351,64);
  for(const r of [.084,.164,.249,.329])ring(sleeve,p.oxide,[0,0,-.561],r,.008,54);
  for(let j=0;j<12;j++){
    const a=tau*j/12;
    rod(sleeve,p.steel,pt(a,.079,-.55),pt(a,.354,-.55),.007,.008,7);
  }
  ring(sleeve,p.flame,[0,0,-.604],.309,.012,56);
  for(let j=0;j<32;j++){
    const a=tau*j/32;
    quad(sleeve,p.oxide,[pt(a,.037,-.819),pt(a+.187,.072,-.8),pt(a+.237,.337,-.752),pt(a+.057,.342,-.79)]);
  }
  const outlet=group(base,"variable nozzle");
  outlet.userData.engine=i;outlet.userData.extension=depth;
  rod(outlet,p.cavity,[0,0,hinge],[0,0,depth-.024],.395,.333,72,true);
  rod(outlet,p.dark,[0,0,depth-.024],[0,0,depth],.333,.341,72,true);
  rod(outlet,p.blueSteel,[0,0,depth],[0,0,depth-.039],.341,.374,72,true);
  rod(outlet,p.oxide,[0,0,depth-.039],[0,0,hinge],.374,.421,72,true);
  for(let j=0;j<20;j++){
    const a=tau*j/20,k=tau/20;
    const b=a+k*.987;
    quad(outlet,j%3===1?p.blueSteel:p.oxide,[pt(a,.468,hinge),pt(b,.468,hinge),
      pt(b-.015,.382,depth-.019),pt(a+.015,.382,depth-.019)]);
    quad(outlet,p.steel,[pt(a-.023,.469,hinge),pt(a+.023,.469,hinge),
      pt(a+.029,.383,depth-.018),pt(a-.029,.383,depth-.018)]);
    rod(outlet,p.blueSteel,pt(a,.468,hinge),pt(a,.421,.409),.006,.004,9);
  }
  const plume=group(base,"plume",[0,0,depth*.91]);
  plume.userData.engine=i;plume.userData.extension=.331;
}

export function shenyangInterior(parts:T.Group[],p:ShenyangFinish,skin:Station[]){
  const frames=new Map<number,T.Group>();
  function structure(part:number){
    let group_=frames.get(part);
    if(!group_){
      group_=group(parts[part],"airframe frames");
      group_.userData.internals=true;frames.set(part,group_);
    }
    return group_;
  }
  for(const [id,a,b] of [[1,-8.288,-8.203],[0,-4.866,.417],[0,1.84,3.622],[2,3.668,6.428]]){
    const frame=structure(id);
    const n=Math.max(1,Math.round((b-a)/.446));
    const stations:Station[]=[];
    const pitch=Array.from({length:n+1},(_,i)=>lerp(a,b,i/n));
    // Carry the shoulder opening on fore and aft frames. The former
    // continuous hoop ran across the air path beside the auxiliary door.
    const port=id===0&&a< -4.1;
    const spans=port?[...pitch.filter(z=>z< -4.22||z> -3.5),-4.058,-3.682].sort((u,v)=>u-v):pitch;
    for(const at of spans){
      const [z,w,lo,hi,c,k]=station(skin,at);
      const recess=port&&z> -3.5&&z< -2.43;
      const row:Station=port?[z,w*.956,lo+(recess ? .128 : .05),hi-.05,c,k]:
        [z,w*.931,lo+.093,hi-.072,c,k];
      stations.push(row);
      hoop(frame,p.steel,row,.016,-Math.PI,Math.PI,32);
    }
    for(let j=0;j<12;j++){
      const points=stations.map(r=>sectionPoint(r,(j+.5)*tau/12));
      const cut=points.findIndex(([x,y,z])=>port&&Math.abs(z+4.058)<.001&&Math.abs(x)>.62&&y>-.12&&y<.30);
      if(cut<0)line(frame,p.cover,points,.008,7,2);
      else {
        line(frame,p.cover,points.slice(0,cut+1),.008,7,2);
        line(frame,p.cover,points.slice(cut+1),.008,7,2);
      }
    }
  }
  for(const [i,s] of [-1,1].entries()){
    // Each side turns inboard behind the collector and flattens between
    // the wheel-well webs. Open the section again at the compressor face.
    const branch:Station[]=plans.aircraft["J-8I"].paired_duct.map(
      ([z,w,lo,hi,x,k])=>[z,w,lo,hi,s*x,k]);
    forwardBranch(group(parts[1],"intake duct"),p,s,branch[0]);
    loft(group(parts[0],"intake duct"),p.cavity,smoothLoft(branch,5).reverse(),BRANCH);
    shoulder(parts[2],p,skin.at(-1)!,i);
    const engine=structure(7+i);
    rotor(parts[7+i],p,i,2.569,.334,true);
    for(const [z0,z1,r0,r1,material] of [
      [2.571,3.604,.365,.333,p.steel],[3.604,4.077,.344,.374,p.blueSteel],
      [4.077,4.945,.382,.379,p.oxide],[4.945,5.391,.385,.411,p.steel],
      [5.391,6.654,.409,.42,p.dark]] as const){
      rod(engine,material,axis(i,z0),axis(i,z1),r0,r1,48,true);
      for(const z of [z0,z1-.048])ring(engine,p.bright,axis(i,z),lerp(r0,r1,(z-z0)/(z1-z0)),.009,48);
    }
    for(const z of [2.844,3.106,3.399,4.849,5.149])rotor(engine,p,i,z,.318,false);
    for(let j=0;j<7;j++){
      const a=tau*j/7;
      const q:V[]=[2.727,3.553,4.118,5.383].map(z=>[s*.54+.41*Math.cos(a),.017+.421*Math.sin(a),z]);
      line(engine,p.brass,q,.009,8);
    }
    nozzle(parts[7+i],p,i);
  }
  for(const [tag_,part_,pos_,half_] of equipment["J-8I"]){
    const tag=String(tag_),half=half_ as V;
    if(tag.startsWith("tank"))continue;
    const node=group(structure(Number(part_)),tag,pos_ as V);
    if(tag==="radar"){
      const dish=group(node,"antenna");
      rod(dish,p.blueSteel,[0,0,.081],[0,0,-.017],.102,.206,36);
      disc(dish,p.brass,[0,0,-.018],.201,40).rotation.y=Math.PI;
      for(const r of [.061,.128,.185])ring(dish,p.steel,[0,0,-.023],r,.005,36);
    }else{
      box(node,tag.startsWith("hydraulic")?p.brass:p.steel,
        [0,0,0],half.map(x=>x*2) as V,Math.min(.026,half[1]*.305));
      for(const side of [-1,1])box(node,p.blueSteel,[side*half[0]*.646,0,0],
        [.014,half[1]*2+.006,half[2]*2+.006]);
    }
  }
}
