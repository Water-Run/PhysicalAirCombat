// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {box,group,hoop,lerp,line,rod,sectionPoint,station,tau,type V,type Rib,type Station,boxEnd} from "./geometry";
import type {TupolevPaint} from "./tupolev_finish";
import equipment from "../../data/installations.json";
import shape from "../../data/shells/Tu-154.json";
import fleet from "../../data/fleet.json";

const hinge=fleet["Tu-154"].plan.hinge;

export function tupolevInterior(parts:T.Group[],p:TupolevPaint,hull:Station[],plan:Rib[],division:number){
  const groups=new Map<number,T.Group>();
  const inside=(id:number)=>{
    if(groups.has(id))return groups.get(id)!;
    const group_=group(parts[id],"internal frames");
    group_.userData.internals=true;
    groups.set(id,group_);
    return group_;
  };
  const [forward,aft]=shape.seams;
  for(const [part,a,b] of [[1,-21.487,forward],[0,forward,aft],[2,aft,17.14]]){
    const carrier=inside(part),n=Math.ceil((b-a)/.72);
    const at=(j:number):Station=>{
      const [z,r,lo,hi,x,k]=station(hull,lerp(a,b,j/n));
      return [z,r*.921,lo+.132,hi-.131,x,k];
    };
    for(let i=0;i<=n;i++){
      const q=at(i),z=q[0];
      if(part===1 && z<-19.336)continue;
      if(part===2){
        for(const side of [-1,1])hoop(carrier,p.wall,q,.023,side*.911,side*Math.PI,19);
      }else{
        const limit=z>-17.67&&z<-13.159?2.56:Math.PI;
        hoop(carrier,p.steel,q,.021,-limit,limit,38);
      }
    }
    for(let i=0;i<18;i++){
      const angle=i*tau/18;
      if((part===2&&Math.cos(angle)>.44)||(part===1&&Math.cos(angle)<-.669))continue;
      const path=Array.from({length:n+1},(_,j)=>sectionPoint(at(j),angle))
        .filter(v=>part!==1||v[2]>-19.136);
      line(carrier,i%3?p.steel:p.alloy,path,.013,6,1);
    }
  }
  for(const [id,a,b] of [[1,-18.472,forward],[0,forward,aft],[2,aft,10.282]]){
    const cabin=group(parts[id],"passenger cabin"),z=(a+b)*.5,size=b-a;
    box(cabin,p.wall,[0,-.487,z],[3.172,.072,size]);
    box(cabin,p.cream,[0,1.344,z],[2.12,.077,size]);
    for(const side of [-1,1]){
      box(cabin,p.cream,[side*1.149,1.078,z],[.42,.302,size],.038);
      box(cabin,p.midnight,[side*1.536,-.341,z],[.035,.183,size]);
      for(let j=0;j<28;j++){
        const station=-15.467+j*.84+(j>=12?1.356:0.);
        if(station<=a||station>b)continue;
        for(const seat of [.48,.934,1.388]){
          box(cabin,p.seat,[side*seat,-.043,station],[.428,.099,.441]);
          box(cabin,p.seat,[side*seat,.291,station+.172],[.432,.69,.098]).rotation.x=.115;
          box(cabin,p.ivory,[side*seat,.657,station+.214],[.337,.133,.098],.015);
        }
        box(cabin,p.steel,[side*.935,-.263,station],[.988,.357,.249]);
      }
    }
  }
  const crew=group(parts[1],"flight deck");
  box(crew,p.wall,[0,-.346,-20.106],[2.259,.092,2.862]);
  box(crew,p.trim,[0,.377,-21.307],[1.965,.489,.369],.063).rotation.x=-.152;
  box(crew,p.dark,[0,.638,-21.403],[2.136,.089,.605],.025);
  box(crew,p.blueGrey,[0,.098,-20.7],[.448,.372,1.424],.035);
  box(crew,p.blueGrey,[1.358,.317,-19.691],[.443,.981,1.381],.027);
  for(const side of [-1,1]){
    for(const offset of [0,1.286]){
      const x=side*.566,z=-20.446+offset;
      box(crew,p.seat,[x,.489,z],[.525,.862,.124],.037).rotation.x=.103;
      box(crew,p.seat,[x,.121,z-.259],[.525,.146,.535],.036);
      box(crew,p.cream,[x,.929,z+.054],[.363,.132,.101],.024);
    }
    rod(crew,p.trim,[side*.566,-.331,-21.017],[side*.566,.422,-20.852],.031,.032);
    rod(crew,p.trim,[side*.356,.423,-20.854],[side*.79,.423,-20.854],.026,.023);
    for(let k=0;k<6;k++){
      const x=side*(.204+.133*k);
      rod(crew,p.alloy,[x,.413,-21.143],[x,.413,-21.101],.048,.05,16);
      rod(crew,p.dark,[x,.413,-21.112],[x,.413,-21.093],.043,.042,16);
    }
  }
  for(const [index,side] of [-1,1].entries()){
    const pressure=(r:Rib,t:number):V=>[side*r[0],r[3],lerp(r[1],r[2],t)];
    for(let k=1;k<plan.length-1;k++){
      const a=plan[k-1],b=plan[k],carrier=inside((k<=division?3:5)+index);
      for(const fraction of [.216,.434,.681]){
        if(fraction>.55&&a[0]<6.81&&b[0]>4.72)continue;
        const at=(r:Rib)=>pressure(r,Math.min(fraction,boxEnd(r,hinge,.07)));
        rod(carrier,p.steel,at(a),at(b),
          Math.min(.065,a[4]*.103),Math.min(.041,b[4]*.095),10);
      }
      for(let j=0;j<5;j++){
        const rib=a.map((x,i)=>lerp(x,b[i],j/5)) as Rib;
        const clear=rib[0]<4.727||rib[0]>6.787;
        rod(carrier,p.wall,pressure(rib,.176),pressure(rib,clear?boxEnd(rib,hinge):.483),.025,.019,10);
      }
    }
    const tail=inside(9+index);
    for(const fraction of [.28,.596]){
      for(let k=1;k<shape.tailplane.length;k++){
        const r=shape.tailplane[k-1] as Rib,s=shape.tailplane[k] as Rib;
        // A slant cut through a round spar projects beyond its centre.
        // Reserve the last 40 mm for the closed tip and paint layer.
        const end=k===shape.tailplane.length-1
          ?r.map((a,j)=>lerp(a,s[j],1.-.04/(s[0]-r[0]))) as Rib:s;
        rod(tail,p.gear,pressure(r,fraction),pressure(end,fraction),
          Math.min(r[4]*.129,.054),Math.min(s[4]*.129,.054),12);
      }
    }
    const frame=inside(0);
    for(let j=0;j<5;j++){
      const y=-.684-.083*j;
      line(frame,j%2?p.brass:p.alloy,[[1.364*side,y,forward],[1.472*side,y,-6.472],
        [1.39*side,y,1.131],[1.278*side,y,aft]],.018,7,1);
    }
  }
  const fin=inside(11);
  rod(fin,p.steel,[0,1.495,14.311],[0,6.817,17.547],.164,.108,18);
  rod(fin,p.gear,[0,1.479,15.753],[0,6.792,18.489],.127,.077,18);
  for(const [label,id,x,h] of equipment["Tu-154"]){
    const key=String(label),half=h as V;
    if(key.startsWith("tank"))continue;
    const carrier=group(inside(Number(id)),key,x as V);
    box(carrier,key.startsWith("hydraulic")?p.brass:p.steel,
      [0,0,0],half.map(r=>2.*r) as V,.026);
    for(const s of [-1,1]){
      box(carrier,p.wall,[s*.574*half[0],0,0],[.031,2.*half[1]+.014,2.*half[2]+.021]);
    }
  }
}
