// SPDX-License-Identifier: GPL-3.0-or-later
// Independent production A-series Ching-Kuo. Longitudinal coordinates are
// measured positive aft in the same body frame used by the flight runtime.
import * as T from "three";
import {batch,box,bulb,disc,foil,group,hoop,lerp,line,loft,quad,ring,rod,sectionPoint,station,
  verticalHinge,type Rib,type Station,type V,boxEnd} from "./geometry";
import {beside,RUDDER,socket,tongue} from "./travel";
import {forwardSkin,handed,openWell,wingBottomY} from "./bays";
import {smoothLoft} from "./sections";
import {BARREL,FIN,ChingKuoFinish} from "./chingkuo_finish";
import {idfGear} from "./chingkuo_gear";
import {clearIntakes,idfPropulsion,idfFrames} from "./chingkuo_interior";
import {idfCanopy,idfPilot} from "./chingkuo_cockpit";
import type {Animate,JetPose} from "./mechanics";
import shell from "../../data/shells/F-CK-1A.json";
import fleet from "../../data/fleet.json";
import landing from "../../data/gear/F-CK-1A.json";

const spec=fleet["F-CK-1A"];
const plan=spec.plan,wing=plan.ribs as Rib[];
const outline=(shell.barrel as Station[]).filter(q=>q[0]<=BARREL[1]);
const skin=smoothLoft(outline,5);
const deck=smoothLoft(shell.spine as Station[],5);
const labels=["centre barrel","forward body","aft fuselage","left root","right root","left wing","right wing",
  "port engine","starboard engine","left tailplane","right tailplane","fin","reserve fin","nose strut",
  "port strut","starboard strut"];

export class ChingKuo {
  readonly root=new T.Group();
  readonly parts=labels.map(label=>group(this.root,label));
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly finish=new ChingKuoFinish();
  private readonly actions:Animate[]=[];

  constructor(){
    this.root.name="F-CK-1A";
    this.fuselage();
    this.tail();
    for(const [i,s] of [-1,1].entries()){
      idfPropulsion(this.parts,this.finish,skin,i,s);
      this.panels(i,s);
      this.supports(i,s);
    }
    idfFrames(this.parts,this.finish,skin);
    this.actions.push(idfCanopy(this.parts[1],this.finish,false));
    idfPilot(this.parts[1],this.finish);
    for(let i=0;i<3;i++)this.actions.push(idfGear(this.parts[13+i],this.finish,i,skin));
    batch(this.root);
  }
  pose(state:JetPose){for(const f of this.actions)f(state);}

  private fuselage(){
    const [centre,front,aft]=this.parts,p=this.finish;
    const [a,b]=shell.seams;
    const paint=(carrier:T.Group,lo:number,hi:number)=>loft(carrier,p.hull,
      skin.filter(q=>q[0]>=lo&&q[0]<=hi),96,undefined,undefined,BARREL);
    const nose=paint(front,outline[0][0],a);
    const mid=paint(centre,a,b);
    clearIntakes(mid);
    paint(aft,b,BARREL[1]);
    const pitot=group(front,"pitot head",[0,-.639,-7.958]);
    rod(pitot,p.radome,[0,0,.054],[0,0,-.082],.025,.014,20);
    rod(pitot,p.steel,[0,0,-.078],[0,0,-.382],.014,.008,16);
    rod(pitot,p.chrome,[0,0,-.38],[0,0,spec.nose_m+7.958],.008,.004,16);
    for(let i=0;i<8;i++){
      const points=skin.filter(r=>r[0]>=-7.599&&r[0]<=-6.473).map(q=>sectionPoint(q,Math.PI*(i+.5)*.25));
      line(front,p.dark,points,.0023,5,1);
    }
    openWell(nose,[[-.296,.164,-4.832],[.296,.684,-2.561]]);
    for(const [i,leg] of landing.legs.entries()){
      const s=i===1?-1:1;
      const [x,,z]=leg.door.hinge;
      const d=leg.door.length*.5,y=x-s*leg.door.width;
      const cut=handed(s,[Math.min(s*x,s*y),-.756,z-d],[Math.max(s*x,s*y),i===0?-.053:.062,z+d]);
      openWell(i===0?nose:mid,cut,true);
    }
    for(const s of [-1,1]){
      const jaw=group(front,"static probes"),front_=group(front,"interrogator aerials");
      // Two short cones on each cheek right behind the radome.
      for(const [at,angle] of [[-6.41,1.47],[-6.35,1.66]]){
        const t=sectionPoint(station(skin,at),s*angle);
        rod(jaw,p.steel,[t[0]-s*.004,t[1],t[2]],[t[0]+s*.012,t[1],t[2]],.021,.017,18);
        rod(jaw,p.chrome,[t[0]+s*.012,t[1],t[2]],[t[0]+s*.095,t[1],t[2]],.013,.003,14);
      }
      // L-shaped air data probe, level with the blade aerials.
      const r=sectionPoint(station(skin,-5.62),s*.98),elbow:V=[r[0]+s*.050,r[1]+.062,r[2]-.030];
      rod(jaw,p.steel,[r[0]-s*.006,r[1]-.006,r[2]],elbow,.022,.013,16);
      bulb(jaw,p.steel,elbow,[.013,.013,.013],14);
      rod(jaw,p.blueMetal,elbow,[elbow[0],elbow[1]-.004,elbow[2]-.158],.012,.008,14);
      // Interrogator aerials, four in a row ahead of the windscreen: sloping
      // front, upright back. Positions from the head-on photograph of 1428.
      for(const x of [.080,.266]){
        const row=station(skin,-5.62),angle=Math.asin(x/row[1]),at=(z:number)=>sectionPoint(station(skin,z),s*angle);
        const front=at(-5.710),back=at(-5.552);
        const lean:V=[s*Math.sin(angle)*.30,Math.cos(angle),0];
        const base=(v:V,side:number):V=>[v[0]+side*.010*Math.cos(angle)-lean[0]*.004,v[1]-side*.010*Math.sin(angle)*s-lean[1]*.004,v[2]];
        const peak:V=[back[0]+lean[0]*.058,back[1]+lean[1]*.058,back[2]-.006];
        const crest:V=[back[0]+lean[0]*.055,back[1]+lean[1]*.055,back[2]-.075];
        const nose_=base(front,0);
        for(const side of [-1,1]){
          const foot=base(back,side),q:[V,V,V,V]=[nose_,foot,peak,crest];
          // Wound so that both cheeks face away from the blade.
          if(side>0)q.reverse();
          quad(front_,p.dark,q);
        }
        quad(front_,p.dark,[base(back,-1),base(back,1),peak,peak]);
        const pad=at(-5.63);
        bulb(front_,p.pale,[pad[0],pad[1]-.001,pad[2]],[.022,.005,.099],18).rotation.z=-s*angle*.82;
      }
      const q=sectionPoint(station(skin,-4.882),s*1.132);
      box(jaw,p.belly,q,[.023,.058,.438],.007);
      for(let i=0;i<5;i++)box(jaw,p.harness,[q[0]+s*.013,q[1],q[2]+.073*(i-2)],[.005,.03,.068]);
    }
    hoop(front,p.dark,station(skin,-6.473),.0038);
    for(const [part,lo,hi] of [[centre,-2.048,b],[aft,b,5.451]] as const){
      const strip=deck.filter(r=>r[0]>=lo&&r[0]<=hi);
      loft(part,p.upper,strip,38);
      for(const s of [-1,1])line(part,p.pale,strip.map(r=>sectionPoint(r,s*1.09)),.005,6,1);
    }
    // Flat blade on the keel behind the nose wheel bay.
    const keel=station(skin,-3.46)[2];
    box(front,p.dark,[0,keel-.022,-3.46],[.105,.052,.31],.012);
    const aerial=group(centre,"radio aerial");
    foil(aerial,p.dark,[[.449,.864,1.164,0,.027],[.712,1.104,1.18,0,.015],
      [.73,1.139,1.176,0,.009]],1,{vertical:true,uvScale:1.});
    for(const s of [-1,1]){
      const scoop=sectionPoint(station(skin,.208),s*.465);
      bulb(centre,p.blueMetal,scoop,[.075,.056,.229],19);
      disc(centre,p.cavity,[scoop[0],scoop[1]+.018,scoop[2]-.191],.045,25).rotation.x=Math.PI;
    }
  }

  private panels(i:number,s:number){
    const p=this.finish,root=this.parts[3+i],tip=this.parts[5+i],material=p.wings[i];
    const start=wing.findIndex(r=>r[0]===plan.flap_start_m);
    if(start<1 || wing[start][0]!==plan.slat_start_m)throw Error("Ching-Kuo: missing movable surface datum");
    const uv={uvScale:4.67,depthUV:6};
    const joint=wing.slice(0,start+1).map(r=>r.slice() as Rib);
    // The middle skin is continuous across the first working rib.
    // Keep the spanwise clearance only at the moving slat and flap
    // endplates. A full-height cut here exposed the rib and manifold.
    const fixedRoot=foil(root,material,joint,s,uv);
    // No buried root panel through the intake or the folded wheel.
    openWell(fixedRoot,handed(s,[.65,-.416,-1.568],[1.247,.341,1.297]));
    openWell(fixedRoot,handed(s,[.67,-.392,1.272],[.981,.379,2.693]));
    const strake=group(root,"leading edge extension");
    const wedge:Station[]=shell.strake.map(([z,width,y])=>{
      const inner=station(skin,z)[1];
      const b=Math.min(width-.048,inner*lerp(.317,.776,Math.max(0,Math.min(1,(z+5.32)/2.58))));
      const half=Math.max(.022,(width-b)*.5);
      const t=.016+.127*half;
      return [z,half,y-t,y+t,s*(width-half),.816];
    });
    const shape=smoothLoft(wedge,4);
    const shelf=loft(strake,p.strake,shape,44);
    openWell(shelf,handed(s,[.636,-.384,-.738],[1.244,.222,1.18]));
    const blade=group(strake,"formation strip");
    const mark=sectionPoint(station(wedge,-1.551),s*Math.PI*.488);
    bulb(blade,p.dark,mark,[.03,.035,.091],15);
    if(s<0){
      const housing=group(strake,"port service shroud");
      const pts:Station[]=[[-3.062,.055,.236,.322,-.81],[-3.012,.071,.217,.339,-.82],
        [-2.921,.089,.198,.355,-.833],[-2.654,.111,.174,.343,-.865],
        [-2.318,.103,.164,.312,-.885],[-1.836,.088,.15,.248,-.92]];
      const rows=smoothLoft(pts,5);
      loft(housing,p.dark,rows,32);
      const rim=pts[0];
      loft(housing,p.blueMetal,[rim,[-3.067,.052,.24,.319,-.81],[-3.061,.046,.245,.314,-.81],
        [-3.005,.043,.242,.317,-.812]],32);
      const mouth=disc(housing,p.cavity,[-.812,.279,-3.006],.045,28);
      mouth.rotation.y=Math.PI;mouth.scale.y=.866;
      for(let j=0;j<6;j++){
        const z=-2.947+.082*j;
        const edge=(theta:number,d:number):V=>{
          const v=sectionPoint(station(rows,z+.042*(theta-1.)),s*theta);
          return [v[0]-d*Math.sin(theta),v[1]+d*Math.cos(theta),v[2]];
        };
        const groove=Array.from({length:8},(_,i)=>edge(.275+i*.166,.001));
        line(housing,p.cavity,groove,.011,8,2);
        line(housing,p.blueMetal,groove.map(([x,y,z])=>[x-.001,y+.002,z+.013]),.005,7,2);
      }
    }
    // The forward extension and the service shroud overlap the root in
    // plan. Their forward ends belong to the removable pressure shell.
    const extensions:T.Mesh[]=[];
    strake.traverse(node=>{if(node instanceof T.Mesh)extensions.push(node);});
    const forward=group(this.parts[1],"forward strake");
    for(const piece of extensions)forwardSkin(piece,shell.seams[0],forward);
    for(const [part,ribs] of [[root,wing.slice(start,plan.division+1)],[tip,wing.slice(plan.division)]] as const){
      const inner=part===root;
      const fore=.135,aft=plan.hinge;
      foil(part,material,ribs,s,{...uv,...socket("F-CK-1A","leading edge",fore),
        ...socket("F-CK-1A",inner?"flap":"aileron",aft),
        openSpan:inner?[true,false]:undefined});
      const panel=(label:string,hinge:number)=>{
        const a=ribs[0],b=ribs.at(-1)!;
        const pin:V=[s*a[0],a[3],lerp(a[1],a[2],hinge)];
        const q=group(part,label,pin);
        q.userData.hinge=hinge;q.userData.side=s;
        q.userData.axis=new T.Vector3(b[0]-a[0],s*(b[3]-a[3]),s*(lerp(b[1],b[2],hinge)-pin[2])).normalize().toArray();
        const blade=ribs.map(r=>r.slice() as Rib);
        const trim=(which:number,adjacent:number,dx:number)=>{
          const first=blade[which],near=blade[adjacent];
          const t=dx/Math.abs(near[0]-first[0]);
          blade[which]=first.map((v,j)=>lerp(v,near[j],t)) as Rib;
        };
        if(inner){
          trim(0,1,.003);
          trim(blade.length-1,blade.length-2,.002);
        }else{
          trim(0,1,.002);trim(blade.length-1,blade.length-2,.013);
        }
        foil(q,material,blade,s,{...uv,free:beside("F-CK-1A",label),pivot:pin,...tongue("F-CK-1A",label,hinge)});
      };
      panel("leading edge",fore);
      panel(inner?"flap":"aileron",aft);
      // Inspection and broken-panel views retain the actual spars.
      const truss=group(part,"wing ribs");truss.userData.internals=true;
      for(const [j,r] of ribs.entries()){
        const x=s*(r[0]+(j===ribs.length-1?-.013:.012));
        rod(truss,p.blueMetal,[x,r[3],lerp(r[1],r[2],boxEnd(r,fore))],[x,r[3],lerp(r[1],r[2],boxEnd(r,aft))],
          r[4]*.131,r[4]*.081,9);
        if(!j)continue;
        const prev=ribs[j-1];
        for(const f of [.203,.619])rod(truss,p.well,
          [s*prev[0],prev[3],lerp(prev[1],prev[2],f)],[s*(r[0]-.009),r[3],lerp(r[1],r[2],f)],
          Math.min(.019,prev[4]*.119),Math.min(.019,r[4]*.11),10);
      }
    }
    const end=wing.at(-1)!;
    const rail=group(tip,"tip",[s*end[0],end[3],1.43]);rail.userData.followsWing=true;
    box(rail,p.upper,[s*.025,.003,.013],[.064,.101,1.52],.024);
    box(rail,p.dark,[s*.058,0,.011],[.012,.043,1.44],.005);
    const lamp=group(rail,"lamp",[s*.025,.006,-.752]);
    bulb(lamp,s>0?p.starboard:p.port,[0,0,0],[.033,.039,.042],15).userData.live=true;
    const tipCap=group(rail,"wingtip insulator");
    bulb(tipCap,p.pale,[s*.025,0,.771],[.029,.045,.065]);
    // The small chordwise projections ahead of the pylons are fixed
    // fairings. They are independent of the slat hinge.
    const nozzle=group(root,"air data vane",[s*1.351,.174,-1.207]);
    bulb(nozzle,p.dark,[0,0,-.059],[.043,.043,.103],16);
    rod(nozzle,p.steel,[0,0,-.135],[0,0,-.204],.014,.008,12);
  }

  private supports(index:number,s:number){
    const p=this.finish;
    for(const k of [index,index+2,index+4,index+6]){
      const pos=spec.stations[k] as V;
      const part=k>=6?this.parts[0]:this.parts[(k<2?3:5)+index];
      const station_=group(part,"station",pos);
      station_.userData.pylon=k;station_.userData.followsWing=k<6;
      if(k<4){
        const y=wingBottomY(wing,Math.abs(pos[0]),pos[2])!;
        const h=y-pos[1];
        const ribs:Station[]=[[-.562,.023,.061,.114],[-.44,.046,.069,.66*h],
          [-.292,.044,.081,h],[.341,.043,.083,h],[.54,.028,.101,h*.68]];
        loft(station_,p.pale,ribs,17);
        box(station_,p.dark,[0,.087,0],[.084,.035,1.117],.008);
      }else if(k<6){
        box(station_,p.pale,[-s*.093,.014,.41],[.074,.071,1.251],.011);
        for(const z of [-.088,.486,.877])
          rod(station_,p.steel,[-s*.119,.013,z],[-s*.064,.018,z],.024,.022,14);
      }else{
        const floor=station(skin,pos[2])[2];
        const top=floor-pos[1];
        box(station_,p.upper,[0,.5*top+.053,0],[.097,top-.099,1.241],.014);
        box(station_,p.dark,[0,.112,0],[.105,.044,1.763],.012);
        for(const z of [-.441,.441]){
          box(station_,p.belly,[0,top-.038,z],[.234,.091,.137],.015);
          rod(station_,p.blueMetal,[-.079,.12,z],[.079,.12,z],.022,.02,16);
        }
      }
      group(station_,"store").userData.slot=k;
    }
    const socket=group(this.parts[2],"stabilator bearing");
    const pin=shell.tailPin;
    const root:V=[s*pin[0],pin[1],pin[2]];
    const axle=new T.Vector3(1,s*shell.tailSlope,0).normalize();
    rod(socket,p.blueMetal,[s*.999,.094,root[2]],[s*1.24,.062,root[2]],.071,.053,26);
    rod(socket,p.steel,[s*1.125,.077,root[2]],[s*1.186,.069,root[2]],.086,.076,28);
    const pivot=group(this.parts[9+index],"stabilator",root);
    pivot.userData.axis=axle.toArray();pivot.userData.side=s;
    foil(pivot,p.upper,shell.tailplane as Rib[],s,{pivot:root,uvScale:3.201,chordUV:true});
    this.actions.push(state=>{pivot.setRotationFromAxisAngle(axle,state.pitch*.336);});
    // Split speed brake: the two leaves on each side share a transverse
    // pivot between the exhaust and the all-moving horizontal tail.
    const spine=group(this.parts[2],"brake carrier",[1.011*s,.022,4.613]);
    box(spine,p.upper,[0,0,-.533],[.225,.143,1.116],.049);
    rod(spine,p.steel,[-.109,0,0],[.109,0,0],.039,.039,21);
    for(const sign of [-1,1]){
      const leaf=group(spine,"dorsal brake",[0,sign*.023,0]);
      leaf.userData.side=sign;leaf.userData.axis=[1,0,0];leaf.userData.extension=.884;
      const ribs:Rib[]=[[.015,.039,.711,sign*.019,.044],[.083,.041,.781,sign*.019,.048],
        [.122,.05,.654,sign*.022,.034],[.143,.061,.386,sign*.022,.026]];
      foil(leaf,sign>0?p.upper:p.belly,ribs,s,{uvScale:.21,chordUV:true});
      const keeper=group(leaf,"brake linkage");
      for(const x of [.047,.103])
        rod(keeper,p.steel,[s*x,sign*.012,.042],[s*x,sign*.009,.471],.008,.006,10);
      this.actions.push(state=>{leaf.rotation.x=-sign*.884*state.speedBrake;});
    }
  }

  private tail(){
    const p=this.finish,base=this.parts[11],tail=this.parts[2];
    const [fraction,bottom,top]=shell.rudder;
    const rudder=verticalHinge(base,p.fin,p.steel,shell.fin as Rib[],1,fraction,bottom,top,FIN,undefined,RUDDER);
    const axis=new T.Vector3(...rudder.userData.axis as V).normalize();
    this.actions.push(state=>{rudder.setRotationFromAxisAngle(axis,state.yaw*.417);});
    const cap=group(base,"fin cap");
    bulb(cap,p.dark,[0,2.947,4.466],[.043,.029,.136],22);
    const light=group(cap,"beacon");
    bulb(light,p.port,[0,2.969,4.484],[.017,.013,.032],15).userData.live=true;
    for(const s of [-1,1]){
      const lift=group(tail,"tail fairing");
      foil(lift,p.upper,[[.859,2.408,4.612,.053,.209],[1.046,2.516,4.612,.041,.177],
        [1.135,2.594,4.455,.036,.144],[1.197,2.744,4.032,.031,.111]],s,{uvScale:1.21});
      box(lift,p.dark,[s*1.102,-.147,3.232],[.037,.077,.34],.009);
      for(let i=0;i<4;i++)box(lift,p.harness,[s*1.122,-.147,3.232+(i-1.5)*.072],[.003,.041,.056],.001);
    }
    const beam=group(tail,"tail cone");
    loft(beam,p.blueMetal,[[4.264,.13,-.415,.422],[4.984,.039,-.345,.455],
      [5.432,.041,-.232,.361],[5.609,.031,-.123,.298],[5.616,.024,-.105,.280],[5.618,.0004,.087,.088]],24);
    const tailLight=group(tail,"beacon",[0,.512,5.452]);
    bulb(tailLight,p.white,[0,0,0],[.032,.028,.021],18);
    const hook=group(tail,"runway hook");
    rod(hook,p.dark,[0,-.437,3.455],[0,-.411,5.183],.032,.025);
    box(hook,p.pale,[0,-.419,5.187],[.109,.085,.187],.024);
    ring(hook,p.steel,[0,-.428,5.213],.049,.013,22).rotation.y=Math.PI/2;
  }
}
