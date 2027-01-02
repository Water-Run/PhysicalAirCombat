// SPDX-License-Identifier: GPL-3.0-or-later
// Original Chengdu J-7G exterior built from public three-view dimensions:
// length 14.885 m (incl. pitot), span 8.32 m, height 4.10 m, double-delta
// cranked-arrow wing (57/42 deg LE sweep), nose intake with moving shock cone,
// single-piece windscreen + rear-hinged bubble canopy, single WP-13F turbojet.
// All coordinates are metres relative to the project CG (right / up / aft).
import * as T from "three";
import {bayBearings,noseAxis,contourPanel,openWell,handed,noseWell,stationBottomY,wingBottomY,wingTopY} from "./bays";
import {strutBay,legFairing,type Plan} from "./skew_bay";
import {batch,box,bulb,canvas,texture,clamp,disc,foil,clearEnds,group,hoop,lerp,line,loft,mesh,quad,ring,rod,
  sectionPoint,station,surface,tau,verticalHinge,type Station,type Rib,type V,ribsBetween,boxEnd} from "./geometry";
import {beside,RUDDER,socket,tailRoot,tongue} from "./travel";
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
const ROOT_PANEL=plan.slat_start_m;
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","WP-13F","reserve motor","left tailplane","right tailplane","vertical tail",
  "ventral reserve","nose strut","left strut","right strut"];

// Tubular Fishbed-derived fuselage with slim forward intake lip, widened
// spine behind the rear-hinged canopy, and waisted aft nozzle collar.
const fuselage=shell.barrel as Station[];
const foreEnd=fuselage.findIndex(r=>r[0]===shell.seams[0]),midEnd=fuselage.findIndex(r=>r[0]===shell.seams[1]);
const limits:[number,number]=[fuselage[0][0],fuselage.at(-1)![0]];
const ribs=smoothLoft(fuselage,4);
const toStation=(z:number)=>station(ribs,z);
function j7SkinY(wx:number,wz:number):number{
  const ys:number[]=[];
  const fy=stationBottomY(ribs,wx,wz);if(fy!==null)ys.push(fy);
  const wy=wingBottomY(plan.ribs as Rib[],Math.abs(wx),wz);if(wy!==null)ys.push(wy);
  if(!ys.length)return station(ribs,wz)[2];
  const skin=Math.min(...ys);
  return skin;
}

// Main leg. Three photographs of the F-7BGI, which shares this airframe, put
// the wheel pocket 1 m ahead of the wheel and the leaf hinge 0.35 m from the
// centre line. The strut folds inward and forward in one swing.
const BAY={hinge:.35,lip:.766,front:-.71,rear:.09};
const FOOT=[-.66,-.20,.105];
const foldedLeg=(side:number)=>{
  const leg=linkage.legs[side<0?1:2],to=T.MathUtils.degToRad;
  return new T.Matrix4().makeRotationX(to(leg.retract.pitch_deg))
    .multiply(new T.Matrix4().makeRotationZ(to(leg.retract.roll_deg))).setPosition(...(leg.pivot as V));
};
/** Axis of the folded strut in plan, with the unit normal towards the nose. */
function laneAxis(side:number){
  const m=foldedLeg(side),a=new T.Vector3(0,0,0).applyMatrix4(m),b=new T.Vector3(0,-1,0).applyMatrix4(m).sub(a);
  const f=b.x>0?-1:1,nx=-b.z,nz=b.x;
  return {at:(l:number,w:number):[number,number]=>[a.x+b.x*l+f*nx*w,a.z+b.z*l+f*nz*w],
    reach:(x:number,w:number)=>(x-a.x-f*nx*w)/b.x};
}
/** Half width of the opening ahead of and behind the strut axis. The rear edge
 *  leaves room for the cover, which stands 0.08 m off the axis as it swings.
 *  The strut itself fills the narrow end around the trunnion. */
const LANE={end:-.062,kink:.26,front:.094,rear:.099,cover:.12};
const laneHalf=(l:number,rear:boolean)=>lerp(.056,rear?LANE.rear:LANE.front,clamp((l-LANE.end)/(LANE.kink-LANE.end)));
/** Convex outline: inboard front, kink, trunnion end, kink, inboard rear. */
function strutLane(side:number):Plan{
  const {at,reach}=laneAxis(side),x=side*BAY.lip;
  return [at(reach(x,LANE.front),LANE.front),at(LANE.kink,LANE.front),at(LANE.end,laneHalf(LANE.end,false)),
    at(LANE.end,-laneHalf(LANE.end,true)),at(LANE.kink,-LANE.rear),at(reach(x,-LANE.rear),-LANE.rear)];
}
/** The folded strut occupies this part of the wing. */
function inLane(side:number,at:V,margin:number){
  if(Math.abs(at[0])<BAY.lip+margin&&at[2]>BAY.front-margin&&at[2]<BAY.rear+margin)return true;
  const lane=strutLane(side),c=[0,1].map(k=>lane.reduce((q,v)=>q+v[k],0)/lane.length);
  return lane.every((a,i)=>{
    const b=lane[(i+1)%lane.length],l=Math.hypot(b[0]-a[0],b[1]-a[1]);
    const d=(x:number,z:number)=>((b[0]-a[0])*(z-a[1])-(b[1]-a[1])*(x-a[0]))/l;
    return d(at[0],at[2])*Math.sign(d(c[0],c[1]))>-margin;
  });
}
/** Lined pocket between the intake duct and the side skin. */
function wheelPocket(parent:T.Group,p:Paints<any>,side:number,skin:T.Mesh){
  const g=group(parent,"main wheel pocket"),n=22;
  const flank=(y:number,z:number)=>{
    const [,w,lo,hi,,k=1]=station(ribs,z),c=Math.min(1,Math.abs(y-(lo+hi)*.5)/((hi-lo)*.5));
    return w*Math.pow(Math.sqrt(1-Math.pow(c,2/k)),k);
  };
  const ring=(z:number):[number,number][]=>{
    const inner=BAY.hinge+.004,top=.372,out:[number,number][]=[[inner,j7SkinY(inner,z)+.012],[inner,top]];
    for(let i=0;i<=n;i++){const y=lerp(top,-.018,i/n);out.push([flank(y,z)-.012,y]);}
    return out;
  };
  // The end walls stand behind the edge of the opening, or a slanting view
  // finds the gap between them and the skin.
  const steps=16,z=(j:number)=>lerp(BAY.front-.006,BAY.rear+.006,j/steps);
  for(let j=0;j<steps;j++){
    const a=ring(z(j)),b=ring(z(j+1));
    for(let i=0;i+1<a.length;i++){
      const f:[V,V,V,V]=[[side*a[i][0],a[i][1],z(j)],[side*a[i+1][0],a[i+1][1],z(j)],[side*b[i+1][0],b[i+1][1],z(j+1)],[side*b[i][0],b[i][1],z(j+1)]];
      if(side<0)f.reverse();
      // The strut foot reaches in through the outer wall.
      const mid=(z(j)+z(j+1))*.5;
      if(i>1&&a[i+1][1]<FOOT[2]&&mid>FOOT[0]&&mid<FOOT[1])continue;
      quad(g,p.strut,f);
    }
  }
  for(const end of [0,steps]){
    const at=z(end),rim=ring(at);
    // The barrel is made of flat facets, up to 6 mm off the smooth section, so
    // the edge follows the skin itself.
    for(let i=0;i<=26;i++){
      const x=lerp(.655,BAY.hinge+.004,i/26);
      const hit=new T.Raycaster(new T.Vector3(side*x,-1,at),new T.Vector3(0,1,0)).intersectObject(skin)[0];
      rim.push([x,(hit?hit.point.y:j7SkinY(x,at))+.003]);
    }
    rim.push(rim[0]);
    // Concentric rows, so that the baked occlusion follows the open side.
    const xyz:number[]=[],uv:number[]=[],idx:number[]=[],m=rim.length,rows=8,ahead=(side>0)===(end>0);
    for(let q=0;q<=rows;q++)rim.forEach(([x,y],i)=>{
      xyz.push(side*lerp(.5,x,q/rows),lerp(0,y,q/rows),at);uv.push(x,y);
      if(!q||!i)return;
      const b=q*m+i,a=b-1,c=b-m,d=a-m;
      idx.push(...(ahead?[d,a,b,d,b,c]:[d,b,a,d,c,b]));
    });
    mesh(g,surface(xyz,uv,idx),p.strut);
    // The skin rises by .7 across the lower edge, so the inner points, which move
    // outboard, need more height to stay clear of it.
    line(g,p.frame,rim.map(([x,y])=>[side*(x+(x<.5?.006:-.006)),y+(y<-.05?x<.5?.009:.004:0),at+(end?-.003:.003)] as V),.003,6);
  }
  for(const u of [.3,.7]){
    const at=lerp(BAY.front,BAY.rear,u);
    rod(g,p.steel,[side*(BAY.hinge+.008),-.40,at],[side*(BAY.hinge+.008),.34,at],.007,.007,8);
  }
}
/** Ends of the notch between the side skin and the lane, inside the wing. */
function notchCheeks(parent:T.Group,p:Paints<any>,side:number){
  const lane=strutLane(side),g=group(parent,"bay lining"),rows=plan.ribs as Rib[];
  for(const [a,b] of [[BAY.front,lane[0][1]],[lane.at(-1)![1],BAY.rear]]){
    for(let i=0;i<8;i++){
      const z0=lerp(a,b,i/8),z1=lerp(a,b,(i+1)/8),x=BAY.lip+.004;
      const low=(z:number)=>wingBottomY(rows,x,z)!+.005,high=(z:number)=>wingTopY(rows,x,z)!-.006;
      const f:[V,V,V,V]=[[side*x,low(z0),z0],[side*x,low(z1),z1],[side*x,high(z1),z1],[side*x,high(z0),z0]];
      if(side<0)f.reverse();
      quad(g,p.strut,f);
    }
  }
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
  // The trunnion sits in the wing; the wheel leaf hangs on the fuselage.
  if(!nose)swing.userData.motion={wing_bearing:true};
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
    // The strut stands outboard of the wheel. A knee at its foot keeps the
    // wheel upright while the leg folds, so the axle stays athwartships.
    const hub=link[0]+side*t*.573,sleeve=.655*l;
    rod(swing,p.steel,[-.030,0,0],[.030,0,0],.034,.034,18);
    rod(swing,p.strut,[0,.03,0],[0,-.30*l,0],.044,.043,20);
    rod(swing,p.strut,[0,-.30*l,0],[0,-sleeve,0],.043,.043,20,true);
    rod(swing,p.darkMetal,[0,-sleeve+.045,0],[0,-sleeve,0],.047,.047,20,true);
    ring(swing,p.steel,[0,-sleeve,0],.040,.006,24).rotation.x=Math.PI*.5;
    rod(oleo,p.chrome,[0,.03,0],[0,l-sleeve+.065,0],.031,.031,20);
    rod(oleo,p.strut,[0,-.052,0],[0,.10,0],.043,.039,18);
    bulb(carrier,p.darkMetal,[0,0,0],[.046,.050,.050],14);
    rod(carrier,p.strut,[0,0,0],[hub,0,0],.036,.032,16);
    line(swing,p.darkMetal,[[side*.05,-.04,.02],[side*.053,-.35*l,.022],[side*.051,-sleeve+.02,.022]],.006,7);
    line(oleo,p.darkMetal,[[side*.047,.10,.018],[side*.05,.03,.02],[side*.03,-.045,.01]],.006,7);
    // The strut door is bolted to the leg and closes the wing lane.
    const cover=group(swing,"strut door"),axis=laneAxis(side),foot=side*(BAY.lip+.004);
    const rim=(u:number,rear:boolean):[number,number]=>{
      const w0=rear?-LANE.rear:LANE.front,l=lerp(axis.reach(foot,w0),LANE.cover,u);
      const gap=rear?.009+.017*(1-clamp((l-LANE.cover)/.14)):.006;
      return axis.at(l,(rear?-1:1)*(laneHalf(l,rear)-gap));
    };
    legFairing(cover,p.covers[1],p.strut,rim,j7SkinY,foldedLeg(side));
    // Ahead of the cover a shroud over the strut fills the end of the lane.
    for(let i=0;i<14;i++){
      const at=(k:number,y:number):V=>{const a=lerp(-1.35,1.35,k/14);return [.0475*Math.sin(a),y,.0475*Math.cos(a)];};
      quad(cover,p.covers[1],[at(i,-.155),at(i+1,-.155),at(i+1,.045),at(i,.045)]);
    }
    const back=foldedLeg(side).invert(),mid=(l:number,up:number|null):V=>{
      const [x,z]=axis.at(l,0);
      return new T.Vector3(x,up===null?pivot[1]:j7SkinY(x,z)+up,z).applyMatrix4(back).toArray() as V;
    };
    for(const l of [.20,.40,.60])rod(swing,p.steel,mid(l,.012),mid(l,null),.012,.010,10);
  }
  gearWheel(wheelGrp,p,r,t);
  // Contoured bay doors matched to the exact fuselage & wing underside skin.
  const doorW=leg.door.width,doorLen=leg.door.length;
  const [dx,,dz]=leg.door.hinge;
  const pin=nose?noseAxis(dx,dz,doorLen,j7SkinY):{y:j7SkinY(dx,dz),slope:0};
  const dy=pin.y;
  const door=group(parent,"hinged door",[dx,dy,dz]);
  const dSide=nose?1:side;
  const seam=nose?.006:.010,a=dz-doorLen*.5+(nose?.012:seam),b=dz+doorLen*.5-seam;
  contourPanel(door,p.covers[nose?0:1],p.strut,[dx,dy,dz],dx+dSide*(nose?.003:.009),dx+dSide*(doorW-(nose?.005:.008)),a,b,j7SkinY,nose?.006:.007,nose?24:72,28);
  bayBearings(parent,door,p.belly,p.strut,j7SkinY,doorLen,dSide,pin.slope,nose?[.16,.79]:[.14,.51,.88],nose?.0038:.008);
  return s=>{
    const lift=1-T.MathUtils.smoothstep(s.gear,.105,.901);
    const doorOpen=T.MathUtils.smoothstep(s.gear,0,.104);
    swing.visible=true;
    swing.rotation.x=lift*T.MathUtils.degToRad(leg.retract.pitch_deg);
    swing.rotation.z=lift*T.MathUtils.degToRad(leg.retract.roll_deg)+T.MathUtils.degToRad(leg.retract.roll_sine_deg)*Math.sin(Math.PI*lift);
    if(!nose)carrier.rotation.z=-swing.rotation.z;
    door.setRotationFromAxisAngle(new T.Vector3(0,pin.slope,1).normalize(),T.MathUtils.degToRad(leg.door.angle_deg)*doorOpen);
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
    const noseSkin=loft(fore,p.body,ribs.slice(0,foreEnd*4+1),52,arc,[0,0,0],limits);
    const midSkin=loft(center,p.body,ribs.slice(foreEnd*4,midEnd*4+1),52,arc,[0,0,0],limits);
    const aftSkin=loft(aft,p.body,ribs.slice(midEnd*4),52,arc,[0,0,0],limits);
    // Lower-only wheel wells — keep upper cheeks and fuselage flanks intact.
    openWell(noseSkin,[[-.18,-.72,-5.156],[.18,-.30,-3.761]],true);
    noseWell(this.parts[13],p,false,[[-.18,-.58,-5.156],[.18,.085,-3.761]],-.36,0.,j7SkinY);
    // Return the upper sill over the lip of the closed panel. Keep
    // the lower opening full size for the wheel and steering fork.
    const lip=group(fore,"nose door reveal");
    for(const side of [-1,1])for(let j=0;j<44;j++){
      const edge=(k:number,outer:boolean):V=>{
        const z=lerp(-5.157,-3.760,k/44);
        const x=(outer?.184:.165)*side;
        return [x,j7SkinY(x,z)+(outer?.002:.024),z];
      };
      quad(lip,p.frame,[edge(j,true),edge(j,false),edge(j+1,false),edge(j+1,true)]);
    }
    // The side skin opens from the leaf hinge up to the wing root.
    for(const side of [-1,1])openWell(midSkin,handed(side,[BAY.hinge-.010,-.72,BAY.front],[BAY.lip,-.022,BAY.rear]));
    // Inside the wing root the foot of the folded strut passes the side skin.
    for(const side of [-1,1])openWell(midSkin,handed(side,[.60,-.05,FOOT[0]],[BAY.lip,FOOT[2],FOOT[1]]));
    for(const side of [-1,1])wheelPocket(center,p,side,midSkin);
    // Barrel laps are flush and live in the finish map. A tube at a row
    // of skin vertices occludes the entire neighbouring strip in the bake.
    // Raised dorsal spine running from the rear-hinged canopy to the fin root,
    // with a tapered solid front bulkhead cap closing cleanly behind the canopy.
    // Both barrels cross the cockpit. Remove the top skin inside the tub
    // so the seat does not pass through a painted deck.
    for(const skin of [noseSkin,midSkin])openWell(skin,[[-.316,.27,-3.853],[.316,.95,-2.636]]);
    const spine:Station[]=[
      [-2.504,.305,.374,1.047,0,.9],[-2.38,.309,.428,1.041,0,.92],
      [-1.713,.296,.472,.998,0,.95],[-.98,.283,.489,.974],
      [-.184,.281,.494,.963],[1.028,.272,.487,.955],[1.668,.269,.503,.945],
      [2.365,.244,.464,.944],[2.945,.203,.449,.963],[3.712,.137,.415,.958],[4.458,.087,.42,.836]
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
    loft(aft,p.plain,[[4.01,.025,.745,.783],[4.474,.121,.668,.888],[4.98,.139,.645,.91],[5.74,.128,.654,.893],[5.972,.082,.694,.852],[6.032,.018,.75,.793]],32);
    ring(aft,p.steel,[0,.773,5.679],.13,.008,32);
    disc(aft,p.darkMetal,[0,.7715,6.032],.0181,24);
    for(const x of [-.231,.231]){
      line(center,p.steel,[[x,.764,-2.56],[x,.803,-1.93],[x,.782,1.72],[x*.72,.772,3.11]],.009);
      rod(fore,p.darkMetal,[x,.595,-4.61],[x*1.19,.581,-4.452],.017,.009,12);
      for(const z of [-2.37,-2.13,-1.89,-1.65])
        rod(center,p.darkMetal,[x,.812,z],[x,.839,z+.012],.008,.008,8);
    }
    rod(center,p.plain,[0,.925,-2.02],[0,1.32,-1.9],.045,.021,12);
    // Ventral Type 30-1 30 mm cannon fairing (right belly forward of wing root).
    bulb(center,p.darkMetal,[.32,-.49,-1.95],[.075,.07,.88],14);
    rod(center,p.steel,[.32,-.49,-2.90],[.32,-.49,-2.40],.024,.024,12);
    // Upper port boom, mounting shoe and incidence vanes.
    loft(fore,p.plain,[[-6.50,.037,.345,.418,-.099],[-6.32,.052,.33,.44,-.098],
      [-5.95,.056,.345,.476,-.087],[-5.60,.014,.41,.477,-.073]],20);
    rod(fore,p.steel,[-.099,.40,-6.43],[-.099,.40,-7.05],.031,.019,14);
    rod(fore,p.chrome,[-.099,.40,-7.05],[-.099,.40,spec.nose_m],.018,.004,14);
    for(const sign of [-1,1]){
      rod(fore,p.darkMetal,[-.099,.40,-7.36],[-.099,.40+sign*.087,-7.261],.009,.004);
      rod(fore,p.chrome,[-.099,.40,-7.36],[-.099+sign*.079,.40,-7.261],.008,.004);
      rod(fore,p.steel,[sign*.452,.038,-5.45],[sign*.527,.05,-5.477],.027,.023);
      rod(fore,p.darkMetal,[sign*.527,.05,-5.477],[sign*.528,.05,-5.604],.014,.003);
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
    loft(mount,p.heat,[fuselage.at(-1)!,[5.78,.404,-.317,.491],
      [5.796,.352,-.265,.439],[5.77,.318,-.231,.405],[5.682,.315,-.228,.402]],52);
    ring(mount,p.darkMetal,[0,.087,5.79],.378,.008,64);
    for(let i=0;i<24;i++){
      const a=tau*i/24;
      bulb(mount,p.steel,[.385*Math.cos(a),.087+.385*Math.sin(a),5.787],[.005,.005,.004],8);
    }
    this.animate.push(jetPipe(this.parts[7],p,-1,[0,.087,5.68]));
    void aftSkin;
  }
  intake(){
    const fore=this.parts[1],p=this.paint;
    // Sharp circular annular lip leading into recessed dark intake duct.
    const lipRows:Station[]=[
      [-6.30,.336,-.321,.351],[-6.40,.334,-.32,.35],[-6.406,.329,-.314,.344],
      [-6.39,.323,-.308,.338],[-6.22,.341,-.324,.358],
      [-5.75,.392,-.360,.424],[-5.20,.42,-.370,.470],
    ];
    // Trace the rolled leading lip from its throat outward, and the
    // duct from the rear forward, so its normals face the open passage.
    loft(fore,p.plain,lipRows.slice(0,4).reverse(),44);
    loft(fore,p.darkMetal,lipRows.slice(3).reverse(),44);
    disc(fore,p.cavity,[0,.05,-5.20],.42,44).rotation.y=Math.PI;
    // Supersonic nose shock cone housing KLJ-6E radar — translates along Z with Mach!
    const cone=group(fore,"intake cone",[0,.015,-6.10]);
    cone.userData.axis=[0,0,1];
    const coneRows:Station[]=[
      [-.62,.004,-.004,.004],[-.40,.082,-.082,.082],[-.16,.146,-.146,.146],
      [.06,.181,-.181,.181],[.27,.196,-.196,.196],[.57,.190,-.190,.190]
    ];
    loft(cone,p.radome,coneRows,36);
    // The moving body is a shell, open at the rear. It slides over the sleeve.
    loft(cone,p.darkMetal,([[.57,.190],[.57,.184],[.27,.184],[.20,.180]] as [number,number][])
      .map(([z,q])=>[z,q,-q,q] as Station),36);
    disc(cone,p.radome,[0,0,-.6201],.0041,18).rotation.y=Math.PI;
    ring(cone,p.steel,[0,0,.274],.196,.004,28);
    // Fixed centre sleeve, carried by three arms behind the rear stop of the
    // cone. The jack moves the cone 0.24 m forward and 0.09 m stays engaged.
    const sleeve=group(fore,"duct centre body");
    loft(sleeve,p.darkMetal,([[-5.86,.170],[-5.84,.176],[-5.42,.176],[-5.30,.172],[-5.201,.150]] as [number,number][])
      .map(([z,q])=>[z,q,.015-q,.015+q] as Station),36);
    disc(sleeve,p.darkMetal,[0,.015,-5.86],.170,36).rotation.y=Math.PI;
    for(let k=0;k<3;k++){
      const a=(k*2+1)*Math.PI/3+Math.PI/2;
      rod(sleeve,p.steel,[Math.cos(a)*.170,.015+Math.sin(a)*.170,-5.42],
        [Math.cos(a)*.412,.043+Math.sin(a)*.405,-5.42],.016,.016,8);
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
      [-4.498,.103,.582,.674],[-4.342,.218,.581,.694],
      [-4.153,.283,.566,.708],[-3.991,.294,.547,.731],
      [-3.882,.293,.539,.742],[-3.831,.286,.534,.727]
    ];
    loft(screen,p.frame,smoothLoft(hood,3),32,arc);
    hoop(screen,p.black,hood.at(-1)!,.014,...arc,32);
    for(const s of [-1,1]){
      line(screen,p.black,[[s*.112,.67,-4.364],[s*.159,.682,-4.162],[s*.205,.699,-3.916]],.007);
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
    // The floor is just above the roof of the nose wheel bay, under the boots.
    box(deck,p.cavity,[0,-.7865,.065],[.644,.017,1.59],.006);
    for(const side of [-1,1])box(deck,p.frame,[side*.309,-.605,.036],[.046,.38,1.58],.022);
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
      for(const [j,all] of [rows.slice(0,seam+1),rows.slice(seam)].entries()){
        const carrier=j===0?root:tip,mat=p.wings[i];
        // The body side is the inner end of the two root panels. The
        // stub that runs on inside it stays with the wing.
        const panel=(label:string,fh:number)=>{
          const slice=j?all:ribsBetween(all,ROOT_PANEL);
          if(!j)foil(carrier,mat,ribsBetween(all,all[0][0],ROOT_PANEL),side,{...tongue("J-7G",label,fh),uvScale:4.165});
          const a=slice[0],b=slice.at(-1)!;
          const piv=(f:number):V=>[side*a[0],a[3],lerp(a[1],a[2],f)];
          const at=piv(fh),g=group(carrier,label,at);
          g.userData.hinge=fh;
          g.userData.axis=new T.Vector3(b[0]-a[0],side*(b[3]-a[3]),side*(lerp(b[1],b[2],fh)-at[2])).normalize().toArray();
          foil(g,mat,clearEnds(slice,undefined,j?.021:0),side,{...tongue("J-7G",label,fh),free:beside("J-7G",label),pivot:at,uvScale:4.165});
        };
        const skin=foil(carrier,mat,all,side,{...socket("J-7G","leading edge",.140),
          ...socket("J-7G",j?"aileron":"flap",hinge),uvScale:4.165});
        if(j===0){
          // The side skin of the fuselage hides the stub inside it. Open the
          // stub for the wheel, then the slanting lane for the folded strut.
          openWell(skin,handed(side,[.586,-.4,BAY.front],[.668,.4,BAY.rear]));
          const lane=strutLane(side),notch:Plan=[[side*.658,BAY.front],[side*BAY.lip,BAY.front],[side*BAY.lip,BAY.rear],[side*.658,BAY.rear]];
          strutBay(carrier,skin,lane,[0,1,2,3,4],p.strut);
          strutBay(carrier,skin,notch,[0,2],p.strut);
          notchCheeks(carrier,p,side);
        }
        panel("leading edge",.140);
        panel(j?"aileron":"flap",hinge);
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
      rod(this.parts[9+i],p.steel,[side*.36,piv[1],piv[2]],[side*.67,piv[1],piv[2]],.034,.032,12);
      const stab=group(this.parts[9+i],"stabilator",piv);
      stab.userData.axis=[1,side*shell.tailSlope,0];
      const hRows=shell.tailplane as Rib[];
      const fit=tailRoot([this.parts[0],this.parts[2]],side,piv,hRows);
      foil(stab,p.tail,fit.ribs,side,{root:fit.root,pivot:piv,uvScale:2.04});
      this.animate.push(s=>{stab.rotation.x=-.38*s.pitch;});
    }
  }
  empennage(){
    const p=this.paint,base=this.parts[11];
    // Tall swept vertical tail (overall height 4.10 m above ground with gear 1.59 m -> y=2.51 m).
    const rows=shell.fin as Rib[];
    const [ratio,bottom,top]=shell.rudder;
    // The rudder ends above the fin's root fairing, whose ridge is at .909.
    const rudder=verticalHinge(base,p.fins[0],p.steel,rows,1,ratio,Math.max(bottom,.921),top,[4.60,4.90],rows,RUDDER);
    const axis=new T.Vector3(...rudder.userData.axis);
    this.animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.38*s.yaw);});
    rod(base,p.plain,[0,2.485,6.02],[0,2.503,6.943],.048,.042,14);
    rod(base,p.steel,[0,2.506,6.872],[0,2.508,7.0],.026,.007,12);
    const beacon=bulb(base,p.light,[0,2.55,6.62],[.028,.035,.052],10);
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
      uv.setXY(i,(position.getZ(i)-2.25)/3.1,(position.getY(i)+.96)/.7);
    // The mounting strip follows the curved belly. The two airbrakes
    // move ahead of it and clear the keel at their trailing edges.
    for(const s of [-1,1]){
      const foot:V[]=[];
      for(let j=0;j<=26;j++){
        const z=2.316+j*.116;
        const x=s*(.018+.029*Math.sin(Math.PI*j/26));
        const y=j7SkinY(x,z);
        foot.push([x,y-.001,z]);
        if(j%2===1)bulb(fair,p.steel,[x,y-.008,z],[.009,.005,.009],8);
      }
      line(fair,p.belly,foot,.012,8);
      rod(base,p.steel,[s*.031,2.47,6.51],[s*.084,2.575,6.544],.014,.009,10);
    }
  }
  internals(){
    const p=this.paint;
    const make=(idx:number)=>{const g=group(this.parts[idx],"airframe frames");g.userData.internals=true;return g;};
    const c=make(0),f=make(1),a=make(2);
    for(const r of fuselage.slice(1,-1)){
      const g=r[0]<shell.seams[0]?f:r[0]>2.9?a:c;
      // At the forward lip the frame is a thin annulus between the duct
      // and the outer barrel, not a circular rib across the airflow.
      if(r[0]<-5.2)hoop(g,p.steel,[r[0],r[1]-.012,r[2]+.012,r[3]-.012,0,r[5]],.007,-Math.PI,Math.PI,44);
      // The rings stand between the side ducts and the skin.
      else hoop(g,p.steel,[r[0],r[1]-.028,r[2]+.028,r[3]-.028],.010,-Math.PI,Math.PI,44);
    }
    // Continuous stringers tie the ring frames together. Follow the
    // curved barrel and split them at the same stations as the hull.
    // The first full frame is aft of the annular inlet. Keep the
    // pressure-shell stringers clear of its rolled, open front edge.
    for(const [group_,from,to] of [[f,1,foreEnd],[c,foreEnd,midEnd],[a,midEnd,fuselage.length-2]] as const){
      for(let k=0;k<14;k++){
        const angle=tau*(k+.5)/14;
        if(group_===f && Math.cos(angle)>.48)continue;
        // No stringer fits between the inlet duct and the skin.
        const rows=fuselage.slice(from,to+1).filter(r=>r[0]>-5.2);
        const at=(r:Station)=>sectionPoint([r[0],r[1]-.03,r[2]+.03,r[3]-.03],angle);
        // The wheel pocket interrupts the side longerons between its frames.
        const mid=at(station(ribs,-.3)),cut=group_===c && Math.abs(mid[0])>BAY.hinge-.03 && mid[1]<.42;
        for(const run of cut?[[...rows.filter(r=>r[0]<BAY.front),station(ribs,BAY.front-.02)],
          [station(ribs,BAY.rear+.02),...rows.filter(r=>r[0]>BAY.rear+.03)]]:[rows])
          line(group_,p.steel,run.map(at),.011,6);
      }
    }
    for(const s of [-1,1]){
      // Intake divides around the pressure cell and rejoins ahead of
      // the compressor. Section widths are an internal volume estimate.
      // The round barrel narrows towards its lower quadrant. Follow the
      // inside wall around the cockpit and lift the return over the wells.
      // Each side passes half of the rated engine flow below choking.
      const channel:Station[]=[[-5.19,.145,-.29,.38,s*.29],[-5.02,.145,-.285,.375,s*.322],
        [-4.55,.158,-.335,.30,s*.352],[-3.8,.165,-.36,.218,s*.383],[-3.08,.166,-.365,.215,s*.388],
        [-2.45,.164,-.365,.218,s*.386],[-1.9,.162,-.36,.235,s*.372],
        [-1.05,.158,-.34,.31,s*.21],[-.70,.155,-.29,.34,s*.165],[.09,.155,-.27,.36,s*.165],[1.75,.154,-.19,.341,s*.162]];
      const [fore,mid]=[1,0].map(i=>{const g=group(this.parts[i],"intake duct");g.userData.internals=true;return g;});
      loft(fore,p.darkMetal,channel.slice(0,6),24);
      loft(mid,p.darkMetal,channel.slice(5),24);
      for(const q of channel.slice(1,-1)){
        const [z,w,lo,hi,x]=q;
        hoop(z<shell.seams[0]?fore:mid,p.steel,[z,w+.008,lo-.008,hi+.008,x],.008);
      }
      for(let k=0;k<3;k++){
        const y=-.131+k*.077;
        line(c,k===2?p.harness:p.chrome,[[s*.37,y+.51,-2.435],[s*.36,y+.51,-1.456],[s*.34,y+.54,-.75],[s*.34,y+.54,.13],
          [s*.438,y+.2,1.79],[s*.39,y+.07,3.328]],.011,8);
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
        const web=(paint:T.Material,a:V,b:V,ra:number,rb:number,n:number)=>{
          if(section===tip){rod(section,paint,a,b,ra,rb,n);return;}
          const at=(u:number)=>a.map((q,j)=>lerp(q,b[j],u)) as V,size=(u:number)=>lerp(ra,rb,u);
          let first=-1;
          for(let k=0;k<=60;k++){
            const free=k<60&&!inLane(s,at((k+.5)/60),.03);
            if(free&&first<0)first=k;
            if(!free&&first>=0){if(k-first>1)rod(section,paint,at(first/60),at(k/60),size(first/60),size(k/60),n);first=-1;}
          }
        };
        for(const u of [.26,.62])web(p.steel,row(ribs[i],u),row(ribs[i+1],u),.021,.012,8);
        for(let k=0;k<3;k++){
          const q=k===0?ribs[i]:ribs[i].map((v,j)=>lerp(v,ribs[i+1][j],k/3)) as Rib;
          web(p.frame,row(q,boxEnd(q,.14)),row(q,boxEnd(q,plan.hinge)),.014,.011,8);
        }
      }
    }
    // Single WP-13F internal engine core.
    const m=make(7);
    rod(m,p.frame,[0,.087,1.8],[0,.087,2.8],.36,.35,24);
    rod(m,p.steel,[0,.087,2.8],[0,.087,4],.35,.33,24);
    rod(m,p.heat,[0,.087,4],[0,.087,4.85],.33,.36,24);
    rod(m,p.darkMetal,[0,.087,4.85],[0,.087,5.528],.36,.308,24);
    for(let j=0;j<15;j++){
      const z=1.819+j*.199;
      ring(m,j<6?p.steel:p.heat,[0,.087,z],j<6?.358:.346,.012,32);
    }
    for(let i=0;i<12;i++){
      const b=i*tau/12,x=Math.sin(b),y=Math.cos(b);
      rod(m,p.heat,[.287*x,.087+.287*y,2.889],[.299*x,.087+.299*y,3.836],.072,.062,12);
      rod(m,p.steel,[.372*x,.087+.372*y,3.004],[.372*x,.087+.372*y,3.639],.012);
    }
    const dish=group(f,"antenna drive");
    rod(dish,p.frame,[0,.015,-5.32],[0,.015,-5.86],.112,.09,24);
    disc(dish,p.harness,[0,.015,-5.913],.145,40).rotation.y=Math.PI;
    ring(dish,p.steel,[0,.015,-5.916],.146,.009,40);
    for(let j=-5;j<=5;j++){
      const y=.025*j,w=Math.sqrt(.135**2-y*y);
      rod(dish,p.darkMetal,[-w,.015+y,-5.918],[w,.015+y,-5.918],.004,.004,6);
    }
    // Registered installations (hydraulics, battery, generator).
    const fit=installations["J-7G" as keyof typeof installations];
    if(fit)for(const row of fit){
      const [key,carrier,pos,sz]=row as [string,number,V,V];
      if(key==="radar"||key.startsWith("tank"))continue;
      const u=group(this.parts[carrier],key,pos);u.userData.internals=true;
      box(u,p.seat,[0,0,0],[sz[0]*1.8,sz[1]*1.8,sz[2]*1.8],.018);
    }
  }
}
