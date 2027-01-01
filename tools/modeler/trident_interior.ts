// SPDX-License-Identifier: GPL-3.0-or-later
// Internal structure carries the same equipment coordinates as the FDM.
// The passenger arrangement is a fitted 80-place cabin, not a claim about
// the individual seating assignment of aircraft 2131 in service.
import * as T from "three";
import {box,group,hoop,line,rod,sectionPoint,station,tau,type Rib,type Station,type V,boxEnd} from "./geometry";
import fleet from "../../data/fleet.json";

const hinge=fleet["Trident-1E"].plan.hinge;
import type {TridentPaint} from "./trident_finish";
import shell from "../../data/shells/Trident-1E.json";
import units from "../../data/installations.json";

export function tridentInterior(parts:T.Group[],p:TridentPaint,hull:Station[],plan:Rib[],division:number){
  const groups=new Map<number,T.Group>();
  const inside=(id:number)=>{
    if(groups.has(id))return groups.get(id)!;
    const g=group(parts[id],"internal frames");
    g.userData.internals=true;
    groups.set(id,g);
    return g;
  };
  const [fore,aft]=shell.seams;
  for(const [id,a,b] of [[1,-16.116,fore],[0,fore,aft],[2,aft,12.471]]){
    const compartment=inside(id);
    const row=(z:number):Station=>{
      const [at,r,lo,hi,x,k]=station(hull,z);
      return [at,r*.926,lo+.104,hi-.104,x,k];
    };
    const count=Math.ceil((b-a)/.61);
    for(let j=0;j<=count;j++){
      const z=a+(b-a)*j/count;
      if(id===1&&z< -13.837)continue;
      const split=(z>-12.48&&z<-11.108)||(z>.576&&z<2.748);
      const start=split?-1.844:-Math.PI;
      if(id===2){
        hoop(compartment,p.wall,row(z),.016,-Math.PI,-.785,24);
        hoop(compartment,p.wall,row(z),.016,.785,Math.PI,24);
      }else hoop(compartment,p.wall,row(z),.016,start,-start,34);
    }
    for(let i=0;i<16;i++){
      const angle=i*tau/16;
      if(id===2&&Math.cos(angle)>.53)continue;
      if(id!==2&&Math.cos(angle)<-.41)continue;
      const path=Array.from({length:count+1},(_,j)=>sectionPoint(row(a+(b-a)*j/count),angle))
        .filter(pt=>id!==1||Math.cos(angle)<.241||pt[2]>-13.837);
      line(compartment,i%4?p.steel:p.alloy,path,.011,7,1);
    }
  }
  const flight=group(parts[1],"flight deck");
  box(flight,p.trim,[0,.316,-15.314],[1.991,.479,.372],.048).rotation.x=-.191;
  box(flight,p.dark,[0,.546,-15.327],[2.024,.074,.472],.028);
  box(flight,p.dark,[0,-.202,-14.775],[2.118,.068,1.568],.024);
  for(const side of [-1,1]){
    const x=side*.511;
    box(flight,p.seat,[x,.458,-14.482],[.447,.819,.144],.052).rotation.x=.081;
    box(flight,p.seat,[x,.173,-14.735],[.467,.106,.502],.034);
    box(flight,p.wall,[x,.869,-14.42],[.313,.193,.12],.041);
    rod(flight,p.trim,[x,.009,-15.007],[x,.413,-14.893],.025,.026,14);
    rod(flight,p.dark,[x-.19,.423,-14.879],[x+.19,.423,-14.879],.021,.021,12);
    for(let k=0;k<6;k++){
      const pos=x+.102*(k-2.5);
      rod(flight,p.silver,[pos,.381,-15.137],[pos,.381,-15.112],.037,.037,16);
      rod(flight,p.cavity,[pos,.381,-15.113],[pos,.381,-15.104],.031,.031,16);
    }
  }
  for(const [id,start,end] of [[1,-13.484,fore],[0,fore,aft]]){
    const length=end-start,mid=.5*(end+start);
    const floor=group(parts[id],"passenger cabin");
    box(floor,p.wall,[0,-.278,mid],[3.076,.068,length]);
    box(floor,p.cream,[0,1.239,mid],[2.218,.071,length]);
    for(const side of [-1,1]){
      box(floor,p.cream,[1.174*side,.979,mid],[.443,.289,length],.039);
      box(floor,p.dark,[1.489*side,-.171,mid],[.029,.14,length]);
    }
    for(let j=0;j<20;j++){
      const z=-10.876+.827*j;
      if(z<start||z>end)continue;
      for(const side of [-1,1])for(const offset of [.582,1.132]){
        const x=side*offset;
        box(floor,p.seat,[x,-.023,z],[.474,.114,.493],.031);
        box(floor,p.seat,[x,.298,z+.187],[.466,.668,.109],.035).rotation.x=.12;
        box(floor,p.cream,[x,.648,z+.227],[.337,.137,.089],.023);
        box(floor,p.wall,[x,-.163,z],[.266,.165,.248]);
      }
    }
  }
  for(const [index,side] of [-1,1].entries()){
    for(let i=1;i<plan.length-1;i++){
      const a=plan[i-1],b=plan[i];
      const root=inside((i<=division?3:5)+index);
      const at=(row:Rib,t:number):V=>[side*row[0],row[3],row[1]+t*(row[2]-row[1])];
      for(const t of [.203,.457,.689]){
        const r=Math.min(.057,b[4]*.105);
        const u=(q:Rib)=>Math.min(t,boxEnd(q,hinge,r+.006));
        rod(root,p.steel,at(a,u(a)),at(b,u(b)),r,r*.938,10);
      }
      for(let j=0;j<4;j++){
        const rib=a.map((n,k)=>n+(b[k]-n)*j/4) as Rib;
        const r=Math.min(.021,rib[4]*.067);
        rod(root,p.wall,at(rib,.148),at(rib,boxEnd(rib,hinge)),r,r,10);
      }
    }
    const truss=inside(9+index);
    rod(truss,p.bare,[.218*side,4.402,12.424],[6.485*side,4.303,15.454],.057,.028,12);
    const cabin=inside(0);
    for(let j=0;j<5;j++)line(cabin,j%2?p.brass:p.steel,[
      [1.223*side,-.662-j*.051,fore],[1.32*side,-.651-j*.051,-3.44],
      [1.382*side,-.423-j*.046,.364],[1.327*side,-.429-j*.046,3.012],
      [1.172*side,-.644-j*.052,aft]],.016,7);
  }
  const fin=inside(11);
  rod(fin,p.steel,[0,1.366,11.335],[0,4.386,12.756],.117,.079,16);
  rod(fin,p.wall,[0,1.492,11.959],[0,4.37,13.183],.089,.052,16);
  for(const [name,index,center,half] of units["Trident-1E"]){
    const key=String(name),extent=half as V;
    if(key.startsWith("tank"))continue;
    const holder=group(inside(Number(index)),key,center as V);
    const paint=key.startsWith("hydraulic")?p.brass:p.steel;
    box(holder,paint,[0,0,0],extent.map(v=>2*v) as V,.027);
    for(const phase of [-.614,.614]){
      box(holder,p.wall,[phase*extent[0],0,0],[.035,extent[1]*2+.012,extent[2]*2+.023],.009);
    }
  }
}
