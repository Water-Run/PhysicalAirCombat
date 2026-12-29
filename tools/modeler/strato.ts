// SPDX-License-Identifier: GPL-3.0-or-later
// 60-0024 in the TF33 configuration. Local coordinates in metres,
// X right, Y up, Z aft. Every pod has two independent fan/engine IDs.
import * as T from "three";
import shape from "../../data/shells/B-52H.json";
import fleet from "../../data/fleet.json";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,mesh,quad,ring,rod,
  sectionPoint,station,surface,tau,type V,type Rib,type Station} from "./geometry";
import {glaze,type Window} from "./glazing";
import {smoothLoft} from "./sections";
import {wingBottomY} from "./bays";
import {fitElevators,fitRudder} from "./liner_parts";
import {makeParts} from "./fleet/kit";
import type {Animate,JetPose} from "./mechanics";
import {StratofortressFinish,bodyUV,finUV} from "./strato_finish";
import {stratofortressUndercarriage} from "./strato_gear";

const spec=fleet["B-52H"];
const plan=spec.plan,wing=plan.ribs as Rib[];
const divide=wing[plan.division][0],end=spec.span_m/2;
const hull=smoothLoft(shape.barrel as Station[],4);
const [noseBreak,tailBreak]=shape.seams;
const ribAt=(x:number):Rib=>{
  let k=1;
  while(k<wing.length-1&&wing[k][0]<x)k++;
  const a=wing[k-1],b=wing[k];
  const t=clamp((x-a[0])/(b[0]-a[0]));
  return a.map((n,i)=>lerp(n,b[i],t)) as Rib;
};
const piece=(a:number,b:number)=>[ribAt(a),...wing.filter(r=>r[0]>a&&r[0]<b),ribAt(b)];
const top=(x:number,z:number)=>2*ribAt(x)[3]-(wingBottomY(wing,x,z)??ribAt(x)[3]);
const body=(parent:T.Group,paint:StratofortressFinish,a:number,b:number)=>
  loft(parent,paint.body,hull.filter(row=>row[0]>=a && row[0]<=b),96,[-Math.PI,Math.PI],[0,0,0],bodyUV);
const motor=(i:number)=>i<2?7+i:14+i;

// Closing the structural cut with end faces must not put a vertical
// highlight on the outer skin at each rigid boundary.
function blendNormals(panel:T.Mesh,side:number,cuts:number[]){
  const {position:v,normal:n}=panel.geometry.attributes;
  const at=(x:number,u:number,face:number)=>{
    const rib=ribAt(x);
    const h=1.49*Math.sqrt(u)-.63*u-1.758*u*u+1.421*u**3-.5075*u**4+.012;
    return new T.Vector3(side*x,rib[3]+face*rib[4]*h,lerp(rib[1],rib[2],u));
  };
  for(let i=0;i<v.count;i++){
    const x=Math.abs(v.getX(i));
    if(!cuts.some(c=>Math.abs(x-c)<.001))continue;
    const rib=ribAt(x),face=Math.sign(v.getY(i)-rib[3])||1;
    const u=clamp((v.getZ(i)-rib[1])/(rib[2]-rib[1]));
    const dx=at(x+.01,u,face).sub(at(x-.01,u,face));
    const dz=at(x,clamp(u+.002),face).sub(at(x,clamp(u-.002),face));
    const normal=dz.cross(dx).normalize().multiplyScalar(face*side);
    n.setXYZ(i,normal.x,normal.y,normal.z);
  }
}

function windows(){
  const cuts:Window[]=[];
  for(const s of [-1,1]){
    const insert=(pairs:[number,number][],rim=.018)=>
      cuts.push({outline:pairs.map(([z,u])=>[z,s*u]),rim});
    insert([[-18.245,.026],[-17.819,.019],[-17.691,.568],[-18.12,.641]]);
    insert([[-18.087,.689],[-17.652,.622],[-17.344,.863],[-17.753,1.055]]);
    insert([[-17.678,1.075],[-17.294,.898],[-16.949,.92],[-16.942,1.14]]);
    insert([[-16.865,1.145],[-16.862,.939],[-16.34,.948],[-16.348,1.155]]);
    insert([[-16.264,1.162],[-16.267,.974],[-15.954,1.012],[-15.964,1.174]]);
    insert([[-17.566,.076],[-17.23,.102],[-17.18,.527],[-17.523,.499]],.013);
  }
  return cuts;
}
// Use the same cut triangles on the flight deck as on the outside. The
// left roof panel has an independent trajectory when the captain exits.
export function upperWindows(skin:T.Mesh,nose:T.Group,p:StratofortressFinish,inside=false){
  const panes=p.glass.clone();panes.opacity=inside?.052:.597;
  glaze(skin,group(nose,"glazing"),bodyUV,windows(),panes,p.dark);
  const hatch=group(nose,"canopy hinge");
  hatch.userData.motion={release_guide:[-.154,.763,.135],tilt:-.194};
  const patch:Window={outline:[[-17.135,-.082],[-16.158,-.082],[-16.158,-.667],[-17.135,-.681]],rim:.013};
  glaze(skin,hatch,bodyUV,[patch],inside?p.wall:p.body,p.edge);
  if(inside){
    for(const sign of [-1,1]){
      const frame=sign<0?hatch:nose;
      for(const z of [-17.127,-16.18]){
        const row=station(hull,z);
        const path=Array.from({length:13},(_,i)=>sectionPoint(row,sign*(.081+.59*i/12)));
        line(frame,p.pit,path.map(([x,y,z])=>[x,y-.021,z] as V),.029,8,2);
      }
      for(const u of [.081,.67]){
        const pts=[-17.13,-16.97,-16.78,-16.56,-16.32,-16.17].map(z=>{
          const [x,y]=sectionPoint(station(hull,z),sign*u);return [x,y-.028,z] as V;
        });
        line(frame,p.trim,pts,.028,8,2);
      }
    }
  }
}

export function pressureHull(nose:T.Group,p:StratofortressFinish){
  const lining=loft(nose,p.wall,hull.filter(row=>row[0]<=noseBreak),96,[-Math.PI,Math.PI],[0,0,0],bodyUV);
  upperWindows(lining,nose,p,true);
}
function crewDeck(nose:T.Group,p:StratofortressFinish){
  const floor=group(nose,"flight deck");
  const datum=spec.eye_m[0];
  box(floor,p.pit,[0,.278,datum+1.314],[2.385,.054,4.922],.018);
  box(floor,p.pit,[0,-.919,datum+1.769],[2.012,.074,3.9],.016);
  box(floor,p.wall,[0,.17,datum+3.917],[2.314,2.131,.053],.012);
  box(floor,p.panel,[0,.679,datum-.89],[1.921,.596,.227],.047);
  box(floor,p.dark,[0,.973,datum-.864],[1.997,.055,.327],.027);
  box(floor,p.panel,[0,.566,datum-.089],[.398,.409,1.448],.041);
  for(let j=0;j<5;j++){
    const x=j<2?(j?1:-1)*Math.abs(spec.eye_m[1]):j===4?0:j===2?-.528:.528;
    const y=j<2?1.194:j===4?1.035:-.192;
    const z=j<2?datum:j===4?-14.146:-15.83;
    const chair=group(floor,"crew station",[x,y,z]);
    if(j>1){
      box(chair,p.panel,[0,-.266,-.536],[.857,.493,.141],.012);
      box(chair,p.dark,[0,-.205,-.451],[.446,.291,.071],.016);
    }else{
      for(let i=-2;i<=2;i++)for(let k=0;k<3;k++){
        const at:V=[i*.152,-.34-k*.122,-.761];
        disc(chair,p.dark,at,.052,18);
        ring(chair,p.rim,at,.055,.003,18);
        box(chair,p.cream,[at[0],at[1]+.015,at[2]+.002],[.004,.032,.002]).rotation.z=.63*i+.21*k;
      }
      rod(chair,p.wall,[0,-.852,-.493],[0,-.459,-.438],.031,.021);
      line(chair,p.dark,[[-.151,-.401,-.427],[-.142,-.501,-.427],[0,-.462,-.41],
        [.142,-.501,-.427],[.151,-.401,-.427]],.013,8,2);
    }
    const support=j===0?group(chair,"ejection seat"):chair;
    box(support,p.wall,[0,-.596,.126],[.495,.163,.496],.024);
    box(support,p.olive,[0,-.271,.249],[.453,.633,.103],.033);
    box(support,p.dark,[0,.029,.214],[.34,.233,.119],.032);
    for(const s of [-1,1]){
      rod(support,p.steel,[s*.226,-.698,.263],[s*.226,.097,.308],.011,.014);
      box(support,p.panel,[s*.227,-.341,.043],[.044,.051,.348],.015);
    }
    const occupant=group(support,j===0?"crew member":"seated crew");
    bulb(occupant,p.olive,[0,-.303,.058],[.192,.243,.13]);
    bulb(occupant,p.sand,[0,-.014,.007],[.093,.136,.11],14);
    bulb(occupant,p.pit,[0,.047,.036],[.114,.129,.149],16);
    bulb(occupant,p.dark,[0,.006,-.064],[.107,.041,.078],16);
    for(const s of [-1,1]){
      rod(occupant,p.olive,[s*.13,-.173,.039],[s*.196,-.322,-.046],.056,.061,14);
      rod(occupant,p.olive,[s*.196,-.322,-.046],[s*.136,-.386,-.326],.056,.04,14);
      bulb(occupant,p.trim,[s*.136,-.386,-.343],[.043,.044,.057],9);
      rod(occupant,p.olive,[s*.108,-.493,.03],[s*.133,-.479,-.297],.071,.069);
      rod(occupant,p.olive,[s*.133,-.479,-.297],[s*.139,-.693,-.436],.066,.056);
      line(occupant,p.brass,[[s*.111,-.121,.083],[s*.123,-.137,-.043],
        [s*.063,-.34,-.074],[s*.134,-.493,-.039]],.012,6,2);
    }
  }
}

function engines(parts:T.Group[],p:StratofortressFinish){
  const profile=smoothLoft([...shape.fan,...shape.fanTail] as Station[],4);
  for(const [i,e] of spec.engines.entries()){
    const [z,x,y]=e.point,s=Math.sign(x);
    const key=motor(i);
    const nacelle=group(parts[key],"TF33 nacelle",[x,y,z]);
    nacelle.userData.engine=i;
    nacelle.userData.followsWing=true;
    nacelle.userData.motion={wing_pin:[x,y,z]};
    nacelle.userData.side=s;
    for(const [a,b,tone] of [[0,8,p.rim],[8,27,p.bare],[27,37,p.edge],[37,profile.length-1,p.bluing]] as const)
      loft(nacelle,tone,profile.slice(a,b+1),50);
    for(const stationZ of [-2.29,-2.02,-1.33,-.24,.51,1.26,1.805,2.095,2.242]){
      hoop(nacelle,p.trim,station(profile,stationZ),.007,-Math.PI,Math.PI,42);
    }
    for(const t of [1.28,1.59,2.42,-1.28,-1.59,-2.42]){
      line(nacelle,p.trim,profile.slice(9,34).map(row=>sectionPoint(row,t)),.0045,5,1);
    }
    const mouth=group(nacelle,"intake duct");
    const bore:Station[]=[profile[0],[-2.392,.424,-.418,.431],[-2.238,.477,-.465,.48],
      [-2.046,.546,-.537,.552],[-1.7,.565,-.564,.569]];
    loft(mouth,p.rim,[bore[1],bore[0]],50);
    loft(mouth,p.stain,bore.slice(1).reverse(),50);
    const hub=group(mouth,"front fan",[0,0,-1.772]);
    hub.userData.engine=i;hub.userData.side=s;
    const count=27;
    const polar=(a:number,r:number,d:number):V=>[r*Math.cos(a),r*Math.sin(a),d];
    for(let k=0;k<count;k++){
      const a=tau*k/count,b=tau/count;
      quad(hub,k%2?p.steel:p.rim,[polar(a,.133,-.043),polar(a+.81*b,.133,.019),
        polar(a+1.32*b,.342,.029),polar(a+.35*b,.342,-.041)]);
      quad(hub,p.wall,[polar(a+.35*b,.342,-.041),polar(a+1.32*b,.342,.029),
        polar(a+1.92*b,.55,.021),polar(a+1.02*b,.55,-.048)]);
    }
    rod(hub,p.steel,[0,0,.019],[0,0,-.172],.164,.115,26);
    rod(hub,p.wall,[0,0,-.172],[0,0,-.287],.115,.026,24);
    ring(hub,p.dark,[0,0,0],.552,.005,38);
    disc(mouth,p.cavity,[0,0,-1.69],.568,50).rotation.y=Math.PI;
    const pipe=group(nacelle,"jet pipe");
    const exhaust:Station[]=[profile.at(-1)!,[2.345,.353,-.369,.372],[2.18,.346,-.356,.363],[1.216,.36,-.369,.376]];
    loft(pipe,p.hot,exhaust.slice(0,2),50);
    loft(pipe,p.cavity,exhaust.slice(1),50);
    disc(pipe,p.dark,[0,0,1.226],.38,40);
    rod(pipe,p.wall,[0,0,1.248],[0,0,2.018],.154,.032,21);
    for(const row of exhaust.slice(1))hoop(pipe,p.hot,row,.006,-Math.PI,Math.PI,34);
    for(let j=0;j<10;j++){
      const a=tau*j/10;
      rod(pipe,p.wall,polar(a,.141,1.28),polar(a,.357,1.38),.014,.009,8);
    }
    const core=group(nacelle,"internal frames");core.userData.internals=true;
    for(let j=0;j<8;j++){
      const pos=-1.583+j*.328;
      const r=.461-.094*Math.sin(j*.511);
      rod(core,j%2?p.wall:p.steel,[0,0,pos],[0,0,pos+.325],r,r*.983,24);
      hoop(core,p.trim,[pos,r,-r,r],.013);
    }
    for(let j=0;j<5;j++){
      const a=tau*j/5;
      line(core,p.brass,[polar(a,.515,-1.58),polar(a,.442,-.972),polar(a,.417,.039),polar(a,.48,1.09)],.013,5,2);
    }
  }
  for(let j=0;j<4;j++){
    const i=(j<2?0:4)+(j%2);
    const [z,x0,y]=spec.engines[i].point;
    const x=.5*(x0+spec.engines[i+2].point[1]),s=Math.sign(x);
    const owner=parts[(Math.abs(x)<divide?3:5)+(s>0?1:0)];
    const anchor:V=[x,y,z];
    const g=group(owner,"paired engine pylon",anchor);
    g.userData.followsWing=true;g.userData.side=s;g.userData.motion={wing_pin:anchor};
    // The web is swept forward below the lower skin. The nacelles
    // remain independent children of their own structural nodes.
    const root=ribAt(Math.abs(x)),attachZ=lerp(root[1],root[2],.283);
    const rise=root[3]-y;
    const rows:Rib[]=[
      [.025,-1.997,1.71,0,.555],[.415,-1.712,2.042,0,.491],
      [rise*.786,attachZ-z-1.727,attachZ-z+.613,0,.306],[rise+.139,attachZ-z-1.144,attachZ-z+.673,0,.274]];
    foil(g,p.bare,rows,1,{vertical:true,uvScale:2.2});
    box(g,p.edge,[0,.061,-.079],[.38,.615,3.575],.063);
    for(const w of [-1,1]){
      rod(g,p.steel,[0,.211,.61],[w*.183,.491,.911],.032,.041,12);
      box(g,p.rim,[w*.21,.131,-1.449],[.038,.046,.331],.009);
    }
  }
}

function spoiler(owner:T.Group,p:StratofortressFinish,side:number,a:number,b:number,bank:boolean){
  const at=(x:number,k:number):V=>{
    const r=ribAt(x),z=lerp(r[1],r[2],k);
    return [side*x,top(x,z)+.011,z];
  };
  const l=at(a,plan.spoiler.front),r=at(b,plan.spoiler.front);
  const base=group(owner,"spoiler support",l);
  base.userData.side=side;base.userData.followsWing=true;
  const panel=group(base,"roll spoiler");
  panel.userData.side=side;
  panel.userData.axis=new T.Vector3(...r).sub(new T.Vector3(...l)).normalize().toArray();
  panel.userData.motion={roll:bank};
  const points:number[]=[],uv:number[]=[],tri:number[]=[];
  for(let j=0;j<=7;j++)for(let k=0;k<=5;k++){
    const q=at(lerp(a,b,j/7),lerp(plan.spoiler.front,plan.spoiler.rear,k/5));
    points.push(q[0]-l[0],q[1]-l[1],q[2]-l[2]);
    uv.push(j/7,k/5);
    if(j&&k){
      const i=j*6+k;
      if(side>0)tri.push(i-7,i-6,i,i-7,i,i-1);
      else tri.push(i-7,i,i-6,i-7,i-1,i);
    }
  }
  // Both faces of the thin hinged spoiler are visible when raised.
  const outer=surface(points,uv,tri);
  mesh(panel,outer,p.edge);
  const reverse:number[]=[];
  for(let k=0;k<tri.length;k+=3)reverse.push(tri[k],tri[k+2],tri[k+1]);
  const under=[...points];
  for(let k=1;k<under.length;k+=3)under[k]-=.011;
  mesh(panel,surface(under,uv,reverse),p.trim);
}
export class Stratofortress {
  readonly root=new T.Group();
  readonly parts=makeParts(this.root);
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  readonly paint=new StratofortressFinish();
  readonly actions:Animate[]=[];
  constructor(){
    this.root.name="B-52H";
    if(spec.engine_count!==8)throw Error("Regenerate the eight individual engine stations");
    this.parts[13].name="forward left truck";
    this.parts[14].name="aft left truck";
    this.parts[15].name="aft right truck";
    for(const name of ["forward right truck","port outrigger","starboard outrigger"]){
      this.parts[Math.max(35,this.parts.length)]=group(this.root,name);
    }
    const p=this.paint;
    const [mid,nose,aft]=this.parts;
    const forward=body(nose,p,hull[0][0],noseBreak);
    upperWindows(forward,nose,p);
    const centre=body(mid,p,noseBreak,tailBreak);
    body(aft,p,tailBreak,hull.at(-1)![0]);
    disc(nose,p.trim,[0,-.3,hull[0][0]],.029,20).rotation.y=Math.PI;
    const closure=disc(aft,p.edge,[0,.926,hull.at(-1)![0]],.234,48);closure.scale.y=1.019;
    for(const [part,z] of [[nose,-18.347],[mid,-4.316],[mid,3.218],[aft,26.759]] as const)hoop(part,p.edge,station(hull,z),.006,-Math.PI,Math.PI,66);
    for(const s of [-1,1]){
      const chin=group(nose,"chin fairing",[s*.464,-.834,-18.923]);
      bulb(chin,p.edge,[0,0,0],[.228,.312,.488],18);
      const low=group(nose,"forward blister",[s*.632,-1.177,-17.457]);
      bulb(low,p.stain,[0,.115,0],[.236,.342,.731],24);
      bulb(low,p.dark,[.004,-.026,-.413],[.176,.181,.202],18);
      bulb(nose,p.bare,[s*1.094,.05,-18.12],[.139,.177,.768],18);
      rod(nose,p.rim,[s*1.103,-.098,-17.87],[s*1.189,-.108,-18.737],.016,.009,12);
      const aftBox=group(aft,"aft blister",[s*.948,.742,19.055]);
      bulb(aftBox,p.bare,[0,0,0],[.196,.362,.827],18);
      for(const z of [11.02,14.24,22.03]){
        const q=sectionPoint(station(hull,z),s*1.53);
        bulb(aft,p.rim,q,[.042,.044,.081],10);
      }
    }
    for(const z of [-15.631,-13.541,-9.497,-2.411,3.891,12.489,14.18]){
      const q=station(hull,z);
      box(z<noseBreak?nose:z<tailBreak?mid:aft,p.stain,[0,q[3]+.051,z],[.041,.175,.297],.018).rotation.x=.713;
    }
    const beacon=group(mid,"beacon",[0,2.118,-5.491]);
    bulb(beacon,p.beacon,[0,0,0],[.086,.096,.106],14).userData.live=true;
    crewDeck(nose,p);
    const outer=this.surfaces();
    engines(this.parts,p);
    fitRudder(this.parts[11],p,shape,this.actions,finUV);
    const span=shape.tailplane.at(-1)![0];
    fitElevators(this.parts,p,shape,this.actions,span,
      (span-shape.tailPin[0])*Math.hypot(1,shape.tailSlope,shape.elevatorSweep),.129);
    stratofortressUndercarriage(this.parts,centre,hull,outer,wing,p,this.actions);
    this.internal();
    batch(this.root);
  }
  pose(s:JetPose){for(const fn of this.actions)fn(s);}
  private surfaces(){
    const p=this.paint,outer:T.Mesh[]=[];
    for(const [i,s] of [-1,1].entries()){
      const inner=this.parts[3+i],tip=this.parts[5+i],coat=p.wing[i];
      const h=plan.hinge;
      const cap=[...wing[0]] as Rib;cap[0]=.491;
      foil(inner,coat,[cap,wing[0]],s,{uvScale:end,chordUV:true});
      blendNormals(foil(inner,coat,piece(wing[0][0],divide),s,{front:0,rear:h-.0015,uvScale:end,chordUV:true}),s,[divide]);
      // A short, reinforced structural sleeve surrounds the outrigger.
      // Its roof and both side walls must follow the same local trunnion
      // as the wheel and door under wing load.
      const [centre,bearingZ,halfWidth]=plan.reinforced_bay;
      const x0=centre-halfWidth,x1=centre+halfWidth;
      blendNormals(foil(tip,coat,piece(divide,x0),s,{uvScale:end,chordUV:true}),s,[divide,x0]);
      blendNormals(foil(tip,coat,piece(x1,end),s,{uvScale:end,chordUV:true}),s,[x1]);
      const sleeve=group(tip,"outrigger collar");
      sleeve.userData.followsWing=true;sleeve.userData.side=s;
      sleeve.userData.motion={wing_pin:[s*centre,.434,bearingZ]};
      const skin=foil(sleeve,coat,piece(x0,x1),s,{uvScale:end,chordUV:true});
      blendNormals(skin,s,[x0,x1]);
      outer.push(skin);
      for(const [a,b,move] of [[wing[0][0],plan.flap_start_m-.012,false],[plan.flap_start_m,8.461,true],
        [8.49,9.129,false],[9.159,divide-.018,true]] as const){
        const flap=move?group(inner,"flap"):inner;
        if(move){flap.userData.hinge=h;flap.userData.side=s;}
        foil(flap,coat,piece(a,b),s,{front:h+.0015,uvScale:end,chordUV:true});
      }
      const ribs=piece(wing[0][0],divide).map(q=>[q[0],q[1],q[2],q[3],q[4]*.84] as Rib);
      foil(inner,p.trim,ribs,s,{front:h-.0015,rear:h+.0015,uvScale:end,chordUV:true});
      for(const [a,b] of plan.spoiler.panels){
        spoiler(a<divide?inner:tip,p,s,a,b,true);
      }
      for(const x of [2.717,6.03,8.04,10.77,13.152,15.376]){
        const rib=ribAt(x),z=lerp(rib[1],rib[2],h);
        const y=wingBottomY(wing,x,z)??rib[3]-.14;
        const guide=group(inner,"flap track",[s*x,y-.071,z-.446]);guide.userData.followsWing=true;
        loft(guide,p.edge,[[-.526,.031,-.049,.05],[-.246,.062,-.081,.091],[.345,.092,-.086,.074]],15);
      }
      const x=24.582,r=ribAt(x);
      const tank=group(tip,"fixed wing tank",[s*x,r[3]-.391,lerp(r[1],r[2],.406)]);
      tank.userData.followsWing=true;tank.userData.side=s;
      loft(tank,p.bare,smoothLoft([[-3.489,.009,-.006,.012],[-3.356,.182,-.184,.186],
        [-2.766,.412,-.414,.417],[-2.023,.475,-.473,.482],[.78,.469,-.468,.473],
        [2.034,.374,-.369,.374],[3.488,.073,-.077,.082],[3.711,.017,-.016,.019]],4),36);
      for(const z of [-1.839,-.238,.659])hoop(tank,p.stain,[z,.47,-.475,.476],.009,-Math.PI,Math.PI,26);
      const light=group(tip,"lamp",[s*28.193,.194,12.583]);
      light.userData.side=s;light.userData.followsWing=true;
      bulb(light,s<0?p.port:p.starboard,[0,0,0],[.042,.043,.116],12).userData.live=true;
    }
    return outer;
  }
  private internal(){
    const p=this.paint;
    const inside=(id:number)=>{const frame=group(this.parts[id],"internal frames");frame.userData.internals=true;return frame;};
    for(const [id,lo,hi] of [[1,-19.44,-18.11],[1,-12.82,noseBreak],[0,noseBreak,tailBreak],[2,tailBreak,26.711]]){
      const frame=inside(id),count=Math.ceil((hi-lo)/.673);
      for(let j=0;j<=count;j++){
        const z=lerp(lo,hi,j/count),r=station(hull,z);
        const q:Station=[z,r[1]-.083,r[2]+.099,r[3]-.099,r[4]??0,r[5]??1];
        const gap=id===0&&((z>-11.408&&z< -6.691)||(z>5.891&&z<10.635))?1.578:Math.PI;
        hoop(frame,p.wall,q,.023,-gap,gap,32);
      }
      for(let j=-3;j<=3;j++){
        const angle=j*.448;
        line(frame,j%2?p.rim:p.steel,Array.from({length:count+1},(_,k)=>{
          const z=lerp(lo,hi,k/count),r=station(hull,z);
          return sectionPoint([z,r[1]-.128,r[2]+.153,r[3]-.142,r[4]??0,r[5]??1],angle);
        }),.014,6,2);
      }
    }
    for(const [i,s]of[-1,1].entries())for(const [id,a,b]of[[3+i,1.572,divide],[5+i,divide,28.16]]){
      const frame=inside(id),ribs=piece(a,b);
      const point=(r:Rib,t:number):V=>[s*r[0],r[3],lerp(r[1],r[2],t)];
      for(let k=1;k<ribs.length;k++){
        for(const t of [.214,.473,.683]){
          if(ribs[k-1][0]<23.5&&ribs[k][0]>21.768)continue;
          rod(frame,p.steel,point(ribs[k-1],t),point(ribs[k],t),.038,.034,12);
        }
      }
      const count=Math.floor((b-a)/.549);
      for(let j=1;j<count;j++){
        const r=ribAt(lerp(a,b,j/count));
        if(Math.abs(r[0]-shape.outriggerX)<.796)continue;
        rod(frame,p.rim,point(r,.153),point(r,.677),.024,.021,10);
      }
    }
    const fin=inside(11);
    for(let j=1;j<shape.fin.length-1;j++){
      const [h,a,b]=shape.fin[j];
      rod(fin,p.steel,[0,h,lerp(a,b,.205)],[0,h,lerp(a,b,.768)],.034,.028,12);
    }
  }
}
