// SPDX-License-Identifier: GPL-3.0-or-later
// The outer aircraft and the flight deck use the same windshield,
// rear cap, pivot and telescoping stay coordinates.
import * as T from "three";
import {box,bulb,canvas,disc,group,lerp,line,loft,quad,ring,rod,sectionPoint,station,tau,texture,
  type Station,type V} from "./geometry";
import {openWell} from "./bays";
import {smoothLoft} from "./sections";
import {flightCrew,retainers} from "./flight_crew";
import type {Animate} from "./mechanics";
import type {LightningFinish} from "./lightning_finish";
import shell from "../../data/shells/Lightning-F6.json";

function instruments(tub:T.Group,p:LightningFinish){
  // Two columns for the stacked engines, one for the airframe.
  // Scales and dial positions are a simulation fit.
  for(let kind=0;kind<6;kind++){
    const row=kind%3;
    const face=canvas(192,192);
    face.translate(96,96);
    face.fillStyle="#141718";face.fillRect(-96,-96,192,192);
    face.fillStyle="#e1deca";face.font="bold 15px Arial, sans-serif";face.textAlign="center";
    const full=[110,1000,30,800,60,1400][kind];
    for(let i=0;i<=40;i++){
      const a=(i/40-.5)*1.5*Math.PI;
      face.save();face.rotate(a);face.fillRect(-1.12,-93,i%4===0?3:1.8,i%4===0?15:6);face.restore();
      if(i%8===0)face.fillText(String(Math.round(full*i/40)),Math.sin(a)*63,-Math.cos(a)*63+5,36);
    }
    face.fillText(["RPM %","TGT C","KLB/H","EAS KT","KFT","GS KT"][kind],0,32);
    face.fillStyle="#bb6352";face.fillRect(81,-3,8,4);
    const cover=new T.MeshStandardMaterial({map:texture(face),roughness:.618,metalness:.08});
    for(const [i,x] of [.048,.15,.252].entries()){
      if((kind>=3)!==(i===2))continue;
      const y=-.277-.065*row;
      disc(tub,cover,[x,y,-.516],.0238,28);
      const needle=group(tub,"engine gauge",[x,y,-.515]);
      needle.userData.engine=Math.min(1,i);
      needle.userData.motion={kind,full};
      rod(needle,p.cream,[0,-.004,0],[0,.0184,0],.0014,.0006,6);
      rod(needle,p.dark,[0,0,-.001],[0,0,.0022],.003,.0024,10);
    }
  }
}

export function lightningCabin(nose:T.Group,skin:T.Mesh,p:LightningFinish,actions:Animate[]){
  openWell(skin,[[-.298,.442,-5.109],[.298,.942,-3.373]]);
  const tub=group(nose,"crew compartment",shell.eye as V);
  box(tub,p.cavity,[0,-.701,-.103],[.632,.043,1.637],.016);
  box(tub,p.canopy,[0,-.526,.681],[.608,.461,.035],.014);
  for(const s of [-1,1]){
    box(tub,p.dark,[s*.297,-.557,-.041],[.049,.241,1.536],.018);
    box(tub,p.canopy,[s*.277,-.433,-.115],[.055,.034,1.284],.016);
    for(let i=0;i<6;i++)box(tub,p.white,[s*.295,-.364,-.275+i*.057],[.021,.009,.015],.003);
  }
  flightCrew(tub,"Lightning-F6");
  instruments(tub,p);
  // Small combiner and separate rubber viewing hood ahead of the seat.
  const sight=group(tub,"optical sight",[0,-.179,-.611]);
  box(sight,p.canopy,[0,0,0],[.164,.048,.169],.019);
  const glass=p.glass.clone();glass.opacity=.303;
  box(sight,glass,[0,.089,-.021],[.142,.124,.006],.002).rotation.x=.398;
  for(const s of [-1,1]){
    rod(sight,p.dark,[s*.078,.002,-.034],[s*.078,.158,.006],.007);
    rod(sight,p.steel,[s*.081,.003,.053],[s*.078,.107,-.008],.006,.004);
  }
  const screen=group(tub,"radar scope",[-.112,-.299,-.457]);
  rod(screen,p.rubber,[0,0,-.106],[0,0,.019],.078,.061,32,true);
  ring(screen,p.canopy,[0,0,.019],.063,.006,36);
  disc(screen,p.visor,[0,0,.003],.059);
  for(const s of [-1,1]){
    const loop:V[]=[];
    for(let i=0;i<=18;i++){
      const a=tau*i/18;
      loop.push([s*.053+.038*Math.cos(a),.14+.021*Math.sin(a),.197]);
    }
    line(tub,p.seal,loop,.005,7,2);
    for(let j=0;j<18;j+=3)rod(tub,p.rubber,loop[j],loop[j+1],.0056);
  }
  lightningCanopy(nose,p,actions);
}

export function lightningCanopy(nose:T.Group,p:LightningFinish,actions:Animate[],inside=false){
  // The visible lower edge is the equator of the canopy cross section.
  const rows=smoothLoft(shell.hood.map(([z,w,b,t])=>[z,w,2*b-t,t] as Station),5);
  const canopy=group(nose,"canopy sill");
  const bow=-4.397,ends=-3.138;
  const pin:V=[0,1.188,-3.052];
  const hinge=group(canopy,"canopy hinge",pin);
  const tilt=.784;
  hinge.userData.motion={release_guide:[0,.182,.008],tilt};
  // A narrow telescoping stay on each side joins the rear arch to
  // the service shelf, including the short guide stroke before rotation.
  for(const side of [-1,1]){
    const foot:V=[side*.155,.968,-3.611];
    const eye:V=[side*.155,.045,-.184];
    const target=new T.Vector3(...foot).sub(new T.Vector3(...pin));
    const sleeve_m=.4,piston_m=.396;
    for(const sleeve of [false,true]){
      const post=group(hinge,"hood stay",sleeve?target.toArray():eye);
      post.userData.motion={foot,eye,sleeve,sleeve_m,piston_m};
      post.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),target.clone().sub(new T.Vector3(...eye)).normalize());
      if(sleeve){
        rod(post,p.trim,[0,-sleeve_m,0],[0,0,0],.011,.013);
        rod(post,p.gear,[0,-sleeve_m,0],[0,-sleeve_m+.02,0],.014,.014,10);
      }else{
        rod(post,p.piston,[0,0,0],[0,piston_m,0],.007,.008,12);
        rod(post,p.steel,[-.024,0,0],[.024,0,0],.0054,.0054,12);
      }
    }
    for(const offset of [-.018,.018]){
      const x=eye[0]+offset;
      ring(hinge,p.alloy,[x,eye[1],eye[2]],.011,.0038,18).rotation.y=Math.PI/2;
      rod(hinge,p.dark,[x,.056,-.184],[x,.085,-.175],.005,.009,10);
    }
  }
  const hood=group(hinge,"hood frame",[0,-pin[1],-pin[2]]);
  const fixed=group(canopy,"fixed windshield");
  // A true end wall closes the hollow dorsal fairing with the cap raised.
  const cap=disc(canopy,p.wall,[0,.996,-3.113],1,44);
  cap.scale.set(.322,.308,1);cap.rotation.y=Math.PI;
  for(const side of [-1,1])rod(canopy,p.alloy,[side*.131,.921,-3.16],[side*.131,1.152,-3.124],.017,.019,12);
  const tint=p.glass.clone();tint.opacity=inside?.069:.291;tint.color.set("#75939f");
  const wind=p.glass.clone();wind.opacity=inside?.078:.437;wind.color.set("#4f6970");
  const bend=(z:number,y:number)=>z-.194*Math.max(0,y-.817)*Math.max(0,1-Math.abs(z-bow)*1.82);
  const point=(row:Station,a:number):V=>{
    const [x,y,z]=sectionPoint(row,a);
    return [x,y,bend(z,y)];
  };
  const forward=[...rows.filter(r=>r[0]<bow-.034),station(rows,bow-.034)];
  const aft=[station(rows,bow+.033),...rows.filter(r=>r[0]>bow+.033&&r[0]<ends),station(rows,ends)];
  // Close the low, arched front foot around the first pane. The two
  // longitudinal seals and the centre windshield struts end on this foot.
  const toe=Array.from({length:25},(_,i)=>point(forward[0],Math.PI*(i/24-.5)));
  line(fixed,p.canopy,toe,.022,9,1);
  line(fixed,p.camo,toe.map(([x,y,z])=>[x,y+.005,z-.009]),.021,9,1);
  for(const [owner,range,mat] of [[fixed,forward,wind],[hood,aft,tint]] as const){
    const pane=loft(owner,mat,range,44,[-Math.PI/2,Math.PI/2]);
    const pos=pane.geometry.attributes.position;
    for(let i=0;i<pos.count;i++)pos.setZ(i,bend(pos.getZ(i),pos.getY(i)));
    pane.geometry.computeVertexNormals();
    for(const s of [-1,1]){
      const rail=range.map(r=>point(r,s*1.571));
      line(owner,p.canopy,rail,.027,10,1);
      line(owner,p.camo,rail.map(([x,y,z])=>[x+s*.013,y+.011,z]),.021,8,1);
      for(const [x,y,z] of [rail[0],rail.at(-1)!]){
        bulb(owner,p.camo,[x+s*.011,y+.008,z],[.023,.024,.022],12);
      }
      retainers(owner,rail,s,.031);
    }
  }
  for(const s of [-1,1]){
    line(fixed,p.rubber,forward.map(r=>point(r,s*.596)),.014,8,1);
    line(fixed,p.camo,forward.map(r=>{
      const [x,y,z]=point(r,s*.596);return [x+s*.009,y+.007,z];
    }),.011,8,1);
  }
  const arch=(owner:T.Group,z:number,r:number,seal=false)=>{
    const points:V[]=[];
    for(let j=0;j<=52;j++)points.push(point(station(rows,z),Math.PI*(j/52-.5)));
    line(owner,p.rubber,points,r+.002,10,1);
    line(owner,p.camo,points.map(([x,y,v])=>[x*1.041,y+.008,v]),r,10,1);
    if(seal)line(owner,p.seal,points.map(([x,y,v])=>[x*1.039,y+.011,v-.022]),.006,8,1);
  };
  arch(fixed,bow-.033,.027);
  arch(hood,bow+.031,.021);
  arch(hood,ends,.019,true);
  // The narrow rear quarter panels and sill fillets are curved surfaces.
  // Duplicate the cross-section shape at the crest of the dorsal fairing.
  for(const s of [-1,1]){
    const belt=aft.map(r=>point(r,s*lerp(1.539,.718,Math.max(0,(r[0]+3.857)/.73))));
    line(hood,p.seal,belt,.009,8,1);
    for(let j=1;j<rows.length;j++){
      const strip=(r:Station,t:number):V=>{
        const [x,h,z]=point(r,s*Math.PI/2);
        return [x*(1.003+.042*t),h-.03-.21*t,z];
      };
      const a=rows[j-1],b=rows[j];
      const piece:[V,V,V,V]=[strip(a,0),strip(a,1),strip(b,1),strip(b,0)];
      if(s>0)piece.reverse();
      quad(canopy,p.camo,piece);
    }
    const mount=group(hood,"mirror",[s*.223,1.21,-4.366]);
    bulb(mount,p.dark,[0,0,0],[.061,.024,.022],15);
    bulb(mount,p.piston,[0,0,.01],[.053,.019,.016],15);
    rod(mount,p.trim,[s*.029,.004,-.009],[s*.059,-.049,-.028],.006);
  }
  actions.push(state=>{
    const f=state.canopy;
    hinge.position.set(0,pin[1]+.182*f,pin[2]+.008*f);
    hinge.rotation.x=tilt*T.MathUtils.smoothstep(f,.18,1);
  });
}
