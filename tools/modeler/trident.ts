// SPDX-License-Identifier: GPL-3.0-or-later
// HS.121 Trident 1E-103. Reference frame is right/up/aft in metres.
// The off-centre nose, high tail and aft engine mounts share physical datums.
import * as T from "three";
import fleet from "../../data/fleet.json";
import shape from "../../data/shells/Trident-1E.json";
import landing from "../../data/gear/Trident-1E.json";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,quad,rod,
  station,vec,type Rib,type Station,type V} from "./geometry";
import {beside,socket,tongue,trackFairing} from "./travel";
import {smoothLoft} from "./sections";
import {contourPanel,handed,openWell,stationBottomY,wingBottomY} from "./bays";
import {glaze,type Window} from "./glazing";
import type {Animate,JetPose} from "./mechanics";
import {TridentPaint,bounds,rows} from "./trident_finish";
import {tridentLeg} from "./trident_gear";
import {tridentInterior} from "./trident_interior";
import {speys} from "./trident_power";
import {fitElevators,fitRudder} from "./liner_parts";

const spec=fleet["Trident-1E"];
const plan=spec.plan.ribs as Rib[],cut=spec.plan.division;
const hull=smoothLoft(shape.barrel as Station[],4);
const [noseJoint,tailJoint]=shape.seams;
const bayDoor=landing.legs[1].door;
const frontEdge=bayDoor.hinge[2]-.5*bayDoor.length-.006;
const backEdge=bayDoor.hinge[2]+.5*bayDoor.length+.006;
const belly=smoothLoft([
  [-4.042,.621,-1.753,-.992],[-3.128,1.316,-1.819,-.816,0,.857],
  [-1.825,1.958,-1.861,-.592,0,.751],[-.534,2.186,-1.876,-.589,0,.649],
  [.825,2.401,-1.884,-.578,0,.636],[1.78,2.429,-1.886,-.583,0,.638],
  [2.517,2.377,-1.882,-.638,0,.671],[3.572,2.025,-1.861,-.777,0,.711],
  [4.378,1.32,-1.792,-.808],[5.011,.24,-1.743,-1.142]
],4);
const names=["centre barrel","forward barrel","rear barrel","left root","right root","left wing",
  "right wing","port Spey 511-5","starboard Spey 511-5","left stabilizer","right stabilizer",
  "vertical tail","unused fin","nose strut","left strut","right strut","centre Spey 511-5"];

function originalSkin(x:number,z:number){
  const list=[stationBottomY(hull,x,z),stationBottomY(belly,x,z),wingBottomY(plan,Math.abs(x),z)]
    .filter((n):n is number=>n!==null);
  if(!list.length)throw new Error("Trident opening outside the airframe at "+x+","+z);
  return Math.min(...list);
}
function skin(x:number,z:number){
  const out=Math.abs(x);
  if(z>=frontEdge-.131&&z<=backEdge+.131&&out>1.927&&out<2.827){
    // A rolled shoulder spans the steep end of the pod section. Without
    // this return, the door would step up at the last fuselage sample.
    const u=(out-1.927)/.9,v=1.-u;
    const a=stationBottomY(belly,1.927,z)!,b=wingBottomY(plan,2.827,z)!;
    return v**3*a+3*v*v*u*(a+.069)+3*v*u*u*(b-.068)+u**3*b;
  }
  return originalSkin(x,z);
}
function windows(z0:number,z1:number){
  const panes:Window[]=[];
  if(z0<noseJoint){
    panes.push({outline:[[-15.891,-.133],[-15.523,-.166],[-15.523,.166],[-15.891,.133]],rim:.019});
    for(const side of [-1,1]){
      panes.push({outline:[[-15.874,side*.173],[-15.498,side*.205],
        [-15.203,side*.671],[-15.676,side*.818]],rim:.023});
      panes.push({outline:[[-15.641,side*.852],[-15.154,side*.711],
        [-14.594,side*.914],[-14.622,side*1.112]],rim:.022});
      panes.push({outline:[[-14.530,side*.95],[-14.394,side*.96],
        [-13.888,side*1.108],[-13.937,side*1.172],[-14.53,side*1.135]],rim:.022});
      panes.push({outline:[[-14.916,side*.709],[-14.762,side*.659],
        [-14.541,side*.781],[-14.642,side*.806]],rim:.013});
    }
  }
  for(const z of rows)if(z0<z&&z<z1)for(const side of [-1,1]){
    // Rounded rectangular cut-outs in the original loft carry the glass.
    const outline:[number,number][]=[];
    for(let j=0;j<16;j++){
      const phi=j*Math.PI/8;
      const sq=(v:number)=>Math.sign(v)*Math.pow(Math.abs(v),.618);
      outline.push([z+.129*sq(Math.cos(phi)),side*(1.414+.103*sq(Math.sin(phi)))]);
    }
    panes.push({outline,rim:.011});
  }
  return panes;
}

function relief(mesh:T.Mesh,side:number,centre=false){
  openWell(mesh,handed(side,[.026,-2.112,frontEdge],[3.209,centre?-.357:-.746,backEdge]));
  if(!centre)openWell(mesh,handed(side,[.026,-1.734,frontEdge],[1.454,-.328,backEdge]));
}

export class Trident {
  readonly root=new T.Group();
  readonly parts=names.map(label=>group(this.root,label));
  readonly p=new TridentPaint();
  readonly eye:V=[spec.eye_m[1],spec.eye_m[2],spec.eye_m[0]];
  readonly motions:Animate[]=[];
  constructor(){
    this.root.name="Trident-1E";
    if(this.eye.some((v,i)=>Math.abs(v-shape.eye[i])>.0001))throw Error("Regenerate Trident eye");
    this.barrel();this.wings();this.tail();
    speys(this.parts,this.p);
    tridentInterior(this.parts,this.p,hull,plan,cut);
    this.bays();
    for(const i of [0,1,2])this.motions.push(tridentLeg(this.parts[13+i],this.p,i,skin));
    batch(this.root);
  }
  pose(s:JetPose){for(const motion of this.motions)motion(s);}

  private barrel(){
    const [centre,nose,aft]=this.parts,p=this.p;
    const segment=(part:T.Group,a:number,b:number)=>{
      const skin=loft(part,p.body,hull.filter(r=>a<=r[0]&&r[0]<=b),72,
        [-Math.PI,Math.PI],[0,0,0],bounds);
      const apertures=windows(a,b);
      if(apertures.length)glaze(skin,group(part,"glazing"),bounds,apertures,p.glass,p.trim);
      return skin;
    };
    const front=segment(nose,bounds[0],noseJoint);
    const middle=segment(centre,noseJoint,tailJoint);
    const stem=segment(aft,tailJoint,bounds[1]);
    openWell(front,[[-1.172,-2.19,-12.236],[1.31,-.984,-11.366]],true);
    openWell(stem,[[-.583,.873,5.352],[.583,2.106,9.881]]);
    const bulge=loft(centre,p.light,belly,56);
    for(const side of [-1,1]){
      // The fuselage continues below the wing crown. Only the fairing
      // needs a full cut through its hidden upper return.
      relief(middle,side);relief(bulge,side,true);
      // The wing/body fairing carries the closed-door contour smoothly
      // onto the fixed skin both forward and aft of the aperture.
      for(const [seam,sense] of [[frontEdge,-1.],[backEdge,1.]]){
        const far=seam+sense*.677;
        const transition=(x:number,z:number)=>{
          const w=clamp((z-seam)/(far-seam));
          const line=lerp(skin(x,seam),originalSkin(x,far),w*w*(3.-2.*w));
          return Math.min(originalSkin(x,z)+.006,line+.004);
        };
        contourPanel(centre,p.light,p.wall,[0,0,0],side*1.911,side*2.862,seam,far,
          transition,.024,62,26);
      }
      const vane=group(nose,"pitot");
      rod(vane,p.bare,[side*1.206,.04,-15.973],[side*1.396,-.038,-16.141],.039,.021,11);
      rod(vane,p.steel,[side*1.396,-.038,-16.141],[side*1.396,-.039,-16.421],.021,.009,11);
      bulb(nose,p.steel,[side*1.268,-.185,-16.071],[.054,.043,.079]);
      rod(aft,p.bare,[side*.623,.408,12.255],[side*.828,.406,12.725],.032,.023);
    }
    disc(nose,p.white,[0,-.517,bounds[0]],.012,16).rotation.y=Math.PI;
    hoop(nose,p.trim,station(hull,-17.524),.007);
    for(const z of [-7.128,2.806]){
      const tab=group(centre,"VHF aerial");
      foil(tab,p.bare,[[1.813,z-.127,z+.114,0,.042],[2.098,z+.062,z+.177,0,.013]],1,{vertical:true});
    }
    const beacon=bulb(centre,p.beacon,[0,1.855,-4.232],[.077,.051,.097],16);
    beacon.userData.live=true;
    for(const t of [-1,1])box(centre,p.steel,[.556*t,-1.721,-3.936],[.049,.085,.225],.011);
  }

  private wings(){
    const p=this.p;
    for(const [i,side] of [-1,1].entries()){
      const halves=[plan.slice(0,cut+1),plan.slice(cut)],skins:T.Mesh[]=[];
      for(const [j,ribs] of halves.entries()){
        const section=this.parts[3+i+2*j];
        const surface=(owner:T.Group,joints:Parameters<typeof foil>[4],strip=ribs)=>{
          const panel=foil(owner,p.wing[i],strip,side,{...joints,free:owner===section?undefined:beside("Trident-1E",owner.name),chordUV:true,uvScale:14.48});
          if(owner===section)skins.push(panel);
          if(joints?.frontJoint&&joints.rearJoint){
            // Recess the top sheet under the deployable lift dumpers, and
            // leave the lower half of the cove behind it alone.
            const above=(x:number,y:number)=>{
              const n=Math.max(1,strip.findIndex(r=>r[0]>=x)),a=strip[n-1],b=strip[n];
              return y>lerp(a[3],b[3],(x-a[0])/(b[0]-a[0]));
            };
            const geo=panel.geometry,pts=geo.attributes.position;
            for(let k=0;k<pts.count;k++){
              const x=Math.abs(pts.getX(k)),u=geo.attributes.uv.getY(k);
              if(x>=2.902 && x<=11.012 && u>.506 && u<.719 && geo.attributes.normal.getY(k)>.5 && above(x,pts.getY(k)))
                pts.setY(k,pts.getY(k)-.026);
            }
            geo.computeVertexNormals();
          }
          if(!j)relief(panel,side);
        };
        const edge=.116,hinge=spec.plan.hinge;
        surface(section,{...socket("Trident-1E","leading edge",edge),
          ...socket("Trident-1E",j?"aileron":"flap",hinge)});
        for(const [label,u] of [["leading edge",edge],[j?"aileron":"flap",hinge]] as const){
          const end=tongue("Trident-1E",label,u);
          const movable=group(section,label);
          movable.userData.side=side;movable.userData.hinge=u;
          if(j)surface(movable,end);
          else{
            // Fixed wing-body roots clear the fuselage and the transverse
            // wheel bay. Both cuts share their stations with surface_point.
            const start=u===edge?spec.plan.slat_start_m:spec.plan.flap_start_m;
            const at=(x:number)=>{
              const k=ribs.findIndex(r=>r[0]>=x);
              const p0=ribs[k-1],p1=ribs[k],t=(x-p0[0])/(p1[0]-p0[0]);
              return p0.map((v,q)=>lerp(v,p1[q],t)) as Rib;
            };
            surface(section,end,[...ribs.filter(r=>r[0]<start-.004),at(start-.004)]);
            surface(movable,end,[at(start+.004),...ribs.filter(r=>r[0]>start+.004)]);
          }
        }
      }
      const outer=this.parts[5+i];
      const tip=group(outer,"tip",[side*14.468,.07,5.44]);
      tip.userData.followsWing=true;
      const glow=bulb(tip,i?p.starboard:p.port,[0,.016,-.161],[.012,.046,.162],18);
      glow.userData.live=true;
      for(const k of [2,3,4,5]){
        const parent=this.parts[(k<cut?3:5)+i];
        this.spoiler(parent,side,plan[k],plan[k+1]);
        const rib=plan[k+1];
        // The carrier housing remains under the fixed spar. Its aft
        // fairing shares the flap's angular and beam displacement.
        const hinge=spec.plan.hinge,z=lerp(rib[1],rib[2],hinge);
        // The last one stays clear of the flap's outer end.
        const radius=side*Math.min(rib[0]-.054,plan[cut][0]-.118);
        const y=rib[3]-.318*rib[4]-.049;
        const at:V=[radius,y,z],fore=group(parent,"track head",at),drive=group(parent,"flap",at);
        drive.userData.hinge=hinge;drive.userData.side=side;
        trackFairing(fore,drive,[p.bare,p.bare],{id:"Trident-1E",ribs:plan,hinge,side,at,skins,
          front:.644,tail:.328,depth:.16,width:.1});
      }
    }
  }

  private spoiler(owner:T.Group,side:number,a:Rib,b:Rib){
    const p=this.p;
    const atSpan=(t:number)=>a.map((x,i)=>lerp(x,b[i],t)) as Rib;
    const inner=atSpan(.017),outer=atSpan(.983);
    const u0=.546,u1=.706;
    const surface=(r:Rib,u:number):V=>[side*r[0],r[3]+r[4]*(1.49*Math.sqrt(u)-.63*u-1.758*u*u+
        1.421*u**3-.5075*u**4+.012)+.007,lerp(r[1],r[2],u)];
    const pivot=surface(inner,u0);
    const axis=vec(surface(outer,u0)).sub(vec(pivot)).multiplyScalar(side).normalize();
    const plate=group(owner,"dorsal brake",pivot);
    plate.userData.axis=axis.toArray();plate.userData.side=1;plate.userData.extension=.626;
    const at=(r:Rib,u:number,d:number):V=>{
      const v=vec(surface(r,u)).sub(vec(pivot));v.y+=d;return v.toArray();
    };
    for(let k=0;k<8;k++){
      const a=lerp(u0,u1,k/8),b=lerp(u0,u1,(k+1)/8);
      for(const h of [0.,-.014]){
        const q=[at(inner,a,h),at(inner,b,h),at(outer,b,h),at(outer,a,h)] as [V,V,V,V];
        if((side<0)!==(h<0))q.reverse();
        quad(plate,h===0?p.bare:p.trim,q);
      }
      for(const r of [inner,outer]){
        const q=[at(r,a,0),at(r,a,-.014),at(r,b,-.014),at(r,b,0)] as [V,V,V,V];
        if((r===outer)!==(side<0))q.reverse();
        quad(plate,p.wall,q);
      }
    }
    for(const u of [u0,u1]){
      const q=[at(inner,u,0),at(outer,u,0),at(outer,u,-.014),at(inner,u,-.014)] as [V,V,V,V];
      if((u===u1)!==(side<0))q.reverse();
      quad(plate,p.wall,q);
    }
    this.motions.push(s=>plate.setRotationFromAxisAngle(axis,-.626*clamp(s.speedBrake)));
  }

  private tail(){
    const p=this.p,fin=this.parts[11];
    fitRudder(fin,p,shape,this.motions,[10.,13.]);
    loft(fin,p.white,[[10.613,.035,4.38,4.431],[10.875,.185,4.243,4.61],
      [11.235,.266,4.144,4.68],[11.976,.289,4.111,4.657],[13.754,.247,4.151,4.624],
      [14.72,.158,4.176,4.439],[15.163,.052,4.197,4.295]],32);
    const beacon=bulb(fin,p.beacon,[0,4.636,11.465],[.071,.044,.064],16);
    beacon.userData.live=true;
    fitElevators(this.parts,p,shape,this.motions,6.757,6.609);
  }

  private bays(){
    const p=this.p;
    const sill=(part:number,a:number,b:number,z0:number,z1:number)=>{
      const stops=group(this.parts[part],"recessed door stop");
      contourPanel(stops,p.wall,p.trim,[0,0,0],a,b,z0,z1,(x,z)=>skin(x,z)+.058,.009,
        Math.max(3,Math.ceil(Math.abs(b-a)*36)),Math.max(3,Math.ceil((z1-z0)*17)));
    };
    sill(0,-.231,.231,frontEdge-.031,backEdge+.031);
    for(const sign of [-1,1]){
      for(const edge of [frontEdge,backEdge])sill(0,sign*.021,sign*3.261,edge-.073,edge+.073);
      sill(0,sign*3.158,sign*3.238,frontEdge-.039,backEdge+.039);
    }
    sill(1,-1.247,1.36,-12.391,-12.186);
    sill(1,-1.247,1.36,-11.416,-11.211);
    sill(1,-1.212,-1.142,-12.238,-11.364);
    sill(1,1.275,1.344,-12.238,-11.364);
    const front=group(this.parts[13],"nose wheel well");
    const z=landing.legs[0].axle[2];
    box(front,p.wall,[.042,-.483,z],[2.452,.026,.836]);
    for(const s of [-1,1]){
      const a=z+s*.452;
      for(let k=0;k<54;k++){
        const u=-1.156+.0453*k,v=u+.0453;
        quad(front,p.wall,[[u,-.481,a],[v,-.481,a],[v,skin(v,a)+.097,a],[u,skin(u,a)+.097,a]]);
      }
      const w=s<0?-1.158:1.292;
      box(front,p.wall,[w,-.841,z],[.017,.724,.828]);
    }
    for(let j=0;j<8;j++){
      const x=-.955+.283*j;
      rod(front,p.gear,[x,-.519,z-.408],[x,-.519,z+.408],.013,.013,9);
    }
    for(const [i,side] of [-1,1].entries()){
      const bay=group(this.parts[14+i],"main wheel well");
      const middle=landing.legs[i+1].axle[2];
      const ceiling=(x:number)=>-.349-.421*clamp((Math.abs(x)-.984)/.728);
      for(let k=0;k<70;k++){
        const a=side*(.041+.045*k),b=a+side*.045;
        const z0=frontEdge-.016,z1=backEdge+.016;
        quad(bay,p.wall,[[a,ceiling(a),z0],[b,ceiling(b),z0],[b,ceiling(b),z1],[a,ceiling(a),z1]]);
        for(const z of [z0,z1])quad(bay,p.wall,[[a,ceiling(a),z],[b,ceiling(b),z],
          [b,skin(b,z)+.063,z],[a,skin(a,z)+.063,z]]);
      }
      box(bay,p.wall,[side*.029,-1.045,middle],[.016,1.387,bayDoor.length]);
      for(let j=0;j<6;j++){
        const a=middle-.715+.286*j;
        line(bay,p.gear,[[side*.081,-.375,a],[side*.957,-.375,a],
          [side*1.734,-.799,a],[side*2.651,-.799,a]],.014,7,1);
      }
    }
  }
}
