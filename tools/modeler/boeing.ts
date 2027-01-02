// SPDX-License-Identifier: GPL-3.0-or-later
// Original Boeing 737-800 exterior from public Boeing Airport Planning
// Manual dimensions: length 39.47 m, fuselage 3.76 x 4.01 m, span 35.79 m
// with 2.45 m blended winglets, height 12.55 m, 25 deg quarter-chord sweep,
// 5 deg dihedral, CFM56-7B flattened-bottom nacelles, 3 flap track fairings
// per wing, wheelbase 15.60 m, track 5.70 m. Coordinates: right / up / aft.
import {harness} from "./harness";
import * as T from "three";
import {fitElevators} from "./liner_parts";
import {wiper} from "./wipers";
import {contourPanel,openWell,handed,noseWell,stationBottomY,wingBottomY,wingBayRoof,wingBayWalls} from "./bays";
import {batch,box,bulb,clamp,color,disc,foil,clearEnds,group,hoop,lerp,loft,mesh,quad,ring,rod,
  sectionPoint,station,surface,tau,line,verticalHinge,type Station,type Rib,type V,ribsBetween} from "./geometry";
import {beside,RUDDER,socket,tongue,trackFairing} from "./travel";
import {Paints,wingletPaint,nacellePaint} from "./livery";
import {equipment} from "./aircraft";
import {glaze,type Window} from "./glazing";
import {smoothLoft} from "./sections";
import type {Animate,JetPose} from "./mechanics";
import linkage from "../../data/gear/B737-800.json";
import fleet from "../../data/fleet.json";
import shape from "../../data/shells/B737-800.json";

const spec=fleet["B737-800"];
const names=["centre barrel","forward barrel","rear deck","left root","right root","left wing",
  "right wing","CFM56 left","CFM56 right","left stabilizer","right stabilizer","vertical tail",
  "reserve fin","nose strut","left strut","right strut"];

// Fitted to Boeing D6-58325-7 Rev C, sheet 2-14. Reference is the
// extended nose axle, 4.09 m behind the nose. All three views use the
// same scale. The APU end lies forward of the rudder trailing edge.
const fuselage=shape.barrel as Station[];
// A derived axle offset can round a few ulps past the first section.
// Use the station itself for slicing, then check the axle separately.
const noseTip=fuselage[0][0];
if(Math.abs(spec.contact_m[1]-noseTip-4.09)>1.e-5)throw Error("737-800 nose datum");
const limits:[number,number]=[noseTip,noseTip+spec.length_m];
const [foreSeam,aftSeam]=shape.seams;
const ribs=smoothLoft(fuselage,4);
const bellyRibs=smoothLoft([
  [-6.0,1.25,-1.99,-.96,0,.85],[-3.5,2.08,-2.127,-.58,0,.78],
  [.5,2.14,-2.149,-.48,0,.76],[4.0,2.02,-2.121,-.52,0,.78],[6.2,1.20,-1.965,-.82,0,.85]
],8);
function b737SkinY(wx:number,wz:number):number{
  const ys:number[]=[];
  const fy=stationBottomY(ribs,wx,wz);if(fy!==null)ys.push(fy);
  const by=stationBottomY(bellyRibs,wx,wz);if(by!==null)ys.push(by);
  const wy=wingBottomY(spec.plan.ribs as Rib[],Math.abs(wx),wz);if(wy!==null)ys.push(wy);
  if(ys.length)return Math.min(...ys);
  return station(ribs,wz)[2];
}

// Match the folded NG installation, including the long fore and aft
// run-outs of the wing/body fairing visible on Skymark JA737N at Naha.
// Never substitute the bottom of the barrel for an out-of-span wing
// sample. This previously created a step where the two lofts overlapped.
const returnPin=1.8228;
const wheelRim=1.1+Math.sqrt(.6**2-.598**2);
const shoulderWidth=3.-returnPin;
function wingHeel(z:number):number{
  return wingBottomY(spec.plan.ribs as Rib[],3.,Math.max(-1.98,Math.min(3.46,z)))!-.011;
}
function shoulderY(x:number,z:number):number{
  const t=clamp((Math.abs(x)-returnPin)/shoulderWidth),u=1.-t;
  const a=-2.036,b=wingHeel(z);
  return u*u*u*a+3*u*u*t*(a+.118)+3*u*t*t*(b-.203)+t*t*t*b-.036*Math.sin(Math.PI*t)**2;
}
// The bottom, shoulder and rolled upper return form one continuous skin.
// Narrow it aft of the wing and fair it into the pressure barrel.
function bellyY(x:number,z:number):number{
  x=Math.abs(x);
  if(x<=wheelRim)return lerp(b737SkinY(x,z),-2.101,T.MathUtils.smoothstep(x,.83,wheelRim));
  if(x>=returnPin)return shoulderY(x,z)-.002;
  const t=(x-wheelRim)/(returnPin-wheelRim);
  return lerp(-2.101,-2.038,t*t*(2.-t));
}
// The main wheels fold into an unpressurized bay below the cabin floor. Close
// its ceiling, both bulkheads and the beams that carry the cut barrel sides.
const mainBayHalfLength=.80;
function mainBay(owner:T.Group,p:Paints<any>,side:number,wz:number){
  const bay=group(owner,"bay lining"),top=-.44,cut=-.85;
  const front=wz-mainBayHalfLength,rear=wz+mainBayHalfLength,n=16;
  // Half width of the pressure barrel at a height below its widest point.
  const half=(y:number,z:number)=>{
    let a=0,b=station(ribs,z)[1];
    for(let i=0;i<40;i++){
      const m=(a+b)*.5,h=stationBottomY(ribs,m,z);
      if(h!==null&&h<y)a=m;else b=m;
    }
    return a;
  };
  const face=(f:[V,V,V,V],inward:V)=>{
    const u=f[1].map((v,k)=>v-f[0][k]),w=f[3].map((v,k)=>v-f[0][k]);
    const d=(u[1]*w[2]-u[2]*w[1])*inward[0]+(u[2]*w[0]-u[0]*w[2])*inward[1]+(u[0]*w[1]-u[1]*w[0])*inward[2];
    quad(bay,p.strut,d>0?f:[f[3],f[2],f[1],f[0]]);
  };
  const z=(j:number)=>lerp(front,rear,j/n);
  for(let j=0;j<n;j++){
    const a=z(j),b=z(j+1);
    face([[0,top,a],[side*half(top,a),top,a],[side*half(top,b),top,b],[0,top,b]],[0,-1,0]);
    // Box beam 8 mm either side of the remaining barrel skin.
    const levels=[cut-.012,(top+cut)*.5,top];
    for(let k=0;k<2;k++)for(const out of [-1,1]){
      const at=(y:number,q:number):V=>[side*(half(Math.max(y,cut),q)+out*.008),y,q];
      face([at(levels[k],a),at(levels[k],b),at(levels[k+1],b),at(levels[k+1],a)],[side*out,0,0]);
    }
    const lip=(q:number,out:number):V=>[side*(half(cut,q)+out*.008),levels[0],q];
    face([lip(a,-1),lip(b,-1),lip(b,1),lip(a,1)],[0,-1,0]);
  }
  for(const [q,inward] of [[front,1],[rear,-1]]){
    const wide=half(top,q);
    for(let i=0;i<20;i++){
      const x0=wide*i/20,x1=wide*(i+1)/20;
      face([[side*x0,bellyY(x0,q)+.015,q],[side*x1,bellyY(x1,q)+.015,q],[side*x1,top,q],[side*x0,top,q]],[0,0,inward]);
    }
    // Outboard of the barrel the bulkhead runs up to the lower wing skin.
    const head=(x:number)=>Math.min(top,(wingBottomY(spec.plan.ribs as Rib[],x,q)??top-.012)+.012);
    for(let i=0;i<14;i++){
      const x0=lerp(wide,2.985,i/14),x1=lerp(wide,2.985,(i+1)/14);
      const f:[V,V,V,V]=[[side*x0,bellyY(x0,q)+.015,q],[side*x1,bellyY(x1,q)+.015,q],[side*x1,head(x1),q],[side*x0,head(x0),q]];
      if(f[3][1]-f[0][1]>.02&&f[2][1]-f[1][1]>.005)face(f,[0,0,inward]);
    }
    // The hydraulic reservoirs hang on the front wall between the first two.
    for(const x of [.42,.97,1.32,1.66])
      rod(bay,p.frame,[side*x,bellyY(x,q)+.05,q+inward*.008],[side*x,top,q+inward*.008],.014,.014,6);
  }
  for(const t of [.17,.39,.61,.83]){
    const q=lerp(front,rear,t);
    rod(bay,p.frame,[side*.02,top-.008,q],[side*(half(top,q)-.03),top-.008,q],.016,.016,6);
  }
}
function shoulderApron(owner:T.Group,paint:T.Material){
  const xyz:number[]=[],uv:number[]=[],idx:number[]=[];
  // Keep the well and its door bearing in the same material section.
  // Beyond the wing a narrower, round section returns to the barrel.
  // Its width, depth and paint boundary have independent run-outs.
  const nx=72,nr=22,nz=156,cols=nx+nr+1;
  const ease=T.MathUtils.smootherstep;
  for(const side of [-1,1]){
    for(let j=0;j<=nz;j++){
      const z=lerp(-4.91,5.07,j/nz);
      const barrel=station(ribs,z);
      const wing=ease(z,-4.09,-.15)*(1.-ease(z,2.668,4.86));
      const cut=ease(z,2.665,3.83)+(1.-ease(z,-3.62,-1.81));
      const end=z<0?clamp((-z-2.18)/2.73):clamp((z-2.99)/2.08);
      const taper=1.-end*end;
      const heel=wingHeel(clamp(z,-1.4,2.66));
      for(let i=0;i<cols;i++){
        const f=Math.min(1,i/nx),t=Math.max(0,(i-nx)/nr),u=1.-t;
        // Roll the wing-side edge back into the upper skin along the
        // tangent to the door. A second arc rounds the unwinged ends.
        const x=i<=nx?3*f:3.+3.*t*u*(.236*u+.13*t)-1.34*t**3;
        const y=i<=nx?bellyY(x,z):heel-.002+3.*t*u*u*.122+
          (3.*t*t*u+t**3)*(-.435-heel+.002);
        const h=f+.121*t;
        const a=1.22*h;
        const [skinX,skinY]=sectionPoint(barrel,Math.PI-a);
        // Project off the actual longitudinal section. Ease the radial
        // stand-off to zero at the join to avoid a raised edge.
        const k=Math.sin(Math.PI*h/1.121);
        const bulge=taper*(.081*(1.-h/1.121)+.335*k*k)-.01
          -end**4*(.027+.223*h*h);
        const roundX=skinX+bulge*Math.sin(a);
        const roundY=skinY-bulge*Math.cos(a);
        const vertex=xyz.length/3;
        // At the trailing edge the last part of the upper return is
        // buried in the flap. Let only the rounded fillet emerge aft.
        const blend=wing*(1.-.295*cut*ease(f,.27,1.));
        xyz.push(side*lerp(roundX,x,blend),lerp(roundY,y,blend),z);
        uv.push((z-limits[0])/(limits[1]-limits[0]),.22-.1*i/nx);
        if(i&&j){
          const a=vertex-cols-1,b=vertex-cols,c=vertex,d=vertex-1;
          idx.push(...(side>0?[a,b,c,a,c,d]:[a,c,b,a,d,c]));
        }
      }
    }
  }
  return mesh(group(owner,"wing root fairing"),surface(xyz,uv,idx),paint);
}

// Fair the fixed fin into the curved afterbody. Both ends of each
// transverse section are captured by the two parent surfaces. Keep the
// skirt entirely inboard of the trimmable stabilizer's root bearing.
function finFillet(base:T.Group,paint:T.Material){
  const bracket=group(base,"dorsal fillet");
  const fin=(z:number,y:number)=>{
    const [,le,te,,thick]=station(shape.fin as Station[],y);
    const u=clamp((z-le)/(te-le));
    return thick*(.012+1.49*Math.sqrt(u)-.63*u-1.758*u**2+1.421*u**3-.5075*u**4);
  };
  for(const side of [-1,1]){
    const xyz:number[]=[],uv:number[]=[],idx:number[]=[];
    for(let i=0;i<=118;i++){
      const z=lerp(12.413,18.924,i/118);
      const [,width,bot,top,,k]=station(ribs,z);
      const roof=(x:number)=>(bot+top)*.5+(top-bot)*.5*Math.pow(1.-Math.pow(clamp(x/width),2/k),.5*k);
      const fade=.05+.95*T.MathUtils.smoothstep(z,12.413,13.93)*(1.-T.MathUtils.smoothstep(z,18.3,18.924));
      let meet=top;
      for(let j=0;j<4;j++)meet=roof(fin(z,meet));
      const peak=meet+.172*fade;
      const x0=fin(z,peak)-.016,x1=Math.min(.574,fin(z,meet)+.163*fade);
      for(let j=0;j<=12;j++){
        const t=j/12;
        const x=x0+(x1-x0)*t*t;
        const y=roof(x)+(peak-roof(x0))*(1.-t)**2-.012*t*t;
        xyz.push(x*side,y,z);
        uv.push((z-10.94)/9.91,Math.max(.006,(y-1.68)/7.85));
        if(i&&j){
          const n=i*13+j;
          if(side>0)idx.push(n-14,n-1,n,n-14,n,n-13);
          else idx.push(n-14,n,n-1,n-14,n-13,n);
        }
      }
    }
    mesh(bracket,surface(xyz,uv,idx),paint);
  }
}

function dualWheel(parent:T.Object3D,p:Paints<any>,r:number,t:number,spacing:number){
  for(const s of [-1,1]){
    const m=group(parent,"hub",[s*spacing,0,0]);
    const path=[[-.50,.56],[-.50,.78],[-.42,.92],[-.28,.99],[-.12,1.],[.12,1.],[.28,.99],[.42,.92],[.50,.78],[.50,.56]];
    const geo=new T.LatheGeometry(path.map(([z,y])=>new T.Vector2(y*r,z*t)),36);
    geo.rotateZ(-Math.PI/2);
    mesh(m,geo,p.rubber);
    rod(m,p.strut,[-.46*t,0,0],[.46*t,0,0],.58*r,.58*r,20);
    rod(m,p.darkMetal,[-.50*t,0,0],[.50*t,0,0],.24*r,.24*r,24);
    const x=s*.482*t;
    for(const ratio of [.33,.54,.78]){
      const rim=ring(m,ratio>.6?p.rubber:p.steel,[x,0,0],r*ratio,.008,32);
      rim.rotation.y=Math.PI*.5;
    }
    for(let j=0;j<10;j++){
      const a=tau*j/10,y=r*.426*Math.sin(a),z=r*.426*Math.cos(a);
      rod(m,p.darkMetal,[x-s*.027,y,z],[x+s*.006,y,z],r*.06,r*.055,8);
      rod(m,p.steel,[x-s*.018,.66*y,.66*z],[x+s*.011,.66*y,.66*z],r*.027,r*.026,6);
    }
    batch(m);
  }
  rod(parent,p.steel,[-spacing,0,0],[spacing,0,0],r*.16,r*.16,12);
}

function airlinerGear(parent:T.Group,p:Paints<any>,index:number,pos:V,height:number,
                      fixedShell:T.Group=parent):Animate {
  const nose=index===0,side=nose?0:index===1?-1:1;
  // Boeing 737-800: nose dual 27 in (r=0.343 m), main dual 44.5 in (r=0.560 m).
  const leg=linkage.legs[index];
  const {radius:r,width:t,spacing:span}=leg.wheel;
  const pivot=leg.pivot as V;
  const swing=group(parent,"gear swing",pivot);
  const cx=pos[0]-pivot[0],cz=pos[2]-pivot[2],l=height+pivot[1]-r;
  const oleo=group(swing,"oleo",[cx,-l,cz]);
  oleo.userData.extension=l;
  const wheels=group(oleo,"wheel");
  // The main journal is outboard of the trunnion. Keep the fixed
  // sleeve over the sliding piston rather than offset inside a tyre.
  const fat=nose?.073:.108;
  const end=l-r-Math.max(leg.retract.shorten_m,.315)-.085;
  const knee:V=[cx,-.70*end,cz];
  rod(swing,p.strut,[0,0,0],knee,fat*1.12,fat,22);
  rod(swing,p.strut,knee,[cx,-end,cz],fat,fat,22);
  rod(swing,p.darkMetal,[cx,-end+.086,cz],[cx,-end,cz],fat*1.12,fat*1.12,22);
  rod(oleo,p.chrome,[0,0,0],[0,l-end+.127,0],fat*.74,fat*.74,22);
  for(const sign of [-1,1]){
    const heel:V=[sign*.062,-.084,nose?-.11:-.406];
    rod(swing,p.steel,knee,heel,.031,.041,14);
    rod(swing,p.darkMetal,[heel[0]-.038,heel[1],heel[2]],[heel[0]+.038,heel[1],heel[2]],.043,.043,18);
  }
  dualWheel(wheels,p,r,t,span*.5);
  let lamp:T.Group|undefined;
  if(nose){
    // Ahead of the piston, which slides up past the lamp as the leg folds.
    const fixture=group(swing,"taxi fixture",[0,-.42,-.225]);
    box(fixture,p.frame,[0,0,0],[.24,.10,.14],.02);
    lamp=group(fixture,"runway lens",[0,0,-.08]);
    disc(lamp,p.light,[0,0,0],.055,18).rotation.y=Math.PI;
    lamp.visible=false;
  }
  // 737NG ATA 32-10-00. The outer leaf pivots on the wing, the centre
  // panel rides the shock strut and the crescent hinges on that panel.
  // In the closed pose the outer tyre face completes the belly contour.
  const {width:doorW,length:doorLen,hinge,angle_deg:angle}=leg.door;
  const [dx,heightAtPin,dz]=hinge;
  const dSide=nose?1:-side;
  const panelY=nose?b737SkinY:shoulderY;
  const front=dz-doorLen*.5+.012,back=dz+doorLen*.5-.012;
  const slope=nose?(panelY(dx,back)-panelY(dx,front))/(back-front):0.;
  const axis=new T.Vector3(0,slope,1).normalize();
  const low=Math.min(...Array.from({length:43},(_,j)=>{
    const t=doorLen*(j/42-.5);
    return panelY(dx,dz+t)-slope*t;
  }));
  const dy=nose?Math.min(heightAtPin,low-.014):low-.018;
  const door=group(parent,"hinged door",[dx,dy,dz]);
  // Seat the outer edge at the hinge. The sliding clearance belongs
  // between the hinge and the cut in the wing, not inside the door.
  const start=dx+dSide*(nose?.006:0),finish=dx+dSide*(doorW-.006);
  let crescent:T.Group|undefined;
  // Link angle is fitted to the shoulder, not a maintenance setting.
  const innerRatio=-.087;
  if(nose)contourPanel(door,p.covers[0],p.strut,[dx,dy,dz],start,finish,front,back,panelY,.018,24,42);
  if(!nose){
    const seam=2.435;
    contourPanel(door,p.belly,p.strut,[dx,dy,dz],start,side*(seam+.003),front,back,panelY,.018,42,42);
    // Author all three edges in the same folded frame. The inverse
    // trunnion turn places the centre skin on the fixed upper cylinder,
    // leaving the oleo, wheels and axle free to compress underneath.
    const unroll=-T.MathUtils.degToRad(leg.retract.roll_deg);
    const centre=group(swing,"door plate");
    centre.rotation.z=unroll;
    contourPanel(centre,p.covers[1],p.strut,pivot,side*(seam-.003),finish,front,back,panelY,.018,42,42);
    // The two panels sweep apart. Back the closed joint with a thin
    // flexible strip on the recess side, clear of the outer leaf.
    contourPanel(centre,p.rubber,p.rubber,pivot,side*(seam-.012),side*(seam+.009),front,back,
      (x,z)=>panelY(x,z)+.019+.005*T.MathUtils.smoothstep(Math.abs(x),seam-.011,seam),.003,5,42);
    for(const sign of [-1,1]){
      const seat=(x:number,z:number):V=>[side*x-pivot[0],panelY(side*x,dz+z)+.012-pivot[1],z];
      // Fixed cylinder brackets and the two upper stays move with the
      // centre section; none is coupled to the sliding axle carrier.
      rod(centre,p.steel,[-side*.24,-.174,sign*.059],seat(2.324,sign*.38),.014,.017,12);
      rod(centre,p.strut,[-side*.531,-Math.abs(cx),sign*.061],seat(1.994,sign*.245),.025,.033,14);
    }
    const hingeX=returnPin*side,hingeY=shoulderY(hingeX,dz);
    crescent=group(centre,"inner leaf",[hingeX-pivot[0],hingeY-pivot[1],dz-pivot[2]]);
    crescent.userData.motion={door_ratio:innerRatio,curved:true};
    const [wx,wz]=shape.openWells[index===1?"14":"15"];
    const flange=group(crescent,"outer axle return",[-hingeX,-hingeY,-dz]);
    const xyz:number[]=[],uv:number[]=[],triangles:number[]=[];
    const rim:V[]=[];
    // Return the moving door to the flat outer sidewall of the folded
    // tyre. A continuous curved skirt joins the strut panel to the seal.
    for(let j=0;j<=52;j++){
      const delta=.596*Math.sin(Math.PI*(j/52-.5)),z=wz+delta;
      const inner=Math.abs(wx)+Math.sqrt(.6**2-delta*delta);
      const y=Math.min(b737SkinY(inner,z)-.002,-2.101);
      const outer=Math.abs(hingeX),stop=shoulderY(outer,z)-.002;
      rim.push([inner*side,y,z]);
      for(let i=0;i<=9;i++){
        const u=i/9,n=j*10+i;
        xyz.push(lerp(inner,outer,u)*side,lerp(y,stop,u*u*(2-u)),z);
        uv.push(u,j/52);
        if(i&&j)triangles.push(n-11,n-10,n,n-11,n,n-1);
      }
    }
    if(side<0)triangles.reverse();
    mesh(flange,surface(xyz,uv,triangles),p.belly);
    line(flange,p.rubber,rim,.0025,8,1);
    // Return the lip up the outside of the tyre, retaining the centre
    // slot around the axle and the open circular face below the aircraft.
    // The free edge also sweeps around the fully compressed outside
    // tyre on landing. The higher fore/aft returns clear its shoulder
    // while the centre recess still admits the offset wheel axle.
    const upper=([x,_,z]:V):V=>[x,-1.847+.177*T.MathUtils.smoothstep(Math.abs(z-wz),.31,.534),z];
    for(let i=1;i<rim.length;i++){
      const [a,b]=side>0?[rim[i],rim[i-1]]:[rim[i-1],rim[i]];
      quad(flange,p.rubber,[a,upper(a),upper(b),b]);
    }
  }
  const opposite=nose?group(parent,"hinged door",[-dx,dy,dz]):null;
  if(opposite){
    opposite.userData.side=1;
    door.userData.side=-1;
    // The starboard panel opens towards the opposite observer. Rotate
    // the serial-number chart so both sides read from left to right.
    contourPanel(opposite,p.covers[0],p.strut,[-dx,dy,dz],-start,-finish,front,back,panelY,.018,24,42,
      undefined,(x,z)=>[(-start-x)/(finish-start),(back-z)/(back-front)]);
    const reveal=group(fixedShell,"nose door reveal");
    const well=group(reveal,"nose hinge bracket");
    for(const gate of [door,opposite]){
      const x=gate.position.x,side=gate.userData.side;
      gate.userData.motion={closed_y:dy,door_axis:axis.toArray(),unseat_m:0.,
        open_rad:Math.abs(angle)*Math.PI/180,door_sign:-side};
      const pin=(t:number):V=>[x,dy+slope*t,dz+t];
      const joint=(t:number):V=>[0,slope*t,t];
      for(const t of [-.811,-.163,.563,.861]){
        rod(well,p.chrome,pin(t-.082),pin(t+.082),.007,.007,14);
        for(const sign of [-1,1]){
          const u=t+sign*.056;
          const a:V=[x+side*.041,panelY(x+side*.041,dz+u)+.014,dz+u];
          rod(well,p.strut,pin(u-.012),pin(u+.012),.013,.013,14);
          rod(well,p.steel,pin(u),a,.009,.016,10);
          rod(gate,p.strut,joint(t+sign*.015),
            [-side*.069,panelY(x-side*.069,dz+t+sign*.019)-dy+.008,t+sign*.019],.01,.011,10);
        }
        rod(gate,p.darkMetal,joint(t-.033),joint(t+.033),.013,.013,16);
      }
      // This outward painted return is part of the exterior skin.
      // Keep it separate from the cavity lining and hinge fittings.
      for(let j=0;j<48;j++){
        const edge=(u:number,top:boolean):V=>{
          const z=lerp(front,back,u/48);
          return [x+side*.015,top?panelY(x,z)+.016:dy+slope*(z-dz)+.004,z];
        };
        quad(reveal,p.belly,[edge(j,false),edge(j+1,false),edge(j+1,true),edge(j,true)]);
      }
    }
  }
  return s=>{
    const lift=1-T.MathUtils.smoothstep(s.gear,.105,.901);
    const open=clamp(s.gear/.104);
    swing.visible=true;
    swing.rotation.x=lift*T.MathUtils.degToRad(leg.retract.pitch_deg);
    swing.rotation.z=lift*T.MathUtils.degToRad(leg.retract.roll_deg);
    door.setRotationFromAxisAngle(axis,T.MathUtils.degToRad(angle)*open);
    if(crescent)crescent.rotation.z=-T.MathUtils.degToRad(angle)*open*innerRatio;
    if(opposite)opposite.setRotationFromAxisAngle(axis,-T.MathUtils.degToRad(angle)*open);
    const shortening=leg.retract.shorten_m*T.MathUtils.smoothstep(lift,.055,.875);
    oleo.position.y=-l+clamp(s.compression[index]+shortening,0,l*.54);
    oleo.rotation.y=nose?-(s.noseSteer??s.steer*.52*(1-lift)):0;
    wheels.rotation.x=-s.wheel[index];
    if(lamp)lamp.visible=s.lamps&&s.gear>.995;
  };
}

export class Boeing {
  readonly root=new T.Group();
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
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
    this.animate.push(airlinerGear(this.parts[13],this.paint,0,[0,0,nose],h,this.parts[1]));
    this.animate.push(airlinerGear(this.parts[14],this.paint,1,[-track,0,main],h));
    this.animate.push(airlinerGear(this.parts[15],this.paint,2,[track,0,main],h));
    equipment(this.parts,this.paint,"B737-800");
    batch(this.root);
    this.pose({gear:1,wheel:[0,0,0],compression:[.1,.1,.1],steer:0,roll:0,pitch:0,yaw:0,
      flap:0,speedBrake:0,power:[0,0],nozzle:[1,1],burner:[0,0],stores:[0,0],canopy:0,lamps:false,time:0,
      flex:[[0,0,0],[0,0,0]],tailFlex:0});
  }
  pose(s:JetPose){for(const f of this.animate)f(s);}
  barrel(){
    const [center,fore,aft]=this.parts,p=this.paint;
    const arc:[number,number]=[-Math.PI,Math.PI];
    const skin=(lo:number,hi:number)=>ribs.filter(r=>r[0]>=lo && r[0]<=hi);
    const radome=p.body.clone(),enamel=color("#bac5cf",.36,.28);
    radome.roughness=.432;radome.metalness=.09;radome.color.set("#fcfcfb");
    const joint=-16.92,windshield=-16.66,endDeck=-14.745;
    const rim=station(ribs,endDeck);
    const nose=group(fore,"radome shell");
    loft(nose,radome,skin(noseTip,joint),96,arc,[0,0,0],limits);
    // Close the pole without relying on a zero-area loft row.
    const pole=station(ribs,noseTip);
    const cap=disc(nose,radome,[0,(pole[2]+pole[3])*.5,noseTip],1.,96);
    const tipUV=cap.geometry.attributes.uv;
    for(let i=0;i<tipUV.count;i++)tipUV.setXY(i,.0003,.25);
    cap.scale.set(pole[1],(pole[3]-pole[2])*.5,1.);
    cap.rotation.y=Math.PI;
    loft(fore,p.body,skin(joint,windshield),96,arc,[0,0,0],limits);
    // Lower half includes the forward portion of the actual nose-wheel
    // aperture. Only the upper half is replaced by the flight-deck shell.
    const chin=loft(fore,p.body,[...skin(windshield,-14.91),rim],48,
      [Math.PI*.5,Math.PI*1.5],[0,0,0],limits);
    // Continue the wrapped fuselage chart across the split at the
    // belly. The two sides of the UV seam must keep their orientation.
    const uv=chin.geometry.attributes.uv;
    for(let i=0;i<uv.count;i++)uv.setY(i,uv.getY(i)*.5-.25);
    openWell(chin,[[-.421,-2.30,-15.423],[.421,-1.05,-13.333]],true);
    const fSkin=loft(fore,p.body,[rim,...skin(-14.39,foreSeam)],96,arc,[0,0,0],limits);
    boeingShell(fore,p,windshield,endDeck);
    const cSkin=loft(center,p.body,skin(foreSeam,aftSeam),96,arc,[0,0,0],limits);
    const aftSkin=loft(aft,p.body,skin(aftSeam,20.20),96,arc,[0,0,0],limits);
    const windows:Window[]=[];
    const surfaceAt=(z:number,a:number)=>sectionPoint(station(ribs,z),a);
    const angle=(z:number,y:number)=>{
      const r=station(ribs,z),t=clamp((2*y-r[3]-r[2])/(r[3]-r[2]),-.999,.999);
      return Math.acos(Math.sign(t)*Math.pow(Math.abs(t),1/r[5]));
    };
    const rad=group(fore,"radome joint");
    hoop(rad,p.frame,station(ribs,joint),.0035,-Math.PI,Math.PI,96);
    for(const side of [-1,1]){
      for(const a of [.50,1.13,1.65,2.24]){
        const points:V[]=[];
        for(let i=0;i<=20;i++)points.push(surfaceAt(lerp(-17.67,joint-.053,i/20),side*a));
        line(rad,enamel,points,.003,6,1);
      }
      for(const y of [-.29,-.57]){
        const base=surfaceAt(-16.14,side*angle(-16.14,y));
        const knee:V=[base[0]+side*.111,y-.035,-16.175];
        bulb(fore,enamel,base,[.015,.045,.076],10);
        rod(fore,p.steel,base,knee,.018,.015,8);
        rod(fore,p.steel,knee,[knee[0],y-.035,-16.322],.012,.007,8);
      }
      const aperture=(z:number,y:number,rx:number,ry:number,round:number)=>{
        const outline:[number,number][]=[];
        for(let j=0;j<20;j++){
          const a=tau*j/20;
          const rad=(n:number)=>Math.sign(n)*Math.pow(Math.abs(n),round);
          const at=z+rx*rad(Math.cos(a));
          outline.push([at,side*angle(at,y+ry*rad(Math.sin(a)))]);
        }
        windows.push({outline,rim:rx>.1?.011:.007});
      };
      // Hold the cabin window belt at the same height through both tapers.
      for(let i=0;i<50;i++){
        const z=-11.88+i*.506;
        if(Math.abs(z+.96)<.36||Math.abs(z-.056)<.36||i===15)continue;
        aperture(z,.452,.127,.184,.67);
      }
      const entry=(z:number,bottom:number,top:number,width:number,exit=false)=>{
        const ship=z<foreSeam?fore:z>aftSeam?aft:center;
        const door=group(ship,exit?"overwing exit":"entry door surround");
        const at=(u:number,y:number)=>{
          const q=surfaceAt(z+u,side*angle(z+u,y));
          q[0]+=side*.004;return q;
        };
        // Long straight edges in side elevation are curved in space.
        // Sample those edges as well as the corner radii. A uniformly
        // stepped superellipse skipped most of the door jamb.
        const trim:V[]=[];
        const r=exit?.075:.131;
        const uv=(a:number):[number,number]=>[Math.cos(a),Math.sin(a)];
        for(let j=0;j<4;j++){
          const [u,v]=uv((j+.5)*Math.PI*.5);
          const cx=Math.sign(u)*(width*.5-r),cy=v>0?top-r:bottom+r;
          for(let k=0;k<7;k++){
            const [x,y]=uv((j+k/7)*Math.PI*.5);
            trim.push(at(cx+x*r,cy+y*r));
          }
          const [x,y]=uv((j+1)*Math.PI*.5);
          const steps=j%2===0?10:24;
          for(let k=0;k<steps;k++){
            const t=k/steps;
            trim.push(at(lerp(cx,j%2?cx:-cx,t)+x*r,lerp(cy,j%2?top+bottom-cy:cy,t)+y*r));
          }
        }
        trim.push(trim[0]);
        line(door,p.frame,trim,exit?.006:.008,8,1);
        aperture(z,.602,exit?.091:.073,exit?.131:.078,.94);
        const handle=at(-.083,.278);
        bulb(door,p.frame,handle,[.019,.035,.116],12);
        // The grip stands proud of its boss.
        const grip=(u:number):V=>{const q=at(u,.28);q[0]+=side*.02;return q;};
        rod(door,p.chrome,grip(-.172),grip(.006),.013,.013,9);
        if(!exit){
          const sill:V[]=[];
          for(let j=0;j<=8;j++)sill.push(at(width*(j/8-.5),bottom-.036));
          line(door,p.darkMetal,sill,.021);
          for(const y of [-.266,.778])rod(door,enamel,at(width*.5-.052,y),at(width*.5+.067,y),.011);
        }
      };
      entry(-12.746,-.673,1.183,side<0?.835:.775);
      entry(-.953,-.202,.937,.54,true);
      entry(.058,-.202,.937,.54,true);
      entry(14.006,-.668,1.194,.807);
    }
    for(const body of [fSkin,cSkin,aftSkin])
      glaze(body,group(body.parent!,"window frames"),limits,windows,p.glass,enamel);
    this.cabin();
    openWell(fSkin,[[-.421,-2.30,-15.423],[.421,-1.05,-13.333]],true);
    noseWell(this.parts[13],p,false,[[-.42,-2.04,-15.43],[.42,-.54,-13.33]],-1.79);
    for(const side of [-1,1])openWell(cSkin,handed(side,[.25,-2.30,.95],[2.65,-.85,2.75]),true);
    // Wing-to-body aerodynamic belly fairing + iconic 737NG recessed circular
    // main-wheel belly wells with aerodynamic rubber lip seals.
    const fair=shoulderApron(center,p.belly);
    for(const side of [-1,1]){
      const [wx,wz,linerRadius]=shape.openWells[side<0?"14":"15"],half=.66;
      openWell(fair,handed(side,[1.1-half,-2.3,wz-half],[wheelRim,-.88,wz+half]),true);
      openWell(fair,handed(side,[wheelRim-.002,-2.3,wz-.600],[1.83,-.88,wz+.600]),true);
      // Continuous passage from the circular tyre recess into the
      // strut slot. There is no rigid plate between these openings.
      openWell(fair,handed(side,[1.824,-2.36,wz-.782],[3.005,-.793,wz+.782]),true);
      mainBay(center,p,side,wz);
      const well=group(center,"main wheel recess");
      const pos:number[]=[],uv:number[]=[],idx:number[]=[];
      // Join the rectangular cutout to a circular rim on the curved belly.
      // The visible hub belongs to the rotating wheel, not to the fairing.
      for(let j=0;j<=64;j++){
        const a=tau*j/64,dx=Math.cos(a),dz=Math.sin(a);
        for(const rr of [half/Math.max(Math.abs(dx),Math.abs(dz))+.004,linerRadius,.584,.575]){
          const x=wx+dx*rr,z=wz+dz*rr;
          const y=bellyY(x,z);
          pos.push(x,rr===.575?-.46:rr===.584?y-.017:y,z);uv.push(j/64,rr);
        }
        if(j)for(let k=0;k<3;k++){
          const n=j*4+k;idx.push(n-4,n,n+1,n-4,n+1,n-3);
        }
      }
      const barrel=mesh(well,surface(pos,uv,idx),p.belly);
      // The outboard wall returns around the axle instead of crossing
      // the folded piston. The rubber weather strip remains at the lip.
      const slot=handed(side,[1.12,-2.32,wz-.600],[1.78,-.40,wz+.600]);
      openWell(barrel,slot);
      const liner=disc(well,p.cavity,[wx,-.45,wz],.59,48);
      liner.rotation.x=Math.PI*.5;
      const seal=ring(well,p.rubber,[wx,b737SkinY(wx,wz)+.035,wz],.58,.024,48);
      seal.rotation.x=Math.PI*.5;
      openWell(seal,slot);

    }
    // Bring the elliptical tailcone all the way to the circular APU
    // outlet. The old open upper and lower crescents led into the cabin.
    loft(aft,p.body,[fuselage.at(-1)!,[20.224,.126,.762,1.078],
      [20.24,.108,.812,1.028]],96,undefined,undefined,limits);
    rod(aft,p.darkMetal,[0,.92,20.162],[0,.92,20.27],.119,.102,36);
    disc(aft,p.cavity,[0,.92,20.275],.094,32);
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
      const chair=group(flight,"crew seat");
      box(chair,fabric,[x,-.282,-15.187],[.547,.147,.53],.044);
      box(chair,fabric,[x,.126,-14.877],[.511,.81,.161],.059).rotation.x=.103;
      box(chair,fabric,[x,.563,-14.823],[.344,.285,.186],.042);
      const pilot=group(flight,"crew member",[x,.677,-15.169]);
      // The trunk rests on the cushion and against the backrest.
      const trunk=bulb(pilot,jacket,[0,-.488,.052],[.213,.401,.146],18);
      rod(pilot,face,[0,-.243,0],[0,-.103,0],.061);
      bulb(pilot,face,[0,-.048,-.054],[.101,.137,.111],22);
      bulb(pilot,hair,[0,.022,-.043],[.105,.078,.119],18);
      line(pilot,p.black,[[-.112,-.034,-.023],[-.095,.075,-.025],[0,.103,-.028],
                         [.095,.075,-.025],[.112,-.034,-.023]],.008,8);
      line(pilot,p.frame,[[side*.118,-.056,-.041],[side*.086,-.104,-.106],
                          [side*.029,-.105,-.177]],.003,6);
      bulb(pilot,p.black,[side*.029,-.105,-.177],[.014,.009,.009],8);
      rod(pilot,p.black,[-.024,-.1,-.155],[.024,-.1,-.155],.0023,.0023,7);
      rod(pilot,fabric,[0,-.206,-.086],[0,-.572,-.131],.015,.032,5);
      bulb(pilot,face,[0,-.057,-.16],[.018,.024,.018],10);
      for(const dir of [-1,1]){
        bulb(pilot,p.black,[dir*.106,-.047,-.027],[.026,.05,.042],12);
        bulb(pilot,hair,[dir*.039,-.034,-.157],[.014,.006,.006],9);
        rod(pilot,hair,[dir*.018,-.016,-.16],[dir*.059,-.015,-.144],.003,.004,8);
        rod(pilot,jacket,[dir*.058,-.194,-.064],[dir*.179,-.268,.014],.066,.059,12);
        box(pilot,fabric,[dir*.153,-.205,-.025],[.084,.014,.068]).rotation.z=-.34*dir;
        for(let j=0;j<(side<0?4:3);j++)
          box(pilot,p.yellow,[dir*(.132+.013*j),-.19-.004*j,-.025],[.005,.006,.067]);
        bulb(pilot,face,[dir*.14,-.523,-.395],[.043,.051,.054],10);
        rod(pilot,jacket,[dir*.164,-.29,.011],[dir*.231,-.539,-.112],.064,.052);
        rod(pilot,face,[dir*.231,-.539,-.112],[dir*.138,-.537,-.396],.045,.032);
        // Shoulder and elbow close the ends of the sleeve.
        bulb(pilot,jacket,[dir*.168,-.281,.012],[.07,.07,.07],14);
        bulb(pilot,face,[dir*.231,-.539,-.112],[.049,.049,.049],12);
      }
      harness(pilot,trunk,[],{webbing:p.black,metal:p.strut},{back:.236,pan:-.886,half:.014});
      rod(flight,p.black,[x,-.435,-15.61],[x,.046,-15.512],.027);
      rod(flight,p.black,[x-.129,.046,-15.512],[x+.129,.046,-15.512],.018);
      bulb(flight,p.black,[x,.046,-15.512],[.048,.045,.044],12);
      rod(flight,p.black,[side*.06,-.047,-15.22],[side*.06,.06,-15.35],.023);
    }
    for(const [i,z0,z1] of [[1,-13.84,foreSeam],[0,foreSeam,aftSeam],[2,aftSeam,14.34]]){
      const cabin=group(this.parts[i],"passenger cabin",[0,-.37,0]);
      const width=i==0?1.56:i==1?1.27:1.09;
      const binWidth=i==0?1.332:.91;
      // Locally raise the floor structure over the wheel crown.
      // Preserve the cabin datum, seats and the neighbouring frames.
      const floor=(a:number,b:number,y:number)=>{
        // The aft pressure barrel turns upward beneath the last door.
        // Clip each corner to the host section at its actual height.
        const panel=box(cabin,p.frame,[0,y,(a+b)*.5],[2*width,.09,b-a]);
        const pos=panel.geometry.attributes.position;
        for(let k=0;k<pos.count;k++){
          const z=panel.position.z+pos.getZ(k),h=cabin.position.y+panel.position.y+pos.getY(k);
          const [,w,lo,hi,,power]=station(ribs,z);
          const dy=Math.abs((2*h-lo-hi)/(hi-lo));
          const limit=w*Math.pow(1.-Math.pow(dy,2/power),power*.5)-.036;
          pos.setX(k,clamp(pos.getX(k),-limit,limit));
        }
        panel.geometry.computeVertexNormals();
      };
      if(i===0){
        floor(z0,1.19,-.46);
        floor(1.19,2.56,-.377);
        floor(2.56,z1,-.46);
      }else floor(z0,z1,-.46);
      box(cabin,p.strut,[0,1.645,(z0+z1)/2],[binWidth*1.39,.077,z1-z0]);
      for(const side of [-1,1]){
        box(cabin,p.strut,[side*binWidth*.69,1.445,(z0+z1)/2],[.312,.298,z1-z0],.033);
        for(let j=0;j<32;j++){
          const z=-12.08+j*.786;
          if(z<z0||z>=z1)continue;
          // Passenger service units belong to this specific ceiling bay.
          const unit=group(cabin,"oxygen station",[side*binWidth*.69,1.288,z-.237]);
          unit.userData.slot=i===2?2:3;
          unit.userData.side=side;
          box(cabin,p.frame,[side*binWidth*.69,1.29,z-.237],[.253,.016,.173],.005);
          for(const edge of [-1,1])bulb(cabin,p.plain,[side*binWidth*.69+edge*.075,1.28,z-.067],[.03,.01,.03],8);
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
      const root=this.parts[3+i],tip=this.parts[5+i],skins:T.Mesh[]=[];
      for(const [j,slice] of [rows.slice(0,seam+1),rows.slice(seam)].entries()){
        const carrier=j===0?root:tip,mat=p.wings[i];
        const panel=(label:string,fh:number,start=slice[0][0],stop=slice.at(-1)![0])=>{
          // The flap starts at the root fairing. The slats start outboard of
          // the pylon: between body and engine the -800 has Krueger flaps in
          // the lower skin, and the leading edge itself does not move.
          const first=label==="flap"?spec.plan.flap_start_m:label==="aileron"?start:spec.plan.slat_start_m;
          const from=Math.min(Math.max(start,first),stop);
          if(from>start){
            const stub=foil(carrier,mat,ribsBetween(slice,slice[0][0],from),side,{...tongue("B737-800",label,fh),uvScale:17.9,chordUV:true});
            if(label==="flap"){
              openWell(stub,wheel,true);
              wingBayRoof(carrier,stub,wheel,p.strut);
            }
          }
          if(from===stop)return;
          const strip=ribsBetween(slice,from,stop),[a]=strip,b=strip.at(-1)!;
          const at:V=[side*a[0],a[3],lerp(a[1],a[2],fh)],g=group(carrier,label,at);
          g.userData.hinge=fh;
          g.userData.axis=new T.Vector3(b[0]-a[0],side*(b[3]-a[3]),side*(lerp(b[1],b[2],fh)-at[2])).normalize().toArray();
          foil(g,mat,clearEnds(strip),side,{...tongue("B737-800",label,fh),free:beside("B737-800",label),pivot:at,uvScale:17.9,chordUV:true});
        };
        const wheel=handed(side,[1.88,-1.72,1.079],[3.005,-.779,2.665]);
        // The outer flap runs on to just past the last track fairing. Aileron
        // and fixed tip follow. The ends are read from the fairings (fit) and
        // kept with the wing, where the forces take them from as well.
        const {flap_end_m,aileron_start_m,aileron_end_m}=spec.plan;
        const inner=slice[0][0],last=slice.at(-1)![0];
        const trailing:[string,number,number][]=j?[["flap",inner,flap_end_m],["aileron",aileron_start_m,aileron_end_m],["",aileron_end_m,last]]:[["flap",inner,last]];
        const fixed=trailing.map(([label,from,to])=>foil(carrier,mat,ribsBetween(slice,from,to),side,{...socket("B737-800","leading edge",.123),
          ...(label?socket("B737-800",label,hinge):{}),uvScale:17.9,chordUV:true}));
        if(!j){
          const slot=handed(side,[1.88,-1.72,1.079],[3.009,-.793,2.665]);
          openWell(fixed[0],slot);
          wingBayRoof(carrier,fixed[0],slot,p.strut);
          wingBayWalls(carrier,fixed[0],slot,p.strut);
        }
        skins.push(...fixed);
        panel("leading edge",.123);
        for(const [label,from,to] of trailing)if(label)panel(label,hinge,from,to);
      }
      // 3 distinctive canoe-shaped Fowler flap track fairings per wing.
      for(const fx of [5.15,8.65,12.15]){
        const rIdx=rows.findIndex(r=>r[0]>=fx);
        const a=rows[Math.max(0,rIdx-1)],b=rows[Math.max(1,rIdx)];
        const u=clamp((fx-a[0])/(b[0]-a[0])),z=lerp(lerp(a[1],b[1],u),lerp(a[2],b[2],u),hinge);
        const at:V=[side*fx,wingBottomY(rows,fx,z)!,z],holder=fx<=rows[seam][0]?root:tip;
        const canoe=group(holder,"flap actuator",at),aft=group(holder,"flap",at);
        canoe.userData.followsWing=true;
        aft.userData.hinge=hinge;aft.userData.side=side;
        trackFairing(canoe,aft,[p.belly,p.belly],{id:"B737-800",ribs:rows,hinge,side,at,skins,
          front:1.15,tail:.75,depth:.26,width:.17});
      }
      // 2.45 m blended winglet sweeping symmetrically upward & outward at both tips.
      const end=rows.at(-1)!;
      const z0=lerp(end[1],end[2],.383);
      const winglet=group(tip,"tip",[side*end[0],end[3],z0]);
      winglet.userData.followsWing=true;
      const wRows=shape.tip.map(([rise,front,rear,span,depth])=>
        [rise,end[1]-z0+front,end[2]-z0+rear,span,depth] as Rib);
      // Rotate the thickness normal through the bend. At the butt joint
      // it is vertical, matching the last station of the main wing.
      const incline=shape.tip.map(r=>T.MathUtils.degToRad(r[5]));
      foil(winglet,wingletPaint(),wRows,side,{vertical:true,uvScale:2.45,incline});
      const light=wRows.at(-1)!;
      const cap=group(winglet,"tip fairing");
      loft(cap,p.chrome,[[light[1]-.046,.012,light[0]-.036,light[0]-.013,side*light[3]],
                          [light[1]+.065,.035,light[0]-.053,light[0]+.016,side*light[3]],
                          [light[2],.017,light[0]-.016,light[0]+.009,side*light[3]]],18);
      const lamp=bulb(winglet,i?p.starboard:p.port,[side*light[3],light[0]-.018,light[1]],[.046,.038,.077],10);
      lamp.userData.live=true;
    }
  }
  engines(){
    const p=this.paint;
    // The two fan cowls have the same access panels and share a paint atlas.
    const enamel=nacellePaint(shape.fan[3][0],shape.fan.at(-1)![0]);
    for(const [i,side] of [-1,1].entries()){
      const pod=this.parts[7+i];
      const [cz,cx,cy]=spec.engines[i].point;
      const fanCowl=group(pod,"fan cowl");
      const rows=shape.fan.map(([z,w,lo,hi,,k])=>[cz+z,w,cy+lo,cy+hi,cx,k] as Station);
      const profile=smoothLoft(rows,3);
      // The inlet rolls from a shallow lower lip into a circular duct.
      // A complete annulus closes the bypass at its trailing edge.
      const lip=color("#bbc2c6",.238,.784);
      const composite=color("#52606c",.408,.471);
      // The accessory gearbox bulges at the lower corners. The upper
      // arc stays round. Preserve each measured width and lowest point.
      const skin=(paint:T.Material,stations:Station[],inside=false)=>{
        const surface_=loft(fanCowl,paint,stations,96);
        const geometry=surface_.geometry,xyz=geometry.attributes.position;
        for(let j=0;j<xyz.count;j++){
          const r=stations[Math.floor(j/97)];
          const angle=tau*(j%97)/96-Math.PI;
          const lower=Math.max(0,-Math.cos(angle));
          const taper=inside?clamp((cz-1.65-r[0])/.223):clamp((cz+1.296-r[0])/.91);
          const bias=lower*lower*taper;
          const q=sectionPoint([r[0],r[1],r[2],r[3],cx,(r[5]??1)-bias*.209],angle);
          xyz.setXYZ(j,...q);
        }
        geometry.computeVertexNormals();
        const normals=geometry.attributes.normal;
        for(let i=0;i<xyz.count;i+=97){
          const n=new T.Vector3().fromBufferAttribute(normals,i)
            .add(new T.Vector3().fromBufferAttribute(normals,i+96)).normalize();
          normals.setXYZ(i,n.x,n.y,n.z);normals.setXYZ(i+96,n.x,n.y,n.z);
        }
      };
      skin(lip,profile.slice(0,10));
      skin(enamel,profile.slice(9));
      const inner:Station[]=[
        rows[0],[cz-1.865,.786,cy-.709,cy+.800,cx,.953],
        [cz-1.819,.772,cy-.712,cy+.788,cx,.977],
        [cz-1.666,.768,cy-.738,cy+.786,cx,.986],
        [cz-1.24,.771,cy-.758,cy+.784,cx],
        [cz-.891,.767,cy-.757,cy+.777,cx]];
      skin(lip,inner.slice(0,3),true);
      skin(composite,inner.slice(2,4),true);
      skin(p.darkMetal,inner.slice(3),true);
      // Keep the rolled lip smooth across the split between its inner
      // and outer wall. The closed latches sit on the lower split line.
      for(const dz of [-1.178,-.732,-.31,.311,.811]){
        const r=station(profile,cz+dz),y=r[2];
        box(fanCowl,p.frame,[cx,y-.001,r[0]],[.142,.007,.055],.002);
        box(fanCowl,p.steel,[cx,y-.005,r[0]],[.094,.008,.031],.003);
        for(const s of [-1,1])bulb(fanCowl,p.chrome,[cx+s*.058,y-.006,r[0]],[.007,.003,.007],8);
      }
      const fan=group(pod,"front fan",[cx,cy+.009,cz-1.069]);
      fan.userData.engine=i;fan.userData.side=side;
      disc(pod,p.cavity,[cx,cy+.009,cz-.837],.772,72).rotation.y=Math.PI;
      rod(fan,p.steel,[0,0,.08],[0,0,-.04],.219,.196,48);
      const graphite=color("#202732",.397,.42);
      const spinner:Station[]=[[-.505,.009,-.009,.009],[-.476,.066,-.066,.066],
        [-.402,.114,-.114,.114],[-.215,.171,-.171,.171],[-.028,.203,-.203,.203]];
      const cone=smoothLoft(spinner,5);
      loft(fan,graphite,cone,48);
      line(fan,p.strut,Array.from({length:60},(_,j)=>sectionPoint(station(cone,-.496+.372*j/59),tau*j/39)),.009,6,1);
      // Cambered rotating blades. Twist decreases toward the casing,
      // and the thin polished leading edge travels with each blade.
      for(let k=0;k<24;k++){
        const verts:number[]=[],uv:number[]=[],idx:number[]=[],edge:V[]=[];
        for(let span=0;span<=8;span++){
          const t=span/8,r=lerp(.201,.752,t);
          for(let l=0;l<=4;l++){
            const u=l*.25;
            const angle=tau*k/24+(.172+.076*t)*(u-.5)+.19*t-.284*t*t+.025*Math.sin(u*Math.PI);
            const v:V=[Math.cos(angle)*r,Math.sin(angle)*r,
              (u-.5)*(.228-.122*t)+.053*t*t-.019*Math.sin(Math.PI*u)];
            verts.push(...v);uv.push(u,t);
            if(l===0)edge.push(v);
            const n=span*5+l;
            if(span&&l)idx.push(n-6,n-5,n,n-6,n,n-1);
          }
        }
        mesh(fan,surface(verts,uv,idx),composite);
        line(fan,p.steel,edge,.0035,5,1);
      }
      // Both inlets look into the same handed rotor. This pose is
      // for the offline stand. The runtime consumes integrated N1 phase.
      this.animate.push(s=>{fan.rotation.z=s.time*s.power[i]*62;});
      const rear=group(pod,"bypass and exhaust");
      const outer=rows.at(-1)!;
      const rearLip:Station=[cz+1.53,.876,cy-.795,cy+.846,cx,.96];
      loft(rear,p.darkMetal,[outer,rearLip,[cz+.84,.862,cy-.77,cy+.825,cx]],64);
      disc(rear,p.cavity,[cx,cy,cz+.858],.861,60);
      const bell:Station[]=[[cz+.82,.67,cy-.67,cy+.67,cx],[cz+1.49,.65,cy-.65,cy+.65,cx],
        [cz+1.92,.573,cy-.573,cy+.573,cx],[cz+2.185,.49,cy-.49,cy+.49,cx]];
      loft(rear,p.heat,smoothLoft(bell,3),64);
      hoop(rear,p.steel,bell[3],.014,-Math.PI,Math.PI,56);
      rod(rear,p.darkMetal,[cx,cy,cz+2.18],[cx,cy,cz+1.735],.487,.462,48,true);
      disc(rear,p.cavity,[cx,cy,cz+1.746],.465,48);
      rod(rear,p.heat,[cx,cy,cz+1.75],[cx,cy,cz+2.28],.31,.24,48);
      rod(rear,graphite,[cx,cy,cz+2.28],[cx,cy,cz+2.99],.242,.035,48);
      const neck=group(pod,"engine pylon");
      const shoulders:Station[]=[];
      for(const [dz,w,bottom,top] of [[-1.12,.073,-.782,-.62],[-.58,.216,-.824,-.535],
                                      [.06,.261,-.892,-.68],[1.52,.212,-.868,-.74],
                                      [2.23,.156,-.884,-.77],[3.49,.019,-.816,-.788]]){
        const y=wingBottomY(spec.plan.ribs as Rib[],Math.abs(cx),cz+dz);
        shoulders.push([cz+dz,w,Math.min(bottom,(y??top)-.065),(y??top)+.035,cx,.732]);
      }
      loft(neck,p.plain,smoothLoft(shoulders,5),32);
      const collar=group(neck,"pylon transition");
      loft(collar,p.plain,smoothLoft([
        [cz+1.344,.251,-.902,-.648,cx,.78],
        [cz+1.560,.235,-.948,-.698,cx,.75],
        [cz+1.827,.21,-.983,-.700,cx,.734],
        [cz+2.187,.133,-.964,-.753,cx,.792],
        [cz+2.541,.081,-.875,-.772,cx,.824]
      ],4),32);
      loft(neck,p.darkMetal,smoothLoft([
        [cz+1.07,.19,cy+.598,cy+.841,cx,.83],
        [cz+1.58,.18,cy+.619,cy+.827,cx,.76],
        [cz+2.035,.14,cy+.513,cy+.847,cx,.88],
        [cz+2.18,.092,cy+.498,cy+.804,cx,.955]
      ],4),28);
      // Short nacelle strake on the inboard face.
      const q=(dz:number,a:number)=>sectionPoint(station(profile,cz+dz),-side*a);
      const edgeA=q(-1.32,.973),edgeB=q(-.47,1.022);
      const lipA:V=[edgeA[0]-side*.052,edgeA[1]+.011,edgeA[2]+.062];
      const lipB:V=[edgeB[0]-side*.256,edgeB[1]+.09,edgeB[2]-.048];
      const lift=(p:V,h:number):V=>[p[0]+side*.004,p[1]+h,p[2]];
      const upper:[V,V,V,V]=[lift(edgeA,.009),lift(edgeB,.012),lipB,lipA];
      const lower:[V,V,V,V]=[lift(edgeA,-.012),lift(edgeB,-.014),lipB,lipA];
      quad(neck,p.plain,upper);quad(neck,p.plain,[lower[3],lower[2],lower[1],lower[0]]);
      for(const j of [0,1]){
        const at=upper[j],base=lower[j],tip=j===0?lipA:lipB;
        mesh(neck,surface([...at,...base,...tip],[0,0,0,1,1,0],[0,1,2]),p.plain);
      }
    }
  }
  empennage(){
    const p=this.paint,base=this.parts[11];
    // Tall swept vertical fin (top y=9.50 -> 12.55 m overall height on 3.05 m gear height).
    // Trailing edge sweeps monotonically aft so the rudder hinge spar stays strictly inside every rib.
    const vRows=shape.fin as Rib[];
    const rudder=verticalHinge(base,p.fins[0],p.steel,vRows,1,.74,2.55,9.18,undefined,undefined,RUDDER);
    // One planar paint chart across the fixed foil and the moving rudder.
    base.traverse(o=>{
      if(!(o instanceof T.Mesh) || o.material!==p.fins[0])return;
      const {position,uv}=o.geometry.attributes;
      const shift=o.parent===rudder?rudder.position:new T.Vector3();
      for(let k=0;k<position.count;k++)
        uv.setXY(k,(position.getZ(k)+shift.z-10.94)/9.91,(position.getY(k)+shift.y-1.68)/7.85);
    });
    const axis=new T.Vector3(...rudder.userData.axis);
    finFillet(base,p.fins[0]);
    this.animate.push(s=>{rudder.setRotationFromAxisAngle(axis,.35*s.yaw);});
    const beacon=bulb(base,p.light,[0,9.466,20.52],[.09,.08,.18],10);beacon.userData.live=true;
    fitElevators(this.parts,{silver:p.tail,bare:p.tail,trim:p.steel},shape,this.animate,
      7.18,new T.Vector3(1,shape.tailSlope,shape.elevatorSweep).length()*(7.135-shape.tailPin[0]),.049);
  }
  internals(){
    const p=this.paint;
    const make=(idx:number)=>{const g=group(this.parts[idx],"airframe frames");g.userData.internals=true;return g;};
    const c=make(0),f=make(1),a=make(2);
    for(let k=1;k<fuselage.length-1;k++){
      const r=fuselage[k];
      const g=r[0]<foreSeam?f:r[0]>aftSeam?a:c;
      const size=Math.min(r[1],(r[3]-r[2])*.5);
      if(size<.25)continue;
      const tube=Math.min(.033,.05*size);
      // The sampling station on the constant barrel can lie inside the
      // open wheel well. Seat the ring against the dry side of the
      // nearer pressure bulkhead, clear of the tyre and return walls.
      const axle=shape.openWells["14"][1],clear=mainBayHalfLength+tube;
      const z=Math.abs(r[0]-axle)<clear?axle+(r[0]<axle?-clear:clear):r[0];
      const [,w,b,t]=station(ribs,z);
      hoop(g,p.steel,[z,w*.82,b+.21*size,t-.21*size],tube,-Math.PI,Math.PI,32);
    }
    for(let i=0;i<2;i++){
      const m=make(7+i),[cz,cx,cy]=spec.engines[i].point;
      rod(m,p.frame,[cx,cy,cz-.798],[cx,cy,cz+.15],.61,.478,28);
      rod(m,p.heat,[cx,cy,cz+.15],[cx,cy,cz+.84],.468,.55,28);
      for(let j=0;j<8;j++){
        const at=cz-.78+.182*j;
        ring(m,p.steel,[cx,cy,at],.47+.113*Math.abs(1-j/4),.019,28);
      }
    }
  }
}

export function boeingShell(deck:T.Group,p:Paints<"B737-800">,start:number,end:number,internal=false){
    const frames=group(deck,"flight deck glazing");
    const pane_glass=p.glass.clone();
    if(internal)pane_glass.opacity=.055;
    const enamel=color("#d3dade",.405,.21),seal=color("#202936",.515,.18);
    const rim=station(ribs,end);
    if(internal){
      enamel.color.set("#98a1aa");
      seal.color.set("#13171b");
    }
    // All the surrounding skin terminates at the sill and brow. The
    // straight mullions meet those same vertices, with no curved panel
    // hiding underneath the glass. Keep the seam on the plane of symmetry.
    for(const side of [-1,1]){
      const atEnd=(angle:number)=>sectionPoint(rim,side*angle);
      const sill:V[]=[[0,.414,-16.596],[side*.779,.337,-16.082],
                      [side*1.017,.192,-15.616],atEnd(1.173)];
      const brow:V[]=[[0,.81,-16.144],[side*.672,.79,-15.802],
                      [side*.919,.753,-15.401],atEnd(.882)];
      const arc=(z:number,angle:number)=>sectionPoint(station(ribs,z),side*angle);
      const mix=(a:V,b:V,u:number):V=>[lerp(a[0],b[0],u),lerp(a[1],b[1],u),lerp(a[2],b[2],u)];
      // Sample a continuous upper or lower stringer and ease its offsets
      // into the elliptical barrel. Never span a window with triangles.
      for(const upper of [false,true]){
        const row=upper?brow:[arc(start,0),...sill];
        const pos:number[]=[],uv:number[]=[],idx:number[]=[];
        const ny=26;
        for(let i=0;i<row.length-1;i++)for(let j=i?1:0;j<=12;j++){
          const target=mix(row[i],row[i+1],j/12),z=target[2];
          const r=station(ribs,z),cy=.5*(r[2]+r[3]),ry=.5*(r[3]-r[2]);
          const edge=upper?Math.asin(Math.pow(clamp(Math.abs(target[0])/r[1]),1/r[5])):
                            Math.acos(Math.pow(clamp((target[1]-cy)/ry),1/r[5]));
          const initial=upper?0:Math.PI*.5;
          const [x0,y0]=sectionPoint(r,side*edge);
          for(let k=0;k<=ny;++k){
            const t=k/ny,theta=lerp(initial,edge,t);
            const q=sectionPoint(r,side*theta);
            q[0]+=(target[0]-x0)*t*t;
            q[1]+=(target[1]-y0)*t*t;
            const n=pos.length/3;
            pos.push(...q);uv.push((z-limits[0])/39.47,.5-side*theta/tau);
            if(n>ny&&k>0){
              const a=n-ny-1;
              if(upper===(side>0))idx.push(a-1,n-1,n,a-1,n,a);
              else idx.push(a-1,n,n-1,a-1,a,n);
            }
          }
        }
        mesh(deck,surface(pos,uv,idx),internal?p.plain:p.body);
      }
      // Blend the straight rear edge of No. 3 with the round pressure shell.
      for(let k=0;k<10;k++){
        const u=k/10,v=(k+1)/10;
        quad(frames,enamel,[atEnd(lerp(1.173,.882,u)),atEnd(lerp(1.173,.882,v)),
                            mix(sill[3],brow[3],v),mix(sill[3],brow[3],u)]);
      }
      for(let n=0;n<3;++n){
        const boundary=[sill[n],brow[n],brow[n+1],sill[n+1]];
        const center=new T.Vector3();
        for(const v of boundary)center.add(new T.Vector3(...v).multiplyScalar(.25));
        const a=new T.Vector3(...boundary[2]).sub(new T.Vector3(...boundary[0]));
        const b=new T.Vector3(...boundary[3]).sub(new T.Vector3(...boundary[1]));
        const normal=a.cross(b).normalize();
        const forward=normal.dot(new T.Vector3(side,.65,-.65))>0;
        const inside=(u:V,ratio:number):V=>{
          const q=new T.Vector3(...u).sub(center).multiplyScalar(ratio);
          q.addScaledVector(normal,-normal.dot(q));return q.add(center).toArray();
        };
        const gasket=boundary.map(v=>inside(v,.911));
        const light=boundary.map(v=>inside(v,.877));
        for(let j=0;j<4;j++){
          const k=(j+1)%4;
          quad(frames,enamel,[boundary[j],boundary[k],gasket[k],gasket[j]]);
          quad(frames,seal,[gasket[j],gasket[k],light[k],light[j]]);
          if(n===0)for(let r=1;r<=9;r++){
            const pt=mix(boundary[j],boundary[k],r/10);
            bulb(frames,p.steel,mix(pt,inside(pt,.91),.53),[.004,.004,.004],6);
          }
        }
        if(internal){
          for(let j=0;j<4;j++){
            const k=(j+1)%4;
            const a=boundary[j],b=boundary[k];
            const edge=(point:V):V=>[.99*point[0],point[1]-.002,point[2]+.006];
            rod(frames,enamel,edge(a),edge(b),.022,.023,14);
          }
        }
        const pane=group(frames,"flat pane "+(side<0?"L":"R")+String(n+1));
        if(!forward)light.reverse();
        // A pane is still flat. Round its four cut corners in the pane
        // plane, keeping the rubber and the light opening coincident.
        const round:V[]=[];
        for(let i=0;i<4;i++){
          const v=light[i];
          const inner=(end:V)=>mix(v,end,(n===2?.06:.033)/Math.hypot(end[0]-v[0],end[1]-v[1],end[2]-v[2]));
          const a=inner(light[(i+3)%4]),b=inner(light[(i+1)%4]);
          for(let j=0;j<=6;j++){
            const t=j/6;
            const q=mix(mix(a,v,t),mix(v,b,t),t);
            if(j)mesh(frames,surface([...v,...round.at(-1)!,...q],[0,0,0,1,1,1],[0,1,2]),seal);
            round.push(q);
          }
        }
        const triangles=round.flatMap((_,i)=>[0,i+1,(i+1)%round.length+1]);
        mesh(pane,surface([...center.toArray(),...round.flat()],
          [.5,.5,...round.flatMap(v=>[Math.abs(v[0]),v[1]])],triangles),pane_glass);
        if(n===0){
          const panePoint=(u:number,v:number):V=>{
            const pt=inside(mix(mix(sill[0],sill[1],u),mix(brow[0],brow[1],u),v),1.);
            // Conform to the plane used by glass, offset outside by a
            // blade thickness. The left and right sides are independent.
            pt[1]+=.009;pt[2]-=.013;return pt;
          };
          wiper(deck,side,panePoint(.065,.056),panePoint(.821,.113),panePoint(.089,.83),.617);
        }
      }
    }
  }
