// SPDX-License-Identifier: GPL-3.0-or-later
// English Electric Lightning F.6, late grey finish. The lower Avon is
// forward of the upper Avon, with two independent jet pipes under one fin.
import {backed} from "./bays";
import * as T from "three";
import {batch,box,bulb,disc,foil,clearEnds,group,hoop,lerp,line,loft,mesh,quad,ring,rod,sectionPoint,
        station,surface,tau,verticalHinge,type V,type Rib,type Station,boxEnd} from "./geometry";
import {beside,RUDDER,socket,tongue} from "./travel";
import {smoothLoft} from "./sections";
import {glaze} from "./glazing";
import {axialCore,jetPipe} from "./axial";
import {LightningFinish,finUV,lengthUV,planDepth} from "./lightning_finish";
import {lightningCabin} from "./lightning_cabin";
import {noseGear,wingGear} from "./lightning_gear";
import type {Animate,JetPose} from "./mechanics";
import shell from "../../data/shells/Lightning-F6.json";
import fleet from "../../data/fleet.json";

const spec=fleet["Lightning-F6"],plan=spec.plan;
const ribs=plan.ribs as Rib[],span=spec.span_m*.5;
const hull=smoothLoft(shell.barrel as Station[],5);
const [front,rear]=shell.seams;
const parts=["centre barrel","forward body","aft fuselage","left root","right root","left wing","right wing",
  "No 1 lower Avon","No 2 upper Avon","left tailplane","right tailplane","fin","spare fin",
  "nose strut","port strut","starboard strut"];
const unit=(i:number):V=>[0,spec.engines[i].point[2],spec.engines[i].point[0]];

// The removable fittings sit on the lower fuselage, forward of the
// main legs. Use the same aircraft datum as the mass and damage models.
function cheekStations(body:T.Group,p:LightningFinish){
  for(const [index,datum] of spec.stations.slice(0,2).entries()){
    const [x,y,z]=datum,s=Math.sign(x);
    const fit=group(body,"station",datum as V);
    fit.userData.pylon=index;
    fit.userData.side=s;
    const rail=group(fit,"cheek fairing");
    const rib=(u:number,w:number,h:number,m:number):Station=>[u,w,h-m,h+m];
    loft(rail,p.belly,[
      rib(-.826,.012,.178,.012),rib(-.758,.047,.178,.04),rib(-.621,.064,.178,.055),
      rib(-.457,.066,.179,.059),rib(.433,.067,.179,.059),rib(.612,.057,.178,.051),
      rib(.743,.029,.172,.029),rib(.774,.009,.169,.009)
    ],24);
    bulb(rail,p.belly,[0,.178,-.825],[.012,.012,.013],12);
    bulb(rail,p.belly,[0,.169,.774],[.009,.009,.012],12);
    for(const side of [-1,1]){
      box(rail,p.steel,[side*.045,.134,-.019],[.019,.025,1.272],.004);
      box(rail,p.alloy,[side*.037,.122,-.017],[.027,.008,1.276],.002);
      for(const u of [-.12,.119]){
        box(rail,p.steel,[side*.032,.121,u],[.024,.033,.071],.004);
        rod(rail,p.silver,[side*.034,.118,u],[side*.051,.118,u],.011,.009,12);
      }
    }
    // Face the saddle to the real (superelliptic) fuselage, so it
    // remains in contact along both lips instead of meeting at one pin.
    const point=(i:number,j:number,upper:boolean):V=>{
      const u=i/12,t=j/8;
      const stationZ=lerp(lerp(-.431,-.541,t),lerp(.596,.423,t),u);
      const edge=sectionPoint(station(hull,z+stationZ),s*(upper?1.805:2.112));
      const taper=.71+.29*Math.sin(u*Math.PI);
      return [lerp(edge[0]-x-s*.012,-s*.017,t),lerp(edge[1]-y,.177+(upper?.052:-.021)*taper,t),stationZ];
    };
    const face=(a:V,b:V,c:V,d:V,reverse:boolean)=>
      quad(rail,p.belly,reverse?[d,c,b,a]:[a,b,c,d]);
    for(let i=0;i<12;i++){
      for(const upper of [false,true]){
        const q=(a:number,b:number)=>point(a,b,upper);
        for(let j=0;j<8;j++)face(q(i,j),q(i+1,j),q(i+1,j+1),q(i,j+1),upper!==(s>0));
      }
      for(const j of [0,8])face(point(i,j,false),point(i,j,true),point(i+1,j,true),point(i+1,j,false),(j===8)!==(s>0));
    }
    for(const i of [0,12])for(let j=0;j<8;j++)
      face(point(i,j,false),point(i,j+1,false),point(i,j+1,true),point(i,j,true),(i===12)!==(s>0));
    for(const u of [-.401,.369]){
      box(rail,p.edge,[s*.061,.177,u],[.015,.013,.137],.004);
      for(const v of [-.045,.045])rod(rail,p.trim,[s*.064,.177,u+v],[s*.071,.177,u+v],.006,.006,8);
    }
    group(fit,"store").userData.slot=index;
  }
}

function annularIntake(nose:T.Group,p:LightningFinish){
  const duct=group(nose,"intake duct");
  const lip:Station[]=[hull[0],[-6.78,.548,-.545,.548],[-6.788,.538,-.537,.539],
    [-6.779,.527,-.526,.529],[-6.749,.523,-.522,.525],[-6.578,.521,-.522,.523]];
  loft(duct,p.piston,lip,96);
  const trunk:Station[]=[lip.at(-1)!,[-6.528,.515,-.518,.522],[-6.486,.51,-.503,.514],
    [-6.438,.501,-.489,.513],[-6.401,.497,-.482,.506]];
  loft(duct,p.wall,smoothLoft(trunk,3).reverse(),80);
  hoop(duct,p.trim,trunk[1],.006,-Math.PI,Math.PI,72);
  const cowling=group(duct,"central fairing");
  const plug:Station[]=[[-7.394,.004,-.012,-.004],[-7.336,.037,-.045,.029],
    [-7.091,.155,-.163,.147],[-6.828,.269,-.277,.261],[-6.733,.301,-.308,.294],
    [-6.58,.327,-.334,.32],[-6.473,.345,-.351,.339],[-6.397,.351,-.357,.345]];
  loft(cowling,p.radome,smoothLoft(plug,4),76);
  for(const j of [3,5])hoop(cowling,j===3?p.steel:p.trim,plug[j],.0032);
  rod(cowling,p.silver,[0,-.008,-7.424],[0,-.008,-7.365],.005,.021,16);
  for(const sign of [-1,1]){
    const splitter=group(duct,"intake splitter");
    const vanes:Station[]=[[-6.633,.007,.311,.534],[-6.526,.025,.298,.536],[-6.374,.037,.301,.537]];
    loft(splitter,p.steel,vanes,20);if(sign<0)splitter.rotation.z=Math.PI;
  }
  // Two full-depth channels pass either side of the front wheel well.
  // A narrow central keel carries the nose strut and the receiver.
  const plate=new T.Shape();plate.absellipse(0,.009,.503,.496,0,tau,false,0);
  for(const s of [-1,1]){
    const opening=new T.Path();
    opening.absellipse(s*.306,.01,.162,.237,0,tau,true,0);
    plate.holes.push(opening);
    const tunnel:Station[]=[[-6.403,.162,-.227,.247,s*.306],[-5.936,.176,-.306,.284,s*.357],
      [-5.626,.183,-.367,.321,s*.399],[-4.885,.189,-.448,.329,s*.415],
      [-4.174,.208,-.483,.296,s*.397],[-3.588,.228,-.526,.267,s*.389],[-2.925,.263,-.671,.256,s*.33]];
    loft(duct,p.cavity,smoothLoft(tunnel,4).reverse(),42);
  }
  mesh(duct,new T.ShapeGeometry(plate,60),p.dark,[0,0,-6.4]);
  const head=group(nose,"pressure head");
  loft(head,p.alloy,shell.receiver as Station[],32);
  for(const side of [-1,1])rod(head,p.silver,[side*.021,-.631,-6.688],[side*.029,-.527,-6.539],.011,.016);
  box(head,p.steel,[0,-.572,-6.618],[.074,.128,.238],.017);
  ring(head,p.dark,[0,-.64,-7.311],.022,.004,20);
  ring(head,p.silver,[0,-.655,-8.922],.011,.002,16);
}

// The shoulder starts on the exact rear superellipse. Its two halves
// transition into circular outlets without a plate across either bore.
function shoulder(parent:T.Group,p:LightningFinish,index:number){
  const r=hull.at(-1)!,exit=unit(index);
  const arc:V[]=[],verts:number[]=[],uv:number[]=[],idx:number[]=[];
  const start=index?-.5*Math.PI:.5*Math.PI;
  for(let j=0;j<=48;j++)arc.push(sectionPoint(r,start+Math.PI*j/48));
  for(let j=1;j<30;j++)arc.push([lerp(arc[48][0],arc[0][0],j/30),arc[0][1],r[0]]);
  const count=arc.length;
  for(let k=0;k<=7;k++){
    const u=k/7;
    for(const [j,[x,y,z]] of arc.entries()){
      const a=Math.atan2(x,y-exit[1]);
      const t=u*(2-u);
      // The rim stands 6 mm outside the nozzle bearing. On one circle
      // the two outlines wove through each other all the way round.
      verts.push(lerp(x,.4435*Math.sin(a),t),lerp(y,exit[1]+.4435*Math.cos(a),t),lerp(z,7.159,u));
      uv.push(u,j/count);
      if(k){
        const p=k*count+j,q=k*count+(j+1)%count;
        idx.push(p-count,p,q,q,q-count,p-count);
      }
    }
  }
  mesh(parent,surface(verts,uv,idx),p.exhaust);
  ring(parent,p.alloy,[0,exit[1],7.159],.4505,.007,72);
  // Each petal is flat and leaves a sickle of up to 15 mm inside that ring.
  // A plate just ahead of the hinges closes it between two rings of the pipe, 1.5 mm clear of its wall.
  const plate=(a:number,r:number):V=>[r*Math.sin(a),exit[1]+r*Math.cos(a),7.1455];
  for(let i=0;i<72;i++){
    const a=tau*i/72,b=tau*(i+1)/72;
    quad(parent,p.exhaust,[plate(a,.4385),plate(a,.445),plate(b,.445),plate(b,.4385)]);
  }
}

function powerplants(parts:T.Group[],p:LightningFinish){
  for(let i=0;i<2;i++){
    const fit=shell.engineCases[i],out=unit(i);
    const [f,a,r]=fit;
    const gas=group(parts[0],"intake duct");
    const low:Station[]=[[-2.925,.498,-.713,.232,0,.833],[-2.463,.467,-.782,.043,0,.852],
      [-2.167,.409,-.844,-.083],[f,.376,-.859,-.107]];
    const high:Station[]=[[-2.925,.511,.038,.622,0,.764],[-2.05,.45,.084,.714,0,.883],
      [-.671,.411,.059,.812],[f,.357,.061,.774]];
    loft(gas,p.wall,smoothLoft(i?high:low,5).reverse(),54);
    axialCore(parts[i+7],p,i,0,out[1],fit);
    for(const [start,end,where]of [[a,rear,0],[rear,7.117,2]]){
      const tube=group(parts[where],"afterburner");tube.userData.internals=true;
      rod(tube,p.hot,[0,out[1],start],[0,out[1],end],r*.924,.397,48,true);
      const count=Math.floor((end-start)/.315);
      for(let j=0;j<count;j++){
        const t=(j+.52)/count;
        ring(tube,j%3?p.alloy:p.brass,[0,out[1],lerp(start,end,t)],lerp(r*.924,.397,t),.007,48);
      }
    }
    shoulder(parts[2],p,i);
    jetPipe(parts[2],p,i,out,.437,(out[2]-7.16)/.82,16);
  }
}

function brakes(owner:T.Group,skin:T.Mesh,p:LightningFinish,actions:Animate[]){
  for(const s of [-1,1]){
    const z=4.676;
    const a=.67,b=1.317;
    const pin=sectionPoint(station(hull,z),s*(a+b)*.5);
    const turn=group(owner,"dorsal brake",pin);
    const axis=new T.Vector3(s*.641,-.85,0).normalize();
    turn.userData.axis=axis.toArray();turn.userData.side=s;turn.userData.extension=.826;
    const panel=group(turn,"brake skin",[-pin[0],-pin[1],-pin[2]]);
    const edge:[number,number][]=[[z,a],[z+.791,a],[z+.861,a+.09],[z+.83,b-.071],
      [z+.74,b],[z,b],[z-.062,b-.082],[z-.062,a+.056]];
    glaze(skin,panel,lengthUV,[{outline:edge.map(([u,v])=>[u,v*s]),rim:0}],p.barrel,p.trim);
    for(const face of panel.children.slice())if(face instanceof T.Mesh)backed(face,p.trim,.01);
    // Return flanges shield the aperture from the tail pipe.
    const boxIn=group(owner,"brake well");
    for(let j=0;j<edge.length;j++){
      const [u,v]=edge[j],[x,y]=edge[(j+1)%edge.length];
      const pt=(z:number,ang:number,depth:number):V=>{
        const [a,b,c]=sectionPoint(station(hull,z),s*ang);
        return [a-s*depth,b-.628*depth,c];
      };
      quad(boxIn,p.wall,[pt(u,v,0),pt(x,y,0),pt(x,y,.067),pt(u,v,.067)]);
      quad(boxIn,p.trim,[pt(u,v,.067),pt(x,y,.067),pt(x,(a+b)/2,.067),pt(u,(a+b)/2,.067)]);
    }
    for(const t of [.836,1.171]){
      const rail:V[]=[];
      for(let j=0;j<8;j++){
        const [x,y,v]=sectionPoint(station(hull,z+.087+.085*j),s*t);
        rail.push([x-s*.012,y-.009,v]);
      }
      line(panel,p.light,rail,.008,8,1);
    }
    const seat=group(owner,"brake support",pin);
    // The eye hangs under the inner face of the panel, whose skin tapers aft.
    const over=sectionPoint(station(hull,z+.224),s*(a+b)*.5);
    const foot:V=[-s*.096,-.064,.753],eye:V=[over[0]-pin[0]-s*.0215,over[1]-pin[1]-.0165,.224];
    const cylinder=group(seat,"brake cylinder",foot);
    const piston=group(seat,"brake piston",eye);
    for(const q of [cylinder,piston]){
      q.userData.axis=axis.toArray();
      q.userData.motion={base:foot,eye,stroke:s*.826,minLength:.4,maxLength:.782};
      q.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),new T.Vector3(...eye).sub(new T.Vector3(...foot)).normalize());
    }
    rod(cylinder,p.steel,[0,0,0],[0,.393,0],.02,.016,14);
    ring(cylinder,p.trim,[0,.361,0],.019,.004,16).rotation.x=Math.PI*.5;
    rod(piston,p.piston,[0,-.407,0],[0,0,0],.009,.009,12);
    bulb(turn,p.gear,eye,[.021,.021,.021],12);
    for(const t of [.22,.42,.62,.76]){
      const skinAt=(f:number):V=>{
        const q=sectionPoint(station(hull,z+t),f*s);
        return [q[0]-pin[0]-s*.018,q[1]-pin[1]-.013,t];
      };
      line(turn,p.alloy,[skinAt(.756),skinAt(.871),skinAt(.996),skinAt(1.094),skinAt(1.214)],.006,8,2);
    }
    actions.push(k=>turn.setRotationFromAxisAngle(axis,-s*.826*k.speedBrake));
  }
}

export class Lightning {
  readonly root=new T.Group();
  readonly parts=parts.map(label=>group(this.root,label));
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  readonly p=new LightningFinish();
  readonly actions:Animate[]=[];
  constructor(){
    this.root.name="Lightning-F6";
    this.fuselage();
    this.empennage();
    powerplants(this.parts,this.p);
    for(const [i,s]of [-1,1].entries())this.wing(i,s);
    batch(this.root);
  }
  pose(state:JetPose){for(const fn of this.actions)fn(state);}
  private fuselage(){
    const [body,nose,aft]=this.parts,p=this.p;
    const paint=(parent:T.Group,a:number,b:number)=>
      loft(parent,p.barrel,hull.filter(q=>q[0]>=a&&q[0]<=b),96,undefined,undefined,lengthUV);
    const fore=paint(nose,hull[0][0],front);
    paint(body,front,rear);
    const tail=paint(aft,rear,hull.at(-1)![0]);
    brakes(aft,tail,p,this.actions);
    annularIntake(nose,p);
    cheekStations(body,p);
    lightningCabin(nose,fore,p,this.actions);
    noseGear(nose,fore,hull,this.parts[13],p,this.actions);
    const spine=smoothLoft(shell.spine as Station[],6);
    for(const [first,last,id]of [[spine[0][0],front,1],[front,rear,0],[rear,spine.at(-1)![0],2]]){
      const strip=[station(spine,first),...spine.filter(q=>q[0]>first&&q[0]<last),station(spine,last)];
      loft(this.parts[id],p.camo,strip,40);
      for(const q of strip.filter((_,i)=>i>0&&i%11===0))hoop(this.parts[id],p.edge,q,.0029,-1.454,1.454);
    }
    const tank=smoothLoft(shell.bellyTank as Station[],6);
    loft(body,p.reservoir,tank,80);
    for(const s of [-1,1]){
      const fin=group(body,"ventral fin");
      foil(fin,p.belly,shell.ventral as Rib[],s,{vertical:true,uvScale:1.806});
      const access=group(body,"ventral service panel");
      bulb(access,p.trim,[s*.474,-1.188,-1.074],[.021,.072,.197],24);
      bulb(access,p.dark,[s*.491,-1.188,-1.099],[.014,.049,.157],22);
      const sidePipe=(start:number,end:number,parent:T.Group)=>{
        const blister=group(parent,"cable fairing");
        const rib=(z:number,rx:number,ry:number):Station=>{
          const [x,y]=sectionPoint(station(hull,z),s*2.068);
          return [z,rx,y-ry,y+ry,x];
        };
        const all=[rib(start,.041,.061),rib(lerp(start,end,.081),.049,.064),
          rib(lerp(start,end,.51),.051,.064),rib(end,.042,.061)];
        loft(blister,p.camo,smoothLoft(all,7),26);
        for(let z=start+.076;z<end-.04;z+=1.237)hoop(blister,p.edge,station(all,z),.0038);
        for(const k of [all[0],all.at(-1)!]){
          bulb(blister,p.camo,[k[4]!,k[2]+.061,k[0]],[.042,.061,.045]);
        }
      };
      sidePipe(-4.676,front,nose);sidePipe(front,3.506,body);
      for(const z of [-1.876,.491,2.461,3.282]){
        const [x,y]=sectionPoint(station(hull,z),s*.882);
        const intake=group(body,"cooling scoop",[x,y,z]);
        rod(intake,p.camo,[0,0,-.098],[-s*.018,-.023,.165],.047,.021,16);
        disc(intake,p.cavity,[0,0,-.099],.038,20).rotation.y=Math.PI;
      }
    }
    const frames=group(body,"keel frames");frames.userData.internals=true;
    for(const [k,q]of (shell.barrel as Station[]).entries())if(q[0]>front&&q[0]<rear){
      hoop(frames,k%3?p.alloy:p.light,[q[0],q[1]-.039,q[2]+.045,q[3]-.055,0,q[5]],.013,-Math.PI,Math.PI,42);
    }
    for(let k=0;k<8;k++){
      const a=tau*k/8;
      const beam=hull.filter(row=>row[0]>front&&row[0]<rear).map(row=>{
        const [x,y,z]=sectionPoint(row,a);return [.94*x,.924*y,z] as V;
      });
      line(frames,p.trim,beam,.009,7,1);
    }
    const aerial=group(body,"upper antenna");
    loft(aerial,p.trim,[[.327,.024,1.135,1.179],[.397,.033,1.126,1.252],
      [.537,.029,1.133,1.255],[.691,.022,1.116,1.154]],24);
    const lamp=group(body,"beacon");
    bulb(lamp,p.beacon,[0,1.211,-1.643],[.025,.027,.063]).userData.live=true;
  }
  private wing(i:number,s:number){
    const p=this.p,inner=this.parts[3+i],tip=this.parts[5+i],coat=p.wing[i];
    const hinge=plan.hinge,root=plan.division;
    const uv={uvScale:span,depthUV:planDepth};
    const front:T.Mesh[]=[];
    for(const [outer,owner,strip]of [[false,inner,ribs.slice(0,root+1)],[true,tip,ribs.slice(root)]] as const){
      const base=foil(owner,coat,strip,s,{...uv,...socket("Lightning-F6",outer?"aileron":"flap",hinge),openSpan:[outer,!outer],underside:(_x,_z,y)=>y});
      front.push(base);
      const moving=outer?strip.slice(0,-1):strip.slice(1);
      const fixed=outer?strip.slice(-2):strip.slice(0,2);
      foil(owner,coat,fixed,s,{...uv,...tongue("Lightning-F6",outer?"aileron":"flap",hinge)});
      const first=moving[0],last=moving.at(-1)!;
      const edge=(q:Rib)=>lerp(q[1],q[2],hinge);
      const pin:V=[first[0]*s,first[3],edge(first)];
      const start=group(owner,outer?"aileron":"flap",pin);
      start.userData.hinge=hinge;start.userData.side=s;
      const axis=new T.Vector3(last[0]-first[0],s*(last[3]-first[3]),s*(edge(last)-edge(first))).normalize();
      start.userData.axis=axis.toArray();
      foil(start,coat,clearEnds(moving),s,{...uv,free:beside("Lightning-F6",outer?"aileron":"flap"),pivot:pin,...tongue("Lightning-F6",outer?"aileron":"flap",hinge)});
      const spar=group(owner,"wing ribs");spar.userData.internals=true;
      for(const q of strip){
        if(q[0]>5.28||(q[0]>1.65&&q[0]<3.81))continue;
        rod(spar,p.light,[q[0]*s,q[3],lerp(q[1],q[2],.14)],[q[0]*s,q[3],lerp(q[1],q[2],boxEnd(q,hinge))],
          .099*q[4],.073*q[4],9);
      }
    }
    wingGear(inner,front,ribs,this.parts[14+i],p,this.actions,i);
    const bulbPin=ribs.at(-1)!;
    const cap=group(tip,"tip",[s*bulbPin[0],bulbPin[3],bulbPin[1]+.241]);
    cap.userData.followsWing=true;
    bulb(cap,p.edge,[-s*.005,0,.114],[.024,.025,.325],20);
    const light=group(cap,"lamp");light.userData.side=s;
    bulb(light,i?p.starboard:p.port,[0,.002,-.121],[.025,.022,.067],19).userData.live=true;
    if(!i){
      // The offset fixed refuelling boom emerges under the port leading edge.
      const receiver=group(inner,"refuelling boom",[-1.56,-.058,-2.206]);
      receiver.userData.followsWing=true;
      const at=(t:number):V=>[-.365*t,.238*t,-3.259*t];
      rod(receiver,p.belly,at(0),at(.887),.065,.048,24);
      rod(receiver,p.alloy,at(.884),at(.978),.067,.064,22);
      rod(receiver,p.silver,at(.973),at(1),.057,.036,20);
      for(const q of [.894,.953,.976])ring(receiver,p.trim,at(q),.064,.007,26);
      rod(receiver,p.camo,[0,0,0],[.126,.143,.321],.081,.111,20);
    }
  }
  private empennage(){
    const p=this.p;
    const [ratio,lo,hi]=shell.rudder;
    const fin=this.parts[11];
    const rudder=verticalHinge(fin,p.fin,p.steel,shell.fin as Rib[],1,ratio,lo,hi,finUV,undefined,RUDDER);
    const axis=new T.Vector3(...rudder.userData.axis as V).normalize();
    this.actions.push(k=>rudder.setRotationFromAxisAngle(axis,k.yaw*.351));
    const beacon=group(fin,"lamp");
    bulb(beacon,p.lamp,[0,3.798,7.561],[.023,.028,.033],14).userData.live=true;
    for(const [i,s]of [-1,1].entries()){
      const pin:V=[shell.tailPin[0]*s,shell.tailPin[1],shell.tailPin[2]];
      const joint=group(this.parts[9+i],"stabilator",pin);
      const axis=new T.Vector3(1,s*shell.tailSlope,0).normalize();
      joint.userData.side=s;joint.userData.axis=axis.toArray();
      foil(joint,p.edge,shell.tailplane as Rib[],s,{pivot:pin,uvScale:2.218,chordUV:true});
      const socket=group(this.parts[2],"tail bearing");
      rod(socket,p.steel,[s*.342,pin[1],pin[2]],[s*.659,pin[1],pin[2]],.064,.058,22);
      const fairing:Rib[]=[[.29,4.423,6.624,-.758,.181],[.474,4.506,6.696,-.759,.161],
        [.607,4.628,6.655,-.762,.136],[.639,4.792,6.522,-.765,.111]];
      foil(socket,p.edge,fairing,s,{uvScale:1.115});
      this.actions.push(k=>joint.setRotationFromAxisAngle(axis,.304*k.pitch));
    }
  }
}
