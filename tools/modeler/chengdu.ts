// SPDX-License-Identifier: GPL-3.0-or-later
// Original Chengdu J-7G exterior built from public three-view dimensions:
// length 14.885 m (incl. pitot), span 8.32 m, height 4.10 m, double-delta
// cranked-arrow wing (57/42 deg LE sweep), nose intake with moving shock cone,
// single-piece windscreen + rear-hinged bubble canopy, single WP-13F turbojet.
// All coordinates are metres relative to the project CG (right / up / aft).
import * as T from "three";
import {contourPanel,openWell,handed,noseWell,stationBottomY,wingBottomY} from "./bays";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,mesh,ring,rod,
  sectionPoint,station,surface,tau,verticalHinge,type Station,type Rib,type V} from "./geometry";
import {Paints} from "./livery";
import {smoothLoft} from "./sections";
import {ejectionSeat,jetPipe,type Animate,type JetPose} from "./mechanics";
import linkage from "../../data/gear/J-7G.json";
import fleet from "../../data/fleet.json";
import plans from "../../data/planforms.json";
import installations from "../../data/installations.json";

const spec=fleet["J-7G"];
const plan=plans["J-7G"];
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","WP-13F","reserve motor","left tailplane","right tailplane","vertical tail",
  "ventral reserve","nose strut","left strut","right strut"];

// Tubular Fishbed-derived fuselage with slim forward intake lip, widened
// spine behind the rear-hinged canopy, and waisted aft nozzle collar.
const fuselage:Station[]=[
  [-6.65,.475,-.44,.47,0,.97],[-6.35,.505,-.48,.51,0,.97],
  [-5.75,.555,-.53,.56,0,.96],[-4.85,.605,-.57,.60,0,.95],
  [-3.85,.635,-.59,.62,0,.94],[-2.85,.650,-.60,.62,0,.94],
  [-1.80,.660,-.61,.61,0,.95],[-.60,.665,-.62,.59,0,.95],
  [.60,.660,-.62,.57,0,.95],[1.80,.645,-.60,.54,0,.96],
  [2.95,.620,-.56,.51,0,.97],[3.95,.585,-.51,.48,0,.98],
  [4.75,.527,-.422,.482,0,.98],[5.16,.454,-.338,.461,0,.99],
  [5.32,.39,-.289,.455,0,1],[5.365,.36,-.273,.447,0,1]
];
const limits:[number,number]=[fuselage[0][0],fuselage.at(-1)![0]];
const ribs=smoothLoft(fuselage,4);
const toStation=(z:number)=>station(ribs,z);
function j7SkinY(wx:number,wz:number):number{
  const ys:number[]=[];
  const fy=stationBottomY(ribs,wx,wz);if(fy!==null)ys.push(fy);
  const wy=wingBottomY(plan.ribs as Rib[],Math.abs(wx),wz);if(wy!==null)ys.push(wy);
  if(!ys.length)return station(ribs,wz)[2];
  const skin=Math.min(...ys);
  // Blend the circular barrel into the lower wing across the inboard
  // leaf. The physical hinge runs inside that return, not along a step.
  const x=Math.abs(wx);
  if(x<.37 || x>1.465 || wz<.257 || wz>1.168)return skin;
  const wing=wingBottomY(plan.ribs as Rib[],Math.max(.594,x),wz)??skin;
  const lip=.5*((fy??wing)+wing-Math.hypot((fy??wing)-wing,.038));
  const cut=clamp((x-.37)/.21);
  const taper=clamp((1.465-x)/.179);
  const rise=.029*Math.exp(-(((x-.858)/.421)**2+((wz-.703)/.264)**2));
  return lerp(skin,lip-rise,cut*cut*(3-2*cut)*taper*taper*(3-2*taper));
}

function gearWheel(parent:T.Object3D,p:Paints<any>,r:number,t:number){
  const m=group(parent,"hub",[0,0,0]);
  const path=[[-.50,.60],[-.50,.78],[-.43,.91],[-.30,.98],[-.15,1.],[0,.985],[.15,1.],[.30,.98],[.43,.91],[.50,.78],[.50,.60]];
  const geo=new T.LatheGeometry(path.map(([z,y])=>new T.Vector2(y*r,z*t)),48);
  geo.rotateZ(-Math.PI/2);
  mesh(m,geo,p.rubber);
  rod(m,p.darkMetal,[-.46*t,0,0],[.46*t,0,0],.64*r,.64*r,24);
  for(const s of [-1,1]){
    rod(m,p.seat,[s*t*.46,0,0],[s*t*.485,0,0],.56*r,.53*r,24);
    ring(m,p.steel,[s*t*.485,0,0],.55*r,r*.034,24).rotation.y=Math.PI*.5;
    rod(m,p.steel,[s*t*.485,0,0],[s*t*.57,0,0],.23*r,.19*r,14);
  }
  batch(m);
}

function j7Gear(parent:T.Group,p:Paints<any>,index:number,pos:V,height:number):Animate {
  const nose=index===0,side=nose?0:index===1?-1:1;
  const leg=linkage.legs[index];
  const {radius:r,width:t}=leg.wheel;
  const pivot=leg.pivot as V;
  const swing=group(parent,"gear swing",pivot);
  // Parallel-link fork. The axle translates into the fuselage while
  // the oleo folds into the thinner wing. All lengths are in metres.
  const link=(leg.upright_link??[0,0,0]) as V;
  const cx=pos[0]-pivot[0]-link[0],cz=pos[2]-pivot[2]-link[2],l=height+pivot[1]-r+link[1];
  const oleo=group(swing,"oleo",[cx,-l,cz]);
  oleo.userData.extension=l;
  const carrier=nose?oleo:group(oleo,"upright fork");
  const wheelGrp=group(carrier,"wheel",link);
  const fat=nose?.046:.043;
  if(!nose){
    const elbow:V=[-side*.023,link[1],0];
    rod(carrier,p.strut,[0,0,0],elbow,.033,.036,12);
    rod(carrier,p.steel,elbow,link,.038,.038,14);
    rod(swing,p.steel,[0,0,-.088],[0,0,.088],.052,.052,16);
  }
  rod(swing,p.strut,[0,0,0],[0,-l*.72,cz*.6],fat*1.12,fat,14);
  rod(swing,p.darkMetal,[0,-l*.68,cz*.58],[0,-l*.78,cz*.64],fat*1.18);
  rod(oleo,p.chrome,[0,0,0],[0,nose?.42:.36,0],fat*.72,fat*.72,14);
  rod(oleo,p.strut,[0,.05,0],[0,.15,0],fat*1.1);
  // Drag brace
  rod(swing,p.steel,[0,-l*.48,cz*.4],[0,-.04,nose?cz-.36:0],.024,.024,8);
  gearWheel(wheelGrp,p,r,t);
  // Landing/taxi projector on nose leg (hidden when gear retracted).
  let lamp:T.Group|undefined;
  if(nose){
    const fixture=group(swing,"taxi fixture",[0,-.45,-.12]);
    rod(fixture,p.frame,[0,0,.04],[0,0,-.04],.055,.068,20);
    lamp=group(fixture,"runway lens",[0,0,-.048]);
    disc(lamp,p.light,[0,0,0],.048,20).rotation.y=Math.PI;
    lamp.visible=false;
  }
  // Contoured bay doors matched to the exact fuselage & wing underside skin.
  const doorW=leg.door.width,doorLen=leg.door.length;
  const [dx,,dz]=leg.door.hinge;
  const dy=j7SkinY(dx,dz);
  const door=group(parent,"hinged door",[dx,dy,dz]);
  const dSide=nose?1:-side;
  contourPanel(door,p.covers[nose?0:1],p.strut,[dx,dy,dz],dx,dx+dSide*doorW,dz-doorLen*.5,dz+doorLen*.5,j7SkinY,.018,24,28);
  let innerLeaf:T.Group|undefined;
  if(!nose){
    const ix=side*.057,iy=j7SkinY(ix,pos[2]);
    const inner=innerLeaf=group(parent,"inner leaf",[ix,iy,pos[2]]);
    contourPanel(inner,p.covers[1],p.strut,[ix,iy,pos[2]],ix,side*.59,pos[2]-.455,pos[2]+.455,j7SkinY,.018,22,28);
  }
  return s=>{
    const lift=1-T.MathUtils.smoothstep(s.gear,.105,.901);
    const doorOpen=T.MathUtils.smoothstep(s.gear,0,.104);
    swing.visible=true;
    swing.rotation.x=lift*T.MathUtils.degToRad(leg.retract.pitch_deg);
    swing.rotation.z=lift*T.MathUtils.degToRad(leg.retract.roll_deg);
    if(!nose)carrier.rotation.z=-swing.rotation.z;
    door.rotation.z=T.MathUtils.degToRad(leg.door.angle_deg)*doorOpen;
    if(innerLeaf)innerLeaf.rotation.z=-side*T.MathUtils.degToRad(leg.leaves![0].angle_deg)*
      doorOpen*T.MathUtils.smoothstep(1-s.gear,0,.143);
    oleo.position.y=-l+clamp(s.compression[index],0,l*.5);
    oleo.rotation.y=nose?-s.steer*.52*(1-lift):0;
    wheelGrp.rotation.x=-s.wheel[index];
    if(lamp)lamp.visible=s.lamps&&s.gear>.995;
  };
}

export class Chengdu {
  readonly root=new T.Group();
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly parts:T.Group[]=[];
  readonly paint=new Paints("J-7G");
  readonly animate:Animate[]=[];
  constructor(){
    this.root.name="J-7G";
    this.parts=names.map(n=>group(this.root,n));
    this.barrel();
    this.intake();
    this.greenhouse();
    this.surfaces();
    this.empennage();
    this.internals();
    const [h,nose,main,track]=spec.contact_m;
    this.animate.push(j7Gear(this.parts[13],this.paint,0,[0,0,nose],h));
    this.animate.push(j7Gear(this.parts[14],this.paint,1,[-track,0,main],h));
    this.animate.push(j7Gear(this.parts[15],this.paint,2,[track,0,main],h));
    batch(this.root);
    this.pose({gear:1,wheel:[0,0,0],compression:[.08,.08,.08],steer:0,roll:0,pitch:0,yaw:0,
      flap:0,speedBrake:0,power:[0,0],nozzle:[1,1],burner:[0,0],stores:[3,3],canopy:0,lamps:false,time:0,
      flex:[[0,0,0],[0,0,0]],tailFlex:0});
  }
  pose(s:JetPose){for(const f of this.animate)f(s);}
  barrel(){
    const [center,fore,aft]=this.parts,p=this.paint;
    const arc:[number,number]=[-Math.PI,Math.PI];
    const noseSkin=loft(fore,p.body,ribs.slice(0,22),52,arc,[0,0,0],limits);
    const midSkin=loft(center,p.body,ribs.slice(21,45),52,arc,[0,0,0],limits);
    const aftSkin=loft(aft,p.body,ribs.slice(44),52,arc,[0,0,0],limits);
    // Lower-only wheel wells — keep upper cheeks and fuselage flanks intact.
    openWell(noseSkin,[[-.18,-.72,-4.70],[.18,-.38,-3.305]],true);
    noseWell(this.parts[13],p,false,[[-.18,-.58,-4.70],[.18,.09,-3.305]],-.414);
    for(const side of [-1,1])openWell(midSkin,handed(side,[.06,-.72,.26],[1.40,-.22,1.16]),true);
    // Carry the inboard rolled lip past the door end frames. Matching
    // the last door cross section closes the notch below the wing root.
    for(const side of [-1,1])for(const end of [-1,1]){
      const edge=end<0?.2576:1.1676;
      const xyz:number[]=[],uv:number[]=[],idx:number[]=[];
      for(let j=0;j<=12;j++)for(let i=0;i<=24;i++){
        const t=j/12,x=.36+i*.018,z=edge+end*.213*t;
        const seam=j7SkinY(x,edge);
        const casing=j7SkinY(x,z);
        const height=lerp(seam,casing+.014,t*t*(3-2*t));
        xyz.push(x*side,height,z);
        uv.push(i/24,j/12);
        const n=j*25+i;
        if(i&&j)idx.push(...(side*end>0?[n-26,n-25,n,n-26,n,n-1]:[n-26,n,n-25,n-26,n-1,n]));
      }
      mesh(center,surface(xyz,uv,idx),p.belly);
    }
    for(const z of [-6.35,-4.85,-2.85,-.60,1.80,3.95,5.35]){
      hoop(z<-2.85?fore:z>2.5?aft:center,p.steel,toStation(z),.0045);
    }
    // Raised dorsal spine running from the rear-hinged canopy to the fin root,
    // with a tapered solid front bulkhead cap closing cleanly behind the canopy.
    // Both barrels cross the cockpit. Remove the top skin inside the tub
    // so the seat does not pass through a painted deck.
    for(const skin of [noseSkin,midSkin])openWell(skin,[[-.309,.24,-3.42],[.309,.83,-2.13]]);
    const spine:Station[]=[
      [-1.652,.317,.156,.944,0,.90],[-1.52,.318,.24,.952,0,.89],[-1.25,.30,.40,.95,0,.88],[-.45,.25,.42,.89],
      [.65,.20,.43,.82],[1.85,.16,.42,.74],[2.95,.12,.40,.66],[3.85,.08,.39,.60]
    ];
    loft(center,p.body,smoothLoft(spine,4),28,[-Math.PI,Math.PI],[0,0,0],limits);
    const bulkhead=group(center,"rear pressure frame");
    const fan:number[]=[0,.55,spine[0][0]],uv=[.5,.5],tri:number[]=[];
    for(let j=0;j<=48;j++){
      const a=tau*j/48;
      fan.push(...sectionPoint(spine[0],a));
      uv.push(.5+.5*Math.sin(a),.5+.5*Math.cos(a));
      if(j)tri.push(0,j,j+1);
    }
    mesh(bulkhead,surface(fan,uv,tri),p.frame);
    hoop(bulkhead,p.black,spine[0],.009,-Math.PI/2,Math.PI/2,48);
    // Parabrake housing bullet at the base of the fin trailing edge.
    bulb(aft,p.plain,[0,.58,5.15],[.14,.16,.68],16);
    // Ventral Type 30-1 30 mm cannon fairing (right belly forward of wing root).
    bulb(center,p.darkMetal,[.32,-.55,-2.35],[.075,.07,.88],14);
    rod(center,p.steel,[.32,-.55,-3.30],[.32,-.55,-2.80],.024,.024,12);
    // Offset nose pitot boom mounted below the intake lip to the right with collar pylon.
    rod(fore,p.plain,[.10,-.40,-6.44],[.10,-.48,-6.52],.028,.018,10);
    rod(fore,p.darkMetal,[.10,-.48,-6.50],[.10,-.48,-7.45],.024,.014,12);
    rod(fore,p.chrome,[.10,-.48,-7.45],[.10,-.48,spec.nose_m],.012,.005,12);
    // Contoured split belly airbrakes conformed flush to the fuselage barrel.
    for(const side of [-1,1]){
      const bx=side*.30,bz=1.55,by=j7SkinY(bx,bz);
      const brake=group(center,"airbrake",[bx,by,bz]);
      contourPanel(brake,p.belly,p.strut,[bx,by,bz],side*.16,side*.44,bz,bz+.74,j7SkinY,.020,6,6);
      this.animate.push(s=>{brake.rotation.x=s.speedBrake*.88;});
    }
    // The aft skin terminates on a bulkhead with an open circular bore.
    // This belongs to the tail; the removable exhaust hangs from the engine.
    const mount=group(aft,"tailpipe socket");
    loft(mount,p.heat,[fuselage.at(-1)!,[5.38,.359,-.272,.446],
      [5.396,.329,-.242,.416],[5.37,.312,-.225,.399],[5.282,.312,-.225,.399]],52);
    ring(mount,p.darkMetal,[0,.087,5.388],.341,.008,64);
    for(let i=0;i<24;i++){
      const a=tau*i/24;
      bulb(mount,p.steel,[.348*Math.cos(a),.087+.348*Math.sin(a),5.384],[.005,.005,.004],8);
    }
    this.animate.push(jetPipe(this.parts[7],p,false,-1,[0,.087,5.28]));
    void aftSkin;
  }
  intake(){
    const fore=this.parts[1],p=this.paint;
    // Sharp circular annular lip leading into recessed dark intake duct.
    const lipRows:Station[]=[
      [-6.56,.476,-.441,.471,0,.97],[-6.68,.472,-.438,.468,0,.97],
      [-6.66,.442,-.408,.438,0,.97],[-6.45,.418,-.384,.414,0,.97],
      [-5.65,.395,-.362,.392,0,.97],[-4.758,.37,-.337,.367,0,.97],
    ];
    loft(fore,p.plain,lipRows.slice(0,3),44);
    loft(fore,p.darkMetal,lipRows.slice(2),44);
    disc(fore,p.cavity,[0,.015,-4.758],.373,44).rotation.y=Math.PI;
    // Supersonic nose shock cone housing KLJ-6E radar — translates along Z with Mach!
    const cone=group(fore,"intake cone",[0,.015,-6.20]);
    cone.userData.axis=[0,0,1];
    const coneRows:Station[]=[
      [-.82,.008,-.008,.008],[-.56,.092,-.092,.092],[-.24,.185,-.185,.185],
      [.08,.250,-.250,.250],[.38,.275,-.275,.275],[.82,.260,-.260,.260],[1.42,.190,-.190,.190]
    ];
    loft(cone,p.radome,coneRows,36);
    rod(cone,p.chrome,[0,0,-.82],[0,0,-.96],.014,.004,12);
    // Boundary layer / inlet guide struts holding the cone inside the duct.
    for(let k=0;k<3;k++){
      const a=(k*2+1)*Math.PI/3;
      rod(fore,p.steel,[Math.cos(a)*.21,.015+Math.sin(a)*.21,-5.55],
        [Math.cos(a)*.38,.015+Math.sin(a)*.38,-5.55],.016,.016,8);
    }
    this.animate.push(s=>{cone.position.z=-6.20+clamp(s.power[0]*.08,0,.18);});
  }
  greenhouse(){
    const fore=this.parts[1],p=this.paint;
    // Single-piece wraparound windscreen + rear-hinged one-piece bubble canopy
    // (signature external cue of the J-7G vs framed J-7E / early MiG-21).
    const profile:Station[]=[
      [-4.22,.16,.54,.58],[-3.96,.30,.55,.73],[-3.66,.37,.56,.925],
      [-3.35,.40,.57,1.082],[-3.05,.413,.58,1.192],[-2.65,.417,.58,1.226],
      [-2.25,.395,.57,1.177],[-1.90,.35,.56,1.052],[-1.68,.312,.55,.944]
    ];
    const glass:Station[]=smoothLoft(profile.map(([z,w,b,h])=>[z,w,2*b-h,h,0,.90] as Station),5);
    const arc:[number,number]=[-Math.PI*.5,Math.PI*.5];
    // Windscreen (fixed forward bow, NO center vertical mullion).
    const bow=17;
    const screen=group(fore,"windscreen");
    loft(screen,p.glass,glass.slice(0,bow+1),48,arc);
    // Place the hinge at the rear crown. The rear hoop clears the fixed
    // pressure frame when raised instead of rotating through the spine.
    const end=glass.at(-1)!;
    const pivot=group(fore,"canopy hinge",[0,end[3],end[0]]);
    const moving=group(pivot,"bubble canopy",[0,-end[3],-end[0]]);
    loft(moving,p.glass,glass.slice(bow),48,arc);
    hoop(screen,p.frame,glass[bow],.016,...arc,48);
    hoop(moving,p.black,[glass[bow][0]+.024,...glass[bow].slice(1)] as Station,.009,...arc,48);
    hoop(moving,p.plain,end,.017,...arc,48);
    const sill=group(fore,"canopy sill");
    for(const side of [-1,1]){
      const edge=glass.map(g=>sectionPoint(g,side*Math.PI*.5));
      const pos:number[]=[],tex:number[]=[],faces:number[]=[];
      for(const [j,[x,y,z]] of edge.entries()){
        const hull=toStation(z);
        const a=sectionPoint(hull,side*1.16);
        const b=sectionPoint(hull,side*1.34);
        const row:V[]=[[x*.94,y-.013,z],[x+side*.016,y-.012,z],
          [lerp(x,a[0],.53),lerp(y,a[1],.42),z],[a[0]+side*.006,a[1],z],[b[0]-side*.012,b[1],z]];
        for(const [i,point] of row.entries()){
          pos.push(...point);tex.push((z-limits[0])/(limits[1]-limits[0]),.5-side*(.24+.022*i));
          const k=j*row.length+i;
          if(i&&j)faces.push(k-6,k-1,k,k-6,k,k-5);
        }
      }
      if(side<0)faces.reverse();
      mesh(sill,surface(pos,tex,faces),p.body);
      line(sill,p.black,edge.map(([x,y,z])=>[x,y-.012,z] as V),.011);
      line(screen,p.frame,edge.slice(0,bow+1),.014);
      line(moving,p.frame,edge.slice(bow),.014);
      line(sill,p.black,[[side*.279,.536,-3.4],[side*.32,.547,-3.03],[side*.31,.53,-2.15],[side*.27,.516,-1.66]],.028);
    }
    // Exterior pilot tub & HTY-5/6 ejection seat.
    const deck=group(fore,"pilot tub",this.eye);
    box(deck,p.cavity,[0,-.655,.065],[.644,.07,1.59],.03);
    for(const side of [-1,1])box(deck,p.frame,[side*.309,-.54,.036],[.046,.25,1.58],.022);
    box(deck,p.black,[0,-.479,.694],[.621,.32,.113],.025);
    box(deck,p.frame,[0,-.429,.879],[.58,.053,.478],.022).rotation.x=.058;
    for(let j=-3;j<=3;j++)box(deck,p.black,[.06*j,-.396,.91],[.032,.011,.184],.004);
    box(deck,p.black,[0,-.259,-.511],[.217,.238,.148],.025).rotation.x=-.18;
    box(deck,p.black,[0,-.12,-.52],[.22,.05,.18],.01);
    box(deck,p.glass,[0,-.05,-.48],[.19,.12,.008]).rotation.x=-.22;
    ejectionSeat(fore,p,this.eye,false,true);
    this.animate.push(s=>{pivot.rotation.x=s.canopy*.64;});
  }
  surfaces(){
    const p=this.paint,rows=plan.ribs as Rib[],seam=plan.division,hinge=plan.hinge;
    for(const [i,side] of [-1,1].entries()){
      const root=this.parts[3+i],tip=this.parts[5+i];
      for(const [j,slice] of [rows.slice(0,seam+1),rows.slice(seam)].entries()){
        const carrier=j===0?root:tip,mat=p.wings[i];
        const a=slice[0],b=slice.at(-1)!;
        const piv=(f:number):V=>[side*a[0],a[3],lerp(a[1],a[2],f)];
        const panel=(label:string,f0:number,f1:number,fh:number)=>{
          const at=piv(fh),g=group(carrier,label,at);
          g.userData.hinge=fh;
          g.userData.axis=new T.Vector3(b[0]-a[0],side*(b[3]-a[3]),side*(lerp(b[1],b[2],fh)-at[2])).normalize().toArray();
          foil(g,mat,slice,side,{front:f0,rear:f1,pivot:at,uvScale:4.165});
        };
        const skin=foil(carrier,mat,slice,side,{front:.142,rear:hinge-.002,uvScale:4.165});
        if(j===0)openWell(skin,handed(side,[.58,-.52,.26],[1.46,-.22,1.16]),true);
        panel("leading edge",0,.139,.140);
        panel(j?"aileron":"flap",hinge+.002,1.,hinge);
      }
      // Small wingtip fairing + nav lamp.
      const end=rows.at(-1)!;
      const cap=group(tip,"tip",[side*end[0],end[3],(end[1]+end[2])*.5]);
      cap.userData.followsWing=true;
      box(cap,p.stripe,[0,0,0],[.042,.048,end[2]-end[1]+.02],.014);
      const lamp=bulb(cap,i?p.starboard:p.port,[side*.021,.015,-.34],[.032,.022,.054],10);
      lamp.userData.live=true;
      // Underwing pylons (stations matching data/fleet.json["J-7G"].stations).
      for(let k=0;k<2;k++){
        const where=spec.stations[k*2+i] as V;
        const sec=rows.find(r=>r[0]>=Math.abs(where[0]))??end;
        const holder=Math.abs(where[0])<=rows[seam][0]?root:tip;
        const main=group(holder,"station",where);
        main.userData.pylon=(side<0?0:1)+k*2;
        main.userData.followsWing=true;
        const storeGrp=group(main,"store");
        storeGrp.userData.slot=(side<0?0:1)+k*2;
        const top=Math.max(.18,sec[3]-sec[4]*.35-where[1]);
        box(main,p.plain,[0,(top+.09)*.5,0],[.072,top-.09,.98],.014);
        box(main,p.darkMetal,[0,.08,0],[.078,.032,1.18],.008);
      }
      // All-moving horizontal stabilators rooted cleanly inside the aft fuselage.
      const piv:V=[side*.46,-.14,4.18];
      rod(this.parts[9+i],p.steel,[side*.36,-.14,4.18],[side*.50,-.14,4.18],.034,.032,12);
      const stab=group(this.parts[9+i],"stabilator",piv);
      stab.userData.axis=[1,-side*.052,side*.02];
      const hRows:Rib[]=[[.40,3.10,5.10,-.14,.120],[.72,3.26,5.08,-.16,.106],[1.10,3.58,5.04,-.19,.088],[1.92,4.35,4.96,-.25,.046],[2.04,4.48,4.93,-.26,.032]];
      foil(stab,p.tail,hRows,side,{pivot:piv,uvScale:2.04});
      this.animate.push(s=>{stab.rotation.x=-.38*s.pitch;});
    }
  }
  empennage(){
    const p=this.paint,base=this.parts[11];
    // Tall swept vertical tail (overall height 4.10 m above ground with gear 1.59 m -> y=2.51 m).
    const vRows:Rib[]=[
      [.40,1.72,5.38,0,.158],[.88,2.62,5.32,0,.136],[1.52,3.52,5.20,0,.104],
      [2.16,4.28,5.05,0,.068],[2.54,4.68,4.96,0,.044]
    ];
    const rudder=verticalHinge(base,p.fins[0],p.steel,vRows,1,.74,.55,2.40);
    const axis=new T.Vector3(...rudder.userData.axis);
    this.animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.38*s.yaw);});
    rod(base,p.stripe,[0,2.52,4.65],[0,2.53,5.06],.030,.024,12);
    const beacon=bulb(base,p.light,[0,2.57,4.96],[.030,.032,.058],10);
    beacon.userData.live=true;
    // Signature J-7G ventral fin beneath the aft fuselage.
    foil(base,p.plain,[[-1.12,4.15,4.82,0,.042],[-.76,3.25,4.95,0,.056],[-.44,2.55,5.02,0,.068]],1,{vertical:true,uvScale:1.4});
  }
  internals(){
    const p=this.paint;
    const make=(idx:number)=>{const g=group(this.parts[idx],"airframe frames");g.userData.internals=true;return g;};
    const c=make(0),f=make(1),a=make(2);
    for(const r of fuselage.slice(1,-1)){
      const g=r[0]<-2.85?f:r[0]>2.5?a:c;
      hoop(g,p.steel,[r[0],r[1]*.84,r[2]+.06,r[3]-.06],.014,-Math.PI,Math.PI,18);
    }
    // Single WP-13F internal engine core.
    const m=make(7);
    rod(m,p.frame,[0,.087,1.40],[0,.087,2.40],.36,.35,24);
    rod(m,p.steel,[0,.087,2.40],[0,.087,3.60],.35,.33,24);
    rod(m,p.heat,[0,.087,3.60],[0,.087,4.45],.33,.36,24);
    rod(m,p.darkMetal,[0,.087,4.45],[0,.087,5.128],.36,.308,24);
    // Registered installations (radar, fuel tanks, hydraulics, battery, generator).
    const fit=installations["J-7G" as keyof typeof installations];
    if(fit)for(const row of fit){
      const [key,carrier,pos,sz]=row as [string,number,V,V];
      const u=group(this.parts[carrier],key,pos);u.userData.internals=true;
      box(u,key.startsWith("tank")?p.harness:p.seat,[0,0,0],[sz[0]*1.8,sz[1]*1.8,sz[2]*1.8],.018);
    }
  }
}
