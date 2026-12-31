// SPDX-License-Identifier: GPL-3.0-or-later
// Original Chengdu J-7G exterior built from public three-view dimensions:
// length 14.885 m (incl. pitot), span 8.32 m, height 4.10 m, double-delta
// cranked-arrow wing (57/42 deg LE sweep), nose intake with moving shock cone,
// single-piece windscreen + rear-hinged bubble canopy, single WP-13F turbojet.
// All coordinates are metres relative to the project CG (right / up / aft).
import * as T from "three";
import {bayBearings,noseAxis,contourPanel,openWell,handed,noseWell,stationBottomY,wingBottomY,wingBayRoof,wingBayWalls} from "./bays";
import {batch,box,bulb,canvas,texture,clamp,disc,foil,group,hoop,lerp,line,loft,mesh,quad,ring,rod,
  sectionPoint,station,surface,tau,verticalHinge,type Station,type Rib,type V} from "./geometry";
import {Paints} from "./livery";
import {alongSill,j7Glazing} from "./chengdu_glass";
import {smoothLoft} from "./sections";
import {ejectionSeat,jetPipe,type Animate,type JetPose} from "./mechanics";
import shell from "../../data/shells/J-7G.json";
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
const fuselage=shell.barrel as Station[];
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
  // Only the axle journal meets the wheel. The front fork straddles
  // the tyre. The main leg folds forward of the tyre plane and the
  // short return rotates with the upright instead of sweeping the rim.
  let lamp:T.Group|undefined;
  if(nose){
    const crown=r+.061;
    const half=.5*t+.033;
    for(const sign of [-1,1]){
      const foot:V=[sign*half,0.,0.],top:V=[sign*half,r*.88,-.016];
      rod(oleo,p.strut,foot,top,.022,.024,14);
      rod(oleo,p.strut,top,[sign*.044,crown,0],.024,.025,14);
      rod(oleo,p.darkMetal,foot,[sign*t*.572,0.,0.],.038,.032,16);
      bulb(oleo,p.steel,foot,[.021,.038,.038],12);
    }
    rod(oleo,p.strut,[-.055,crown,0],[.055,crown,0],.031,.031,16);
    rod(oleo,p.chrome,[0,crown,0],[0,.606,0],.027,.027,16);
    rod(swing,p.strut,[0,0,cz],[0,-.268,cz],.048,.044,18);
    // The sleeve still holds 59 mm of the piston with no load on the wheel.
    rod(swing,p.strut,[0,-.25,cz],[0,-.48,cz],.041,.041,18);
    rod(swing,p.darkMetal,[0,-.442,cz],[0,-.48,cz],.047,.047,16);
    rod(swing,p.steel,[0,0,0],[0,0,cz],.042,.042,18);
    // Keep the light and its support abaft the floor of the seat pan
    // when the leg turns up. Leave clearance in front of the glass.
    rod(swing,p.steel,[.028,-.203,cz],[.077,-.026,cz-.055],.016,.019,10);
    const fixture=group(swing,"taxi fixture",[0,-.206,cz-.049]);
    rod(fixture,p.frame,[0,0,.043],[0,0,-.027],.043,.053,20);
    lamp=group(fixture,"runway lens",[0,0,-.032]);
    disc(lamp,p.light,[0,0,0],.045,28).rotation.y=Math.PI;
    lamp.visible=false;
  }else{
    const lead=-r-.061,inner=-side*.063;
    const hinge:V=[0,0,lead+.042],elbow:V=[inner,link[1],0];
    const bearing:V=[inner,.021,lead+.046];
    ring(carrier,p.steel,hinge,.031,.008,20);
    rod(carrier,p.strut,[inner*.54,.012,hinge[2]],bearing,.012,.021,14);
    rod(carrier,p.strut,bearing,elbow,.028,.032,14);
    rod(carrier,p.darkMetal,elbow,[link[0]-side*(t*.573),link[1],0],.041,.036,18);
    bulb(carrier,p.steel,elbow,[.028,.042,.042],12);
    line(carrier,p.darkMetal,[[inner-side*.027,.026,lead+.031],[inner-side*.03,.071,-.219],
      [inner-side*.031,.131,-.036],elbow],.006,7);
    rod(swing,p.steel,[0,0,lead-.04],[0,0,.069],.04,.04,16);
    // A straight sleeve surrounds the piston, with a second bearing
    // ahead of the axle. Its centre stays on the upright's roll axis.
    rod(swing,p.strut,[0,0,lead],[cx,-l*.251,lead],.038,.031,16);
    rod(swing,p.strut,[cx,-l*.251,lead],[cx,-l*.61,lead],.031,.031,16,true);
    rod(swing,p.darkMetal,[cx,-l*.599,lead],[cx,-l*.65,lead],.036,.035,16,true);
    ring(swing,p.steel,[cx,-l*.652,lead],.029,.005,20).rotation.x=Math.PI*.5;
    rod(oleo,p.chrome,[0,.019,lead],[0,.491,lead],.021,.021,18);
    rod(oleo,p.strut,[0,.031,lead],[0,.092,lead],.027,.026,14);
    rod(oleo,p.steel,[0,0,lead-.032],[0,0,lead+.067],.017,.017,14);
    rod(swing,p.steel,[cx,-l*.454,lead+.038],[0,-.04,lead+.17],.014,.021,12);
  }
  gearWheel(wheelGrp,p,r,t);
  // Contoured bay doors matched to the exact fuselage & wing underside skin.
  const doorW=leg.door.width,doorLen=leg.door.length;
  const [dx,,dz]=leg.door.hinge;
  const pin=nose?noseAxis(dx,dz,doorLen,j7SkinY):{y:j7SkinY(dx,dz),slope:0};
  const dy=pin.y;
  const door=group(parent,"hinged door",[dx,dy,dz]);
  const dSide=nose?1:-side;
  const a=dz-doorLen*.5+.012,b=dz+doorLen*.5-.012;
  contourPanel(door,p.covers[nose?0:1],p.strut,[dx,dy,dz],dx+dSide*.009,dx+dSide*(doorW-.008),a,b,j7SkinY,.011,24,28);
  bayBearings(parent,door,p.belly,p.strut,j7SkinY,doorLen,dSide,pin.slope,nose?[.16,.79]:[.14,.51,.88]);
  let innerLeaf:T.Group|undefined;
  if(!nose){
    const ix=side*.057,iy=j7SkinY(ix,pos[2]);
    const inner=innerLeaf=group(parent,"inner leaf",[ix,iy,pos[2]]);
    // Align the free edge with the outer panel's inner station. Keep
    // the 8 mm running gap for the opposing doors clear of the flap.
    contourPanel(inner,p.covers[1],p.strut,[ix,iy,pos[2]],ix+side*.009,side*.590,a,b,j7SkinY,.011,22,28);
    door.userData.motion={closed_y:dy,open_rad:Math.abs(leg.door.angle_deg)*Math.PI/180,door_axis:[0,0,1],unseat_m:0.};
    inner.userData.motion={closed_y:iy,open_rad:leg.leaves![0].angle_deg*Math.PI/180,
      door_axis:[0,0,1],unseat_m:.058,spans_root:true};
  }
  return s=>{
    const lift=1-T.MathUtils.smoothstep(s.gear,.105,.901);
    const doorOpen=T.MathUtils.smoothstep(s.gear,0,.104);
    swing.visible=true;
    swing.rotation.x=lift*T.MathUtils.degToRad(leg.retract.pitch_deg);
    swing.rotation.z=lift*T.MathUtils.degToRad(leg.retract.roll_deg);
    if(!nose)carrier.rotation.z=-swing.rotation.z;
    door.setRotationFromAxisAngle(new T.Vector3(0,pin.slope,1).normalize(),T.MathUtils.degToRad(leg.door.angle_deg)*doorOpen);
    if(innerLeaf){
      const ratio=doorOpen*T.MathUtils.smoothstep(1-s.gear,0,.143);
      innerLeaf.position.y=innerLeaf.userData.motion.closed_y-.058*Math.min(1,ratio/.14);
      innerLeaf.rotation.z=-side*T.MathUtils.degToRad(leg.leaves![0].angle_deg)*Math.max(0,(ratio-.14)/.86);
    }
    oleo.position.y=-l+clamp(s.compression[index]+leg.retract.shorten_m*T.MathUtils.smoothstep(lift,.055,.875-(leg.retract.draw_lead??0)),0,l*.54);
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
    const noseSkin=loft(fore,p.body,ribs.slice(0,21),52,arc,[0,0,0],limits);
    const midSkin=loft(center,p.body,ribs.slice(20,41),52,arc,[0,0,0],limits);
    const aftSkin=loft(aft,p.body,ribs.slice(40),52,arc,[0,0,0],limits);
    // Lower-only wheel wells — keep upper cheeks and fuselage flanks intact.
    openWell(noseSkin,[[-.18,-.72,-4.70],[.18,-.38,-3.305]],true);
    noseWell(this.parts[13],p,false,[[-.18,-.58,-4.70],[.18,.09,-3.305]],-.414,0.,j7SkinY);
    // Return the upper sill over the lip of the closed panel. Keep
    // the lower opening full size for the wheel and steering fork.
    const lip=group(fore,"nose door reveal");
    for(const side of [-1,1])for(let j=0;j<44;j++){
      const edge=(k:number,outer:boolean):V=>{
        const z=lerp(-4.701,-3.304,k/44);
        const x=(outer?.184:.165)*side;
        return [x,j7SkinY(x,z)+(outer?.002:.024),z];
      };
      quad(lip,p.frame,[edge(j,true),edge(j,false),edge(j+1,false),edge(j+1,true)]);
    }
    // Keep the upper return down to the first full wing rib. Removing
    // the barrel to the top of the fork slot left a slit above the wing.
    for(const side of [-1,1])openWell(midSkin,handed(side,[.06,-.72,.26],[1.40,-.22,1.16]),true);
    const jamb=group(center,"main bay reveal");
    for(const s of [-1,1])for(let j=0;j<38;j++){
      const edge=(i:number,x:number):V=>{
        const z=lerp(.257,1.168,i/38);
        return [s*x,j7SkinY(s*x,z)+.023,z];
      };
      quad(jamb,p.frame,[edge(j,.05),edge(j,.076),edge(j+1,.076),edge(j+1,.05)]);
    }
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
      // Short end web under the rolled lip, outside the door travel.
      // The vertical fork pocket ends behind this web, just inboard
      // of the wing's first rib.
      const z=edge+end*.012,face:number[]=[],tex:number[]=[],tri:number[]=[];
      for(let i=0;i<=16;i++){
        const x=.538+.087*i/16;
        const bottom=j7SkinY(x,edge)+.005;
        const top=stationBottomY(ribs,x,z)!+.033;
        face.push(side*x,bottom,z,side*x,Math.max(top,bottom+.005),z);
        tex.push(i/16,0,i/16,1);
        const n=i*2;
        if(i)tri.push(...(side*end>0?[n-2,n,n+1,n-2,n+1,n-1]:[n-2,n+1,n,n-2,n-1,n+1]));
      }
      mesh(center,surface(face,tex,tri),p.belly);
    }
    // Barrel laps are flush and live in the finish map. A tube at a row
    // of skin vertices occludes the entire neighbouring strip in the bake.
    // Raised dorsal spine running from the rear-hinged canopy to the fin root,
    // with a tapered solid front bulkhead cap closing cleanly behind the canopy.
    // Both barrels cross the cockpit. Remove the top skin inside the tub
    // so the seat does not pass through a painted deck.
    for(const skin of [noseSkin,midSkin])openWell(skin,[[-.316,.27,-4.263],[.316,.95,-3.046]]);
    const spine:Station[]=[
      [-2.904,.305,.374,1.047,0,.9],[-2.78,.309,.428,1.041,0,.92],
      [-2.113,.296,.472,.998,0,.95],[-1.38,.283,.489,.974],
      [-.584,.281,.494,.963],[.628,.272,.487,.955],[1.268,.269,.503,.945],
      [1.965,.244,.464,.944],[2.545,.203,.449,.963],[3.312,.137,.415,.958],[4.058,.087,.42,.836]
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
    loft(aft,p.plain,[[3.51,.025,.625,.663],[3.974,.121,.548,.768],[4.48,.139,.525,.79],[5.24,.128,.534,.773],[5.472,.082,.574,.732],[5.532,.018,.63,.673]],32);
    ring(aft,p.steel,[0,.653,5.179],.13,.008,32);
    for(const x of [-.231,.231]){
      line(center,p.steel,[[x,.764,-2.96],[x,.803,-2.33],[x,.782,1.32],[x*.72,.772,2.71]],.009);
      rod(fore,p.darkMetal,[x,.595,-5.01],[x*1.19,.581,-4.852],.017,.009,12);
      for(const z of [-2.77,-2.53,-2.29,-2.05])
        rod(center,p.darkMetal,[x,.812,z],[x,.839,z+.012],.008,.008,8);
    }
    rod(center,p.plain,[0,.925,-2.077],[0,1.211,-1.983],.045,.021,12);
    // Ventral Type 30-1 30 mm cannon fairing (right belly forward of wing root).
    bulb(center,p.darkMetal,[.32,-.55,-2.35],[.075,.07,.88],14);
    rod(center,p.steel,[.32,-.55,-3.30],[.32,-.55,-2.80],.024,.024,12);
    // Upper port boom, mounting shoe and incidence vanes.
    loft(fore,p.plain,[[-6.754,.037,.409,.482,-.099],[-6.572,.052,.395,.506,-.098],
      [-6.199,.056,.413,.538,-.087],[-5.957,.014,.459,.511,-.073]],20);
    rod(fore,p.steel,[-.099,.45,-6.68],[-.099,.45,-7.415],.031,.019,14);
    rod(fore,p.chrome,[-.099,.45,-7.415],[-.099,.45,spec.nose_m],.018,.004,14);
    for(const sign of [-1,1]){
      rod(fore,p.darkMetal,[-.099,.45,-7.74],[-.099,.45+sign*.087,-7.641],.009,.004);
      rod(fore,p.chrome,[-.099,.45,-7.74],[-.099+sign*.079,.45,-7.641],.008,.004);
      rod(fore,p.steel,[sign*.528,.038,-5.71],[sign*.603,.05,-5.737],.027,.023);
      rod(fore,p.darkMetal,[sign*.603,.05,-5.737],[sign*.604,.05,-5.864],.014,.003);
    }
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
    this.animate.push(jetPipe(this.parts[7],p,-1,[0,.087,5.28]));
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
    // Trace the rolled leading lip from its throat outward, and the
    // duct from the rear forward, so its normals face the open passage.
    loft(fore,p.plain,lipRows.slice(0,3).reverse(),44);
    loft(fore,p.darkMetal,lipRows.slice(2).reverse(),44);
    disc(fore,p.cavity,[0,.015,-4.758],.373,44).rotation.y=Math.PI;
    // Supersonic nose shock cone housing KLJ-6E radar — translates along Z with Mach!
    const cone=group(fore,"intake cone",[0,.015,-6.20]);
    cone.userData.axis=[0,0,1];
    const coneRows:Station[]=[
      [-.916,.004,-.004,.004],[-.592,.115,-.115,.115],[-.24,.205,-.205,.205],
      [.08,.250,-.250,.250],[.38,.275,-.275,.275],[.82,.260,-.260,.260],[1.42,.190,-.190,.190]
    ];
    loft(cone,p.radome,coneRows,36);
    disc(cone,p.radome,[0,0,-.9161],.0041,18).rotation.y=Math.PI;
    ring(cone,p.steel,[0,0,.384],.274,.004,28);
    // Boundary layer / inlet guide struts holding the cone inside the duct.
    for(let k=0;k<3;k++){
      const a=(k*2+1)*Math.PI/3;
      rod(fore,p.steel,[Math.cos(a)*.21,.015+Math.sin(a)*.21,-5.55],
        [Math.cos(a)*.38,.015+Math.sin(a)*.38,-5.55],.016,.016,8);
    }
    // Runtime cone travel follows air data. Park at the retracted stop.
  }
  greenhouse(){
    const fore=this.parts[1],p=this.paint;
    const {screen,pivot,base:sill}=j7Glazing(fore,{outer:p.plain,rubber:p.black,frame:p.frame,glass:p.glass,steel:p.steel});
    const arc:[number,number]=[-Math.PI*.5,Math.PI*.5];
    // Dark glare shield under the fixed pane, contoured around the HUD.
    // Enclose the forward lip of the tub so the upper barrel cannot show
    // as a white strip inside the windscreen.
    const hood:Station[]=[
      [-4.898,.103,.582,.674],[-4.742,.218,.581,.694],
      [-4.553,.283,.566,.708],[-4.391,.294,.547,.731],
      [-4.282,.293,.539,.742],[-4.231,.286,.534,.727]
    ];
    loft(screen,p.frame,smoothLoft(hood,3),32,arc);
    hoop(screen,p.black,hood.at(-1)!,.014,...arc,32);
    for(const s of [-1,1]){
      line(screen,p.black,[[s*.112,.67,-4.764],[s*.159,.682,-4.562],[s*.205,.699,-4.316]],.007);
    }
    for(const side of [-1,1]){
      const edge=alongSill(side);
      const pos:number[]=[],tex:number[]=[],faces:number[]=[];
      for(const [j,[x,y,z]] of edge.entries()){
        const hull=toStation(z);
        const a=sectionPoint(hull,side*1.16);
        const b=sectionPoint(hull,side*1.34);
        const row:V[]=[[x*.94,y-.034,z],[x+side*.016,y-.027,z],
          [lerp(x,a[0],.53),lerp(y,a[1],.42),z],[a[0]+side*.006,a[1],z],[b[0]-side*.012,b[1],z]];
        for(const [i,point] of row.entries()){
          pos.push(...point);tex.push((z-limits[0])/(limits[1]-limits[0]),.5-side*(.084+.021*i));
          const k=j*row.length+i;
          if(i&&j)faces.push(k-6,k-1,k,k-6,k,k-5);
        }
      }
      if(side<0)faces.reverse();
      mesh(sill,surface(pos,tex,faces),p.body);
      for(let j=3;j<edge.length-1;j+=3){
        const [x,y,z]=edge[j];
        bulb(sill,p.steel,[x+side*.011,y-.032,z],[.007,.009,.009],8);
      }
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
    this.animate.push(s=>{pivot.rotation.x=s.canopy*.72;});
  }
  private carrier(holder:T.Group,slot:number,where:V,outer:boolean){
    const p=this.paint,rows=plan.ribs as Rib[];
    const [x,y,z]=where;
    const main=group(holder,"station",where);
    main.userData.pylon=slot;
    main.userData.followsWing=true;
    group(main,"store").userData.slot=slot;
    const bottom=(dx:number,dz:number)=>{
      const at=wingBottomY(rows,Math.abs(x+dx),z+dz);
      if(at==null)throw Error("Missing J-7G carrier surface "+slot);
      return at-y;
    };
    // The outer hanger is near the aileron. End the load-bearing pad
    // ahead of its hinge, leaving only the lower rail projecting aft.
    const front=-.408,rear=outer?.034:.311;
    const low=outer?.083:.099;
    const pad:Station[]=[[-.588,.006,low,low+.021],[-.501,.031,low,low+.066],
      [front-.035,.039,low,low+.124]];
    for(let i=0;i<=10;i++){
      const u=i/10,dz=lerp(front,rear,u);
      const width=lerp(.041,.034,u);
      pad.push([dz,width,low,bottom(0,dz)+.005,0,.512]);
      // Match the spreading foot to the underside at both edges too.
      if(i>0){
        const a=lerp(front,rear,(i-1)/10);
        for(const side of [-1,1]){
          const at=(d:number,w:number,h:number):V=>[side*w,bottom(side*w,d)+h,d];
          quad(main,p.plain,[at(a,0,.002),at(dz,0,.002),at(dz,.055,-.006),at(a,.055,-.006)]);
          quad(main,p.steel,[at(a,.055,-.006),at(dz,.055,-.006),at(dz,.055,.002),at(a,.055,.002)]);
        }
      }
    }
    pad.push([rear+.063,.032,low,low+.097],[rear+.157,.021,low,low+.047],[.51,.006,low,low+.021]);
    loft(main,p.plain,pad,20);
    box(main,p.darkMetal,[0,low,-.036],[.084,.032,1.178],.006);
    for(const side of [-1,1]){
      box(main,p.steel,[side*.039,low+.008,-.036],[.013,.024,1.114],.003);
      for(const u of [.18,.77]){
        const d=lerp(front,rear,u);
        rod(main,p.steel,[side*.029,low+.048,d],[side*.046,low+.048,d],.011,.008,12);
        rod(main,p.steel,[side*.026,bottom(0,d)-.046,d],[side*.041,bottom(0,d)-.046,d],.009,.007,10);
      }
    }
    // These stay with the wing when the removable assembly is absent.
    // Fit the two pick-ups to the spacing of the spars in internals().
    const webs=group(holder,"carrier rib");
    webs.userData.internals=true;
    const j=rows.findIndex(r=>r[0]>=Math.abs(x));
    const a=rows[j-1],b=rows[j],f=(Math.abs(x)-a[0])/(b[0]-a[0]);
    const level=lerp(a[3],b[3],f);
    const spanAt=(u:number)=>lerp(lerp(a[1],a[2],u),lerp(b[1],b[2],u),f);
    const back=Math.max(z+rear,spanAt(.62));
    rod(webs,p.steel,[x,level,spanAt(.26)],[x,level,back],.012,.011,10);
    for(const u of [.18,.77]){
      const d=lerp(front,rear,u);
      const landing=y+bottom(0,d)+.004;
      rod(webs,p.frame,[x,level,z+d],[x,landing,z+d],.015,.021,12);
      box(webs,p.steel,[x,landing+.006,z+d],[.061,.012,.057],.003);
    }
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
          const sheet=foil(g,mat,slice,side,{front:f0,rear:f1,pivot:at,uvScale:4.165});
          if(label==="flap"){
            // The inboard corner crosses the aft edge of the wheel well.
            // Relieve its lower face using the same aperture as the wing.
            const cut=handed(side,[.58,-.52,.26],[1.46,-.22,1.16]);
            const local=(v:V):V=>[v[0]-at[0],v[1]-at[1],v[2]-at[2]];
            openWell(sheet,[local(cut[0]),local(cut[1])],true);
            wingBayRoof(g,sheet,[local(cut[0]),local(cut[1])],p.strut);
          }
        };
        const skin=foil(carrier,mat,slice,side,{front:.142,rear:hinge-.002,uvScale:4.165});
        if(j===0){
          // A shallow crown at the wing root bridges the top of the
          // fork pocket without lowering a rigid web through the oleo.
          const {position,normal}=skin.geometry.attributes;
          for(let k=0;k<position.count;k++){
            const x=Math.abs(position.getX(k)),z=position.getZ(k),y=position.getY(k);
            if(y<-.3 || normal.getY(k)<.1)continue;
            const span=1-T.MathUtils.smoothstep(x,.661,1.047);
            const fore=T.MathUtils.smoothstep(z,-.647,.203);
            const aft=1-T.MathUtils.smoothstep(z,1.174,1.597);
            position.setY(k,lerp(y,Math.max(y,-.196),span*fore*aft));
          }
          skin.geometry.computeVertexNormals();
          openWell(skin,handed(side,[.58,-.52,.26],[1.46,-.22,1.16]),true);
          // The retracted fork passes through the inboard rib inside the
          // fuselage. Remove its end cap without opening the upper airfoil.
          openWell(skin,handed(side,[.586,-.52,.26],[.604,-.214,1.16]));
          wingBayRoof(carrier,skin,handed(side,[.58,-.52,.26],[1.46,-.22,1.16]),p.strut);
          wingBayWalls(carrier,skin,handed(side,[.58,-.52,.26],[1.46,-.22,1.16]),p.strut);
        }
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
        const holder=Math.abs(where[0])<=rows[seam][0]?root:tip;
        this.carrier(holder,k*2+i,where,k===1);
      }
      // All-moving horizontal stabilators rooted cleanly inside the aft fuselage.
      const piv:V=[side*shell.tailPin[0],shell.tailPin[1],shell.tailPin[2]];
      rod(this.parts[9+i],p.steel,[side*.36,.035,4.196],[side*.50,.035,4.196],.034,.032,12);
      const stab=group(this.parts[9+i],"stabilator",piv);
      stab.userData.axis=[1,side*shell.tailSlope,0];
      const hRows=shell.tailplane as Rib[];
      foil(stab,p.tail,hRows,side,{pivot:piv,uvScale:2.04});
      this.animate.push(s=>{stab.rotation.x=-.38*s.pitch;});
    }
  }
  empennage(){
    const p=this.paint,base=this.parts[11];
    // Tall swept vertical tail (overall height 4.10 m above ground with gear 1.59 m -> y=2.51 m).
    const rows=shell.fin as Rib[];
    const [ratio,bottom,top]=shell.rudder;
    const rudder=verticalHinge(base,p.fins[0],p.steel,rows,1,ratio,bottom,top,[4.43,4.36]);
    const axis=new T.Vector3(...rudder.userData.axis);
    this.animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.38*s.yaw);});
    rod(base,p.plain,[0,2.485,5.713],[0,2.503,6.47],.048,.042,14);
    rod(base,p.steel,[0,2.506,6.399],[0,2.508,6.527],.026,.007,12);
    const beacon=bulb(base,p.light,[0,2.55,6.194],[.028,.035,.052],10);
    beacon.userData.live=true;
    const fair=group(this.parts[2],"ventral keel");
    // One continuous, thin blade. Map the diagonal dielectric panel in the
    // side projection, so the paint seam does not introduce a rib or cap.
    const sheet=canvas(768,192);
    sheet.fillStyle="#"+p.plain.color.getHexString();
    sheet.fillRect(0,0,768,192);
    sheet.fillStyle="#"+p.radome.color.getHexString();
    sheet.beginPath();
    sheet.moveTo(0,0);sheet.lineTo(243,0);sheet.lineTo(372,192);sheet.lineTo(0,192);
    sheet.fill();
    sheet.strokeStyle="rgba(22,38,51,.5)";
    sheet.lineWidth=2;
    sheet.stroke();
    for(const x of [260,627]){
      sheet.beginPath();
      sheet.moveTo(x,13);sheet.lineTo(x+100,188);sheet.stroke();
      for(let i=0;i<9;i++){
        sheet.fillStyle="rgba(36,54,61,.52)";
        sheet.fillRect(x+5+i*10,15+i*17.5,2.3,2.3);
      }
    }
    const paint=p.plain.clone();
    paint.color.set(0xffffff);
    paint.map=texture(sheet);
    const blade=foil(fair,paint,shell.ventral as Rib[],1,{vertical:true});
    const {position,uv}=blade.geometry.attributes;
    for(let i=0;i<position.count;i++)
      uv.setXY(i,(position.getZ(i)-2.4)/2.8,(position.getY(i)+.96)/.7);
    // The mounting strip follows the curved belly. The two airbrakes
    // move ahead of it and clear the keel at their trailing edges.
    for(const s of [-1,1]){
      const foot:V[]=[];
      for(let j=0;j<=26;j++){
        const z=2.466+j*.1;
        const x=s*(.018+.029*Math.sin(Math.PI*j/26));
        const y=j7SkinY(x,z);
        foot.push([x,y-.001,z]);
        if(j%2===1)bulb(fair,p.steel,[x,y-.008,z],[.009,.005,.009],8);
      }
      line(fair,p.belly,foot,.012,8);
      rod(base,p.steel,[s*.031,2.47,6.087],[s*.084,2.575,6.121],.014,.009,10);
    }
  }
  internals(){
    const p=this.paint;
    const make=(idx:number)=>{const g=group(this.parts[idx],"airframe frames");g.userData.internals=true;return g;};
    const c=make(0),f=make(1),a=make(2);
    for(const r of fuselage.slice(1,-1)){
      const g=r[0]<-2.85?f:r[0]>2.5?a:c;
      // At the forward lip the frame is a thin annulus between the duct
      // and the outer barrel, not a circular rib across the airflow.
      if(r[0]<-6)hoop(g,p.steel,[r[0],r[1]-.034,r[2]+.034,r[3]-.034,0,r[5]],.012,-Math.PI,Math.PI,44);
      else if(r[0]>.257 && r[0]<1.168){
        // The main wheel pockets interrupt the lower arc. Close the web
        // above the retracted gear instead of crossing the bay walls.
        const halfWidth=r[1]*.84,top=r[3]-.06;
        const run:V[]=[];
        for(let j=0;j<=36;j++){
          const a=2.01*(j/18-1);
          run.push(sectionPoint([r[0],halfWidth,r[2]+.06,top],a));
        }
        line(g,p.steel,run,.014,8,1);
        rod(g,p.steel,run[0],run[36],.014,.014,10);
      }else hoop(g,p.steel,[r[0],r[1]*.84,r[2]+.06,r[3]-.06],.014,-Math.PI,Math.PI,18);
    }
    // Continuous stringers tie the ring frames together. Follow the
    // curved barrel and split them at the same stations as the hull.
    // The first full frame is aft of the annular inlet. Keep the
    // pressure-shell stringers clear of its rolled, open front edge.
    for(const [group_,from,to] of [[f,1,5],[c,5,10],[a,10,14]] as const){
      for(let k=0;k<14;k++){
        const angle=tau*(k+.5)/14;
        if(group_===f && Math.cos(angle)>.48)continue;
        const segments=fuselage.slice(from,to+1).map(r=>{
          const q=sectionPoint([r[0],r[1]*.887,r[2]+.072,r[3]-.073],angle);
          // Run the side longerons above the inboard wheel pocket.
          if(group_===c && Math.abs(q[0])>.486 && q[1]<-.165 && r[0]>=-.6 && r[0]<=1.8)q[1]=-.185;
          return q;
        });
        line(group_,p.steel,segments,.011,6);
      }
    }
    for(const s of [-1,1]){
      // Intake divides around the pressure cell and rejoins ahead of
      // the compressor. Section widths are an internal volume estimate.
      // The round barrel narrows towards its lower quadrant. Follow the
      // inside wall around the cockpit and lift the return over the wells.
      const channel:Station[]=[[-4.724,.145,-.322,.287,s*.181],[-4.546,.139,-.338,.264,s*.291],
        [-4.147,.112,-.35,.246,s*.396],[-3.48,.118,-.355,.249,s*.424],
        [-2.85,.125,-.364,.27,s*.425],[-2.27,.149,-.372,.291,s*.406],
        [-1.38,.17,-.383,.256,s*.361],[.476,.18,-.183,.25,s*.297],[1.384,.154,-.19,.331,s*.162]];
      loft(f,p.darkMetal,channel.slice(0,5),24);
      loft(c,p.darkMetal,channel.slice(4),24);
      for(const q of channel.slice(1,-1))hoop(q[0]<-2.85?f:c,p.steel,q,.008);
      for(let k=0;k<3;k++){
        const y=-.131+k*.077;
        line(c,k===2?p.harness:p.chrome,[[s*.497,y,-2.835],[s*.522,y,-1.856],[s*.536,y,.371],
          [s*.438,y,1.39],[s*.39,y+.07,2.928]],.011,8);
      }
      const root=make(3+(s>0?1:0)),tip=make(5+(s>0?1:0));
      // Set the end of the web behind the rolled root seam. The
      // transverse rods must finish inside the first rib, not on its edge.
      const row=(r:Rib,u:number):V=>{
        if(r!==ribs[0])return [r[0]*s,r[3],lerp(r[1],r[2],u)];
        const v=.064;
        return [lerp(r[0],ribs[1][0],v)*s,lerp(r[3],ribs[1][3],v),
          lerp(lerp(r[1],r[2],u),lerp(ribs[1][1],ribs[1][2],u),v)];
      };
      const ribs=plan.ribs as Rib[];
      for(let i=0;i+1<ribs.length;i++){
        const section=i<plan.division?root:tip;
        for(const u of [.26,.62])rod(section,p.steel,row(ribs[i],u),row(ribs[i+1],u),.021,.012,8);
        for(let k=0;k<3;k++){
          const q=k===0?ribs[i]:ribs[i].map((v,j)=>lerp(v,ribs[i+1][j],k/3)) as Rib;
          rod(section,p.frame,row(q,.15),row(q,.751),.014,.011,8);
        }
      }
    }
    // Single WP-13F internal engine core.
    const m=make(7);
    rod(m,p.frame,[0,.087,1.40],[0,.087,2.40],.36,.35,24);
    rod(m,p.steel,[0,.087,2.40],[0,.087,3.60],.35,.33,24);
    rod(m,p.heat,[0,.087,3.60],[0,.087,4.45],.33,.36,24);
    rod(m,p.darkMetal,[0,.087,4.45],[0,.087,5.128],.36,.308,24);
    for(let j=0;j<15;j++){
      const z=1.419+j*.199;
      ring(m,j<6?p.steel:p.heat,[0,.087,z],j<6?.358:.346,.012,32);
    }
    for(let i=0;i<12;i++){
      const b=i*tau/12,x=Math.sin(b),y=Math.cos(b);
      rod(m,p.heat,[.287*x,.087+.287*y,2.489],[.299*x,.087+.299*y,3.436],.072,.062,12);
      rod(m,p.steel,[.372*x,.087+.372*y,2.604],[.372*x,.087+.372*y,3.239],.012);
    }
    const dish=group(f,"antenna drive");
    rod(dish,p.frame,[0,.015,-5.32],[0,.015,-5.86],.121,.097,24);
    disc(dish,p.harness,[0,.015,-5.913],.161,40).rotation.y=Math.PI;
    ring(dish,p.steel,[0,.015,-5.916],.163,.009,40);
    for(let j=-5;j<=5;j++){
      const y=.025*j,w=Math.sqrt(.15**2-y*y);
      rod(dish,p.darkMetal,[-w,.015+y,-5.918],[w,.015+y,-5.918],.004,.004,6);
    }
    // Registered installations (fuel tanks, hydraulics, battery, generator).
    const fit=installations["J-7G" as keyof typeof installations];
    if(fit)for(const row of fit){
      const [key,carrier,pos,sz]=row as [string,number,V,V];
      if(key==="radar")continue;
      const u=group(this.parts[carrier],key,pos);u.userData.internals=true;
      box(u,key.startsWith("tank")?p.harness:p.seat,[0,0,0],[sz[0]*1.8,sz[1]*1.8,sz[2]*1.8],.018);
    }
  }
}
