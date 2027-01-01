// SPDX-License-Identifier: GPL-3.0-or-later
// Original F-5A exterior built from the three orthographic projections of
// the NASA test aircraft, NTRS 19750004862, figure 1. Coordinates in metres
// from the project mass reference, right / up / aft. No Tiger II meshes.
import * as T from "three";
import {contourPanel,openWell,handed,noseWell,stationBottomY,wingBottomY,wheelRoof,wingBayRoof,wingBayWalls} from "./bays";
import {batch,box,bulb,disc,foil,clearEnds,group,hoop,lerp,line,loft,mesh,quad,rod,
  sectionPoint,station,surface,tau,verticalHinge,type Station,type Rib,type V} from "./geometry";
import {Paints} from "./livery";
import {equipment} from "./aircraft";
import {smoothLoft} from "./sections";
import {tailLip} from "./nozzle";
import {ejectionSeat,freedomBayEnd,jetPipe,landingGear,stores,ventralStrake,type Animate,type JetPose} from "./mechanics";
import {crownGlazing,crownProfile} from "./crown";
import {frameAround,seatAperture,seatTub} from "./flight_crew";
import fleet from "../../data/fleet.json";
import tail from "../../data/shells/F-5A.json";
import plans from "../../data/planforms.json";

const spec=fleet["F-5A"];
const plan=plans["F-5A"];
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","left J85","right J85","left tailplane","right tailplane","vertical tail",
  "reserve fin","nose strut","left strut","right strut"];

// The pointed early nose is noticeably slimmer than the later radar nose.
// The section behind the seat transitions into the raised central spine.
const fuselage:Station[]=[
  [-7.734,.008,-.213,-.192],[-7.545,.073,-.236,-.144],
  [-7.187,.177,-.285,-.065],[-6.676,.264,-.321,.033],
  [-6.014,.358,-.366,.138],[-5.482,.406,-.409,.224],
  [-5.091,.443,-.434,.279],[-4.668,.468,-.449,.362],
  [-4.185,.488,-.455,.454,0,.894],[-3.826,.501,-.463,.488,0,.793],
  [-3.368,.504,-.471,.519,0,.751],[-2.667,.511,-.47,.545,0,.754],
  [-2.229,.512,-.463,.558,0,.823],[-1.828,.51,-.458,.589,0,.923],
  [-1.54,.499,-.45,.665],[-1.22,.492,-.435,.638],[-.633,.476,-.417,.611],
  [.209,.452,-.393,.555],[1.015,.489,-.403,.482],[2.055,.556,-.428,.405],
  [2.684,.604,-.422,.362,0,.92],[3.331,.638,-.394,.322,0,.86],
  [4.206,.621,-.372,.276,0,.786],[4.997,.59,-.349,.223,0,.831],
  // The barrel stops inside the engine cases, ahead of the hot collars.
  // boatTail() carries on through the valley between the two pipes.
  [5.318,.566,-.324,.216,0,.78],[5.37,.5,-.322,.213,0,.84]
];
const limits:[number,number]=[fuselage[0][0],5.579];
// The closed tail of the barrel. Its sides are hollowed to follow the two
// round exhausts, whose axes are at x .311, y -.057, and it ends in a
// vertical edge. Fitted to the gap between the nozzles.
function boatTail(parent:T.Group,skin:T.Material,hot:T.Material){
  const rows:[Station,number][]=[[fuselage.at(-1)!,.2845],[[5.44,.47,-.317,.208,0,.84],.2845],
    [[5.5,.44,-.306,.186,0,.84],.2855],[[5.56,.4,-.289,.15,0,.86],.288],[[5.6,.34,-.268,.112,0,.9],.291],
    [[5.63,.3,-.24,.07,0,.9],1]];
  const steps=80,rings=rows.map(([row,round])=>Array.from({length:steps+1},(_,i):V=>{
    const [x,y,z]=sectionPoint(row,lerp(-Math.PI,Math.PI,i/steps));
    const reach=Math.max(0,.311-Math.sqrt(Math.max(0,round**2-(y+.057)**2)));
    return [Math.sign(x)*Math.min(Math.abs(x),reach),y,z];
  }));
  for(const [from,to,paint] of [[0,3,skin],[3,5,hot]] as [number,number,T.Material][]){
    const xyz:number[]=[],uv:number[]=[],tri:number[]=[];
    for(let k=from;k<=to;k++)for(let i=0;i<=steps;i++){
      xyz.push(...rings[k][i]);uv.push((rings[k][i][2]-limits[0])/(limits[1]-limits[0]),1-i/steps);
      if(k===from||!i)continue;
      const c=(k-from)*(steps+1)+i,b=c-steps-1;
      tri.push(b-1,c-1,c,b-1,c,b);
    }
    mesh(parent,surface(xyz,uv,tri),paint);
  }
}
const ribs=smoothLoft(fuselage,4);
const toStation=(z:number)=>station(ribs,z);
const ductStations=(side:number):Station[]=>smoothLoft([
  [-2.218,.168,-.252,.175,side*.686,.786],[-2.112,.178,-.284,.182,side*.699,.727],
  [-1.965,.185,-.311,.192,side*.705,.649],[-1.74,.201,-.349,.218,side*.694,.611],
  [-1.268,.229,-.402,.264,side*.666,.663],[-.71,.253,-.424,.297,side*.631,.734],
  [-.184,.258,-.435,.321,side*.588,.842],[.511,.267,-.43,.338,side*.518,.912],
  [1.142,.264,-.431,.339,side*.454],[1.978,.275,-.428,.341,side*.422],
],4);
const ductL=ductStations(-1),ductR=ductStations(1);
function f5aSkinY(wx:number,wz:number):number{
  const ys:number[]=[];
  const fy=stationBottomY(ribs,wx,wz);if(fy!==null)ys.push(fy);
  const dy=stationBottomY(wx<0?ductL:ductR,wx,wz);if(dy!==null)ys.push(dy);
  const wy=wingBottomY(plan.ribs as Rib[],Math.abs(wx),wz);if(wy!==null)ys.push(wy);
  if(ys.length)return Math.min(...ys);
  return station(ribs,wz)[2];
}

export class Freedom {
  readonly root=new T.Group();
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly parts:T.Group[]=[];
  readonly paint=new Paints("F-5A");
  readonly animate:Animate[]=[];
  constructor(){
    this.root.name="F-5A";
    this.parts=names.map(n=>group(this.root,n));
    this.barrel();
    this.greenhouse();
    this.fin();
    const [height,nose,main,track]=spec.contact_m;
    this.animate.push(landingGear(this.parts[13],this.paint,false,0,[0,0,nose],height,f5aSkinY));
    for(const [i,side] of [-1,1].entries()){
      this.intake(side,i);
      this.surfaces(side,i);
      this.animate.push(landingGear(this.parts[14+i],this.paint,false,1+i,[side*track,0,main],height,f5aSkinY));
    }
    equipment(this.parts,this.paint,"F-5A");
    batch(this.root);
  }
  pose(s:JetPose){for(const f of this.animate)f(s);}
  barrel(){
    const [center,forward,aft]=this.parts,p=this.paint;
    const arc:[number,number]=[-Math.PI,Math.PI];
    loft(forward,p.darkMetal,ribs.slice(0,5),52,arc,[0,0,0],limits);
    const fore=loft(forward,p.body,ribs.slice(4,33),52,arc,[0,0,0],limits);
    const waist=loft(center,p.body,ribs.slice(32,81),52,arc,[0,0,0],limits);
    for(const skin of [fore,waist])openWell(skin,[[-.22,-.771,-5.41],[.22,.139,-3.52]],true);
    seatAperture([fore,waist],this.eye);
    noseWell(this.parts[13],p,false,[[-.22,-.46,-5.41],[.22,.139,-3.52]],-.326,0.,f5aSkinY);
    for(const side of [-1,1])openWell(waist,handed(side,[.269,-.82,.214],[1.803,-.172,freedomBayEnd]),true);
    loft(aft,p.body,ribs.slice(80),52,arc,[0,0,0],limits);
    rod(forward,p.chrome,[0,-.202,spec.nose_m],[0,-.202,-7.73],.009,.027,16);
    rod(forward,p.black,[0,-.202,-7.812],[0,-.202,-7.671],.026,.036,18);
    // Skin butt joints are engraved in the material. The load-bearing
    // ring frames stay inside the shell and remain visible in cutaway.
    // Anti-glare insert conforms to the taper. No coplanar offset panels.
    const shield=ribs.filter(r=>r[0]>=-6.676&&r[0]<=-3.66)
      .map(r=>[r[0],r[1]+.003,r[2],r[3]+.004,0,r[5]] as Station);
    loft(forward,p.black,shield,22,[-.698,.698]);
    for(const side of [-1,1]){
      const origin=sectionPoint(toStation(-5.816),side*.874);
      const lip=group(forward,"nose fairing",origin);
      bulb(lip,p.steel,[0,0,.032],[.067,.057,.241],14).rotation.x=-.161;
      rod(lip,p.frame,[0,-.018,-.148],[0,.003,.018],.041,.047,18);
      disc(lip,p.cavity,[0,-.018,-.15],.037).rotation.y=Math.PI;
      const vent=sectionPoint(toStation(-5.628),side*1.764);
      for(let j=0;j<6;++j)
        box(forward,p.frame,[vent[0]+side*(.006+.002*j),vent[1],vent[2]+j*.034],[.006,.065,.011],.003).rotation.x=.233;
      // Contoured belly airbrakes conformed flush to the lower fuselage skin.
      const bx=side*.30,bz=-.716,by=f5aSkinY(bx,bz);
      const brake=group(center,"airbrake",[bx,by,bz]);
      contourPanel(brake,p.belly,p.strut,[bx,by,bz],side*.18,side*.42,bz,bz+.62,f5aSkinY,.020,6,6);
      rod(brake,p.darkMetal,[-.11,.008,0],[.11,.008,0],.014);
      box(aft,p.frame,[side*.55,-.074,5.231],[.036,.124,.472],.012);
      for(let k=0;k<9;++k)box(aft,p.darkMetal,[side*(.648-k*.001),-.034,3.17+k*.066],[.009,.176,.021],.003);
      ventralStrake(aft,p.plain,[side*.39,-.333,3.364],[side*.39,-.309,4.721],
                    [side*.46,-.583,4.75],[side*.46,-.59,4.366]);
    }
    // Raised cable spine follows the canopy fairing down to the fin.
    loft(center,p.body,smoothLoft([
      [-2.191,.254,.292,.742,0,.707],[-1.899,.346,.254,.843,0,.822],[-1.83,.382,.239,.964,0,.814],
      [-1.466,.398,.178,.976,0,.853],[-1.19,.372,.147,.942],
      [-.64,.33,.186,.874],[.295,.293,.243,.753],[1.339,.221,.223,.652],
      [2.116,.177,.198,.591],[2.702,.143,.214,.582],[3.347,.064,.296,.544]
    ],5),28,undefined,undefined,limits);
    // The lower centre barrel ends in a narrow, closed boat-tail
    // between the two exhaust sockets. Leave each gas path open.
    boatTail(aft,p.body,p.darkMetal);
    rod(aft,p.steel,[0,.146,5.221],[0,.162,5.616],.098,.079,24);
    disc(aft,p.darkMetal,[0,.163,5.62],.067);
    box(center,p.darkMetal,[0,.955,-1.381],[.052,.056,.174],.009);
    quad(center,p.frame,[[-.003,.957,-1.457],[-.003,1.097,-1.31],[-.003,1.077,-1.274],[-.003,.937,-1.294]]);
    // Frames and stringers remain visible through a material tear.
    const structure=group(center,"airframe frames");
    structure.userData.internals=true;
    for(let n=8;n<21;++n){
      const [z,w,l,h]=fuselage[n],y=(l+h)*.5,r=(h-l)*.37;
      // The frames follow the upper edge of the tyre recess.
      const bay=z>.18&&z<1.29;
      const end=bay?1.72:Math.PI,row:Station=[z,w*.76,y-r,y+r];
      const open=frameAround(Array.from({length:21},(_,j)=>sectionPoint(row,(j/10-1)*end)),this.eye);
      if(open.length)line(structure,p.frame,open,.012,6,1);
    }
  }
  greenhouse(){
    const p=this.paint,f=this.parts[1];
    const section:Station[]=[
      [-4.209,.129,.409,.466],[-4.04,.264,.412,.532],[-3.868,.333,.43,.611],
      [-3.583,.383,.443,.736],[-3.271,.416,.466,.882],[-3.196,.419,.468,.916],
      [-2.948,.424,.479,1.003],[-2.643,.43,.49,1.044],[-2.248,.429,.501,1.04],
      [-2.009,.412,.517,1.01],[-1.821,.385,.542,.965]
    ];
    const glass:Station[]=smoothLoft(section.map(([z,w,b,h])=>[z,w,2*b-h,h,0,.867] as Station),5);
    const crown=crownProfile(section),hinge=crown.hinge;
    const pivot=group(f,"canopy hinge",hinge);
    const moving=group(pivot,"canopy frame",[0,-hinge[1],-hinge[2]]);
    crownGlazing(f,moving,crown,p.glass,p.plain,p.steel,-3.98);
    hoop(f,p.frame,glass[0],.019,-Math.PI*.5,Math.PI*.5);
    for(const side of [-1,1]){
      const points:number[]=[],uv:number[]=[],indices:number[]=[];
      for(const [i,row] of glass.entries()){
        const z=row[0],point=sectionPoint(row,side*Math.PI*.5);
        const leg=sectionPoint(toStation(z),side*1.41);
        const ledge:V[]=[point,[point[0]+.019*side,point[1]-.028,z],
          [leg[0]-.008*side,leg[1]+.137,z],leg];
        for(const [k,v] of ledge.entries()){
          points.push(...v);uv.push((z-limits[0])/(limits[1]-limits[0]),.5-side*(.09+.034*k));
          if(k&&i){const n=i*4+k;indices.push(n,n-4,n-5,n,n-5,n-1);}
        }
      }
      if(side<0)indices.reverse();
      mesh(f,surface(points,uv,indices),p.body);
      line(f,p.frame,glass.slice(0,25).map(g=>sectionPoint(g,side*.79)),.014);
      const rail=group(moving,"sill handle",[side*.372,.572,-2.712]);
      rod(rail,p.steel,[0,0,0],[0,.005,.167],.011);
      for(const k of [0,1]){
        rod(rail,p.frame,[0,k*.005,k*.167],[side*.066,-.021+k*.008,k*.167],.009,.012,12);
        box(rail,p.frame,[side*.064,-.021+k*.008,k*.167],[.013,.025,.032],.004);
      }
    }
    // Exterior-only cockpit insert, visible pilot and instrument shroud.
    const deck=group(f,"pilot tub",this.eye);
    seatTub(deck,-.313);
    bulb(deck,p.black,[0,-.271,-.632],[.284,.127,.269],16);
    box(deck,p.frame,[0,-.098,-.499],[.211,.039,.177],.012);
    box(deck,p.glass,[0,-.069,-.469],[.188,.116,.009]).rotation.x=-.284;
    // The fixed aft shelf fits below the curved pressure frame. The
    // high, rectangular plug used to catch the hoop as it first lifted.
    loft(deck,p.darkMetal,[[.423,.287,-.309,-.142,0,.42],
      [.504,.271,-.299,-.124,0,.47],[.681,.236,-.281,-.132,0,.53],
      [.778,.207,-.268,-.164,0,.62]],24);
    for(const side of [-1,1]){
      const x=.183*side;
      rod(deck,p.steel,[x,-.157,.429],[x,-.155,.697],.012,.012,12);
      line(deck,p.black,[[x*.68,-.143,.457],[x*.73,-.117,.496],[x*.77,-.109,.608],
        [x*.7,-.143,.715]],.008,8,3);
      box(deck,p.frame,[x,-.157,.657],[.094,.043,.078],.01);
    }
    ejectionSeat(f,p,this.eye,false,true);
  }
  intake(side:number,index:number){
    const p=this.paint;
    const unit=this.parts[7+index];
    const duct=group(unit,"duct");
    const sections:Station[]=[
      [-2.218,.168,-.252,.175,side*.686,.786],[-2.112,.178,-.284,.182,side*.699,.727],
      [-1.965,.185,-.311,.192,side*.705,.649],[-1.74,.201,-.349,.218,side*.694,.611],
      [-1.268,.229,-.402,.264,side*.666,.663],[-.71,.253,-.424,.297,side*.631,.734],
      [-.184,.258,-.435,.321,side*.588,.842],[.511,.267,-.43,.338,side*.518,.912],
      [1.142,.264,-.431,.339,side*.454],[1.978,.275,-.428,.341,side*.422],
      [2.689,.317,-.42,.325,side*.414],[3.242,.333,-.383,.308,side*.41],
      [4.147,.349,-.377,.276,side*.373],[4.83,.341,-.359,.247,side*.35],
      [5.247,.321,-.349,.236,side*.321],[5.414,.308,-.342,.231,side*.312]
    ];
    const start=sections[0];
    const lip:Station[]=[[start[0]+.028,.168,-.252,.174,side*.686,.786],
      [start[0]-.006,.159,-.243,.163,side*.686,.786],
      [start[0]+.002,.151,-.238,.155,side*.686,.786],
      [start[0]+.045,.149,-.239,.148,side*.686,.786]];
    const cladding=loft(duct,p.intake,smoothLoft(sections,4),40);
    openWell(cladding,handed(side,[.269,-.82,.214],[1.803,-.086,freedomBayEnd]));
    loft(duct,p.plain,lip,40);
    loft(duct,p.cavity,[lip[3],[-1.738,.142,-.231,.145,side*.681,.85],[-1.17,.13,-.211,.115,side*.656],
      [-1.066,.002,-.06,-.057,side*.6]],32);
    const fan=group(unit,"front fan",[side*.665,-.052,-1.41]);
    fan.userData.engine=index;
    const throat=disc(duct,p.cavity,[side*.665,-.052,-1.375],.163,48);
    throat.rotation.y=Math.PI;
    throat.scale.y=1.18;
    rod(fan,p.frame,[0,0,.016],[0,0,-.055],.056,.01,20);
    for(let k=0;k<18;k++){
      const a=tau*k/18;
      rod(fan,p.darkMetal,[.048*Math.cos(a),.048*Math.sin(a),.004],
        [.126*Math.cos(a+.18),.126*Math.sin(a+.18),0],.012,.006,6);
    }
    box(duct,p.plain,[side*.526,-.032,-2.036],[.021,.464,.434],.007).rotation.x=-.045;
    for(const y of [-.163,.103])rod(duct,p.darkMetal,[side*.472,y,-2.1],[side*.54,y,-2.1],.011);
    for(let k=0;k<6;++k){
      const z=1.493+k*.097;
      const point=sectionPoint(station(sections,z),side*.95);
      box(duct,p.darkMetal,point,[.019,.095,.027],.004).rotation.x=.323;
    }
    const end=sections.at(-1)!;
    hoop(duct,p.darkMetal,end,.005);
    tailLip(duct,p.darkMetal,end,p.id,[side*.311,-.057,5.50],40);
    hoop(duct,p.steel,sections.at(-2)!,.008);
    this.animate.push(jetPipe(unit,p,side,[side*.311,-.057,5.50]));
  }
  surfaces(side:number,i:number){
    const p=this.paint;
    const root=this.parts[3+i],tip=this.parts[5+i];
    const array=plan.ribs as Rib[],seam=plan.division;
    // Small early extension under the intake shoulder, ending exactly
    // at the inner exposed wing. On the original aircraft the main panels
    // have zero dihedral, with drooped, separately hinged stabilators.
    const extension:Rib[]=[[.46,-2.117,.363,-.187,.091],[.71,-1.844,.3,-.189,.093],
       [.869,-1.471,.286,-.191,.085],[1.123,-.978,.251,-.191,.055]];
    const shoulder=foil(root,p.wings[i],extension,side,{uvScale:4.05});
    // Trim the inboard web back to the duct wall, including the underside.
    openWell(shoulder,handed(side,[.22,-.39,-2.25],[.817,.15,-1.27]));
    const wing=[array.slice(0,seam+1),array.slice(seam)];
    for(const [j,rows] of wing.entries()){
      const carrier=j===0?root:tip;
      const mat=p.wings[i],hinge=plan.hinge;
      const begin=rows[0],last=rows.at(-1)!;
      const pivot=(f:number):V=>[side*begin[0],begin[3],lerp(begin[1],begin[2],f)];
      const panel=(label:string,a:number,b:number,f:number)=>{
        const at=pivot(f),g=group(carrier,label,at);
        g.userData.hinge=f;
        g.userData.axis=new T.Vector3(last[0]-begin[0],0.,side*(lerp(last[1],last[2],f)-at[2])).normalize().toArray();
        // Stop the movable slat at the nacelle. The structural planform
        // still carries the buried root, but no blade enters the inlet.
        const section=(!j&&label==="leading edge")?rows.slice(1):rows;
        foil(g,mat,clearEnds(section),side,{front:a,rear:b,pivot:at,uvScale:4.046});
      };
      const skin=foil(carrier,mat,rows,side,{front:.151,rear:hinge-.001,uvScale:4.046,
        underside:j?undefined:(_x,_z,y)=>y});
      if(!j){
        openWell(skin,handed(side,[.269,-.82,.214],[1.92,-.093,freedomBayEnd]),true);
        openWell(skin,handed(side,[.48,-.39,.29],[.491,-.132,1.16]));
        wheelRoof(skin,.748,.063,freedomBayEnd);
        wingBayRoof(root,skin,handed(side,[.269,-.82,.214],[1.92,-.093,freedomBayEnd]),p.strut);
        wingBayWalls(root,skin,handed(side,[.269,-.82,.214],[1.92,-.093,freedomBayEnd]),p.strut);
      }
      panel("leading edge",0,.149,.15);
      panel(j?"aileron":"flap",hinge+.001,1.,hinge);
      // Compression seals link the fixed box to each moving surface.
      // Keep them recessed, visible through the hinge line only.
      const sealed=rows.map(r=>[r[0],r[1],r[2],r[3],r[4]*.816] as Rib);
      for(const t of [.15,hinge])
        foil(carrier,p.frame,sealed,side,{front:t-.0016,rear:t+.0016,uvScale:4.046});
      const structure=group(carrier,"airframe frames");
      structure.userData.internals=true;
      for(let n=0;n<rows.length-1;n++){
        const a=rows[n],b=rows[n+1];
        const at=(r:Rib,t:number):V=>[side*r[0],r[3],lerp(r[1],r[2],t)];
        // Follow the thinning section, and stop inside the tip rib and ahead
        // of the wall that faces the flap.
        const reach=Math.min(1,(array.at(-1)![0]-.04-a[0])/(b[0]-a[0]));
        const outer=b.map((v,k)=>lerp(a[k],v,reach)) as Rib;
        for(const t of [.21,.64])
          rod(structure,p.steel,at(a,t),at(outer,t),Math.min(.014,.17*a[4]),Math.min(.011,.17*outer[4]),8);
        rod(structure,p.darkMetal,at(a,.17),at(a,hinge-.022),Math.min(.014,.17*a[4]),Math.min(.012,.17*a[4]),8);
      }
    }
    const end=array.at(-1)!;
    const cap=group(tip,"tip",[side*end[0],end[3],(end[1]+end[2])*.5]);
    cap.userData.followsWing=true;
    box(cap,p.belly,[0,0,0],[.052,.055,end[2]-end[1]+.017],.018);
    const lamp=bulb(cap,i?p.starboard:p.port,[.021*side,.028,-.39],[.041,.026,.067],12);
    lamp.userData.live=true;
    for(let k=0;k<3;k++){
      const where=spec.stations[k*2+i] as V;
      const section=array.find(r=>r[0]>=Math.abs(where[0]))??end;
      const height=section[3]-section[4]*.4-where[1];
      this.animate.push(stores(Math.abs(where[0])<=array[seam][0]?root:tip,p,side,k,where,k===1,height));
    }
    const pivot:V=[side*tail.tailPin[0],tail.tailPin[1],tail.tailPin[2]];
    rod(this.parts[9+i],p.plain,[side*.48,-.198,4.425],[side*.64,-.206,4.425],.075,.058,14);
    const plane=group(this.parts[9+i],"stabilator",pivot);
    plane.userData.axis=[1,side*tail.tailSlope,side*tail.tailSweep];
    const stabilator=tail.tailplane as Rib[];
    foil(plane,p.tail,stabilator,side,{pivot,uvScale:2.256});
    rod(plane,p.frame,[-.02,0,0],[.14,0,0],.038,.038,16);
    const marker=bulb(plane,p.plain,[side*.238,.031,.223],[.054,.039,.211],13);
    marker.rotation.y=.036*side;
  }
  fin(){
    const p=this.paint;
    const base=this.parts[11];
    const ribs=tail.fin as Rib[];
    const [fraction,bottom,topBearing]=tail.rudder;
    verticalHinge(base,p.fins[0],p.frame,ribs,1,fraction,bottom,topBearing);
    const top=group(base,"cap");
    rod(top,p.stripe,[0,2.527,4.098],[0,2.54,4.604],.034,.029,15);
    const lamp=bulb(base,p.light,[0,2.581,4.368],[.032,.036,.069],12);
    lamp.userData.live=true;
    for(const side of [-1,1]){
      box(base,p.plain,[.062*side,1.435,4.453],[.022,.062,.211],.011);
      line(base,p.steel,[[side*.038,1.434,4.316],[side*.069,1.437,4.435],[side*.07,1.437,4.542]],.008);
    }
    loft(base,p.intake,smoothLoft([[1.864,.035,.364,.602],[2.438,.11,.341,.619],
      [3.276,.113,.268,.453],[4.51,.087,.235,.39],[5.331,.071,.167,.264]]),24);
  }
}
