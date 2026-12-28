// SPDX-License-Identifier: GPL-3.0-or-later
// Independently fitted single-seat J-10A. Body axes are right/up/aft in
// metres. The shell, front wing bearings and wheel paths also feed contact.
import * as T from "three";
import fleet from "../../data/fleet.json";
import planforms from "../../data/planforms.json";
import shell from "../../data/shells/J-10A.json";
import gear from "../../data/gear/J-10A.json";
import {batch,box,bulb,clamp,foil,group,hoop,lerp,line,loft,quad,ring,rod,vec,
  sectionPoint,station,verticalHinge,type Rib,type Station,type V} from "./geometry";
import {handed,openSlot,openWell,profilePanel,sectionY,loftSection,stationBottomY,wingBottomY,type PanelRow} from "./bays";
import {smoothLoft} from "./sections";
import type {Animate,JetPose} from "./mechanics";
import {DragonFinish} from "./firebird_finish";
import {dragonGear,dragonSill,noseSill,wheelSlot} from "./firebird_gear";
import {dragonCanopy,dragonSeat} from "./firebird_cockpit";
import {dragonInterior,dragonNozzle} from "./firebird_interior";

const spec=fleet["J-10A"],wing=planforms["J-10A"];
const plan=wing.ribs as Rib[];
const shells=shell.barrel as Station[];
const seam=shell.seams;
const limits:[number,number]=[-8.43,5.57];
const steps=80;
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","AL-31FN","unused port","left foreplane","right foreplane","vertical tail",
  "unused fin","nose strut","left strut","right strut"];

// The canopy, dorsal spine and inlet are independent skins. Their combined
// section is recorded in the contact envelope. Cut the pressure cell in the
// upper barrel instead of allowing the instrument panel to pierce the shell.
const hull=smoothLoft(shells.slice(2,-1).map(row=>{
  const [z,w,b,t,x=0,k=1]=row;
  let top=t,lo=b;
  if(z>=-6.45 && z<1.82)top=Math.min(t,.735+.043*Math.exp(-((z+1.8)**2)*.21));
  if(z>=-5.572 && z< -2.15){
    const t=clamp((z+4.802)/2.63);
    lo=lerp(-.124,-.758,t*t*(3.-2.*t));
  }
  return [z,w,lo,top,x,k] as Station;
}),4);
const intake=smoothLoft(shell.intake as Station[],4);
function ventral(x:number,z:number){
  const values=[stationBottomY(hull,x,z),stationBottomY(intake,x,z),wingBottomY(plan,Math.abs(x),z)]
    .filter((q):q is number=>q!==null);
  if(!values.length)throw new Error("Unbounded J-10A door at "+x+","+z);
  return Math.min(...values);
}

function fanBearing(p:DragonFinish,parent:T.Group,pin:V,side:number){
  const bearing=group(parent,"foreplane journal",pin);
  const along=(d:number):V=>[side*d,d*shell.tailSlope,0];
  rod(bearing,p.steel,along(-.224),along(.101),.061,.061,28);
  rod(bearing,p.slate,along(-.206),along(-.009),.116,.079,32);
  rod(bearing,p.dark,along(-.009),along(.019),.077,.074,32);
  for(const d of [-.106,-.018])ring(bearing,p.dark,along(d),.048,.006).rotation.y=Math.PI/2;
  // A fixed fairing surrounds the journal. Leave room for the root's
  // radial excursion when the inclined bearing turns under load.
  foil(parent,p.slate,[[.495,-4.382,-2.118,.377,.184],
      [.648,-4.358,-2.135,.401,.155],[.754,-4.302,-2.157,.413,.13],
      [.804,-4.257,-2.186,.419,.114]],side);
  for(const dz of [-.152,.152]){
    const centre=along(-.019);
    rod(bearing,p.steel,[centre[0],centre[1]+.037,dz],[centre[0],centre[1]-.037,dz],.008,.008,10);
  }
}

function brake(parent:T.Group,p:DragonFinish,skin:T.Mesh,side:number,upper:boolean):Animate {
  const fore=upper?4.046:4.012,aft=upper?5.128:5.052;
  const lo=upper?.196:.065,hi=upper?.543:.489;
  const sense=upper?1:-1;
  const opening=handed(side,[lo-.006,upper?.19:-.97,fore-.005],[hi+.006,upper?1.055:-.18,aft+.005]);
  openWell(skin,opening);
  const profile=(extra:number)=>{
    const grid:PanelRow[]=[];
    for(let j=0;j<=28;j++){
      const z=lerp(fore-extra,aft+extra,j/28),section=loftSection(hull,steps,z,side);
      const row:PanelRow={z,pts:[],nrm:[]};
      for(let i=0;i<=14;i++){
        const x=side*lerp(lo-extra,hi+extra,i/14);
        const y=sectionY(section,x,upper);
        const slope=(sectionY(section,x+.001,upper)-sectionY(section,x-.001,upper))/.002;
        const length=Math.hypot(1.,slope);
        row.pts.push([x,y]);
        row.nrm.push([-sense*slope/length,sense/length]);
      }
      grid.push(row);
    }
    return grid;
  };
  const rows=profile(0);
  // A straight hinge tangent to the leading contour seats both bearings
  // outside the convex shell. A horizontal hinge through the middle of
  // this curved skin drives its inboard corner through the fuselage.
  const edge=rows[0].pts;
  const slope=(edge[14][1]-edge[0][1])/(edge[14][0]-edge[0][0]);
  const y=sense*Math.max(...edge.map(([x,h])=>sense*(h-slope*(x-edge[7][0]))));
  const pivot:V=[edge[7][0],y+sense*.004,fore];
  const axis=new T.Vector3(1,slope,0).normalize();
  const panel=group(parent,"dorsal brake",pivot);
  panel.userData.side=sense;
  panel.userData.extension=upper?.884:.721;
  panel.userData.axis=axis.toArray();
  profilePanel(panel,p.slate,p.wall,pivot,rows,.013,.0018);
  // Carry the return flanges under the full rim of the opening, including
  // the relief for the rotating panel. Keep the actuator well closed.
  const seat=group(parent,"brake saddle",pivot);
  const frame=profile(.009);
  const ribs=frame.map(r=>({z:r.z,nrm:r.nrm,pts:r.pts.map(([x,y])=>[x,y-.081*sense] as [number,number])}));
  profilePanel(seat,p.cavity,p.wall,pivot,ribs,.007,0.);
  for(const edge of [0,14]){
    for(let j=1;j<frame.length;j++){
      const a=frame[j-1],b=frame[j];
      const [x,y]=a.pts[edge],v=b.pts[edge][1];
      quad(parent,p.wall,[[x,y,a.z],[x,v,b.z],[x,v-.081*sense,b.z],[x,y-.081*sense,a.z]]);
    }
  }
  for(const end of [0,frame.length-1]){
    const r=frame[end];
    for(let k=0;k<14;k++){
      const [x,y]=r.pts[k],[u,v]=r.pts[k+1];
      quad(parent,p.wall,[[x,y,r.z],[u,v,r.z],[u,v-.081*sense,r.z],[x,y-.081*sense,r.z]]);
    }
  }
  for(const k of [3,11]){
    const point=(x:number):V=>[x,pivot[1]+slope*(x-pivot[0]),fore];
    const x=edge[k][0];
    rod(parent,p.steel,point(x-.021),point(x+.021),.009,.009,10);
    const path=rows.slice(2,-2).map(r=>[r.pts[k][0]-pivot[0],r.pts[k][1]-pivot[1]-.022*sense,r.z-fore] as V);
    line(panel,p.dark,path,.006,6,1);
  }
  const mount=(i:number,depth:number):V=>[
    0,rows[i].pts[7][1]-pivot[1]-sense*depth,rows[i].z-fore];
  const base=mount(24,.053),eye=mount(10,.039);
  const stroke=sense*panel.userData.extension;
  const barrel=group(seat,"brake cylinder",base),piston=group(seat,"brake piston",eye);
  const sleeve=.414,shaft=.399;
  for(const joint of [barrel,piston]){
    joint.userData.motion={base,eye,stroke,minLength:sleeve+.014,maxLength:sleeve+shaft-.024};
    joint.userData.axis=axis.toArray();
  }
  for(const [at,point] of [[seat,base],[panel,eye]] as const){
    const a=vec(point).addScaledVector(axis,-.043),b=vec(point).addScaledVector(axis,.043);
    rod(at,p.steel,a.toArray(),b.toArray(),.013,.013,12);
    for(const x of [-.038,.038]){
      const loc=vec(point).addScaledVector(axis,x);
      rod(at,p.frame,loc.toArray(),loc.add(new T.Vector3(0,(at===panel?1:-1)*sense*.031,0)).toArray(),.009,.012,9);
    }
  }
  rod(barrel,p.steel,[0,0,0],[0,sleeve,0],.021,.018,14);
  rod(barrel,p.dark,[0,sleeve-.016,0],[0,sleeve,0],.022,.022,14);
  rod(piston,p.chrome,[0,-shaft,0],[0,0,0],.011,.011,14);
  return s=>{
    panel.setRotationFromAxisAngle(axis,-stroke*s.speedBrake);
    piston.position.copy(vec(eye).applyQuaternion(panel.quaternion));
    barrel.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),piston.position.clone().sub(barrel.position).normalize());
    piston.quaternion.copy(barrel.quaternion);
  };
}

export class Firebird {
  readonly root=new T.Group();
  readonly parts=names.map(n=>group(this.root,n));
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  readonly finish=new DragonFinish();
  readonly motions:Animate[]=[];
  constructor(){
    this.root.name="J-10A";
    if(this.eye.some((v,i)=>Math.abs(v-shell.eye[i])>.0001))throw Error("Regenerate the J-10A pilot reference");
    this.barrel();
    this.inlet();
    this.surfaces();
    this.tail();
    this.motions.push(dragonCanopy(this.parts[1],this.finish,[0,0,0],false,hull));
    dragonSeat(this.parts[1],this.finish,this.eye);
    dragonNozzle(this.parts[7],this.finish);
    dragonInterior(this.parts,this.finish,hull,plan);
    for(let i=0;i<3;i++)this.motions.push(dragonGear(this.parts[13+i],this.finish,i,ventral));
    batch(this.root);
  }
  pose(state:JetPose){for(const fn of this.motions)fn(state);}

  private barrel(){
    const [body,nose,aft]=this.parts,p=this.finish;
    const arc:[number,number]=[-Math.PI,Math.PI];
    const segment=(part:T.Group,start:number,end:number,coat=p.body)=>
      loft(part,coat,hull.filter(r=>r[0]>=start&&r[0]<=end),steps,arc,[0,0,0],limits);
    segment(nose,hull[0][0],-6.91,p.radome);
    const front=segment(nose,-6.91,seam[0]);
    const centre=segment(body,seam[0],seam[1]);
    const tail=segment(aft,seam[1],hull.at(-1)![0]);
    openWell(front,[[-.315,.526,-5.971],[.315,.936,-3.923]]);
    // The curved intake starts below the pressure cell. Trim the lower
    // return of the barrel where it would otherwise cross the flow path.
    openWell(front,[[-.519,-.691,-4.785],[.519,.052,seam[0]]],true);
    for(const skin of [front,centre])
      openWell(skin,[[-.244,-.955,-4.1475],[.244,-.183,-2.4945]],true);
    for(const s of [-1,1]){
      openWell(centre,handed(s,[.025,-.955,-.662],[1.089,-.215,1.018]),true);
      this.motions.push(brake(aft,p,tail,s,true),brake(aft,p,tail,s,false));
    }
    // Pitot base and pressure vanes are separate from the grey radome.
    rod(nose,p.radome,[0,.054,-8.429],[0,.054,-8.522],.046,.024,24);
    rod(nose,p.steel,[0,.054,-8.515],[0,.054,-8.826],.025,.017,20);
    rod(nose,p.chrome,[0,.054,-8.822],[0,.054,spec.nose_m],.017,.0043,16);
    hoop(nose,p.dark,station(hull,-6.91),.0054);
    for(const s of [-1,1]){
      rod(nose,p.dark,[s*.427,.009,-6.917],[s*.564,.003,-6.872],.017,.007);
      const fair=group(nose,"angle vane",[s*.551,.017,-6.748]);
      bulb(fair,p.light,[0,0,0],[.024,.029,.086]);
      rod(fair,p.steel,[0,0,0],[s*.047,0,-.074],.006,.003,8);
      bulb(nose,p.light,[s*.647,.284,-3.973],[.068,.053,.189]);
    }
    const spine=smoothLoft([
      [-3.498,.235,.545,1.12],[-3.22,.245,.547,1.104],
      [-2.72,.256,.550,1.098],[-2.15,.259,.565,1.067],[-1.73,.231,.578,1.021],
      [-1.19,.215,.615,.951],[-.77,.193,.655,.912],[-.16,.164,.708,.864],
      [.65,.117,.715,.813],[1.28,.111,.734,.794],[1.82,.094,.729,.791]
    ],4);
    loft(nose,p.slate,spine.slice(0,5),32);
    loft(body,p.slate,spine.slice(4),32);
    for(const s of [-1,1]){
      line(body,p.light,spine.slice(4,-1).map(r=>sectionPoint(r,s*.74)),.0045,6,1);
      rod(nose,p.steel,[.278*s,.615,-3.473],[.279*s,.895,-3.60],.015,.012);
    }
    box(body,p.slate,[0,1.053,-1.264],[.037,.271,.119],.008).rotation.x=-.104;
    const aerial=group(body,"dorsal blade");
    foil(aerial,p.light,[[.717,-.963,-.596,0,.049],[1.088,-.73,-.575,0,.016]],1,{vertical:true,uvScale:1.1});
    for(const z of [seam[0],seam[1],5.465]){
      // The forward joint stops at the walls of the nose-wheel well.
      // A full hoop would saw through the strut as the leg moved aft.
      const end=z<0?Math.PI-.274:Math.PI;
      hoop(z<0?nose:aft,p.dark,station(hull,z),.004,-end,end);
    }
  }

  private inlet(){
    const [core,nose]=this.parts,p=this.finish;
    const duct=group(nose,"intake duct");
    const flare=(surface:T.Mesh)=>{
      const geo=surface.geometry;
      const pos=geo.attributes.position;
      for(let i=0;i<pos.count;i++){
        const z=pos.getZ(i),y=pos.getY(i);
        const lip=clamp((-y-.217)/.514)*.466*clamp(1.-(z+5.444)/1.04);
        pos.setZ(i,z+lip);
      }
      geo.computeVertexNormals();
    };
    const arc:[number,number]=[-Math.PI,Math.PI];
    for(const [part,rows] of [[duct,intake.filter(r=>r[0]<=seam[0])],
          [core,intake.filter(r=>r[0]>=seam[0])]] as const){
      const lower=loft(part,p.belly,rows,64,arc,[0,0,0],limits);
      flare(lower);
      openWell(lower,[[-.244,-.956,-4.1475],[.244,-.331,-2.4945]],true);
    }
    const lip=intake[0];
    const inner:Station[]=[[-5.441,.579,-.701,-.269,0,.356],
      [-5.215,.562,-.689,-.246,0,.375],[-4.802,.546,-.589,-.184,0,.403],
      [-4.314,.537,-.193,.024,0,.496],[-4.066,.543,-.145,.071,0,.498],
      [-3.614,.547,-.138,.104,0,.532],[-3.22,.559,-.132,.189,0,.61],
      [-2.661,.552,-.146,.304,0,.685],[-1.876,.526,-.149,.386,0,.77],
      [-1.241,.489,-.188,.403,0,.88],[-.26,.435,-.202,.453,0,.94],
      [.747,.461,-.279,.494,0,.98],[1.584,.481,-.393,.565],[2.091,.486,-.4,.572]];
    flare(loft(duct,p.steel,[lip,inner[0]],64));
    const channel=smoothLoft(inner,4);
    flare(loft(duct,p.wall,channel.slice(0,5),64));
    flare(loft(duct,p.cavity,channel.slice(4,25),64));
    loft(group(core,"intake duct"),p.cavity,channel.slice(24),64);
    // Fixed separator and six supporting struts precede the movable
    // internal ramp. They do not rotate through the cowl lip.
    box(duct,p.dark,[0,-.21,-5.321],[1.134,.018,.427],.008);
    rod(duct,p.steel,[-.559,-.205,-5.529],[.559,-.205,-5.529],.006,.006,12);
    const ramp=group(duct,"inlet cowl",[0,-.311,-5.303]);
    ramp.userData.engine=0;
    ramp.userData.extension=-.11;
    box(ramp,p.wall,[0,0,.273],[.977,.019,.546],.008);
    rod(ramp,p.steel,[-.503,0,0],[.503,0,0],.012,.012,16);
    for(const side of [-1,1]){
      for(let j=0;j<3;j++){
        const x=(.128+j*.194)*side;
        const y=stationBottomY(hull,x,-5.251)??0.;
        rod(duct,p.light,[x,-.209,-5.354],[x,y+.016,-5.329],.011,.009,9);
        rod(duct,p.frame,[x,-.209,-5.353],[x,y+.009,-5.223],.006,.008,7);
      }
      const cheek=group(duct,"intake shoulder");
      loft(cheek,p.slate,[[-5.128,.012,-.25,-.222,.582*side,.778],
        [-4.714,.055,-.235,.094,.556*side,.77],[-4.047,.078,-.18,.188,.56*side,.75],
        [-3.228,.092,-.144,.212,.566*side,.85]],21);
    }
    const n=gear.legs[0].door;
    noseSill(nose,p,ventral);
    const tub=group(this.parts[13],"forward wheel bay");
    const z=n.hinge[2];
    box(tub,p.cavity,[0,-.185,z],[.469,.018,n.length-.012]);
    for(const s of [-1,1]){
      box(tub,p.wall,[s*.237,-.435,z],[.010,.482,n.length-.013]);
      for(const f of [-.35,-.17,.03,.22,.37]){
        rod(tub,p.strut,[s*.228,-.193,z+n.length*f],[s*.228,-.676,z+n.length*f],.006,.006,8);
      }
      box(tub,p.wall,[0,-.448,z+s*(n.length*.5-.005)],[.47,.504,.012]);
    }
  }

  private surfaces(){
    const p=this.finish;
    for(const [i,side] of [-1,1].entries()){
      const inner=this.parts[3+i],outer=this.parts[5+i];
      const material=p.planes[i],cut=wing.division;
      const slices=[plan.slice(0,cut+1),plan.slice(cut)];
      for(const [part,rows] of [[inner,slices[0]],[outer,slices[1]]] as const){
        const fixed=foil(part,material,rows,side,{front:.116,rear:wing.hinge-.0014,uvScale:4.875,chordUV:true});
        if(part===inner){
          openSlot(fixed,handed(side,[.024,-.955,-.662],[1.674,-.285,1.018]),side,wheelSlot);
        }
        // Recessed hinge webs keep the two control gaps closed in a
        // vertical view. Their material follows the fixed wing carrier.
        for(const [u,margin] of [[.115,.001],[wing.hinge,.0014]]){
          const recessed=rows.map(row=>[...row.slice(0,4),row[4]*.82] as Rib);
          const web=foil(part,p.dark,recessed,side,{front:u-margin,rear:u+margin,uvScale:4.875,chordUV:true});
          if(part===inner&&u<.3)
            openSlot(web,handed(side,[.024,-.955,-.662],[1.674,-.285,1.018]),side,wheelSlot);
        }
        const mov=(label:string,start:number,end:number,hinge:number)=>{
          const a=rows[0],b=rows.at(-1)!;
          const at:V=[side*a[0],a[3],lerp(a[1],a[2],hinge)];
          const panel=group(part,label,at);
          panel.userData.hinge=hinge;
          panel.userData.side=side;
          panel.userData.axis=new T.Vector3(b[0]-a[0],side*(b[3]-a[3]),
            side*(lerp(b[1],b[2],hinge)-at[2])).normalize().toArray();
          foil(panel,material,rows,side,{pivot:at,front:start,rear:end,uvScale:4.875,chordUV:true});
        };
        mov("leading edge",0,.114,.115);
        mov(part===inner?"flap":"aileron",wing.hinge+.0014,1.,wing.hinge);
      }
      const edge=plan.at(-1)!;
      const cap=group(outer,"tip",[side*edge[0],edge[3],(edge[1]+edge[2])*.5]);
      cap.userData.followsWing=true;
      bulb(cap,p.slate,[0,0,0],[.036,.023,.296],24);
      const lamp=bulb(cap,i?p.starboard:p.port,[side*.017,.009,-.133],[.018,.012,.041]);
      lamp.userData.live=true;
      const pin:V=[side*shell.tailPin[0],shell.tailPin[1],shell.tailPin[2]];
      const plane=this.parts[9+i],bearing=group(plane,"stabilator",pin);
      bearing.userData.side=side;
      bearing.userData.axis=[1.,side*shell.tailSlope,0];
      foil(bearing,p.slate,shell.tailplane as Rib[],side,{pivot:pin,uvScale:2.207});
      fanBearing(p,plane,pin,side);
      const axis=new T.Vector3(...bearing.userData.axis as V).normalize();
      this.motions.push(s=>{bearing.setRotationFromAxisAngle(axis,s.pitch*.32);});
      for(let k=i;k<spec.stations.length;k+=2){
        const point=spec.stations[k] as V;
        const carrier=side*point[0]<plan[cut][0]?inner:outer;
        const bracket=group(carrier,"station",point);
        bracket.userData.pylon=k;
        bracket.userData.followsWing=true;
        const hook=group(bracket,"store");hook.userData.slot=k;
        const y=wingBottomY(plan,Math.abs(point[0]),point[2])??-.38;
        const h=Math.max(.1,y-point[1]);
        box(bracket,p.slate,[0,h*.5+.037,0],[.068,h-.039,.894],.015);
        box(bracket,p.dark,[0,.038,0],[.085,.046,1.014],.009);
      }
    }
    for(const [i,leg] of gear.legs.entries()){
      if(!i)continue;
      const side=i===1?-1:1;
      dragonSill(this.parts[2+i],p,side,ventral);
      const cell=group(this.parts[13+i],"main wheel well");
      const z=leg.door.hinge[2];
      box(cell,p.wall,[side*.452,-.181,z],[.799,.016,1.649]);
      for(const edge of [-1,1]){
        const end=z+edge*(leg.door.length*.5-.01);
        for(let j=0;j<24;j++){
          const a=side*(.057+j*.032),b=a+side*.032;
          quad(cell,p.wall,[[a,-.184,end],[b,-.184,end],
            [b,ventral(b,end)+.042,end],[a,ventral(a,end)+.042,end]]);
        }
      }
      box(cell,p.wall,[side*.016,-.435,z],[.011,.498,1.659]);
      for(let j=0;j<7;j++)rod(cell,p.steel,[side*.07,-.196,z-.712+j*.237],[side*.737,-.196,z-.712+j*.237],.008,.008,8);
    }
  }

  private tail(){
    const p=this.finish,base=this.parts[11],aft=this.parts[2];
    const [fraction,bottom,top]=shell.rudder;
    const control=verticalHinge(base,p.fin,p.dark,shell.fin as Rib[],1,fraction,bottom,top,[1.53,11.54]);
    const axis=new T.Vector3(...control.userData.axis as V).normalize();
    this.motions.push(s=>{control.setRotationFromAxisAngle(axis,s.yaw*.33);});
    const fair=smoothLoft([[1.645,.013,.781,.795],[2.298,.174,.717,.96],[2.941,.213,.709,1.137],
      [3.419,.196,.713,1.225],[5.409,.146,.689,1.245],[6.258,.145,.922,1.296],
      [6.712,.123,.915,1.293],[6.871,.102,1.021,1.231],[6.93,.017,1.093,1.141]],4);
    loft(aft,p.slate,fair,36);
    ring(aft,p.dark,[0,1.122,6.794],.122,.008,32);
    box(base,p.slate,[0,3.34,6.578],[.126,.286,1.186],.048);
    box(base,p.dark,[0,3.322,7.144],[.109,.248,.079],.029);
    const lamp=bulb(base,p.port,[0,3.477,6.572],[.022,.013,.037],12);
    lamp.userData.live=true;lamp.userData.beacon=true;
    for(const side of [-1,1]){
      const web=group(aft,"tail fillet");
      foil(web,p.slate,[[.481,3.523,6.091,-.347,.128],[.744,3.603,6.112,-.368,.101],
          [1.044,3.91,6.095,-.371,.058],[1.089,3.967,6.047,-.377,.033]],side,{uvScale:1.1});
      const blade=group(aft,"ventral fin");
      foil(blade,p.light,shell.ventral as Rib[],side,{vertical:true,uvScale:1.15});
      line(blade,p.slate,[[side*.84,-.372,3.956],[side*.84,-.372,4.65],[side*.84,-.372,5.621]],.021);
    }
  }
}
