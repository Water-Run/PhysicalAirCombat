// SPDX-License-Identifier: GPL-3.0-or-later
// Original Boeing 737-800 AI exterior from public Boeing Airport Planning
// Manual dimensions: length 39.47 m, fuselage 3.76 x 4.01 m, span 35.79 m
// with 2.45 m blended winglets, height 12.55 m, 25 deg quarter-chord sweep,
// 5 deg dihedral, CFM56-7B flattened-bottom nacelles, 3 flap track fairings
// per wing, wheelbase 15.60 m, track 5.70 m. Coordinates: right / up / aft.
import * as T from "three";
import {contourPanel,openWell,handed,noseWell,stationBottomY,wingBottomY} from "./bays";
import {batch,box,bulb,clamp,color,disc,foil,group,hoop,lerp,loft,mesh,quad,ring,rod,
  station,surface,tau,verticalHinge,type Station,type Rib,type V} from "./geometry";
import {Paints} from "./livery";
import {glaze,type Window} from "./glazing";
import {smoothLoft} from "./sections";
import type {Animate,JetPose} from "./mechanics";
import linkage from "../../data/gear/B737-800.json";
import fleet from "../../data/fleet.json";

const spec=fleet["B737-800"];
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","CFM56 left","CFM56 right","left stabilizer","right stabilizer","vertical tail",
  "reserve fin","nose strut","left strut","right strut"];

// Fitted to Boeing D6-58325-7 Rev C, sheet 2-14. Reference is the
// extended nose axle, 4.09 m behind the nose. All three views use the
// same scale. The APU end lies forward of the rudder trailing edge.
const noseTip=spec.contact_m[1]-4.09;
const fuselage:Station[]=[
  [noseTip,.012,-.659,-.585],[-17.76,.177,-.912,-.285],[-17.62,.32,-1.078,-.155],
  [-17.35,.50,-1.238,.009],[-16.89,.673,-1.466,.259],[-16.63,.765,-1.579,.425],
  [-16.29,.887,-1.705,.701,0,.915],[-15.92,1.007,-1.829,.939,0,.907],
  [-15.46,1.145,-1.942,1.163,0,.928],[-14.91,1.293,-2.028,1.361,0,.96],
  [-14.39,1.429,-2.062,1.467],[-13.72,1.564,-2.066,1.554],
  [-12.3,1.754,-2.066,1.703],[-11.5,1.819,-2.066,1.768],[-10,1.873,-2.066,1.843],
  [-8.35,1.88,-2.066,1.868],[2.50,1.88,-2.066,1.868],[8.46,1.88,-2.066,1.868],
  [10.83,1.80,-1.88,1.868],[13.28,1.54,-1.51,1.86],[15.2,1.24,-1.08,1.81],
  [17.72,.753,-.381,1.70],[19.87,.203,.476,1.325],[20.20,.132,.63,1.217]
];
const limits:[number,number]=[noseTip,noseTip+39.47];
const ribs=smoothLoft(fuselage,4);
const bellyRibs=smoothLoft([
  [-6.0,1.25,-1.99,-.96,0,.85],[-3.5,2.08,-2.127,-.58,0,.78],
  [.5,2.14,-2.149,-.48,0,.76],[4.0,2.02,-2.121,-.52,0,.78],[6.2,1.20,-1.965,-.82,0,.85]
],3);
function b737SkinY(wx:number,wz:number):number{
  const ys:number[]=[];
  const fy=stationBottomY(ribs,wx,wz);if(fy!==null)ys.push(fy);
  const by=stationBottomY(bellyRibs,wx,wz);if(by!==null)ys.push(by);
  const wy=wingBottomY(spec.plan.ribs as Rib[],Math.abs(wx),wz);if(wy!==null)ys.push(wy);
  if(ys.length)return Math.min(...ys);
  return station(ribs,wz)[2];
}

function dualWheel(parent:T.Object3D,p:Paints<any>,r:number,t:number,spacing:number){
  for(const s of [-1,1]){
    const m=group(parent,"hub",[s*spacing,0,0]);
    const path=[[-.50,.56],[-.50,.78],[-.42,.92],[-.28,.99],[-.12,1.],[.12,1.],[.28,.99],[.42,.92],[.50,.78],[.50,.56]];
    const geo=new T.LatheGeometry(path.map(([z,y])=>new T.Vector2(y*r,z*t)),36);
    geo.rotateZ(-Math.PI/2);
    mesh(m,geo,p.rubber);
    rod(m,p.strut,[-.46*t,0,0],[.46*t,0,0],.58*r,.58*r,20);
    rod(m,p.darkMetal,[-.50*t,0,0],[.50*t,0,0],.24*r,.24*r,12);
    batch(m);
  }
  rod(parent,p.steel,[-spacing,0,0],[spacing,0,0],r*.16,r*.16,12);
}

function airlinerGear(parent:T.Group,p:Paints<any>,index:number,pos:V,height:number):Animate {
  const nose=index===0,side=nose?0:index===1?-1:1;
  const absX=Math.abs(pos[0]);
  // Boeing 737-800: nose dual 27 in (r=0.343 m), main dual 44.5 in (r=0.560 m).
  const leg=linkage.legs[index];
  const {radius:r,width:t,spacing:span}=leg.wheel;
  const pivot=leg.pivot as V;
  const swing=group(parent,"gear swing",pivot);
  const cx=pos[0]-pivot[0],cz=pos[2]-pivot[2],l=height+pivot[1]-r;
  const oleo=group(swing,"oleo",[cx,-l,cz]);
  oleo.userData.extension=l;
  const wheels=group(oleo,"wheel");
  const fat=nose?.085:.14;
  rod(swing,p.strut,[0,0,0],[0,-l*.72,cz*.5],fat*1.12,fat,16);
  rod(oleo,p.chrome,[0,0,0],[0,.48,0],fat*.74,fat*.74,16);
  rod(swing,p.steel,[0,-l*.45,cz*.3],[side*.055,-.05,nose?cz-.55:-.45],.04,.04,12);
  dualWheel(wheels,p,r,t,span*.5);
  let lamp:T.Group|undefined;
  if(nose){
    const fixture=group(swing,"taxi fixture",[0,-.42,-.18]);
    box(fixture,p.frame,[0,0,0],[.24,.10,.14],.02);
    lamp=group(fixture,"runway lens",[0,0,-.08]);
    disc(lamp,p.light,[0,0,0],.055,18).rotation.y=Math.PI;
    lamp.visible=false;
  }
  // Authentic 737NG gear doors:
  // - Nose gear: contoured belly door matched to the lower forward fuselage.
  // - Main gear: contoured wing-underside strut-slot door ONLY (real 737s have
  //   NO inner belly doors covering the tires; the tires nest flush into the
  //   recessed circular belly rubber wheel-well seals!).
  const doorW=nose?.84:1.18;
  const doorLen=nose?2.10:1.58;
  const dx=nose?-doorW*.5:side*(absX+.15);
  const dz=nose?pos[2]-.65:pos[2];
  const dy=b737SkinY(dx,dz);
  const door=group(parent,"hinged door",[dx,dy,dz]);
  const dSide=nose?1:-side;
  const panelY=(x:number,z:number)=>{
    const y=b737SkinY(x,z);
    if(nose)return y;
    // Enclose the nested cylinder beneath the shallow wing. Blend into
    // the fixed fairing along the hinge and at both longitudinal edges.
    const f=clamp((3.-Math.abs(x))/.31);
    const edge=clamp((.79-Math.abs(z-dz))/.25);
    return lerp(y,Math.min(y,-1.235-.095*(2.60-Math.abs(x))),f*edge);
  };
  contourPanel(door,p.belly,p.strut,[dx,dy,dz],dx,dx+dSide*doorW,dz-doorLen*.5,dz+doorLen*.5,panelY,.026,20,16);
  return s=>{
    const lift=1-clamp((s.gear-.105)/.796);
    const open=clamp(s.gear/.104);
    swing.visible=true;
    swing.rotation.x=lift*T.MathUtils.degToRad(leg.retract.pitch_deg);
    swing.rotation.z=lift*T.MathUtils.degToRad(leg.retract.roll_deg);
    door.rotation.z=(nose?-1:side)*1.46*open;
    oleo.position.y=-l+clamp(s.compression[index],0,l*.45);
    oleo.rotation.y=nose?-s.steer*.52*(1-lift):0;
    wheels.rotation.x=-s.wheel[index];
    if(lamp)lamp.visible=s.lamps&&s.gear>.995;
  };
}

export class Boeing {
  readonly root=new T.Group();
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly parts:T.Group[]=[];
  readonly paint=new Paints("B737-800");
  readonly animate:Animate[]=[];
  constructor(){
    this.root.name="B737-800";
    this.parts=names.map(n=>group(this.root,n));
    this.barrel();
    this.wings();
    this.engines();
    this.empennage();
    this.internals();
    const [h,nose,main,track]=spec.contact_m;
    this.animate.push(airlinerGear(this.parts[13],this.paint,0,[0,0,nose],h));
    this.animate.push(airlinerGear(this.parts[14],this.paint,1,[-track,0,main],h));
    this.animate.push(airlinerGear(this.parts[15],this.paint,2,[track,0,main],h));
    batch(this.root);
    this.pose({gear:1,wheel:[0,0,0],compression:[.1,.1,.1],steer:0,roll:0,pitch:0,yaw:0,
      flap:0,speedBrake:0,power:[0,0],nozzle:[1,1],burner:[0,0],stores:[0,0],canopy:0,lamps:false,time:0,
      flex:[[0,0,0],[0,0,0]],tailFlex:0});
  }
  pose(s:JetPose){for(const f of this.animate)f(s);}
  barrel(){
    const [center,fore,aft]=this.parts,p=this.paint;
    const arc:[number,number]=[-Math.PI,Math.PI];
    loft(fore,p.plain,ribs.slice(0,17),72,arc,[0,0,0],limits);
    const fSkin=loft(fore,p.body,ribs.slice(16,61),72,arc,[0,0,0],limits);
    const cSkin=loft(center,p.body,ribs.slice(60,73),72,arc,[0,0,0],limits);
    const aftSkin=loft(aft,p.body,ribs.slice(72),72,arc,[0,0,0],limits);
    const windows:Window[]=[];
    for(const side of [-1,1]){
      // Coordinates in the same longitudinal station / circumferential
      // angle chart as the shell. Three separate lights on each side.
      const windscreen:[number,number][][]=[
        [[-16.63,.026],[-16.194,.024],[-15.954,.55],[-16.156,.90]],
        [[-16.121,.919],[-15.908,.592],[-15.552,.76],[-15.702,1.18]],
        [[-15.649,1.202],[-15.495,.792],[-15.106,.924],[-14.926,1.085]]];
      for(const pane of windscreen)windows.push({outline:pane.map(([z,a])=>[z,a*side]),rim:.025});
      for(let i=0;i<52;i++){
        const u=.148+i*(.624/51);
        if(Math.abs(u-.465)<.011||Math.abs(u-.493)<.011)continue;
        const z=lerp(limits[0],limits[1],u);
        const outline:[number,number][]=[];
        for(let j=0;j<16;j++){
          const a=tau*j/16;
          const round=(n:number)=>Math.sign(n)*Math.pow(Math.abs(n),.68);
          outline.push([z+.128*round(Math.cos(a)),side*(1.316+.094*round(Math.sin(a)))]);
        }
        windows.push({outline,rim:.012});
      }
    }
    for(const skin of [fSkin,cSkin,aftSkin]){
      glaze(skin,group(skin.parent!,"window frames"),limits,windows,p.glass,p.frame);
    }
    this.cabin();
    openWell(fSkin,[[-.421,-2.30,-15.423],[.421,-1.05,-13.333]],true);
    noseWell(this.parts[13],p,false,[[-.42,-2.04,-15.43],[.42,-.54,-13.33]],-1.79);
    for(const side of [-1,1])openWell(cSkin,handed(side,[.25,-2.30,.95],[2.65,-.85,2.75]),true);
    // Wing-to-body aerodynamic belly fairing + iconic 737NG recessed circular
    // main-wheel belly wells with aerodynamic rubber lip seals.
    const fair=loft(center,p.belly,bellyRibs,64,[-Math.PI,Math.PI],[0,0,0],limits);
    for(const side of [-1,1]){
      const wx=side*1.10,wz=spec.contact_m[2],half=.66;
      openWell(fair,handed(side,[1.1-half,-2.3,wz-half],[1.1+half,-.88,wz+half]),true);
      const well=group(center,"main wheel recess");
      const pos:number[]=[],uv:number[]=[],idx:number[]=[];
      // Join the rectangular cutout to a circular rim on the curved belly.
      // The visible hub belongs to the rotating wheel, not to the fairing.
      for(let j=0;j<=64;j++){
        const a=tau*j/64,dx=Math.cos(a),dz=Math.sin(a);
        for(const rr of [half/Math.max(Math.abs(dx),Math.abs(dz))+.004,.589,.584,.575]){
          const x=wx+dx*rr,z=wz+dz*rr;
          const y=b737SkinY(x,z);
          pos.push(x,rr===.575?-.46:rr===.584?y-.017:y,z);uv.push(j/64,rr);
        }
        if(j)for(let k=0;k<3;k++){
          const n=j*4+k;idx.push(n-4,n,n+1,n-4,n+1,n-3);
        }
      }
      mesh(well,surface(pos,uv,idx),p.belly);
      const liner=disc(well,p.cavity,[wx,-.45,wz],.59,48);
      liner.rotation.x=Math.PI*.5;
      const seal=ring(well,p.rubber,[wx,b737SkinY(wx,wz)+.035,wz],.58,.024,48);
      seal.rotation.x=Math.PI*.5;
    }
    // APU exhaust at tailcone tip.
    rod(aft,p.darkMetal,[0,.92,20.1],[0,.92,20.27],.19,.15,24);
    disc(aft,p.cavity,[0,.92,20.275],.13,20);
    // Anti-collision dorsal & ventral red beacons.
    const topB=bulb(center,p.port,[0,1.91,-1.8],[.08,.09,.13],10);topB.userData.live=true;
    const botB=bulb(center,p.port,[0,-2.19,.8],[.08,.09,.13],10);botB.userData.live=true;

  }
  cabin(){
    const p=this.paint,flight=group(this.parts[1],"flight deck");
    const fabric=color("#354559",.86,.022),jacket=color("#dae2e6",.79,.02);
    const face=color("#b88160",.73,.02),hair=color("#28201c",.91,.02);
    const screen=color("#183441",.29,.12);
    // Windshield glare shield, panel, centre pedestal, two seats and crew.
    box(flight,p.frame,[0,-.585,-15.13],[1.54,.08,2.56],.026);
    box(flight,p.black,[0,.152,-15.826],[1.58,.09,.39],.042);
    box(flight,p.frame,[0,-.074,-15.81],[1.65,.41,.26],.036).rotation.x=-.16;
    box(flight,p.darkMetal,[0,-.275,-15.12],[.414,.49,1.13],.035);
    box(flight,p.cavity,[0,.319,-13.902],[1.734,1.60,.096],.045);
    for(let i=0;i<6;i++){
      const x=(i-2.5)*.262;
      box(flight,p.black,[x,-.036,-15.647],[.259,.24,.043],.012);
      box(flight,screen,[x,-.036,-15.62],[.212,.19,.009]);
      for(let k=0;k<4;k++)box(flight,p.strut,[x-.084+.056*k,.143,-15.618],[.025,.01,.008]);
    }
    for(const side of [-1,1]){
      const x=.443*side;
      box(flight,fabric,[x,-.282,-15.187],[.547,.147,.53],.044);
      box(flight,fabric,[x,.126,-14.877],[.511,.81,.161],.059).rotation.x=.103;
      box(flight,fabric,[x,.563,-14.823],[.344,.285,.186],.042);
      const pilot=group(flight,"crew member",[x,.677,-15.169]);
      bulb(pilot,jacket,[0,-.451,.02],[.213,.364,.146],18);
      rod(pilot,face,[0,-.243,0],[0,-.103,0],.061);
      bulb(pilot,face,[0,-.048,-.054],[.101,.137,.111],22);
      bulb(pilot,hair,[0,.011,-.019],[.105,.088,.104],18);
      bulb(pilot,face,[0,-.057,-.16],[.018,.024,.018],10);
      for(const dir of [-1,1]){
        bulb(pilot,p.black,[dir*.106,-.047,-.027],[.026,.05,.042],12);
        rod(pilot,jacket,[dir*.164,-.29,.011],[dir*.231,-.539,-.112],.064,.052);
        rod(pilot,face,[dir*.231,-.539,-.112],[dir*.138,-.537,-.396],.045,.032);
        rod(pilot,p.black,[dir*.15,-.26,-.023],[dir*.096,-.702,-.126],.022);
      }
      rod(flight,p.black,[x,-.435,-15.61],[x,.046,-15.512],.027);
      rod(flight,p.black,[x-.129,.046,-15.512],[x+.129,.046,-15.512],.018);
      bulb(flight,p.black,[x,.046,-15.512],[.048,.045,.044],12);
      rod(flight,p.black,[side*.06,-.047,-15.22],[side*.06,.06,-15.35],.023);
    }
    for(const [i,z0,z1] of [[1,-13.84,-9.31],[0,-9.31,13.4],[2,13.4,14.34]]){
      const cabin=group(this.parts[i],"passenger cabin",[0,-.37,0]);
      const width=i==0?1.56:i==1?1.27:1.09;
      const binWidth=i==0?1.332:.91;
      box(cabin,p.frame,[0,-.46,(z0+z1)/2],[2*width,.09,z1-z0]);
      box(cabin,p.strut,[0,1.645,(z0+z1)/2],[binWidth*1.39,.077,z1-z0]);
      for(const side of [-1,1]){
        box(cabin,p.strut,[side*binWidth*.69,1.445,(z0+z1)/2],[.312,.298,z1-z0],.033);
        for(let j=0;j<32;j++){
          const z=-12.08+j*.786;
          if(z<z0||z>=z1)continue;
          for(let a=0;a<(i==2?2:3);a++){
            const x=side*(.481+a*.471);
            box(cabin,fabric,[x,.381,z+.201],[.437,.82,.109]).rotation.x=.104;
            box(cabin,p.strut,[x,.733,z+.217],[.326,.124,.131]);
            if(a!=2 || (j+(side>0?1:0))%3==0)continue;
            bulb(cabin,j%2?p.seat:p.darkMetal,[x,.359,z],[.183,.288,.117],8);
            bulb(cabin,face,[x,.704,z-.04],[.094,.132,.109],10);
            bulb(cabin,hair,[x,.760,z-.025],[.098,.081,.109],10);
          }
        }
      }
    }
  }
  wings(){
    const p=this.paint,rows=spec.plan.ribs as Rib[],seam=spec.plan.division,hinge=spec.plan.hinge;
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
          foil(g,mat,slice,side,{front:f0,rear:f1,pivot:at,uvScale:17.9});
        };
        foil(carrier,mat,slice,side,{front:.125,rear:hinge-.002,uvScale:17.9});
        panel("leading edge",0,.122,.123);
        panel(j?"aileron":"flap",hinge+.002,1.,hinge);
      }
      // 3 distinctive canoe-shaped Fowler flap track fairings per wing.
      for(const fx of [5.15,8.65,12.15]){
        const rIdx=rows.findIndex(r=>r[0]>=fx);
        const a=rows[Math.max(0,rIdx-1)],b=rows[Math.max(1,rIdx)];
        const u=clamp((fx-a[0])/(b[0]-a[0]));
        const y=lerp(a[3],b[3],u)-lerp(a[4],b[4],u)*.42-.10;
        const z=lerp(a[2],b[2],u)-.35;
        const holder=fx<=rows[seam][0]?root:tip;
        const canoe=group(holder,"flap actuator",[side*fx,y,z]);
        canoe.userData.followsWing=true;
        bulb(canoe,p.belly,[0,0,0],[.19,.18,1.55],14);
      }
      // 2.45 m blended winglet sweeping symmetrically upward & outward at both tips.
      const end=rows.at(-1)!;
      const winglet=group(tip,"tip",[side*end[0],end[3],0]);
      winglet.userData.followsWing=true;
      const wRows:Rib[]=[
        [0,end[1],end[2],0,end[4]],
        [.65,end[1]+.42,end[2]+.30,.24,.12],
        [1.55,end[1]+1.12,end[2]+.78,.52,.08],
        [2.45,end[1]+1.82,end[2]+1.22,.72,.045],
      ];
      foil(winglet,p.stripe,wRows,side,{vertical:true,uvScale:2.5});
      const lamp=bulb(winglet,i?p.starboard:p.port,[side*.72,2.45,end[1]+1.82],[.09,.07,.16],10);
      lamp.userData.live=true;
    }
  }
  engines(){
    const p=this.paint;
    for(const [i,side] of [-1,1].entries()){
      const pod=this.parts[7+i];
      const cx=side*5.02,cy=-1.16,cz=-2.64;
      // Characteristic CFM56-7B "hamster pouch" flattened-bottom intake lip.
      // Lower y clipped flat relative to upper crown to keep ground clearance.
      const nRows:Station[]=[
        [cz-1.88,.82,-.66,.86,cx,.92],[cz-1.72,.94,-.76,.98,cx,.90],
        [cz-1.10,1.02,-.84,1.06,cx,.88],[cz+.15,1.00,-.82,1.04,cx,.90],
        [cz+1.35,.92,-.74,.96,cx,.92],[cz+2.10,.78,-.62,.80,cx,.95],
      ];
      const shifted=nRows.map(([z,w,lo,hi,x,e])=>[z,w,cy+lo,cy+hi,x,e] as Station);
      loft(pod,p.plain,smoothLoft(shifted,3),40);
      // Dark intake barrel + chrome lip ring.
      hoop(pod,p.chrome,shifted[0],.055,-Math.PI,Math.PI,36);
      loft(pod,p.darkMetal,[[cz-1.86,.78,cy-.62,cy+.82,cx,.92],[cz-.95,.775,cy-.72,cy+.78,cx,.96]],36);
      disc(pod,p.cavity,[cx,cy,-.95+cz],.78,32).rotation.y=Math.PI;
      // Rotating 24-blade CFM56 fan + spinner cone.
      const fan=group(pod,"front fan",[cx,cy,cz-1.35]);
      fan.userData.engine=i;fan.userData.side=side;
      rod(fan,p.darkMetal,[0,0,.05],[0,0,-.38],.22,.02,20);
      for(let k=0;k<24;k++){
        const a=tau*k/24;
        rod(fan,p.steel,[Math.cos(a)*.18,Math.sin(a)*.18,0],[Math.cos(a+.15)*.76,Math.sin(a+.15)*.76,-.03],.045,.028,6);
      }
      this.animate.push(s=>{fan.rotation.z=side*s.time*s.power[i]*62;});
      // Core exhaust nozzle & plug (high-bypass turbofan, no variable AB petals).
      rod(pod,p.heat,[cx,cy,cz+2.05],[cx,cy,cz+2.75],.52,.38,28);
      rod(pod,p.darkMetal,[cx,cy,cz+2.75],[cx,cy,cz+3.28],.24,.04,20);
      // Swept pylon connecting nacelle crown cleanly into wing underside.
      quad(pod,p.plain,[[cx-.26,cy+.92,cz-.70],[cx+.26,cy+.92,cz-.70],[cx+.20,cy+.52,cz+2.45],[cx-.20,cy+.52,cz+2.45]]);
      box(pod,p.plain,[cx,cy+.92,cz+.75],[.44,.65,3.15],.08);
    }
  }
  empennage(){
    const p=this.paint,base=this.parts[11];
    // Tall swept vertical fin (top y=9.50 -> 12.55 m overall height on 3.05 m gear height).
    // Trailing edge sweeps monotonically aft so the rudder hinge spar stays strictly inside every rib.
    const vRows:Rib[]=[
      [1.68,10.94,19.01,0,.78],[3.05,14.86,19.38,0,.64],[4.95,16.32,19.86,0,.48],
      [7.30,18.07,20.34,0,.32],[9.50,19.81,20.76,0,.18]
    ];
    const rudder=verticalHinge(base,p.fins[0],p.steel,vRows,1,.74,2.55,9.18);
    const axis=new T.Vector3(...rudder.userData.axis);
    this.animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.35*s.yaw);});
    const beacon=bulb(base,p.light,[0,9.466,20.52],[.09,.08,.18],10);beacon.userData.live=true;
    for(const [i,side] of [-1,1].entries()){
      const piv:V=[side*.79,1.25,16.55];
      const stab=group(this.parts[9+i],"stabilator",piv);
      stab.userData.axis=[1,-side*.12,0];
      const hRows:Rib[]=[
        [.67,15.26,19.12,1.25,.42],[3.80,17.4,20.26,1.73,.28],[7.175,20.11,21.652,2.13,.14]
      ];
      foil(stab,p.tail,hRows,side,{pivot:piv,uvScale:7.18});
      this.animate.push(s=>{stab.rotation.x=-.24*s.pitch;});
    }
  }
  internals(){
    const p=this.paint;
    const make=(idx:number)=>{const g=group(this.parts[idx],"airframe frames");g.userData.internals=true;return g;};
    const c=make(0),f=make(1),a=make(2);
    for(let k=1;k<fuselage.length-1;k++){
      const r=fuselage[k];
      const g=r[0]<-10?f:r[0]>10?a:c;
      hoop(g,p.steel,[r[0],r[1]*.88,r[2]+.16,r[3]-.16],.04,-Math.PI,Math.PI,20);
    }
    for(let i=0;i<2;i++){
      const m=make(7+i),cx=(i?1:-1)*5.02;
      rod(m,p.frame,[cx,-1.16,-3.8],[cx,-1.16,-2.0],.62,.54,18);
      rod(m,p.heat,[cx,-1.16,-2.0],[cx,-1.16,-.9],.54,.46,18);
    }
  }
}
