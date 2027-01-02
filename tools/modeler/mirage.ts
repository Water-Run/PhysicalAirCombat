// SPDX-License-Identifier: GPL-3.0-or-later
// Single-seat Mirage 2000-5EI 2046. Body coordinates are right / up / aft.
// Both lower wing bays cross the chine. The diagonal intake strakes are fixed,
// and all pitch control belongs to the two trailing surfaces on each wing.
import * as T from "three";
import {batch,box,bulb,foil,clearEnds,group,hoop,lerp,line,loft,mesh,quad,ring,rod,sectionPoint,surface,
        station,tau,verticalHinge,ribsBetween,type V,type Rib,type Station} from "./geometry";
import {beside,RUDDER,slatEnd,socket,tongue,trackFairing} from "./travel";
import {smoothLoft} from "./sections";
import {backed,openWell,handed,wingBottomY,stationBottomY} from "./bays";
import type {JetPose,Animate} from "./mechanics";
import {axialCore,jetPipe} from "./axial";
import {mirageGlass,mirageCrew} from "./mirage_glass";
import {mirageCowl} from "./mirage_cockpit";
import {mirageInlet,clearPassage,inletFloor} from "./mirage_inlet";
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
const stationY=(x:number,z:number)=>{
  const wing=wingBottomY(ribs,Math.abs(x),z);
  const body=stationBottomY(hull,Math.abs(x),z);
  const duct=inletFloor(x,z);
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

function powerplant(parts:T.Group[],p:MirageFinish){
  const engine=profile.engines[0],fit=shell.engineCases[0],y=engine.point[2];
  axialCore(parts[7],p,0,0,y,fit,true);
  const at=group(parts[2],"jet pipe support",[0,y,0]);
  // The ring starts inside the last skin section and comes out behind it. An
  // oval of its own used to stand proud of the skin on both lower sides.
  // Its front edge meets the skin, or the fuselage is open to the rear.
  const edge=hull.at(-1)![0];
  const inset=(z:number,d:number):Station=>{
    const [,w,lo,hi]=station(hull,Math.min(z,edge));
    return [z,w-d,lo+d-y,hi-d-y];
  };
  const frame:Station[]=[inset(edge-.055,.001),inset(edge-.045,.011),inset(edge+.004,.011),
    [5.673,.556,-.521,.53],[5.711,.526,-.513,.523]];
  loft(at,p.petal,frame,76);
  for(const q of frame.slice(2))hoop(at,p.wall,q,.007,-Math.PI,Math.PI,64);
  for(let i=0;i<36;i++){
    const a=tau*i/36;
    rod(at,p.silver,[.564*Math.sin(a),.005+.525*Math.cos(a),5.653],
      [.548*Math.sin(a),.005+.52*Math.cos(a),5.686],.0041,.0046,7);
  }
  jetPipe(parts[7],p,0,[0,y,engine.point[0]],.521,(engine.point[0]-5.709)/.82,21);
}

function equipment(parts:T.Group[],p:MirageFinish){
  for(const [tag_,id_,point_,half_]of layout["Mirage-2000-5"]){
    const id=Number(id_),tag=String(tag_),point=point_ as V,half=half_ as V;
    if(tag.startsWith("tank"))continue;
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
      box(fixture,p.cockpit,[0,0,0],half.map(v=>v*1.836) as V,.016);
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
  // The return of each intake passes through the first fuselage
  // hoops. Leave exactly the same D-shaped passage through those
  // frames as through the skin, including the longitudinal strips.
  for(const member of frames.children)if(member instanceof T.Mesh)
    for(const s of [-1,1])clearPassage(member,s);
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
    // A flat-topped fairing either floated under the D-section inlet
    // or cut into the wing. Trace the support at both edges and ease
    // off before the two free ends of the removable outer skin.
    const path:number[]=[],uv:number[]=[],faces:number[]=[];
    const crossSection=[[-.84,.0],[-1.,.12],[-1.,.94],[-.93,.995],[-.8,1.],
      [-.6,1.],[-.4,1.],[-.2,1.],[0.,1.],[.2,1.],[.4,1.],[.6,1.],[.8,1.],
      [.93,.995],[1.,.94],[1.,.12],[.84,.0]];
    const width=crossSection.length;
    for(let j=0;j<=32;j++){
      const t=j/32,d=lerp(-.519,.477,t)*scale;
      const fullness=T.MathUtils.smoothstep(t,0.,.241)*(1.-T.MathUtils.smoothstep(t,.784,1.));
      const b=lerp(.014,.053,fullness);
      for(const [k,[u,v]] of crossSection.entries()){
        const a=u*b;
        const meet=stationY(x+a,z+d)-y+.0035;
        if(!Number.isFinite(meet)||meet<.155)throw Error("Missing fairing contour "+slot);
        const top=lerp(.143,meet,fullness);
        path.push(a,lerp(.118,top,v),d);
        uv.push(t,k/width);
        const n=j*width+k,r=j*width+(k+1)%width;
        if(j)faces.push(n-width,n,r,n-width,r,r-width);
        if(k>=2&&j===0)faces.push(0,k-1,k);
        if(k>=2&&j===32)faces.push(j*width,n,n-1);
      }
    }
    mesh(base,surface(path,uv,faces),p.upper);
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
  backed(mesh(moving,sheet,p.wing[side>0?1:0]),p.trim,.009);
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
      loft(this.parts[id],p.spine,shell_,64,undefined,undefined,[spine[0][0],spine.at(-1)![0]]);
    }
    this.actions.push(mirageGlass(nose,p,false,fore));
    mirageCrew(nose,p);
    mirageCowl(nose,p,false);
    mirageNose(nose,fore,hull,this.parts[13],p,this.actions);
    for(const [i,s]of [-1,1].entries()){
      clearPassage(barrel,s);
      mirageInlet(this.parts,p,s);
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
    const rudder=verticalHinge(fin,p.fin,p.trim,shell.fin as Rib[],1,f,a,b,finUV,undefined,RUDDER);
    const axis=new T.Vector3(...rudder.userData.axis as V);
    this.actions.push(q=>rudder.setRotationFromAxisAngle(axis,q.yaw*.417));
    // Fin fittings read off a side photograph of 2038 with the nose tip and
    // the exhaust lip as the scale (Hsinchu, 5 March 2026), sides from 2006,
    // 2013 and the rear view of 2023.
    const cap=group(fin,"fin fairing");
    loft(cap,p.upper,smoothLoft([[5.02,.008,2.336,2.362],[5.15,.046,2.301,2.412],[5.32,.087,2.272,2.462],
      [5.5,.098,2.262,2.472],[5.735,.099,2.262,2.472]],4),30);
    loft(cap,p.canopy,smoothLoft([[5.735,.101,2.260,2.474],[5.9,.101,2.262,2.472],[5.95,.088,2.277,2.458],[5.956,.03,2.34,2.39]],3),30);
    for(const s of [-1,1])foil(cap,p.upper,[[.035,4.47,5.45,2.318,.03],[.16,4.76,5.42,2.316,.018],[.188,5.0,5.40,2.315,.01]],s,{uvScale:1.2});
    box(cap,p.upper,[0,2.355,4.29],[.105,.285,.35],.022);
    box(cap,p.yellow,[0,2.355,4.088],[.112,.29,.052],.012);
    const probe=(x:number,y:number,tip:number,root:number)=>{
      const way=Math.sign(root-tip);
      rod(cap,p.upper,[x,y,root],[x,y-.006,tip+way*.1],.036,.021,16);
      rod(cap,p.yellow,[x,y-.006,tip+way*.1],[x,y-.009,tip],.021,.013,14);
    };
    for(const s of [-1,1]){
      probe(s*.061,2.135,3.765,4.2);probe(s*.055,2.722,4.598,4.93);probe(s*.05,2.722,5.918,5.5);
      box(cap,p.canopy,[s*.047,2.54,5.575],[.016,.064,.2],.006);
      bulb(cap,p.glass,[s*.052,2.54,5.55],[.012,.022,.05],12);
      // Flush formation light on each side, parallel to the leading edge.
      box(cap,p.rim,[s*.054,1.905,3.975],[.012,.045,.34],.005).rotation.x=-.80;
    }
    // One broad flat housing under the fin, with a rounded end over the nozzle.
    const housing=group(fin,"fin base");
    const fairing:Station[]=[[2.2,.098,.60,.815],[2.45,.128,.60,.808],[3.1,.178,.585,.80],[3.9,.232,.58,.795],
      [4.7,.262,.58,.79],[5.38,.268,.582,.785],[5.80,.262,.59,.775],[5.90,.243,.605,.755],[5.945,.19,.635,.72],[5.952,.05,.67,.69]];
    const tube=smoothLoft(fairing.map(([z,w,lo,hi])=>[z,w,lo,hi,0,.62] as Station),3);
    loft(housing,p.upper,tube,48);
    for(const z of [3.06,4.86,5.4])hoop(housing,p.trim,station(tube,z),.003);
    for(const s of [-1,1])bulb(group(fin,"lamp"),p.lamp,[s*.13,.675,5.95],[.015,.011,.016],12).userData.live=true;
    const dorsal=group(this.parts[0],"beacon");
    bulb(dorsal,p.beacon,[0,.634,.611],[.028,.027,.056],17).userData.live=true;
    rod(this.parts[0],p.slate,[0,.48,.611],[0,.613,.611],.064,.043,16);
    loft(this.parts[0],p.ink,[[-1.60,.030,.60,.65],[-1.52,.026,.60,.74],[-1.455,.022,.60,.835],[-1.415,.012,.60,.84]],26);
  }
  private delta(i:number,s:number,barrel:T.Mesh){
    const p=this.p,inner=this.parts[3+i],outer=this.parts[5+i],paint=p.wing[i];
    const uv={uvScale:tip,depthUV:planDepth};
    const cut=plan.division,h=plan.hinge,skins:T.Mesh[]=[];
    for(const [inside,owner,rows]of [[true,inner,ribs.slice(0,cut+1)],[false,outer,ribs.slice(cut)]] as const){
      const skin=foil(owner,paint,rows,s,{...uv,...socket("Mirage-2000-5","leading edge",.115),
        ...socket("Mirage-2000-5",inside?"flap":"aileron",h),openSpan:[inside,false],underside:(_x,_z,y)=>y});
      skins.push(skin);
      const move=(label:string,list:Rib[],hinge:number)=>{
        const a=list[0],b=list.at(-1)!;
        const at:V=[s*a[0],a[3],lerp(a[1],a[2],hinge)];
        const g=group(owner,label,at);
        g.userData.hinge=hinge;g.userData.side=s;
        g.userData.axis=new T.Vector3(b[0]-a[0],s*(b[3]-a[3]),s*(lerp(b[1],b[2],hinge)-at[2])).normalize().toArray();
        foil(g,paint,clearEnds(list,undefined,label==="leading edge"?Math.max(0,b[0]-slatEnd("Mirage-2000-5")):0),s,{...uv,free:beside("Mirage-2000-5",label),pivot:at,...tongue("Mirage-2000-5",label,hinge)});
      };
      move("leading edge",inside?rows.slice(2):rows,.115);
      move(inside?"flap":"aileron",inside?rows.slice(1):rows.slice(0,-1),h);
      if(inside){
        clearPassage(skin,s);
        const leading=foil(owner,paint,rows.slice(0,3),s,{...uv,...tongue("Mirage-2000-5","leading edge",.115)});
        clearPassage(leading,s);
      }
      foil(owner,paint,inside?rows.slice(0,2):rows.slice(-2),s,{...uv,...tongue("Mirage-2000-5",inside?"flap":"aileron",h)});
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
      const [r]=ribsBetween(ribs,x),z=lerp(r[1],r[2],h);
      // Elevon actuators. The rear half of each fairing turns with the elevon.
      const at:V=[x*s,wingBottomY(ribs,x,z)!,z];
      const housing=group(seat,"elevon housing",at),hump=group(seat,seat===inner?"flap":"aileron",at);
      housing.userData.followsWing=true;
      hump.userData.hinge=h;hump.userData.side=s;
      trackFairing(housing,hump,[p.upper,p.upper],{id:"Mirage-2000-5",ribs,hinge:h,side:s,at,skins,
        front:.26,tail:.02,depth:.031,width:.037});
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
