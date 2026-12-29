// SPDX-License-Identifier: GPL-3.0-or-later
// One framed transparency and two copies of the same physical aperture:
// model coordinates on the airframe and eye coordinates on the flight deck.
import * as T from "three";
import {box,bulb,disc,group,lerp,line,loft,mesh,rod,sectionPoint,smooth,station,surface,
  type V,type Station} from "./geometry";
import {openWell} from "./bays";
import {smoothLoft} from "./sections";
import {flightCrew,retainers} from "./flight_crew";
import type {MirageFinish} from "./mirage_finish";
import type {Animate} from "./mechanics";
import shell from "../../data/shells/Mirage-2000-5.json";
// The drawing supplies the outside crown. Use one fair sill and one
// rake function for both copies of the glazing and for every frame seam.
const barrel=smoothLoft(shell.barrel as Station[],5);
const sill=(z:number)=>.061+.023*(z+5.611)+.027*smooth((z+4.42)/1.18);
const crown=shell.hood.map(([z,w,,t])=>[z,w,2*sill(z)-t,t] as Station);
crown.push([-3.267,.377,2*sill(-3.267)-.714,.714]);
const hood=smoothLoft(crown,7);
const pivot:V=[0,.629,-3.236];
const bow=-4.40;
const rake=(y:number,z:number)=>.302*(y-sill(z))*(1.-smooth((z-bow)/1.121));
const rim=(row:Station,a:number):V=>{
  const [x,y,z]=sectionPoint(row,a);
  return [x,y,z-rake(y,z)];
};
export const mirageSill=(z:number):V=>rim(station(hood,z),Math.PI*.5);
const rise:V=[0,.143,-.013],tilt=.811;

export function mirageGlass(parent:T.Group,p:MirageFinish,inside:boolean,skin?:T.Mesh):Animate{
  const eye:V=inside?shell.eye as V:[0,0,0];
  const root=group(parent,"pressure rail",[-eye[0],-eye[1],-eye[2]]);
  if(skin)openWell(skin,[[-.36,-.23,-5.305],[.36,.421,-3.373]],false,undefined,undefined,[
    (x,z)=>Math.abs(x)-(.202+(z+5.305)*.21)]);
  const wind=group(root,"fixed windshield");
  const bearing=group(root,inside?"canopy arch":"canopy hinge",pivot);
  bearing.userData.motion={release_guide:rise,tilt};
  const bubble=group(bearing,"moving canopy",[-pivot[0],-pivot[1],-pivot[2]]);
  const fixed=[...hood.filter(row=>row[0]<bow-.022),station(hood,bow-.022)];
  const opening=[station(hood,bow+.023),...hood.filter(row=>row[0]>bow+.023)];
  const arch=(node:T.Group,row:Station,thick:number,seal=false)=>{
    const loop=Array.from({length:61},(_,j)=>rim(row,(j/60-.5)*Math.PI));
    line(node,p.rubberBlack,loop,thick+.0018,12,1);
    line(node,inside?p.canopy:p.slate,loop.map(([x,y,z])=>[x*1.023,y+.008,z+.001]),thick,10,1);
    if(seal)line(node,p.seal,loop.map(([x,y,z])=>[x*1.011,y+.012,z-.021]),.0042,6,1);
  };
  for(const [node,rows,moving]of [[wind,fixed,false],[bubble,opening,true]] as const){
    const shade=p.glass.clone();
    shade.opacity=inside?(moving?.048:.063):(moving?.247:.293);
    shade.color.set(moving?"#828c93":"#738895");
    shade.side=inside?T.BackSide:T.DoubleSide;
    const pane=loft(node,shade,rows,52,[-Math.PI/2,Math.PI/2]);
    const pos=pane.geometry.attributes.position;
    for(let j=0;j<pos.count;j++){
      const y=pos.getY(j),z=pos.getZ(j);
      pos.setZ(j,z-rake(y,z));
    }
    pane.geometry.computeVertexNormals();
    for(const side of [-1,1]){
      const base=rows.map(row=>rim(row,side*Math.PI*.5));
      line(node,p.rubberBlack,base,.009,10,1);
      line(node,inside?p.cockpit:p.upper,base.map(([x,y,z])=>[x*1.011,y+.003,z]),.0075,10,1);
      if(!inside)retainers(node,base,side,.029);
      if(moving){
        const lock=rows.map(row=>rim(row,side*(1.52-.061*smooth((row[0]-bow)*7))));
        line(node,p.canopy,lock,.0091,7,1);
        for(let k=2;k<base.length-2;k+=4){
          const [x,y,z]=base[k];
          rod(node,p.steel,[x*.941,y-.004,z],[x*.93,y+.004,z],.004,.004,8);
        }
      }
    }
  }
  arch(wind,fixed.at(-1)!,.0205);
  arch(bubble,opening[0],.022);
  arch(bubble,opening.at(-1)!,.022,true);
  // The front windscreen is uninterrupted across the central optical axis.
  for(const s of [-1,1]){
    const edge=hood.map(row=>rim(row,s*Math.PI*.5));
    // Loft to the local fuselage, easing the chine into the outer shell.
    // The former two parallel tubes and one vertical skirt left daylight
    // above the hump of the pressure frame on a front-quarter view.
    const points:number[]=[],indices:number[]=[],uv:number[]=[];
    const count=9;
    for(const [i,[x,y,z]] of edge.entries()){
      const [,width,bottom,top]=station(barrel,z);
      const y1=Math.min(y-.036,top-lerp(.054,.366,smooth((z+5.6)/.98)));
      const at=(q:number)=>width*Math.sqrt(Math.max(0.,1.-((q-.5*(top+bottom))/(.5*(top-bottom)))**2));
      for(let k=0;k<=count;k++){
        const u=k/count;
        const v=lerp(y-.002,y1,u);
        const left=Math.abs(x)-at(y-.002);
        const radius=at(v)+lerp(left,-.009,smooth(u))+.006*Math.sin(Math.PI*u);
        points.push(s*radius,v,z);
        uv.push((z+5.611)/2.344,u);
        if(!i||!k)continue;
        const n=i*(count+1)+k,a=n-count-1;
        if(s>0)indices.push(a-1,n-1,n,a-1,n,a);
        else indices.push(a-1,n,n-1,a-1,a,n);
      }
    }
    mesh(root,surface(points,uv,indices),inside?p.cockpit:p.upper).name="formed sill return";
    line(root,p.rubberBlack,edge.map(([x,y,z])=>[x*.99,y-.014,z]),.0095,8,1);
    line(root,inside?p.canopy:p.slate,edge.map(([x,y,z])=>[x*1.01,y-.023,z]),.008,8,1);
    // Keep the fixed bracket on the lifting bow and the complete box
    // on a separate gimbal. Its local +Z points toward the observer.
    const view=group(bubble,"mirror support",[s*.249,.511,-4.381]);
    view.userData.side=s;
    view.userData.axis=[1,0,0];
    view.userData.motion={aperture:[.087,.047],surface_z:.014,hinge:[0,0,-.012]};
    const axis=new T.Vector3(shell.eye[0]-view.position.x,shell.eye[1]-view.position.y,
      shell.eye[2]-view.position.z).normalize().add(new T.Vector3(.137*s,-.054,1).normalize()).normalize();
    view.quaternion.setFromUnitVectors(new T.Vector3(0,0,1),axis);
    view.rotateZ(-s*.337);
    const stem=group(bubble,"mirror stem");
    stem.userData.side=s;
    const foot=rim(opening[0],s*.865);
    const pin=view.position.clone().addScaledVector(axis,-.012).toArray() as V;
    const elbow:V=[(foot[0]+pin[0])*.5,pin[1]+.04,foot[2]+.026];
    rod(stem,p.canopy,foot,elbow,.009,.008,10);
    rod(stem,p.trim,elbow,pin,.007,.006,10);
    bulb(stem,p.rubberBlack,pin,[.011,.011,.011],12);
    box(view,p.canopy,[0,0,0],[.102,.061,.018],.008);
    const coating=p.visor.clone();
    coating.userData.dynamic=true;coating.name="mirror plate";
    const mirror=box(view,coating,[0,0,.011],[.088,.048,.004],.002);
    mirror.name="mirror plate";
    mirror.userData.side=s;
  }
  const bulkhead=disc(root,p.cockpit,[0,.297,-3.236],1,46);
  bulkhead.rotation.y=Math.PI;bulkhead.scale.set(.381,.426,1.);
  // A pressure seal remains on the fixed shelf under the rear hinge.
  for(const s of [-1,1]){
    rod(root,p.trim,[s*.137,.258,-3.389],[s*.137,.49,-3.382],.024,.021,12);
    box(root,p.canopy,[s*.111,.411,-3.379],[.116,.087,.078],.023);
    const node=group(bubble,"hinge link");
    rod(node,p.canopy,[s*.182,.574,-3.489],[s*.146,.691,-3.369],.013,.018,15);
  }
  return state=>{
    bearing.position.set(pivot[0],pivot[1]+rise[1]*state.canopy,pivot[2]+rise[2]*state.canopy);
    bearing.rotation.x=tilt*T.MathUtils.smoothstep(state.canopy,.18,1);
  };
}

export function mirageCrew(nose:T.Group,p:MirageFinish){
  const seat=group(nose,"cockpit bay",shell.eye as V);
  flightCrew(seat,"Mirage-2000-5");
  box(seat,p.rubberBlack,[0,-.757,-.149],[.667,.061,1.451],.027);
  for(const s of [-1,1]){
    box(seat,p.canopy,[s*.292,-.619,-.125],[.096,.258,1.305],.018);
    box(seat,p.cockpit,[s*.282,-.437,-.099],[.089,.065,1.083],.016);
    for(let k=0;k<12;k++){
      const z=-.522+k*.061;
      box(seat,p.display,[s*.302,-.397,z],[.092,.018,.044],.002);
      for(let i=-1;i<=1;i++)
        rod(seat,k%4===1?p.steel:p.cream,[s*.301+i*.021,-.389,z],[s*.301+i*.021,-.378,z-.004],.004,.003,6);
    }
  }
  const grip=group(seat,"central grip",[.022,-.459,-.336]);
  rod(grip,p.trim,[0,-.196,.059],[0,.026,-.007],.023,.014);
  bulb(grip,p.canopy,[0,.034,-.012],[.031,.056,.029]);
}
