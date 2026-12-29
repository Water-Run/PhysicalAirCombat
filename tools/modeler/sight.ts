// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {box,color,group,line,ring,rod,surface} from "./geometry";

// All dimensions are local metres relative to the design eye point. These
// fitted optical assemblies do not assume any particular screen resolution.
const assemblies:Record<string,number[]>={
  "F-20":[.305,.229,-.602,-.021,-.228,.932,.208,-.028],
  "MiG-29A":[.284,.221,-.613,-.021,-.169,.985,.184,-.035],
  "F-15C":[.294,.244,-.579,-.016,-.306,.876,.213,-.024],
  "J-7G":[.239,.204,-.551,-.016,-.153,.93,.171,-.029],
  "J-10A":[.332,.237,-.636,-.014,-.281,.896,.216,-.021],
  "Mirage-2000-5":[.287,.199,-.546,-.021,-.186,.871,.221,-.032],
};
export class Sight {
  constructor(parent:T.Object3D,id:string) {
    const mig=id==="MiG-29A";
    const frame=group(parent,"collimator");
    const housing=color("#1d2022",.6,.47),metal=color("#42484a",.39,.64);
    const glass=new T.MeshStandardMaterial({
      color:mig?"#507356":"#2e6579",roughness:.21,metalness:.42,transparent:true,opacity:.18,
      depthWrite:false,side:T.DoubleSide,
    });
    const [w,h,z,center,angle,taper,tangent,datum]=assemblies[id];
    const depth=Math.sin(angle)*h*.5;
    // The finite clear aperture and the reflected rays occupy the same
    // trapezoidal mesh. Its bottom lip is narrower than the upper edge.
    const outline=[[-taper,-1],[taper,-1],[1,.824],[.977,.94],[.896,1],
                  [-.896,1],[-.977,.94],[-1,.824]];
    const vertices:number[]=[],uv:number[]=[],triangles:number[]=[];
    for(const [i,[a,b]] of outline.entries()){
      vertices.push(.5*w*a,.5*h*b,0);uv.push(.5+.5*a,.5+.5*b);
      if(i>1) triangles.push(0,i-1,i);
    }
    const mount=new T.Mesh(surface(vertices,uv,triangles),glass);
    mount.position.set(0,center,z);
    mount.rotation.x=angle;
    mount.userData.optics=[tangent,tangent*.75,datum,.108,.073];
    mount.name="collimating combiner";
    glass.name="combiner";
    frame.add(mount);
    const edge=new T.MeshBasicMaterial({color:mig?"#588f70":"#a59479",transparent:true,opacity:.49,depthWrite:false});
    const top=center+Math.cos(angle)*h/2;
    for(let j=0;j<outline.length;++j){
      const index=(j+1)%outline.length;
      const v=(k:number):[number,number,number]=>[outline[k][0]*w/2,center+outline[k][1]*h*.5*Math.cos(angle),z+depth*outline[k][1]];
      rod(frame,edge,v(j),v(index),mig?.0021:.00126,.00142,10);
    }
    for(const sign of [-1,1]){
      const x=sign*(w*.5+.005);
      const arm=rod(frame,housing,[sign*(w*.5-.024),-.165,z+.013],[x,top,z+depth],mig?.009:.006,.003,8);
      arm.castShadow=false;
      rod(frame,metal,[x,.022,z-.008],[sign*(w*.5-.02),-.182,z-.135],mig?.008:.006);
      const bolt=rod(frame,metal,[x,.026,z-.025],[x,.026,z-.003],.008);
      bolt.castShadow=false;
      const ix=sign*(w*.5-.027);
      box(frame,housing,[ix,-.146,z-.069],[.034,.044,.174],.005);
      rod(frame,metal,[ix,-.163,z-.083],[x,-.027,z-.032],.014,.012,8);
      rod(frame,metal,[x,-.027,z-.032],[ix,-.14,z+.002],.013,.008,8);
      rod(frame,housing,[x,.038,z-.013],[ix,-.139,z-.121],.009,.014,7);
      rod(frame,metal,[x,-.028,z-.028],[x,-.028,z+.003],.013,.012,12);
      rod(frame,housing,[x,-.028,z+.003],[x,-.028,z+.006],.007,.005,6);
      for(let j=0;j<3;++j) {
        const a=ix+j*.013*sign;
        line(frame,housing,[[a,-.149,z-.067],[a+.032*sign,-.175,z-.073],
             [a+.036*sign,-.179,z-.135],[a+.065*sign,-.196,z-.171]],.0046);
      }
    }
    box(frame,housing,[0,-.164,z-.092],[w-.04,.037,.167],.007);
    box(frame,metal,[0,-.178,z-.093],[.205,.015,.171],.005);
    ring(frame,metal,[0,-.146,z-.09],w*.234,.0045).rotation.x=Math.PI/2;
    const objective=glass.clone(); objective.name="objective";
    rod(frame,objective,[0,-.143,z-.09],[0,-.141,z-.09],w*.224,w*.224,40);
    for(const s of [-1,1]) {
      box(frame,metal,[s*.098,-.172,z-.005],[.034,.028,.013],.002);
      rod(frame,housing,[s*.098,-.172,z+.002],[s*.098,-.172,z+.007],.006,.005,8);
    }
  }
}
