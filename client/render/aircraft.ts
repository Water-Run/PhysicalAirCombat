// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {batch,box,bulb,foil,group,hoop,lerp,line,loft,quad,rod,sectionPoint,station,
        type Station,type Rib,type V} from "./geometry";
import {Paints, type AircraftId,type Livery} from "./livery";
import {ejectionSeat,jetPipe,landingGear,parked,stores,type Animate,type JetPose} from "./mechanics";
import profiles from "../../data/aircraft.json";

// Right / up / aft, in metres from the reference CG. Hand-authored sections
// derived from overall dimensions and three-view proportions, not game meshes.
const f5:Station[]=[
  [-8.57,.005,-.172,-.16],[-8.18,.061,-.213,-.095],[-7.41,.188,-.333,.062],
  [-6.83,.282,-.399,.175],[-6.19,.362,-.468,.298],[-5.61,.438,-.498,.412],
  [-4.86,.493,-.512,.505],[-4.15,.515,-.515,.568],[-3.35,.514,-.519,.614],
  [-2.67,.513,-.49,.657],[-2.19,.509,-.487,.677],[-1.77,.502,-.462,.685],
  [-1.09,.489,-.455,.671],[0,.496,-.464,.622],[.65,.576,-.495,.558],
  [1.31,.702,-.495,.502,0,.92],[1.95,.764,-.474,.474,0,.84],[2.88,.754,-.439,.414,0,.784],
  [3.79,.735,-.407,.389,0,.73],[4.55,.714,-.387,.339,0,.72],[5.26,.681,-.363,.295,0,.684],
  [5.48,.654,-.346,.272,0,.68],[5.49,.004,-.042,-.029],
];
const mig29:Station[]=[
  [-9.92,.005,-.157,-.146],[-9.33,.092,-.24,-.016],[-8.79,.239,-.35,.177],
  [-8.18,.394,-.459,.348],[-7.48,.51,-.544,.511],[-6.78,.579,-.554,.626],
  [-6.32,.609,-.573,.671],[-5.58,.648,-.579,.713],[-4.75,.657,-.592,.751],
  [-3.82,.67,-.61,.802],[-3.11,.702,-.627,.866],[-2.51,.76,-.644,.948],
  [-1.75,.812,-.607,.955],[-1.06,.911,-.561,.935],[0,1.001,-.473,.836],
  [.85,1.103,-.424,.786],[1.76,1.063,-.407,.691],[2.45,.985,-.375,.624],
  [3.12,.91,-.324,.54],[4.05,.821,-.256,.416],[4.83,.731,-.201,.312],
  [5.48,.631,-.147,.229],[5.97,.57,-.087,.16],[6.17,.527,-.024,.139],
  [6.245,.029,.046,.063],
];

export const enum Part {
  Center, Nose, Tail, RootL, RootR, WingL, WingR, MotorL, MotorR, StabL, StabR,
  FinL, FinR, NoseGear, GearL, GearR, Count,
}
const groupNames=["keel","forward","tailcone","left root","right root","left wing","right wing",
  "left engine","right engine","left stabilator","right stabilator","port fin","starboard fin",
  "nose strut","left strut","right strut"];

function coaming(p:T.Group,paint:Paints,rows:Station[],mig:boolean) {
  const glass:Station[]=mig ? [
    [-6.47,.214,.647,.725],[-6.25,.357,.612,.814],[-5.91,.421,.594,.981],
    [-5.45,.488,.598,1.205],[-5.04,.506,.616,1.337],[-4.83,.507,.641,1.392],
    [-4.42,.515,.641,1.438],[-4.01,.503,.635,1.45],[-3.61,.466,.655,1.39],
    [-3.21,.421,.691,1.26],[-2.92,.389,.735,1.114],[-2.64,.312,.786,.982]
  ] : [
    [-5.85,.207,.329,.401],[-5.64,.331,.31,.523],[-5.31,.388,.302,.697],
    [-4.96,.419,.318,.86],[-4.49,.435,.349,1.015],[-4.12,.444,.36,1.098],
    [-3.75,.455,.374,1.145],[-3.38,.448,.39,1.14],[-3.08,.423,.406,1.104],
    [-2.78,.407,.435,1.02],[-2.55,.389,.453,.877],[-2.32,.336,.508,.673]
  ];
  const sole=(i:number):Station=>{
    const row=glass[i];
    return [row[0],row[1],row[2]*2-row[3],row[3]];
  };
  const sections=glass.map((_,i)=>sole(i));
  const angle=1.44;
  // Fixed windshield and a separate clamshell with a real back hinge.
  const pivot:V=[0,glass[11][2],glass[11][0]];
  const canopy=group(p,"canopy hinge",pivot);
  const assembly=group(canopy,"transparency",[0,-pivot[1],-pivot[2]]);
  const arc:[number,number]=[-angle,angle];
  loft(p,paint.glass,sections.slice(0,6),32,arc);
  loft(assembly,paint.glass,sections.slice(5),32,arc);
  for(const i of [0,5,10,11]){
    const target=i>5?assembly:p;
    hoop(target,paint.frame,sections[i],i===5?.044:.031,...arc);
  }
  for(const side of [-1,1]) {
    for(const [obj,start,end] of [[p,0,6],[assembly,5,12]] as const) {
      line(obj,paint.plain,sections.slice(start,end).map(row=>sectionPoint(row,angle*side)),.037);
      line(obj,paint.black,sections.slice(start,end).map(row=>sectionPoint(row,(angle-.074)*side)),.012);
    }
    if(!mig) line(p,paint.frame,sections.slice(0,6).map(row=>sectionPoint(row,.66*side)),.022);
    const x=side*(mig?.531:.461);
    box(p,paint.frame,[x,mig?.626:.397,mig?-3.94:-3.36],[.076,.092,mig?2.15:1.93],.022);
    box(p,paint.black,[x+side*.044,mig?.566:.342,mig?-4.14:-3.72],[.032,.028,.235],.011);
  }
  // Raised dorsal fairing aft of the glazing.
  const spine:Station[]=mig?[
    [-3.12,.451,.58,1.265],[-2.71,.477,.626,1.098],[-2.37,.467,.587,1.005],
    [-1.31,.443,.684,.99],[.3,.395,.69,.872],[1.54,.29,.477,.731],[3.08,.115,.42,.534],
  ] : [
    [-2.69,.371,.448,.966],[-2.4,.353,.473,.79],[-2.06,.334,.461,.727],
    [-1.34,.304,.452,.71],[.33,.237,.394,.661],[1.72,.159,.352,.512],[3.08,.11,.324,.426],
  ];
  loft(p,paint.plain,spine,24);
  // Anti-glare panel in front of the windshield.
  const noseStart=mig?-7.47:-6.85;
  const strip=rows.filter(r=>r[0]>=noseStart && r[0]<glass[2][0]).map(r=>
    [r[0],r[1]+.007,r[2],r[3]+.009] as Station);
  strip.push(station(rows,glass[2][0]));
  if(strip.length>1) loft(p,paint.black,strip,16,[-.61,.61]);
  if(mig){
    bulb(p,paint.frame,[.316,.701,-6.033],[.228,.194,.331]);
    bulb(p,paint.darkMetal,[.31,.79,-6.141],[.168,.159,.194]);
    bulb(p,paint.glass,[.31,.799,-6.201],[.165,.156,.159]);
  }
  return (s:JetPose)=>{canopy.rotation.x=-s.canopy*.64;};
}

function fuselage(parts:T.Group[],paint:Paints,mig:boolean,eye:V,anim:Animate[]) {
  const [base,nose,tail]=parts;
  const rows=mig?mig29:f5;
  const first=5,split=mig?8:7, aft=mig?18:16;
  const uv:[number,number]=[rows[0][0],rows[rows.length-1][0]];
  const radome=mig?4:3;
  loft(nose,paint.radome,rows.slice(0,radome+1),52);
  loft(nose,paint.body,rows.slice(radome,split+1),52,undefined,undefined,uv);
  loft(base,paint.body,rows.slice(split,aft+1),52,undefined,undefined,uv);
  loft(tail,paint.body,rows.slice(aft),52,undefined,undefined,uv);
  hoop(nose,paint.black,rows[radome],.015);
  hoop(nose,paint.steel,rows[first],.005);
  hoop(base,paint.frame,rows[split],.007);
  const tubeEnd=mig?-10.72:-9.065;
  rod(nose,paint.steel,[0,-.157,rows[0][0]+.09],[0,-.157,tubeEnd],.026,.009);
  rod(nose,paint.chrome,[0,-.157,tubeEnd],[0,-.157,tubeEnd-.23],.008,.004);
  for (const side of [-1,1]) {
    const port=mig?-6.56:-5.97;
    const s=station(rows,port);
    bulb(nose,paint.darkMetal,[s[1]*side,s[3]*.23,port],[.029,.057,.12]);
    rod(nose,paint.steel,[side*s[1],-.15,port-.239],[side*(s[1]+.088),-.171,port-.49],.019,.01);
    if(!mig) {
      rod(nose,paint.black,[side*.215,.205,-6.332],[side*.26,.272,-5.625],.043,.067);
      rod(nose,paint.steel,[side*.252,.242,-6.314],[side*.222,.254,-6.528],.026,.02);
    }
  }
  anim.push(coaming(base,paint,rows,mig));
  // A dark recess masks the lower sill while still exposing the cockpit tub.
  const tub=group(base,"cockpit tub");
  box(tub,paint.cavity,[0,eye[1]-.35,eye[2]],[mig?.86:.743,.078,1.342],.034);
  box(tub,paint.black,[0,eye[1]-.277,eye[2]-.729],[.714,.167,.421],.074);
  box(tub,paint.darkMetal,[0,eye[1]-.096,eye[2]-.758],[.227,.198,.139],.024);
  box(tub,paint.glass,[0,eye[1]+.003,eye[2]-.762],[.238,.157,.009]).rotation.x=-.3;
  ejectionSeat(base,paint,eye,mig,true);
  const tip=mig?6.14:5.39;
  box(tail,paint.darkMetal,[0,mig?.028:-.103,tip],[.191,.127,.32],.04);
  if(!mig){
    for(const s of [-1,1]){
      quad(tail,paint.plain,[[s*.185,-.322,3.146],[s*.205,-.347,4.79],
                             [s*.258,-.588,4.683],[s*.239,-.61,4.46]]);
    }
  }
  rod(base,paint.steel,[0,-.492,-1.425],[0,-.823,-1.324],.024,.008);
  quad(base,paint.frame,[[0,-.35,-.12],[0,-.37,.35],[0,-.82,.261],[0,-.836,.13]]);
  const z=mig?-.163:.472;
  box(base,paint.frame,[0,mig?.89:.62,z],[.147,.063,.562],.022);
  quad(base,paint.plain,[[0,mig?.9:.636,z-.21],[0,mig?.93:.627,z+.22],
                       [0,mig?1.208:.935,z+.19],[0,mig?1.25:.951,z+.05]]);
}

function engines(parts:T.Group[],p:Paints,mig:boolean,side:number,i:number,animate:Animate[]) {
  const parent=parts[Part.MotorL+i];
  const rows:Station[]=mig ? [
    [-2.835,.48,-.853,.101,1.021*side,.367],[-2.612,.517,-.895,.14,1.041*side,.418],
    [-2.087,.537,-.923,.212,1.052*side,.45],[-1.33,.583,-.952,.27,1.123*side,.56],
    [.1,.61,-.955,.329,1.177*side,.73],[1.377,.644,-.929,.398,1.173*side,.838],
    [2.772,.661,-.865,.461,1.178*side,.962],[4.17,.621,-.821,.441,1.175*side,1],
    [5.32,.568,-.772,.367,1.175*side],[5.69,.536,-.754,.318,1.175*side]
  ]:[
    [-2.844,.238,-.361,.264,side*.746,.633],[-2.616,.257,-.399,.288,side*.748,.737],
    [-2.234,.281,-.421,.319,side*.726,.856],[-1.556,.291,-.448,.351,side*.683,.896],
    [-.95,.271,-.439,.398,side*.643],[.12,.243,-.466,.388,side*.585],
    [1.067,.228,-.447,.341,side*.574],[2.556,.331,-.422,.284,side*.462],
    [3.84,.371,-.399,.343,side*.366],[4.985,.346,-.378,.31,side*.343],
    [5.476,.314,-.341,.276,side*.343],
  ];
  loft(parent,p.intake,rows,36);
  const front=rows[0];
  const cx=front[4]!, cy=(front[2]+front[3])/2;
  const at=(z:number,k:number):Station=>[z,front[1]*k,lerp(cy,front[2],k),lerp(cy,front[3],k),cx,front[5]];
  loft(parent,p.darkMetal,[front,at(front[0]+.052,.93),at(front[0]+.491,.851)],36);
  loft(parent,p.cavity,[at(front[0]+.101,.931),at(front[0]+.148,.001)],36);
  hoop(parent,p.plain,front,.016,-Math.PI,Math.PI,36);
  if(mig) {
    for(const dz of [0,.18]) rod(parent,p.frame,[.6*side,.002,front[0]+.146+dz],[1.43*side,.002,front[0]+.146+dz],.012);
    // Flush topside auxiliary intake louvres.
    for (let j=0;j<5;++j) {
      const zz=-2.45+.247*j;
      const yy=.33+.015*j;
      box(parent,p.cavity,[1.095*side,yy,zz],[.634,.035,.194],.008);
      box(parent,p.darkMetal,[1.095*side,yy+.014,zz-.013],[.632,.026,.158],.009).rotation.x=-.174;
    }
    hoop(parent,p.darkMetal,rows[7],.012);
    hoop(parent,p.steel,rows[8],.014);
  } else {
    box(parent,p.plain,[.522*side,-.044,-2.73],[.024,.588,.317],.011);
    for(let j=0;j<4;++j) {
      const zz=1.86+j*.151;
      box(parent,p.frame,[.768*side,.029,zz],[.036,.229,.114],.01);
    }
  }
  const last=rows[rows.length-1];
  animate.push(jetPipe(parent,p,mig,side,[last[4]!,mig?-.217:-.033,last[0]-.059]));
}

function liftingSurfaces(parts:T.Group[],p:Paints,mig:boolean,side:number,i:number,anim:Animate[]) {
  const root=parts[Part.RootL+i], wing=parts[Part.WingL+i], stab=parts[Part.StabL+i];
  const mat=p.wings[i], span=mig?5.68:4.065;
  const fillet:Rib[]=mig?[
    [.386,-5.206,2.35,.162,.671],[.744,-4.335,2.574,.154,.527],
    [1.14,-3.183,2.583,.147,.356],[1.638,-2.217,2.56,.123,.231],
    [2.18,-1.733,2.302,.072,.176],
  ]:[
    [.406,-2.861,2.036,-.085,.175],[.949,-1.732,2.091,-.117,.172],
    [1.431,-1.161,2.02,-.133,.147],[1.698,-.333,1.98,-.14,.119],
  ];
  foil(root,mat,fillet,side,{uvScale:span});
  const shape:Rib[]=mig?[
    [1.45,-2.473,2.55,.108,.275],[2.38,-1.59,2.327,.046,.222],
    [3.21,-.802,2.211,-.01,.181],[4.29,.22,2.03,-.088,.122],
    [5.68,1.479,1.916,-.192,.051],
  ]:[
    [.713,-.955,2.132,-.14,.166],[1.52,-.445,2.061,-.14,.142],
    [2.339,.059,1.987,-.14,.113],[3.064,.511,1.919,-.14,.081],
    [4.065,1.128,1.836,-.14,.05]
  ];
  const split=mig?3:2;
  const inner=shape.slice(0,split+1), outer=shape.slice(split);
  const end=mig?.734:.709;
  for(const [g,ribs,character] of [[root,inner,"flap"],[wing,outer,"aileron"]] as const) {
    const begin=ribs[0], last=ribs[ribs.length-1];
    foil(g,mat,ribs,side,{front:.116,rear:end,uvScale:span});
    const anchor:V=[0,begin[3],lerp(begin[1],begin[2],end)];
    const hinge=group(g,character,anchor);
    foil(hinge,mat,ribs,side,{front:end+.004,pivot:anchor,uvScale:span});
    const axis=new T.Vector3(last[0]-begin[0],side*(last[3]-begin[3]),side*(lerp(last[1],last[2],end)-anchor[2])).normalize();
    const front:V=[0,begin[3],lerp(begin[1],begin[2],.115)];
    const slat=group(g,"leading edge",front);
    foil(slat,mat,ribs,side,{rear:.113,pivot:front,uvScale:span});
    const slatAxis=new T.Vector3(last[0]-begin[0],side*(last[3]-begin[3]),side*(lerp(last[1],last[2],.115)-front[2])).normalize();
    anim.push(s=>{
      hinge.quaternion.setFromAxisAngle(axis,character==="aileron" ? -side*.391*s.roll : s.flap*(mig?.436:.698));
      slat.quaternion.setFromAxisAngle(slatAxis,-.246*s.flap);
    });
  }
  for(const rib of shape.slice(1,-1)) {
    const z=lerp(rib[1],rib[2],end);
    const holder=rib[0]<shape[split][0]?root:wing;
    bulb(holder,p.belly,[side*rib[0],rib[3]-.035,z],[.05,.042,.211],10);
  }
  const tip=shape[shape.length-1];
  box(wing,p.stripe,[side*tip[0],tip[3],(tip[1]+tip[2])*.5],[.074,.068,tip[2]-tip[1]+.04],.026);
  const lamp=bulb(wing,side<0?p.port:p.starboard,[side*(tip[0]+.025),tip[3]+.021,tip[1]+.074],[.053,.039,.094],12);
  lamp.userData.live=true;
  anim.push(s=>{lamp.visible=s.lamps;});
  const horizontal:Rib[]=mig?[
    [1.36,3.119,6.404,.131,.158],[1.982,3.714,6.764,.106,.135],
    [3.294,5.676,7.189,-.116,.079],[3.78,6.466,7.4,-.212,.046],
  ]:[
    [.524,3.383,5.237,.071,.115],[.98,3.732,5.21,.041,.084],
    [2.15,4.638,5.146,-.042,.027],
  ];
  const pivot:V=[0,horizontal[0][3],mig?5.073:4.388];
  const movable=group(stab,"stabilator",pivot);
  foil(movable,p.tail,horizontal,side,{pivot,uvScale:horizontal.at(-1)![0]});
  anim.push(s=>{movable.rotation.x= -.406*s.pitch-(mig?.084:0)*side*s.roll;});
  if(mig){
    foil(stab,p.tail,[[1.421,1.882,5.713,.152,.18],[1.973,1.734,5.756,.143,.126],
                      [2.187,2.693,4.683,.121,.055]],side,{uvScale:2.2});
    rod(stab,p.plain,[side*1.864,.168,4.54],[side*1.864,.221,5.908],.184,.097);
  }
}

function verticalTail(parent:T.Group,p:Paints,mig:boolean,side:number,animate:Animate[]) {
  const ribs:Rib[]=mig?[
    [.187,1.86,5.766,1.712,.208],[.553,2.297,5.77,1.768,.173],
    [1.883,3.724,5.81,1.983,.123],[2.872,4.856,5.847,2.151,.066],
  ]:[
    [.239,1.886,5.531,0,.2],[.712,2.694,5.419,0,.153],
    [1.231,3.269,5.228,0,.129],[2.49,4.111,4.832,0,.076],
  ];
  const max=ribs.at(-1)![0], split=mig?.732:.752;
  const mat=p.fins[side>0 ? 1:0];
  foil(parent,mat,ribs,side,{vertical:true,uvScale:max,rear:split});
  const pivot:V=[side*ribs[0][3],0,lerp(ribs[0][1],ribs[0][2],split)];
  const rudder=group(parent,"rudder",pivot);
  foil(rudder,mat,ribs,side,{vertical:true,uvScale:max,front:split+.005,pivot});
  animate.push(s=>{rudder.rotation.y=.417*s.yaw;});
  const top=ribs[ribs.length-1];
  rod(parent,p.black,[top[3]*side,max-.009,top[1]],[top[3]*side,max-.009,top[2]],.044,.041);
  rod(parent,p.plain,[top[3]*side,max-.01,top[2]-.319],[top[3]*side,max-.01,top[2]+.277],.054,.022);
  const strobe=bulb(parent,p.light,[top[3]*side,max,top[2]+.28],[.034,.03,.049],10);
  strobe.userData.live=true;
  animate.push(s=>{strobe.visible=s.lamps && (s.time%1.25)<.095;});
}

export class Jet {
  readonly root=new T.Group();
  readonly parts:T.Group[];
  readonly eye:V;
  readonly paints:Paints;
  readonly animate:Animate[]=[];
  constructor(readonly id:AircraftId,style:Livery="strait"){
    const mig=id==="MiG-29A";
    const p=this.paints=new Paints(mig,style);
    this.root.name=id;
    const spec=profiles[id];
    this.eye=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
    const parts=this.parts=groupNames.map(k=>group(this.root,k));
    const anim=this.animate;
    fuselage(parts,p,mig,this.eye,anim);
    const [h,nose,main,track] = spec.contact_m;
    anim.push(landingGear(parts[Part.NoseGear],p,mig,0,[0,0,nose],h));
    for(const [i,side] of [-1,1].entries()){
      engines(parts,p,mig,side,i,anim);
      liftingSurfaces(parts,p,mig,side,i,anim);
      if(mig || i===0) verticalTail(parts[Part.FinL+i],p,mig,side,anim);
      anim.push(landingGear(parts[Part.GearL+i],p,mig,i+1,[side*track,0,main],h));
      const positions:V[]=mig ? [[side*2.865,-.41,.458],[side*4.242,-.434,1.016]]
        : [[side*1.646,-.535,.651],[side*4.201,-.142,1.062]];
      for(const [slot,pos] of positions.entries())
        anim.push(stores(parts[(slot ? Part.WingL:Part.RootL)+i],p,side,slot,pos,!mig&&slot===1));
      if(!mig) {
        const airbrake=group(parts[Part.Center],"airbrake",[side*.561,-.435,-1.244]);
        box(airbrake,p.belly,[0,0,.43],[.42,.032,.861],.015);
        for(let k=-1;k<=1;k++) box(airbrake,p.frame,[.117*k,.027,.426],[.022,.029,.736]);
        anim.push(s=>{airbrake.rotation.x=s.speedBrake*.91;});
      }
    }
    if(mig)for(const side of [-1,1]){
      const airbrake=group(parts[Part.Tail],"dorsal brake",[0,side*.19+.039,4.642]);
      box(airbrake,p.plain,[0,0,.715],[1.037,.052,1.459],.021);
      for(let k=-1;k<=1;k++) box(airbrake,p.darkMetal,[.328*k,-side*.037,.706],[.048,.046,1.276]);
      anim.push(s=>{airbrake.rotation.x=side*(.073-s.speedBrake*.935);});
    }
    batch(this.root);
    this.pose(parked());
  }
  pose(s:JetPose){for(const update of this.animate) update(s);}
}
