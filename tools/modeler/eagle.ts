// SPDX-License-Identifier: GPL-3.0-or-later
// Original single-seat Eagle exterior. Stations in metres, right/up/aft.
// Station choices and registration to the simulation are in docs/geometry.md.
import * as T from "three";
import {batch,box,bulb,clamp,clearEnds,disc,foil,group,hoop,lerp,line,loft,mesh,quad,ring,rod,type Paint,
        sectionPoint,station,surface,tau,verticalHinge,type V,type Rib,type Station,boxEnd,ribsBetween} from "./geometry";
import {beside,besidePod,RUDDER,socket,tongue} from "./travel";
import {openWell,handed,noseWell,stationBottomY} from "./bays";
import {eagleBrake} from "./eagle_brake";
import {ductClearance} from "./fuel_bay_structure";
import {smoothLoft} from "./sections";
import {eagleCanopy} from "./eagle_canopy";
import {aftBay,eagleSeat} from "./eagle_seat";
import {jetPipe,landingGear,type Animate,type JetPose} from "./mechanics";
import {equipment} from "./aircraft";
import {Paints} from "./livery";
import fleet from "../../data/fleet.json";
import shape from "../../data/shells/F-15C.json";
import bays from "../../data/tank-plans.json";

const spec=fleet["F-15C"];
const span=spec.span_m*.5, plan=spec.plan, wing=plan.ribs as Rib[];
const barrel=shape.barrel as Station[], rows=smoothLoft(barrel,4);
const bodyRange:[number,number]=[barrel[0][0],barrel.at(-1)![0]];
const labels=["keel","forward body","aft deck","left wing box","right wing box","left wing","right wing",
  "left nacelle","right nacelle","left tailplane","right tailplane","left fin","right fin","nose leg","port leg","starboard leg"];

// The top lip leads the lower lip. Continue the slope through the inner
// wall so that the view through the inlet reaches the compressor.
function slopingIntake(m:T.Mesh,end=-2.89){
  const p=m.geometry.getAttribute("position");
  for(let i=0;i<p.count;++i){
    const z=p.getZ(i);
    const lower=clamp((shape.cowl.lipTop-p.getY(i))/shape.cowl.lipDepth);
    p.setZ(i,z+shape.cowl.lipSweep*lower*clamp((end-z)/(end+5.505)));
  }
  m.geometry.computeVertexNormals();
}

// The collar turns about this height, and its rings shrink towards it.
const axisY=shape.cowl.hinge[1];

// Tipping the cowl slides the chin back into the fixed nacelle. The rear edge
// laps 3 to 7 mm inside it, so the two skins never cut each other.
const lap=(y:number,fair=1)=>1-.008*fair*clamp((axisY+.07-y)/.15);

// The swept collar squeezes two metres of section into the last forearm of
// the chin. Taking the rings as they come turned a gentle taper into a step
// with a hard glint along it. Each line along the collar now fairs from the
// lip to the bearing, by as much as the sweep has shortened it. The curve is
// a fit between those two measured outlines and arrives flush at the bearing.
function fairCollar(m:T.Mesh,end:number,steps=56){
  const p=m.geometry.getAttribute("position"),n=steps+1,last=p.count-n;
  const at=(i:number)=>[p.getX(i),p.getY(i),p.getZ(i)];
  const lip=Array.from({length:n},(_,j)=>at(j)),rear=Array.from({length:n},(_,j)=>at(last+j));
  const axis=rear.reduce((sum,q)=>sum+q[0],0)/n;
  for(let i=0;i<p.count;++i){
    const j=i%n,[x,y,z]=at(i),[x0,y0,z0]=lip[j],u=clamp((z-z0)/(end-z0));
    const lower=clamp((shape.cowl.lipTop-y0)/shape.cowl.lipDepth),fair=1-(1-u)**1.5;
    const k=lap(y0+(rear[j][1]-y0)*fair,fair);
    p.setXYZ(i,axis+(lerp(x,lerp(x0,rear[j][0],fair),lower)-axis)*k,axisY+(lerp(y,lerp(y0,rear[j][1],fair),lower)-axisY)*k,
        z+shape.cowl.lipSweep*lower*(1-u));
  }
  m.geometry.computeVertexNormals();
}

// The shoulder over intake and engine. It runs on aft as the tail boom, beside
// the inner end of the flap.
function shoulder(s:number):Station[]{
  return [
    // The tip and the muzzle stand .17 m higher than first fitted, by the photographs.
    [-4.677,.013,.627,.665,s*1.466],[-4.015,.112,.571,.717,s*1.554,.63],
    [-3.414,.18,.502,.75,s*1.612,.593],[-2.987,.244,.43,.768,s*1.651,.621],
    [-2.467,.455,.391,.78,s*1.508,.612],
    [-1.873,.52,.293,.82,s*1.528,.569],[.837,.54,.243,.81,s*1.544,.575],
    [2.785,.455,.242,.74,s*1.553,.652],[3.652,.369,.236,.66,s*1.55,.679],
    [4.561,.209,.229,.54,s*1.618,.777],[5.416,.146,.226,.45,s*1.662,.859],
    [6.804,.093,.232,.358,s*1.669,.892],[7.064,.024,.25,.304,s*1.687]];
}
function nacelle(side:number):Station[]{
  const [z,x,y]=spec.engines[side<0?0:1].point;
  const stations=[...shape.fan,...shape.fanTail] as Station[];
  return stations.map(([q,w,b,t,c=0,n=1])=>[z+q,w,y+b,y+t,x+side*c,n]);
}

// The wheel passes through the front part, whose two doors shut again once
// the leg is down. The narrow rear part takes the strut, and its one door
// stays open on an inboard hinge.
const mainWell=[[.463,1.462,-1.071,.29],[.721,1.269,.29,1.05]];
const wellRoof=.13;

// Closed walls and roof around both parts of the well. The walls stand 18 mm
// outside the opening, clear of the door roots as they turn.
function wellLining(parent:T.Group,p:Paints<"F-15C">,s:number,floor:(x:number,z:number)=>number){
  const bay=group(parent,"bay lining"),gap=.018;
  const [[a,b,front,step],[c,d,,rear]]=mainWell;
  // The outline runs once around the bay, seen from below on the right side.
  const outline:[number,number][]=[[a-gap,front-gap],[b+gap,front-gap],[b+gap,step+gap],[d+gap,step+gap],
    [d+gap,rear+gap],[c-gap,rear+gap],[c-gap,step+gap],[a-gap,step+gap]];
  const face=(m:Paint,f:[V,V,V,V],inward:V)=>{
    const u=f[1].map((v,k)=>v-f[0][k]),w=f[3].map((v,k)=>v-f[0][k]);
    const n=[u[1]*w[2]-u[2]*w[1],u[2]*w[0]-u[0]*w[2],u[0]*w[1]-u[1]*w[0]];
    quad(bay,m,n[0]*inward[0]+n[1]*inward[1]+n[2]*inward[2]>0?f:[f[3],f[2],f[1],f[0]]);
  };
  for(let i=0;i<outline.length;i++){
    const [x0,z0]=outline[i],[x1,z1]=outline[(i+1)%outline.length];
    // Turning left along the outline, the bay lies on the right hand.
    const run=Math.hypot(x1-x0,z1-z0),inward:V=[-s*(z1-z0)/run,0,(x1-x0)/run];
    const n=Math.max(2,Math.ceil(run/.09));
    for(let j=0;j<n;j++){
      const at=(t:number,top:boolean):V=>{
        const x=s*lerp(x0,x1,t),z=lerp(z0,z1,t);
        return [x,top?wellRoof:Math.min(wellRoof-.01,floor(x,z)+.006),z];
      };
      face(p.strut,[at(j/n,false),at((j+1)/n,false),at((j+1)/n,true),at(j/n,true)],inward);
      // Every other panel edge carries a frame flange.
      if(j%2){
        const foot=at(j/n,false),head=at(j/n,true);
        foot[1]+=.05;
        const off=(v:V):V=>[v[0]+inward[0]*.004,v[1],v[2]+inward[2]*.004];
        if(head[1]-foot[1]>.03)rod(bay,p.frame,off(foot),off(head),.007,.007,6);
      }
    }
  }
  for(const [x0,x1,z0,z1] of [[a-gap,b+gap,front-gap,step+gap],[c-gap,d+gap,step+gap,rear+gap]]){
    face(p.strut,[[s*x0,wellRoof,z0],[s*x1,wellRoof,z0],[s*x1,wellRoof,z1],[s*x0,wellRoof,z1]],[0,-1,0]);
    for(let z=z0+.12;z<z1-.05;z+=.19)rod(bay,p.frame,[s*(x0+.004),wellRoof-.005,z],[s*(x1-.004),wellRoof-.005,z],.008,.008,6);
  }
  for(const [k,m] of [p.steel,p.black,p.chrome].entries())
    rod(bay,m,[s*(a+.03+k*.021),wellRoof-.018,front+.02],[s*(a+.03+k*.021),wellRoof-.018,step-.01],.006,.006,8);
}

export class Eagle {
  readonly root=new T.Group();
  readonly parts=labels.map(label=>group(this.root,label));
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly p=new Paints("F-15C","strait",{swatch:"eagle",body:"",fin:"AC",sub:"85  124",size:28});
  readonly animate:Animate[]=[];
  constructor(){
    this.root.name="F-15C";
    this.barrel();
    this.glass();
    this.frame();
    for(const [i,s] of [-1,1].entries()){
      this.inlet(i,s);
      this.wings(i,s);
      this.empennage(i,s);
    }
    const [h,nose,main,track]=spec.contact_m;
    this.animate.push(landingGear(this.parts[13],this.p,false,0,[0,0,nose],h,(x,z)=>stationBottomY(rows,x,z)??-.397));
    for(const [i,s] of [-1,1].entries()){
      const duct=smoothLoft(nacelle(s),4);
      const underside=(x:number,z:number)=>{
        const a=stationBottomY(duct,x,z),b=stationBottomY(rows,x,z);
        return Math.min(a??.1,b??.1);
      };
      wellLining(this.parts[14+i],this.p,s,underside);
      this.animate.push(landingGear(this.parts[14+i],this.p,false,1+i,[s*track,0,main],h,underside));
      // Remove only material inside the fixed air passage. The wing
      // overlap, root-rib closing sheets and the fixed recess previously
      // divided the air path, in places all the way down to the well.
      const trunk=bays.aircraft["F-15C"].passages[0];
      const root=this.parts[3+i];
      for(const shelf of [root,root.getObjectByName("airframe frames"),this.parts[0].getObjectByName("brake saddle")]){
        if(!shelf)continue;
        for(const n of [...shelf.children])if(n instanceof T.Mesh)ductClearance(n,trunk,s,shelf.position);
      }
    }
    equipment(this.parts,this.p,"F-15C");
    batch(this.root);
  }
  pose(state:JetPose){for(const move of this.animate)move(state);}

  barrel(){
    const p=this.p,[keel,nose,aft]=this.parts;
    const split=rows.findIndex(q=>q[0]===shape.seams[0]);
    const rear=rows.findIndex(q=>q[0]===shape.seams[1]);
    const radar=rows.findIndex(q=>q[0]===-8.995);
    loft(nose,p.radome,rows.slice(0,radar+1),64);
    const deck=loft(nose,p.body,rows.slice(radar,split+1),64,undefined,undefined,bodyRange);
    const shell=loft(keel,p.body,rows.slice(split,rear+1),64,undefined,undefined,bodyRange);
    loft(aft,p.body,rows.slice(rear),56,undefined,undefined,bodyRange);
    openWell(deck,[[-.43,.332,-7.434],[.43,1.44,-5.629]]);
    openWell(deck,[[-.365,.701,-5.629],[.365,1.44,-4.771]]);
    openWell(deck,[[-.242,-.94,-6.86],[.242,-.05,-4.463]],true);
    noseWell(this.parts[13],p,false,[[-.235,-.39,-6.86],[.235,.379,-4.463]],-.315,0.,(x,z)=>stationBottomY(rows,x,z)??-.397);
    for(const side of [-1,1])for(const [a,b,from,to] of mainWell)
      openWell(shell,handed(side,[a,-1.,from],[b,.06,to]),true);
    for(const z of [-8.995,-8.962,-7.81,-4.106,.369,2.31])
      hoop(z<shape.seams[0]?nose:keel,z===-8.995?p.black:p.steel,station(rows,z),.004);
    for(const side of [-1,1]){
      for(const z of [-8.14,-7.93]){
        const at=sectionPoint(station(rows,z),side*1.615);
        bulb(nose,p.steel,at,[.027,.032,.128],18);
        rod(nose,p.steel,at,[at[0]+side*.087,at[1]+.006,z-.22],.022,.01);
      }
      const at=sectionPoint(station(rows,-7.36),side*1.72);
      bulb(nose,p.radome,at,[.028,.088,.146],16);
      const antenna=sectionPoint(station(rows,-5.27),side*1.23);
      box(nose,p.strut,antenna,[.013,.031,.458],.006);
    }
    // Tapered ventral blade, with a finite leading edge and tip.
    foil(nose,p.plain,[[-.59,-7.283,-7.19,0,.009],[-.571,-7.313,-7.189,0,.012],
      [-.334,-7.477,-7.224,0,.024]],1,{vertical:true,uvScale:1.});
    // The short turtledeck terminates ahead of the brake hinge.
    // The aft bow rotates over the hinge. Start the stationary fairing
    // below the crown, aft of that swept envelope, not inside the glazing.
    const spine:Station[]=[[-3.929,.067,1.323,1.382],[-3.894,.102,1.272,1.386],
      [-3.868,.146,1.223,1.388],[-3.84,.18,1.19,1.4],
      [-3.777,.321,1.109,1.428],[-3.6,.385,1.08,1.385],[-3.2,.35,1.,1.312],
      [-2.82,.401,.938,1.258],[-2.68,.414,.934,1.223],[-2.655,.41,.923,1.205]];
    loft(keel,p.body,smoothLoft(spine,3),28,undefined,undefined,bodyRange);
    this.animate.push(eagleBrake(keel,shell,p,bodyRange));
    box(keel,p.strut,[0,1.307,-3.06],[.037,.25,.096],.013).rotation.x=.41;
    const beacon=group(keel,"beacon",[0,1.383,-3.017]);
    bulb(beacon,p.red,[0,0,0],[.037,.035,.065],12);
  }

  glass(){
    const p=this.p,body=this.parts[1];
    const glazing=eagleCanopy(body,p.plain);
    this.animate.push(state=>{glazing.moving.rotation.x=state.canopy*.72;});
    // The tub walls meet the sill. The canopy, seat and occupant have
    // independent actuators in the native rig.
    for(const side of [-1,1]){
      const pos:number[]=[],uv:number[]=[],faces:number[]=[];
      const frame=glazing.sample;
      for(const [j,r] of frame.entries()){
        const [x,y,z]=sectionPoint(r,side*Math.PI*.5);
        const hull=station(rows,z);
        const shoulder=sectionPoint(hull,side*Math.asin(clamp(Math.abs(x)/hull[1])));
        const end=sectionPoint(hull,side*1.139);
        const fillet:V[]=[
          [x*.945,y-.042,z],[x+side*.019,y-.047,z],[x+side*.039,y-.094,z],
          [lerp(x,end[0],.52),lerp(y,shoulder[1],.81)-.035,z],
          [end[0]-side*.015,end[1]-.017,z]
        ];
        for(const [k,v] of fillet.entries()){
          pos.push(...v);
          uv.push((z-bodyRange[0])/(bodyRange[1]-bodyRange[0]),.5-side*(.109+k*.022));
          const n=j*5+k;
          if(j&&k)faces.push(n-6,n-5,n,n-6,n,n-1);
        }
        if(j%3===1 && j>4 && j<frame.length-3)
          bulb(body,p.steel,[x+side*.038,y-.072,z],[.006,.009,.009],8);
      }
      if(side>0)faces.reverse();
      mesh(body,surface(pos,uv,faces),p.body);
      const channel=frame.filter(r=>r[0]>-7.64 && r[0]<-4.575)
        .map(r=>sectionPoint(r,side*Math.PI*.5));
      line(body,p.black,channel.map(([x,y,z])=>[x*.924,y-.082,z] as V),.015,8);
      line(body,p.steel,channel.map(([x,y,z])=>[x*.948,y-.066,z] as V),.006,8);
      const wall=group(body,"side console",[side*.332,.718,-6.481]);
      box(wall,p.frame,[0,-.146,0],[.069,.533,1.752],.024);
      box(wall,p.black,[0,.072,-.137],[.098,.053,1.338],.012);
      for(let k=0;k<17;k++){
        const z=k*.074-.706;
        const m=k%5===0?p.steel:p.darkMetal;
        rod(wall,m,[0,.092,z],[0,.12,z],.014,.014,8);
      }
      const sideSeal=group(body,"inner pressure rail");
      for(let j=1;j<channel.length;j++){
        // Terminate the rigid tub at the underside of the fixed sill.
        // The retainer and its locking lugs move above this return.
        const seat=(t:V):V=>[t[0]-side*.021,t[1]-.052,t[2]];
        const a=seat(channel[j-1]),b=seat(channel[j]);
        const low=(t:V):V=>[side*.334,.73,t[2]];
        const four:[V,V,V,V]=[a,b,low(b),low(a)];
        if(side>0)four.reverse();
        quad(sideSeal,p.frame,four);
      }
      for(let k=0;k<3;k++){
        const z=-7.473+k*.083;
        box(body,p.darkMetal,[side*.262,.949,z],[.027,.042,.052],.005);
      }
    }
    // Bridge over the raised nose-wheel well, retaining both side
    // rails and the floor fore and aft of the wheel crown.
    for(const s of [-1,1])box(body,p.black,[s*.317,.307,-6.311],[.151,.072,1.996],.009);
    box(body,p.black,[0,.408,-6.311],[.483,.031,1.996],.008);
    for(const s of [-1,1])box(body,p.black,[s*.249,.366,-6.311],[.018,.094,1.996],.004);
    const dash=group(body,"instrument coaming");
    box(dash,p.black,[0,.845,-7.217],[.764,.257,.485],.066).rotation.x=.114;
    for(const side of [-1,1]){
      const cheek:Station[]=[[-7.656,.065,.856,.971,side*.125],[-7.384,.184,.816,1.052,side*.171],
        [-7.096,.199,.736,1.063,side*.187],[-6.986,.183,.758,1.029,side*.186]];
      loft(dash,p.black,smoothLoft(cheek,3),28);
      rod(dash,p.frame,[side*.132,1.04,-7.229],[side*.134,1.359,-7.023],.015,.012);
      rod(dash,p.darkMetal,[side*.132,1.032,-7.036],[side*.134,1.356,-7.015],.009,.008);
      ring(dash,p.steel,[side*.137,1.128,-7.028],.021,.004,14).rotation.y=Math.PI*.5;
    }
    const combiner=p.glass.clone();
    combiner.color.set("#729889");combiner.opacity=.318;
    box(dash,combiner,[0,1.234,-7.091],[.257,.265,.007],.002).rotation.x=.535;
    box(dash,p.darkMetal,[0,1.053,-7.102],[.292,.058,.187],.015);
    aftBay(body);
    eagleSeat(body,this.eye);
  }

  inlet(i:number,s:number){
    const p=this.p,m=this.parts[7+i],profile=nacelle(s);
    const first=profile[0],z0=first[0],z1=profile.at(-1)![0];
    const lip=(offset:number,k:number):Station=>{
      const [z,w,b,t,x=0]=first,y=(t+b)/2;
      return [z+offset,w*k,y+(b-y)*k,y+(t-y)*k,x,.157];
    };
    const hinge=shape.cowl.hinge as V;
    const trunnion=group(m,"inlet cowl",hinge);
    trunnion.userData.engine=i;
    trunnion.userData.extension=shape.cowl.travel;
    // Put the rigid lip and its return wall on one bearing. The stationary
    // throat runs under the moving collar, keeping the duct sealed.
    const moving=group(trunnion,"intake collar",[0,-hinge[1],-hinge[2]]);
    const rows=smoothLoft(profile.slice(0,-1),4);
    const seam=rows.findIndex(r=>Math.abs(r[0]-hinge[2])<.0001);
    if(seam<1)throw new Error("Unregistered inlet bearing");
    const skin=loft(m,p.intake,rows.slice(seam),56,undefined,undefined,[z0,z1]);
    const joint=station(rows,hinge[2]);
    const sleeve=(z:number,scale:number):Station=>[z,joint[1]*scale,lerp(axisY,joint[2],scale),
        lerp(axisY,joint[3],scale),joint[4],joint[5]];
    // The fixed rub strip under the collar follows the collar's own swept
    // outline. Cut from the joint section alone it stood proud of the chin.
    const strip=(z:number,scale:number):Station=>{
      const r=station(rows,z);
      return [z,r[1]*scale,lerp(axisY,r[2],scale),lerp(axisY,r[3],scale),r[4],r[5]];
    };
    slopingIntake(loft(m,p.steel,[strip(-3.81,.951),strip(-3.603,.972),strip(-3.58,1.)],56),hinge[2]);
    const hood=loft(moving,p.intake,rows.slice(0,seam+1),56,undefined,undefined,[z0,z1]);
    // The collar ends square at its bearing. A swept rear edge ran half a
    // metre over the fixed skin in the very same surface.
    fairCollar(hood,hinge[2]);
    const edge=loft(moving,p.steel,[sleeve(-3.581,1.),sleeve(-3.574,.951)],56).geometry.attributes.position;
    for(let j=0;j<edge.count;j++){
      const k=lap(edge.getY(j));
      edge.setXY(j,joint[4]+(edge.getX(j)-joint[4])*k,axisY+(edge.getY(j)-axisY)*k);
    }
    this.animate.push(state=>trunnion.rotation.x=-shape.cowl.travel*(state.inlet?.[i]??0));
    for(const [a,b,from,to] of mainWell)openWell(skin,handed(s,[a,-1.,from],[b,-.104,to]),true);
    const lipSkin=loft(moving,p.steel,[lip(.013,.94),lip(-.015,.964),lip(-.012,.997),lip(0.,1)],56);
    slopingIntake(lipSkin);
    const channel=group(m,"intake duct");
    const inlet=[lip(.013,.94),lip(.241,.92),lip(.783,.893),lip(1.41,.846),lip(2.16,.778)];
    const movingDuct=group(moving,"intake duct");
    const inner=loft(movingDuct,p.darkMetal,smoothLoft(inlet.slice(0,5),3).reverse(),56);
    slopingIntake(inner);
    // The diffuser turns upwards over the wheel well, then meets the
    // compressor case. Use the same sections as the tank clearance cut.
    const returnWall=bays.aircraft["F-15C"].passages[0].map(
      ([z,w,b,t,x,k])=>[z,w-.004,b+.004,t-.004,s*x,k] as Station);
    const seat=returnWall.at(-1)!;
    loft(channel,p.darkMetal,[inlet[4],...returnWall].reverse(),56);
    // A flared transition overlaps both travel extremes. Without the
    // lower return the open lip can expose the forward gear-bay wall.
    loft(channel,p.darkMetal,[lip(1.803,.953),lip(2.058,.879),lip(2.16,.778)].reverse(),56);
    const [z,w,b,t,x=0]=seat,y=(b+t)*.5,r=Math.min(w,(t-b)*.5);
    const fan=group(channel,"front fan",[x,y,z-.042]);
    fan.userData.engine=i;
    disc(channel,p.cavity,[x,y,z],r,56).rotation.y=Math.PI;
    for(let k=0;k<26;k++){
      const theta=k*tau/26;
      const edge=(f:number,a:number,q:number):V=>[r*f*Math.cos(theta+a),r*f*Math.sin(theta+a),q];
      quad(fan,k%2?p.steel:p.frame,[edge(.26,0,0),edge(.974,.17,.019),
          edge(.977,.38,.038),edge(.26,.166,.031)]);
    }
    rod(fan,p.frame,[0,0,.042],[0,0,-.192],r*.306,r*.105,32);
    // Split intake shoulder, service vents and recessed outer cheek.
    const tower=this.parts[3+i];
    const strake=shoulder(s);
    const bearing=strake.findIndex(r=>r[0]===2.785);
    loft(tower,p.shoulder,smoothLoft(strake.slice(0,bearing+1),4),32);
    loft(this.parts[2],p.plain,smoothLoft(strake.slice(bearing),4),32);
    for(let j=0;j<2;j++){
      const z=-4.24+.975*j;
      const ventX=s*(1.036+.072*j);
      const roof=(q:number)=>station(rows,q)[3];
      const a=group(j?m:moving,"bypass vent",[ventX,roof(z),z]);
      a.rotation.x=-Math.atan2(roof(z+.1)-roof(z-.1),.2);
      const count=j?9:5;
      const width=j?.414:.31;
      box(a,p.frame,[0,-.003,0],[.289,.012,width+.012],.005);
      box(a,p.cavity,[0,.003,0],[.268,.003,width],.002);
      // The slanted louvres stand clear of the plate under them.
      for(let n=0;n<count;n++)box(a,p.steel,[0,.0105,width*((n+.5)/count-.5)],
          [.258,.004,width/count*.48]).rotation.x=.195;
    }
    // Fair the outboard nacelle into the fin saddle without bridging
    // the stabilator hinge or entering the moving hot sleeve.
    const fairing:Station[]=[
      [2.474,.234,.087,.588,s*1.307,.57],
      [3.239,.401,-.019,.554,s*1.343,.547],
      [4.18,.419,-.056,.514,s*1.368,.55],
      [5.138,.346,-.013,.456,s*1.481,.609],
      // Aft of the last nacelle ring the inner edge clears the petals and
      // their actuators. The outer edge keeps its line.
      [5.56,.231,.024,.432,s*1.596,.594],
      [5.728,.198,.043,.421,s*1.628,.59],
      [6.164,.201,.077,.406,s*1.631,.586],
      [6.506,.196,.101,.399,s*1.634,.524],
      [6.818,.166,.137,.386,s*1.657,.633],
      [7.058,.129,.184,.381,s*1.675,.744],
      [7.209,.058,.284,.366,s*1.694,.876],
      [7.242,.012,.321,.333,s*1.703]];
    loft(this.parts[2],p.plain,smoothLoft(fairing,3),44);
    const light=group(tower,"lamp",[s*1.661,.661,-3.283]);
    bulb(light,i?p.starboard:p.port,[0,0,0],[.036,.027,.126],16);

    // Aft metal sleeve and actuator ring share the engine datum.
    const tail=profile.at(-2)!;
    const nozzle:V=[tail[4]!, (tail[2]+tail[3])*.5,5.531];
    const band:Station[]=[profile.at(-4)!,profile.at(-3)!,tail,[5.711,.592,nozzle[1]-.592,nozzle[1]+.592,nozzle[0]]];
    // The same steps as the nacelle skin. With any other count the two
    // outlines weave through each other along the joint.
    loft(m,p.heat,band.slice(-2),56);
    for(let j=0;j<11;j++){
      const z=4.529+.098*j;
      const [q,w,l,h,x]=station(profile,z);
      hoop(m,j%3?p.frame:p.steel,[q,w+.002,l-.002,h+.002,x],.0052,-Math.PI,Math.PI,56);
    }
    // A firewall ring closes the slots between liner, sleeve and skin.
    rod(m,p.heat,[nozzle[0],nozzle[1],5.333],[nozzle[0],nozzle[1],5.335],.527,.624,56,true);
    this.animate.push(jetPipe(m,p,s,nozzle));
  }

  wings(i:number,s:number){
    const p=this.p,mat=p.wings[i],inner=this.parts[3+i],outer=this.parts[5+i];
    const split=plan.division,end=wing.at(-1)!;
    for(const j of [0,1]){
      const owner=j?outer:inner;
      const strip=j?wing.slice(split):wing.slice(0,split+1);
      const first=strip[0];
      const at=(r:Rib,f:number):V=>[s*r[0],r[3],lerp(r[1],r[2],f)];
      foil(owner,mat,strip,s,{rear:plan.hinge-.001,...socket("F-15C",j?"aileron":"flap",plan.hinge),uvScale:span});
      const stop=j?strip.findIndex(r=>r[0]===plan.aileron_end_m):strip.length-1;
      if(stop<=0)throw new Error("Eagle trailing-edge hinge has no end rib");
      // The tail boom closes the inner end of the flap.
      const blade=j?strip.slice(0,stop+1):ribsBetween(strip,plan.flap_start_m);
      if(!j)foil(owner,mat,ribsBetween(strip,first[0],plan.flap_start_m),s,{front:plan.hinge+.001,...tongue("F-15C","flap",plan.hinge),uvScale:span});
      const hinge=group(owner,j?"aileron":"flap",at(blade[0],plan.hinge));
      hinge.userData.hinge=plan.hinge;
      hinge.userData.axis=new T.Vector3(...at(blade.at(-1)!,plan.hinge)).sub(hinge.position).normalize().toArray();
      foil(hinge,mat,clearEnds(blade),s,{...tongue("F-15C",j?"aileron":"flap",plan.hinge),free:j?beside("F-15C","aileron"):[besidePod(smoothLoft(shoulder(s),4),0,blade[0][0]),beside("F-15C","flap")[1]],pivot:at(blade[0],plan.hinge),uvScale:span});
      if(j)foil(owner,mat,strip.slice(stop),s,{...tongue("F-15C","aileron",plan.hinge),uvScale:span});
      for(let m=0;m<blade.length-1;++m){
        const q=at(blade[m],plan.hinge);
        rod(owner,p.steel,q,at(ribsBetween(blade,blade[m][0]+.163)[0],plan.hinge),.013,.012);
      }
      const spars=group(owner,"airframe frames");
      spars.userData.internals=true;
      const inside=end[0]-.06;
      for(let k=0;k<strip.length-1;k++){
        const a=strip[k],b=strip[k+1];
        // The spars stop at the closing rib, inside the tip skin.
        if(a[0]>=inside)break;
        const reach=Math.min(1,(inside-a[0])/(b[0]-a[0]));
        for(const f of [.225,.625]){
          const from=at(a,f),to=at(b,f);
          rod(spars,p.frame,from,from.map((v,q)=>lerp(v,to[q],reach)) as V,a[4]*.11,lerp(a[4],b[4],reach)*.11,8);
        }
        rod(spars,p.steel,at(a,.165),at(a,boxEnd(a,plan.hinge)),a[4]*.084,a[4]*.066,8);
      }
    }
    const tip=group(outer,"tip",[s*end[0],end[3],(end[1]+end[2])*.5]);
    tip.userData.followsWing=true;
    // The rounded leading corner is followed by a clipped aft tip,
    // not the long, square-ended cap of a straight tapered wing.
    bulb(tip,p.plain,[-s*.014,0,0],[.018,.025,.076],20);
    const l=group(tip,"lamp",[-s*.008,.005,-.018]);
    bulb(l,i?p.starboard:p.port,[0,0,0],[.016,.018,.054],16);
    // One pylon under each wing carries a launch rail on either cheek. The
    // fuselage launchers use their own body axes and never flex with a wing.
    for(let j=0;j<spec.stations.length/2;j++){
      const index=2*j+i,at=spec.stations[index] as V;
      const owner=j>=2?this.parts[0]:inner;
      const rack=group(owner,"station",at);
      rack.userData.pylon=index;
      rack.userData.followsWing=j<2;
      const store=group(rack,"store");
      store.userData.slot=index;
      if(j<2)this.wingPylon(rack,at,s*(Math.abs(spec.stations[0][0])+Math.abs(spec.stations[2][0]))*.5);
      else{
        // Fins stand clear of the nacelle floor and wall when they lie flat
        // and upright, as on the aircraft.
        store.rotation.z=Math.PI*.25;
        this.cornerLauncher(rack,at,s);
      }
      this.animate.push(state=>{store.visible=!!(state.stores[i]&(1<<j));});
    }
  }

  // Half of the pylon, cut on its centre plane. Both halves share the wing
  // station of that plane, so they bend as one body, and each half stays
  // with its own rail if the other is torn off.
  wingPylon(rack:T.Group,at:V,centre:number){
    const p=this.p,x=centre-at[0],away=Math.sign(-x);
    rack.userData.pylon_station=centre;
    const body=(shape.wingPylon as number[][]).map(([z,w,b,t]):Station=>[z-at[2],w,b-at[1],t-at[1],x,.42]);
    const range:[number,number]=away>0?[0,Math.PI]:[-Math.PI,0];
    loft(rack,p.plain,body,28,range).name="pylon cheek";
    const v:number[]=[],uv:number[]=[],index:number[]=[];
    // The cut faces of the two halves stand 3 mm apart, just inside the skin.
    const cut=x+away*.0015;
    body.forEach(([z,,b,t],k)=>{
      v.push(cut,b,z,cut,t,z);uv.push(k/8,0,k/8,1);
      if(!k)return;
      const n=2*k;
      if(away>0)index.push(n-2,n-1,n,n-1,n+1,n);else index.push(n-2,n,n-1,n-1,n,n+1);
    });
    mesh(rack,surface(v,uv,index),p.plain);
    for(const aft of [false,true]){
      const edge=body[aft?body.length-1:0],mid=(edge[2]+edge[3])*.5;
      const c:number[]=[x,mid,edge[0]],w=[.5,.5],f:number[]=[];
      for(let k=0;k<=14;k++){
        const a=lerp(...range,k/14);
        c.push(...sectionPoint(edge,a));w.push(.5+.5*Math.sin(a),.5+.5*Math.cos(a));
        if(k)f.push(...(aft?[0,k+1,k]:[0,k,k+1]));
      }
      mesh(rack,surface(c,w,f),p.plain);
    }
    // Adapter on the cheek, then the rail. Panel, bolts and hangers are
    // placed from the photographs, their depth is fitted to the round.
    const wall=Math.abs(x)-.078,to=Math.sign(x);
    // The adapter grows out of the cheek and runs back into it.
    const shoe=(z:number,inner:number,h:number):Station=>[z,(wall-inner)*.5,.012-h,.012+h,to*(wall+inner)*.5,.34];
    loft(rack,p.plain,[shoe(-.5,wall-.004,.018),shoe(-.31,.2,.047),shoe(-.2,.162,.058),
      shoe(.66,.162,.058),shoe(.8,.2,.047),shoe(1.02,wall-.004,.018)],24);
    box(rack,p.plain,[to*.13,.004,.17],[.076,.086,2.42],.011);
    box(rack,p.steel,[to*.0955,.004,.17],[.009,.052,2.36],.003);
    bulb(rack,p.plain,[to*.13,.004,-1.04],[.037,.042,.15],16);
    for(const z of [-.52,.61]){
      box(rack,p.strut,[to*.08,.004,z],[.03,.026,.074],.004);
      for(const y of [-.031,.055])rod(rack,p.steel,[to*(wall-.004),y,z+.16],[to*(wall-.016),y,z+.16],.011,.011,8);
    }
  }

  // The launcher fills the space between the round and the rolled lower
  // corner of the nacelle. Its inner edge follows the hull at every section.
  cornerLauncher(rack:T.Group,at:V,s:number){
    const p=this.p,datum=smoothLoft(nacelle(s),4),r=.104;
    const hull=(x:number,y:number,z:number,sink:number):V=>{
      const [,w,b,t,c=0,n=1]=station(datum,at[2]+z);
      const cy=.5*(t+b),h=.5*(t-b),dx=at[0]+x-c,dy=at[1]+y-cy,e=2/n;
      const k=sink/Math.pow(Math.pow(Math.abs(dx/w),e)+Math.pow(Math.abs(dy/h),e),1/e);
      return [c+dx*k-at[0],cy+dy*k-at[1],z];
    };
    const spread=[-.56,-.3,0,.3,.56],corner=s>0?Math.PI*.75:Math.PI*.25;
    // The main gear door reaches this corner. The aft launcher starts
    // behind its rear edge.
    const start=at[2]>0?-.16:-.86,feet=at[2]>0?[.02,.62]:[-.62,.62];
    const length=[0,.07,.2,.35,.5,.65,.8,.93,1].map(k=>lerp(start,.86,k));
    const v:number[]=[],uv:number[]=[],index:number[]=[],wide=2*spread.length;
    length.forEach((z,k)=>{
      // Both ends run out into the skin.
      const lift=k===0||k===length.length-1?.12:1;
      const outer=spread.map(a=>[Math.cos(corner+a)*r,Math.sin(corner+a)*r] as [number,number]);
      const base=outer.map(([x,y])=>hull(x,y,z,.985));
      const face=outer.map(([x,y],m):V=>[lerp(base[m][0],x,lift),lerp(base[m][1],y,lift),z]);
      for(const q of [...face,...base.reverse()]){v.push(...q);uv.push(k/(length.length-1),q[1]);}
      if(!k)return;
      for(let m=0;m<wide;m++){
        const n=(m+1)%wide,a=(k-1)*wide,b=k*wide;
        index.push(a+m,b+m,a+n,a+n,b+m,b+n);
      }
    });
    const body=surface(v,uv,index).toNonIndexed();
    body.computeVertexNormals();
    mesh(rack,body,p.plain).name="corner launcher";
    const u=[Math.cos(corner),Math.sin(corner)],side=[-u[1],u[0]];
    for(const z of feet){
      // Ejector foot and its two sway pads.
      rod(rack,p.strut,[u[0]*(r-.012),u[1]*(r-.012),z],[u[0]*(r+.05),u[1]*(r+.05),z],.027,.036,14);
      for(const q of [-1,1]){
        const pad=(d:number,l:number):V=>[u[0]*d+side[0]*q*l,u[1]*d+side[1]*q*l,z+.07];
        rod(rack,p.steel,pad(r*.86,.056),pad(r+.055,.05),.012,.017,10);
      }
    }
  }

  empennage(i:number,s:number){
    const p=this.p,tail=this.parts[2],base=this.parts[11+i];
    const pin=shape.tailPin as V;
    const pivot:V=[s*pin[0],pin[1],pin[2]];
    const axis=new T.Vector3(1,s*shape.tailSlope,0).normalize();
    const stabilator=group(this.parts[9+i],"stabilator",pivot);
    stabilator.userData.axis=axis.toArray();
    const tailplane=shape.tailplane as Rib[];
    foil(stabilator,p.tail,tailplane,s,{pivot,uvScale:4.362});
    const socket=group(tail,"tail socket");
    const shaft=(x:number):V=>[s*x,pivot[1]+shape.tailSlope*(x-pin[0]),pivot[2]];
    // Seat the flared outer housing inside the fixed tail fairing. The
    // spindle moves with the flexible panel and runs coaxially through
    // its root rib. A thick fixed shaft would cut through both skins.
    const root=tailplane[0][0];
    rod(socket,p.plain,shaft(1.527),shaft(root-.055),.096,.082,28);
    rod(socket,p.steel,shaft(root-.08),shaft(root-.051),.074,.072,24);
    const axle=group(stabilator,"root spindle",[-pivot[0],-pivot[1],-pivot[2]]);
    rod(axle,p.steel,shaft(root-.083),shaft(root+.046),.031,.027,24);
    rod(axle,p.plain,shaft(root-.053),shaft(root+.015),.046,.043,28);
    // The outboard edge of the fin saddle must remain inboard of the
    // root rib through pitch, differential control and structural flex.
    // Blend extra width into the nacelle, away from the turning panel.
    const support:Station[]=[[3.616,.031,.390,.466,s*1.699],
      [4.45,.146,.308,.784,s*1.686],[5.531,.169,.238,.692,s*1.666],
      [6.332,.146,.256,.591,s*1.686],[6.821,.128,.244,.565,s*1.701],
      [7.031,.119,.237,.543,s*1.707],[7.248,.075,.289,.477,s*1.705],
      [7.35,.008,.364,.391,s*1.715],[7.356,.0002,.377,.377,s*1.715]];
    loft(base,p.plain,smoothLoft(support,4),36);
    const [fraction,bottom,top]=shape.rudder;
    verticalHinge(base,p.fins[i],p.steel,shape.fin as Rib[],s,fraction,bottom,top,[6.102,4.71],undefined,RUDDER);
    // Dissimilar tip housings and navigation lights.
    const mast=group(base,"tip antenna fairing");
    const r=i?.041:.088;
    loft(mast,p.plain,[[5.62,.002,3.697,3.701,s*1.715],
      [5.723,r*.56,3.70-r*.56,3.70+r*.56,s*1.715],
      [5.919,r,3.70-r,3.70+r,s*1.715],[6.97,r,3.70-r,3.70+r,s*1.715],
      [7.052,r*.8,3.70-r*.8,3.70+r*.8,s*1.715],[7.082,.001,3.697,3.699,s*1.715]],36);
    for(const z of [5.992,6.473,6.88])ring(mast,p.steel,[s*1.715,3.70,z],r+.001,.003,32);
    rod(base,p.plain,[s*1.715,3.569,6.694],[s*1.715,3.655,6.694],.034,.041,20);
    const light=group(base,"beacon",[s*1.715,3.573,6.986]);
    bulb(light,p.red,[0,0,0],[.029,.032,.042],12);
    box(base,p.strut,[s*1.792,.871,5.124],[.009,.044,.675],.004);
  }

  frame(){
    const p=this.p;
    for(const [j,r] of barrel.entries()){
      const [z,w,lo,hi]=r;
      if(j<4||z>3.4||z> -7.68&&z< -4.35)continue;
      const internal=group(this.parts[z<shape.seams[0]?1:z>shape.seams[1]?2:0],"airframe frames");
      internal.userData.internals=true;
      const mid=(lo+hi)*.5,d=(hi-lo)*.38;
      hoop(internal,p.steel,[z,w*.79,mid-d,mid+d],.012,-Math.PI,Math.PI,26);
    }
    for(let i=0;i<2;i++){
      const spool=group(this.parts[7+i],"compressor");
      spool.userData.internals=true;
      const at=(z:number):V=>[spec.engines[i].point[1],spec.engines[i].point[2],z];
      for(const [z,r,len] of [[2.012,.344,.42],[2.55,.386,.75],[3.4,.422,.64],[4.17,.456,1.104]])
        rod(spool,z<3?p.steel:p.heat,at(z-len*.48),at(z+len*.48),r,r*.98,28);
      for(let j=0;j<9;j++)ring(spool,p.frame,at(2.266+j*.131),.388,.015,36);
    }
  }
}
