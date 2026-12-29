// SPDX-License-Identifier: GPL-3.0-or-later
// Single-seat Mirage 2000-5EI 2046. Body coordinates are right / up / aft.
// Both lower wing bays cross the chine. The diagonal intake strakes are fixed,
// and all pitch control belongs to the two trailing surfaces on each wing.
import * as T from "three";
import {batch,box,bulb,disc,foil,group,hoop,lerp,line,loft,mesh,quad,ring,rod,sectionPoint,
        station,tau,verticalHinge,type V,type Rib,type Station} from "./geometry";
import {smoothLoft} from "./sections";
import {openWell,handed,wingBottomY,stationBottomY} from "./bays";
import type {JetPose,Animate} from "./mechanics";
import {axialCore,jetPipe} from "./axial";
import {mirageGlass,mirageCrew} from "./mirage_glass";
import {mirageNose,mirageMain} from "./mirage_gear";
import {MirageFinish,bodyUV,finUV,planDepth} from "./mirage_finish";
import shell from "../../data/shells/Mirage-2000-5.json";
import layout from "../../data/installations.json";
import fleet from "../../data/fleet.json";

const profile=fleet["Mirage-2000-5"],plan=profile.plan;
const hull=smoothLoft(shell.barrel as Station[],5);
const [front,rear]=shell.seams;
const ribs=plan.ribs as Rib[],tip=profile.span_m/2;
const partLabels=["centre barrel","forward body","aft fuselage","left delta root","right delta root",
  "left outer delta","right outer delta","M53-P2","unused engine","unused","unused","fin","unused",
  "nose strut","port strut","starboard strut"];
const spine=smoothLoft(shell.spine as Station[],6);
const inlet=smoothLoft(shell.intake as Station[],5);
const stationY=(x:number,z:number)=>{
  const wing=wingBottomY(ribs,Math.abs(x),z);
  const body=stationBottomY(hull,Math.abs(x),z);
  const duct=z<.31?stationBottomY(inlet,Math.abs(x),z):null;
  return Math.min(body??Infinity,wing??Infinity,duct??Infinity);
};

function noseFittings(nose:T.Group,p:MirageFinish){
  const radome=group(nose,"radome");
  hoop(radome,p.ink,station(hull,-6.212),.0036,-Math.PI,Math.PI,54);
  const fairing=hull[0];
  bulb(radome,p.rubber,[0,(fairing[2]+fairing[3])/2,fairing[0]+.0105],[.006,.007,.011],10);
  for(const s of [-1,1]){
    const vane=group(nose,"incidence vane");
    const point=sectionPoint(station(hull,-5.744),s*1.394);
    rod(vane,p.steel,point,[s*.512,-.296,-5.754],.035,.018,18);
    rod(vane,p.alloy,[s*.512,-.296,-5.754],[s*.602,-.295,-5.912],.015,.006,12);
    const probe=sectionPoint(station(hull,-6.021),s*1.849);
    bulb(nose,p.dark,probe,[.01,.03,.03],15);
    for(let k=0;k<6;k++){
      const [x,y,z]=sectionPoint(station(hull,-5.48+k*.038),2.041*s);
      rod(nose,p.trim,[x,y-.022,z],[x+s*.015,y+.024,z+.009],.005,.005,7);
    }
    const stripe=group(nose,"side light");
    const wall=sectionPoint(station(hull,-4.641),s*1.37);
    box(stripe,p.ink,wall,[.015,.054,.313],.005);
    for(let j=0;j<3;j++){
      const [x,y,z]=wall;
      box(stripe,p.seal,[x+s*.011,y,z-.093+j*.092],[.009,.021,.079],.004);
    }
  }
}

function diffuser(parts:T.Group[],p:MirageFinish,s:number){
  const profile=inlet.map(([z,w,b,t,x,k])=>[z,w,b,t,s*x!,k] as Station);
  const row=profile[0];
  for(const [from,to,part] of [[row[0],front,1],[front,.276,0]]){
    const rows=[station(profile,from),...profile.filter(q=>q[0]>from&&q[0]<to),station(profile,to)];
    const fair=group(parts[part],"intake collar");
    loft(fair,p.diffuser[s>0?1:0],rows,64,undefined,undefined,[-3.364,.276]);
    for(const z of [from+.051,from+.089,to-.041])hoop(fair,p.ink,station(profile,z),.0028,-Math.PI,Math.PI,42);
  }
  const duct=group(parts[1],"intake duct");
  const outer:Station[]=[row,[-3.378,.367,-.638,.182,s*.66,.842],[-3.38,.363,-.634,.178,s*.66,.842],
    [-3.366,.353,-.629,.172,s*.661,.842]];
  loft(duct,p.alloy,outer,64);
  // The opaque back of each turn is seen through the front lip.
  const passage:Station[]=[outer.at(-1)!,[-3.23,.326,-.594,.139,s*.684,.848],
    [-2.982,.31,-.561,.13,s*.677,.852],[-2.726,.289,-.539,.124,s*.69,.888]];
  loft(duct,p.cavity,smoothLoft(passage,5).reverse(),52);
  const mouth=disc(duct,p.cavity,[s*.69,-.207,-2.722],1,50);
  mouth.scale.set(.302,.355,1);mouth.rotation.y=Math.PI;
  for(const z of [-3.317,-3.179,-2.977])hoop(duct,p.trim,station(passage,z),.0033);
  // Semi-cone: the inboard half is buried inside the splitter.
  const cone=group(parts[1],"intake cone");
  cone.userData.side=s;cone.userData.extension=.181;
  const ramp:Station[]=[[-3.807,.008,-.263,-.247,s*.542],[-3.738,.043,-.29,-.21,s*.538],
    [-3.349,.202,-.456,-.037,s*.542],[-3.082,.219,-.474,-.027,s*.545],[-2.917,.179,-.438,-.059,s*.559]];
  loft(cone,p.slate,smoothLoft(ramp,6),52);
  hoop(cone,p.ink,ramp[2],.0052);
  bulb(cone,p.steel,[s*.542,-.255,-3.804],[.011,.011,.019],12);
  const plate=group(parts[1],"splitter");
  loft(plate,p.upper,[[-3.48,.007,-.542,.204,s*.525],[-3.365,.009,-.624,.187,s*.54],
    [-3.147,.018,-.571,.177,s*.551],[-2.768,.011,-.479,.137,s*.551]],28);
  const blade=group(parts[1],"intake strake");
  const rows:Rib[]=[[.889,-3.285,-2.391,.007,.065],[1.044,-3.219,-2.531,.02,.051],
    [1.179,-3.115,-2.693,.039,.034],[1.253,-3.026,-2.769,.052,.021]];
  foil(blade,p.upper,rows,s,{uvScale:1.28});
  bulb(blade,p.slate,[s*1.246,.052,-2.899],[.021,.009,.083],14);
  box(blade,p.trim,[s*.958,.065,-2.897],[.033,.082,.244],.012);
  box(blade,p.warning,[s*.979,.063,-2.897],[.011,.047,.209],.005);
  const throat=group(parts[0],"intake duct");
  const trunk:Station[]=[[-2.49,.29,-.54,.115,.675*s],[-1.688,.312,-.521,.162,.514*s],
    [-1.226,.286,-.446,.19,.454*s],[-.663,.273,-.291,.243,.403*s],
    [.359,.257,-.226,.289,.281*s],[1.216,.231,-.248,.35,.204*s]];
  loft(throat,p.trim,smoothLoft(trunk,5),32);
}

function powerplant(parts:T.Group[],p:MirageFinish){
  const engine=profile.engines[0],fit=shell.engineCases[0],y=engine.point[2];
  axialCore(parts[7],p,0,0,y,fit,true);
  const at=group(parts[2],"jet pipe support",[0,y,0]);
  const frame:Station[]=[[5.492,.589,-.558,.558],[5.633,.578,-.541,.544],
    [5.673,.559,-.53,.53],[5.711,.526,-.52,.523]];
  loft(at,p.petal,frame,76);
  for(const q of frame.slice(1))hoop(at,p.wall,q,.007,-Math.PI,Math.PI,64);
  for(let i=0;i<36;i++){
    const a=tau*i/36;
    rod(at,p.silver,[.579*Math.sin(a),.538*Math.cos(a),5.589],
      [.548*Math.sin(a),.527*Math.cos(a),5.683],.0041,.0046,7);
  }
  jetPipe(parts[7],p,0,[0,y,engine.point[0]],.521,(engine.point[0]-5.709)/.82,21);
}

function equipment(parts:T.Group[],p:MirageFinish){
  for(const [tag_,id_,point_,half_]of layout["Mirage-2000-5"]){
    const id=Number(id_),tag=String(tag_),point=point_ as V,half=half_ as V;
    const fixture=group(parts[id],tag,point);fixture.userData.internals=true;
    if(tag==="radar"){
      const antenna=group(fixture,"antenna");
      rod(antenna,p.wall,[0,0,.047],[0,0,.166],.178,.089,26);
      rod(antenna,p.brass,[0,0,-.034],[0,0,.037],.277,.271,40);
      ring(antenna,p.dark,[0,0,-.035],.265,.008,42);
      for(let j=-5;j<=5;j++){
        const y=j*.039,x=Math.sqrt(.24**2-y*y);
        rod(antenna,p.trim,[-x,y,-.036],[x,y,-.036],.0035,.0035,6);
      }
      for(const s of [-1,1])box(fixture,p.ink,[s*.193,0,.124],[.059,.11,.202],.011);
    }else{
      box(fixture,tag.startsWith("tank")?p.brass:p.cockpit,[0,0,0],half.map(v=>v*1.836) as V,.016);
      for(const s of [-1,1]){
        const x=half[0]*s*.569;
        box(fixture,p.steel,[x,0,0],[.022,half[1]*1.881,half[2]*1.875],.005);
      }
    }
  }
  const frames=group(parts[0],"internal frames");frames.userData.internals=true;
  for(const q of shell.barrel as Station[])if(q[0]>front&&q[0]<rear&&(q[0]<.16||q[0]>1.355)){
    hoop(frames,p.alloy,[q[0],q[1]*.92,q[2]+.054,q[3]-.056,0,q[5]],.013,-Math.PI,Math.PI,38);
  }
  for(let i=0;i<5;i++){
    const a=(i-2)*.379;
    line(frames,p.wall,hull.filter(r=>r[0]>front&&r[0]<rear).map(r=>{
      const [x,y,z]=sectionPoint(r,a);
      return [x*.891,y-.038,z] as V;
    }),.009,8,1);
  }
}

function racks(parts:T.Group[],p:MirageFinish){
  for(const [slot,row]of profile.stations.entries()){
    const pos=row as V,[x,y,z]=pos;
    const wing=slot<2;
    const support=wing?5+slot:0;
    const base=group(parts[support],"station",pos);
    base.userData.pylon=slot;
    if(wing)base.userData.followsWing=true;
    const hook=group(base,"store");hook.userData.slot=slot;
    const height=stationY(x,z)-y;
    if(!Number.isFinite(height)||height<.143)throw Error("unsupported Mirage fitting "+slot);
    const scale=wing?1.032:.953;
    const cap:Station[]=[[-.537*scale,.017,.129,height*.515],[-.406*scale,.046,.118,height*.992],
      [-.166*scale,.056,.111,height+.061],[.297*scale,.053,.113,height+.041],
      [.457*scale,.027,.132,height*.813]];
    loft(base,p.upper,cap,26);
    for(const row of [cap[0],cap.at(-1)!]){
      const seal=disc(base,p.upper,[0,.5*(row[2]+row[3]),row[0]],1.,28);
      seal.scale.set(row[1],.5*(row[3]-row[2]),1);
      if(row[0]<0)seal.rotation.y=Math.PI;
    }
    box(base,p.wall,[0,.112,0],[.093,.044,1.132*scale],.009);
    for(const at of [-.183,.213]){
      box(base,p.steel,[0,.099,at],[.143,.031,.071],.005);
      for(const s of [-1,1])rod(base,p.steel,[s*.033,.151,at],[s*.106,.104,at],.012,.009,8);
    }
  }
}

function brake(owner:T.Group,skin:T.Mesh,p:MirageFinish,side:number,sense:number){
  // Separate perforated visual panel and recess at the root on each face.
  const lo=1.322,hi=1.911,f=-.196,a=.258;
  const surfaceY=(x:number,z:number)=>{
    const yy=wingBottomY(ribs,Math.abs(x),z)!;
    const row=ribs[2],end=ribs[3],outer=ribs[4];
    const b=x>end[0]?outer:end,c=x>end[0]?end:row;
    const h=lerp(c[3],b[3],(x-c[0])/(b[0]-c[0]));
    return sense>0?2*h-yy:yy;
  };
  const mid=(lo+hi)*.5;
  const pin:V=[side*mid,surfaceY(mid,f),f];
  const local=group(owner,"brake support",pin);
  local.userData.side=side;local.userData.followsWing=true;
  const moving=group(local,"dorsal brake");
  moving.userData.axis=[1,side*(surfaceY(hi,f)-surfaceY(lo,f))/(hi-lo),0];
  moving.userData.side=sense;moving.userData.extension=.792;
  const top=sense>0?-.475:-.951,bottom=sense>0?0.:-.606;
  const xyz:number[]=[],normals:number[]=[],uv:number[]=[];
  openWell(skin,handed(side,[lo,top,f],[hi,bottom,a]),false,undefined,tri=>{
    for(const v of tri){
      xyz.push(v[0]-pin[0],v[1]-pin[1]+.0007*sense,v[2]-pin[2]);
      normals.push(...v.slice(3,6));uv.push(v[6],v[7]);
    }
  });
  const sheet=new T.BufferGeometry();
  sheet.setAttribute("position",new T.Float32BufferAttribute(xyz,3));
  sheet.setAttribute("normal",new T.Float32BufferAttribute(normals,3));
  sheet.setAttribute("uv",new T.Float32BufferAttribute(uv,2));
  mesh(moving,sheet,p.wing[side>0?1:0]);
  const at=(x:number,z:number,drop:number):V=>[side*(x-mid),surfaceY(x,z)-pin[1]-sense*drop,z-f];
  for(let j=0;j<12;j++)for(let k=0;k<8;k++){
    const x0=lerp(lo,hi,j/12),x1=lerp(lo,hi,(j+1)/12);
    const z0=lerp(f,a,k/8),z1=lerp(f,a,(k+1)/8);
    const piece:[V,V,V,V]=[at(x0,z0,.034),at(x0,z1,.034),at(x1,z1,.034),at(x1,z0,.034)];
    if(side*sense<0)piece.reverse();
    quad(local,p.trim,piece);
  }
  for(const x of [lo+.062,lo+.216,lo+.397,hi-.054]){
    line(moving,p.alloy,[at(x,f+.037,.01),at(x,.056,.011),at(x,a-.036,.01)],.0064,8,2);
  }
}

export class Mirage{
  readonly root=new T.Group();
  readonly parts=partLabels.map(name=>group(this.root,name));
  readonly eye=shell.eye as V;
  readonly p=new MirageFinish();
  readonly actions:Animate[]=[];
  constructor(){
    this.root.name="Mirage-2000-5";
    const [center,nose,aft]=this.parts,p=this.p;
    const skin=(owner:T.Group,z0:number,z1:number)=>
      loft(owner,p.body,hull.filter(row=>row[0]>=z0&&row[0]<=z1),96,undefined,undefined,bodyUV);
    const fore=skin(nose,bodyUV[0],front),barrel=skin(center,front,rear);
    skin(aft,rear,bodyUV[1]);
    noseFittings(nose,p);
    for(const [a,b,id]of [[spine[0][0],front,1],[front,spine.at(-1)![0],0]]){
      const shell_=[station(spine,a),...spine.filter(r=>r[0]>a&&r[0]<b),station(spine,b)];
      loft(this.parts[id],id===1?p.upper:p.slate,shell_,58);
      for(let j=5;j<shell_.length;j+=9)hoop(this.parts[id],p.ink,shell_[j],.0027,-1.411,1.411);
    }
    this.actions.push(mirageGlass(nose,p,false,fore));
    mirageCrew(nose,p);
    mirageNose(nose,fore,hull,this.parts[13],p,this.actions);
    for(const [i,s]of [-1,1].entries()){
      diffuser(this.parts,p,s);
      this.delta(i,s,barrel);
    }
    powerplant(this.parts,p);
    equipment(this.parts,p);
    this.tail();
    racks(this.parts,p);
    batch(this.root);
  }
  pose(p:JetPose){for(const act of this.actions)act(p);}
  private tail(){
    const p=this.p,fin=this.parts[11];
    const [f,a,b]=shell.rudder;
    const rudder=verticalHinge(fin,p.fin,p.trim,shell.fin as Rib[],1,f,a,b,finUV);
    const axis=new T.Vector3(...rudder.userData.axis as V);
    this.actions.push(q=>rudder.setRotationFromAxisAngle(axis,q.yaw*.417));
    const cap=group(fin,"fin fairing");
    const rows:Station[]=[[4.487,.014,2.652,2.678],[4.814,.045,2.663,2.802],
      [4.982,.069,2.701,3.031],[5.216,.066,2.703,3.072],[5.514,.041,2.683,3.064],[5.725,.019,2.702,2.843]];
    loft(cap,p.upper,smoothLoft(rows,4),36);
    rod(cap,p.slate,[0,2.555,4.183],[0,2.555,5.733],.057,.092,27);
    rod(cap,p.canopy,[0,2.555,5.727],[0,2.555,5.834],.093,.085,24);
    rod(cap,p.slate,[0,2.849,5.128],[0,2.879,5.804],.051,.025,20);
    rod(cap,p.seal,[0,2.879,5.799],[0,2.879,5.847],.026,.022,16);
    for(const s of [-1,1]){
      const foot=group(fin,"fin base");
      rod(foot,p.upper,[s*.109,.699,3.089],[s*.122,.694,5.897],.047,.069,22);
      rod(foot,p.trim,[s*.122,.694,5.891],[s*.124,.694,5.947],.068,.052);
      const bead=group(fin,"lamp");
      bulb(bead,p.lamp,[s*.112,.718,5.946],[.015,.011,.031],12).userData.live=true;
    }
    const dorsal=group(this.parts[0],"beacon");
    bulb(dorsal,p.beacon,[0,.634,.611],[.028,.027,.056],17).userData.live=true;
    rod(this.parts[0],p.slate,[0,.48,.611],[0,.613,.611],.064,.043,16);
    loft(this.parts[0],p.ink,[[-1.641,.029,.592,.788],[-1.54,.023,.578,.795],[-1.503,.011,.574,.609]],26);
  }
  private delta(i:number,s:number,barrel:T.Mesh){
    const p=this.p,inner=this.parts[3+i],outer=this.parts[5+i],paint=p.wing[i];
    const uv={uvScale:tip,depthUV:planDepth};
    const cut=plan.division,h=plan.hinge;
    for(const [inside,owner,rows]of [[true,inner,ribs.slice(0,cut+1)],[false,outer,ribs.slice(cut)]] as const){
      const skin=foil(owner,paint,rows,s,{...uv,front:.116,rear:h-.0013,openSpan:[inside,false],underside:(_x,_z,y)=>y});
      const move=(label:string,list:Rib[],start:number,end:number,hinge:number)=>{
        const a=list[0],b=list.at(-1)!;
        const at:V=[s*a[0],a[3],lerp(a[1],a[2],hinge)];
        const g=group(owner,label,at);
        g.userData.hinge=hinge;g.userData.side=s;
        g.userData.axis=new T.Vector3(b[0]-a[0],s*(b[3]-a[3]),s*(lerp(b[1],b[2],hinge)-at[2])).normalize().toArray();
        foil(g,paint,list,s,{...uv,front:start,rear:end,pivot:at});
      };
      move("leading edge",inside?rows.slice(2):rows,0,.114,.115);
      move(inside?"flap":"aileron",inside?rows.slice(1):rows.slice(0,-1),h+.0013,1.,h);
      if(inside)foil(owner,paint,rows.slice(0,3),s,{...uv,front:0,rear:.114});
      foil(owner,paint,inside?rows.slice(0,2):rows.slice(-2),s,{...uv,front:h+.0013});
      const deeper=rows.map(row=>[row[0],row[1],row[2],row[3],row[4]*.721] as Rib);
      for(const hinge of [.115,h])foil(owner,p.trim,deeper,s,{...uv,front:hinge-.0013,rear:hinge+.0013});
      if(inside){
        for(const d of [-1,1])brake(inner,skin,p,s,d);
        mirageMain(inner,barrel,hull,skin,ribs,this.parts[14+i],p,this.actions,i);
      }
      const spar=group(owner,"delta torsion box");
      spar.userData.internals=true;
      for(const q of rows.slice(1,-1)){
        if(q[0]<2.17)continue;
        rod(spar,p.alloy,[s*q[0],q[3],lerp(q[1],q[2],.151)],
          [s*q[0],q[3],lerp(q[1],q[2],.69)],.123*q[4],.098*q[4],10);
      }
    }
    for(const x of [1.376,2.144,2.888,3.586]){
      const seat=x<ribs[cut][0]?inner:outer;
      const z=3.857-.069*(x-1.72);
      const y=wingBottomY(ribs,x,z-.207)!;
      const hump=group(seat,"elevon housing",[x*s,y-.005,z-.178]);
      hump.userData.followsWing=true;
      bulb(hump,p.upper,[0,0,0],[.037,.026,.222],16);
    }
    const end=ribs.at(-1)!;
    const cap=group(outer,"tip",[s*end[0],end[3],end[1]+.157]);
    cap.userData.followsWing=true;
    bulb(cap,p.warning,[-s*.025,0,.017],[.025,.028,.166],17);
    const lamp=group(cap,"lamp");lamp.userData.side=s;
    bulb(lamp,i?p.starboard:p.port,[-.016*s,.012,-.066],[.016,.019,.044],16).userData.live=true;
    for(const z of [3.164,3.317])rod(cap,p.wall,[-s*.031,0,z-end[1]],[-s*.005,0,z-end[1]+.168],.0045,.0022,7);
  }
}
