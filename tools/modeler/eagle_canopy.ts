// SPDX-License-Identifier: GPL-3.0-or-later
// Single-seat F-15. A single set of raked bows and glazing stations is
// used for the eye-relative cockpit and the articulated exterior.
import * as T from "three";
import {box,bulb,color,group,line,mesh,rod,sectionPoint,smooth,surface,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import shape from "../../data/shells/F-15C.json";
const rows=shape.canopy as Station[];
const detail=7;
const sample=smoothLoft(rows,detail);
const bow=shape.windshieldBow*detail,brace=shape.aftBow*detail;
const separation=sample[bow][0];
const hinge=shape.hoodAxis as V;

function panePoint(r:Station,t:number,off:V):V{
  const p=sectionPoint(r,t);
  const crown=Math.cos(t);
  const rake=.057*smooth(1-Math.abs(r[0]-separation)/.861)-
             .058*smooth(1-Math.abs(r[0]-sample[brace][0])/.676);
  return [p[0]-off[0],p[1]-off[1],p[2]+rake*crown-off[2]];
}

// A curved, finite-width arch with a bright outside edge, a dark inner
// band, and a recessed seal. The joint between adjacent panes is raked
// as one piece rather than leaning two independently fitted ellipses.
const seal=color("#171e21",.615,.11);
const metal=color("#8a9397",.34,.694);
const insideTrim=color("#202325",.719,.088);
const rivet=color("#393e42",.363,.587);

export function eagleCanopy(parent:T.Group,skin:T.MeshStandardMaterial,eye?:V){
  const internal=!!eye;
  const zero:V=[0,0,0];
  const base=group(parent,"canopy cradle",eye?[-eye[0],-eye[1],-eye[2]]:zero);
  const moving=group(base,internal?"canopy arch":"canopy hinge",hinge);
  const wind=group(base,internal?"windscreen bow":"windscreen");
  const bubble=group(moving,"bubble canopy");
  const glass=new T.MeshStandardMaterial({color:internal?"#7a9396":"#6a8995",
    opacity:internal?.031:.268,transparent:true,side:T.DoubleSide,depthWrite:false,
    roughness:internal?.102:.083,metalness:0});
  for(const rear of [false,true]){
    const pane=rear?bubble:wind;
    const strip=(rear?sample.slice(bow):sample.slice(0,bow+1)).map(r=>{
      // The two pane edges terminate under their respective bows. Leave
      // room for the bottom corners to travel forward as the hood lifts.
      const row:Station=[...r];
      row[0]+=(rear?.052:-.026)*smooth(1-Math.abs(row[0]-separation)/.162);
      return row;
    });
    const off=rear?hinge:zero;
    const v:number[]=[],uv:number[]=[],faces:number[]=[];
    const n=64;
    for(const [j,frame] of strip.entries())for(let k=0;k<=n;k++){
      v.push(...panePoint(frame,Math.PI*(k/n-.5),off));
      uv.push(k/n,j/(strip.length-1));
      if(!k||!j)continue;
      const q=j*(n+1)+k,a=q-n-1;
      faces.push(a-1,q-1,q,a-1,q,a);
    }
    mesh(pane,surface(v,uv,faces),glass);
    for(const side of [-1,1]){
      const edge=strip.map(r=>panePoint(r,Math.PI*.5*side,off));
      const rail=group(pane,"glazing retainer");
      const rim=(dx:number,dy:number)=>edge.map(([x,y,z])=>[x+dx*side,y+dy,z] as V);
      line(rail,seal,rim(-.007,-.011),.018,10,1);
      line(rail,internal?insideTrim:skin,rim(.004,.001),.013,10,1);
      line(rail,metal,rim(.002,-.023),.0052,8,1);
      for(let k=1;k<edge.length-1;k+=2){
        const [x,y,z]=edge[k];
        bulb(rail,rivet,[x+side*(internal?-.012:.016),y-.004,z],[.0035,.0045,.0045],8);
      }
      if(rear){
        for(let j=4;j<edge.length-5;j+=4){
          const [x,y,z]=edge[j];
          box(rail,insideTrim,[x-side*.016,y-.025,z],[.017,.018,.05],.003);
        }
      }
    }
  }
  const arch=(owner:T.Group,label:string,r:Station,off:V,width:number,dz:number,bolts:boolean)=>{
    const hoop=group(owner,label);
    const span=56;
    const path=(e:number,l:number):V[]=>Array.from({length:span+1},(_,j)=>{
      const t=Math.PI*(j/span-.5);
      const [x,y,z]=panePoint(r,t,off);
      return [x+e*Math.sin(t),y+e*Math.cos(t),z+dz+l];
    });
    const inner=path(-.023,0);
    // Retainer is a closed thin shell, including both returns.
    const breaks=[path(.005,-width/2),path(.005,width/2),path(-.013,width/2),path(-.013,-width/2)];
    const pos:number[]=[],uv:number[]=[],index:number[]=[];
    for(let part=0;part<4;part++){
      const a=breaks[part],b=breaks[(part+1)%4];
      for(let j=0;j<=span;j++){
        const k=pos.length/3;
        pos.push(...a[j],...b[j]);uv.push(j/span,0,j/span,1);
        if(j)index.push(k-2,k-1,k+1,k-2,k+1,k);
      }
    }
    mesh(hoop,surface(pos,uv,index),internal?insideTrim:skin);
    line(hoop,seal,inner,.017,9,1);
    for(const sign of [-1,1]){
      line(hoop,seal,path(-.0068,sign*width*.51),.0094,10,1);
      // The bright bead stays on the outer face, clear of both edges.
      line(hoop,internal?insideTrim:metal,path(.003,sign*(width*.5-.0062)),.0041,8,1);
    }
    if(bolts){
      const rivets=path(internal?-.032:.006,internal?.015:0);
      for(let i=1;i<span;i+=2)
        bulb(hoop,internal?metal:rivet,rivets[i],[.0037,.0037,.0041],8);
    }
  };
  arch(wind,"front seal",sample[0],zero,.022,0,false);
  arch(wind,"windscreen hoop",sample[bow],zero,.048,-.026,true);
  arch(bubble,"hood catch",sample[bow],hinge,.026,.054,false);
  arch(bubble,"rear hoop",sample[brace],hinge,.026,0,true);
  arch(bubble,"aft seal",sample.at(-1)!,hinge,.044,-.004,false);
  // Narrow rails on each side. The locking hooks travel with the hood;
  // the sockets, hooks' wear plates and canopy jacks stay on the sill.
  for(const s of [-1,1]){
    const edge=sample.map(r=>panePoint(r,s*Math.PI*.5,zero));
    const frame=group(base,"canopy rail");
    const curb=(dx:number,dy:number)=>edge.map(([x,y,z])=>[x+dx*s,y+dy,z] as V);
    line(frame,seal,curb(-.006,-.068),.022,10,1);
    line(frame,internal?insideTrim:skin,curb(.016,-.064),.019,10,1);
    line(frame,metal,curb(-.03,-.055),.005,8,1);
    const pivot=group(base,"rear trunnion",hinge);
    rod(pivot,metal,[s*.09,-.021,0],[s*.239,-.021,0],.017,.017,16);
    box(pivot,insideTrim,[s*.178,-.057,.0],[.055,.087,.141],.015);
    for(const i of [bow+7,bow+17,brace-4,brace+9]){
      const [x,y,z]=edge[i];
      box(frame,metal,[x-s*.011,y-.075,z],[.038,.03,.074],.005);
      box(moving,seal,[x-s*.017,y-hinge[1]-.022,z-hinge[2]],[.017,.034,.053],.005);
    }
    if(internal){
      for(const i of [bow+1,bow+5,brace-1]){
        const [x,y,z]=edge[i];
        rod(frame,insideTrim,[x,y-.028,z],[s*.418,.942,z+.042],.022,.025);
      }
      const sealLine:V[]=[[0,.989,-7.956],[s*.172,.98,-7.894],
                         [s*.332,.964,-7.501],[s*.453,.951,-7.176]];
      line(frame,seal,sealLine,.017,9,4);
    }
  }
  return {base,moving,sample,hinge};
}
