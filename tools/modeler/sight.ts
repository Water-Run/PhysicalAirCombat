// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {box,canvas,clamp,color,deg,group,line,rect,ring,rod,texture} from "./geometry";
import {arc,pen,text} from "./instruments";
import {modes,wrapAngle,type Instruments} from "./state";

const green="#7bff85",gold="#ffb03c";

export class Sight {
  private readonly face=canvas(768,576);
  private readonly map=texture(this.face);
  private readonly screen:T.Mesh;
  private readonly width:number;
  private readonly focal:number;
  private last=-1;

  constructor(parent:T.Object3D,private readonly mig:boolean) {
    const frame=group(parent,"collimator");
    const housing=color("#1d2022",.6,.47),metal=color("#42484a",.39,.64);
    const glass=new T.MeshStandardMaterial({
      color:mig?"#507356":"#2e6579",roughness:.21,metalness:.42,transparent:true,opacity:.18,
      depthWrite:false,side:T.DoubleSide,
    });
    this.width=mig?.317:.305;
    const w=this.width, h=w*.75;
    const z=mig?-.63:-.602;
    const center=-.021;
    this.focal=768*Math.abs(z)/w;
    const mount=rect(frame,glass,[0,center,z],w+.011,h+.013);
    mount.rotation.x=-.228;
    const edge=new T.MeshBasicMaterial({color:mig?"#588f70":"#a59479",transparent:true,opacity:.49,depthWrite:false});
    const top=center+h/2+.006;
    rod(frame,edge,[-w/2,top,z-.029],[w/2,top,z-.029],.0015);
    for(const sign of [-1,1]){
      const x=sign*(w*.5+.005);
      const arm=rod(frame,housing,[sign*(w*.5-.024),-.165,z+.013],[x,top,z-.029],mig?.009:.006,.003,8);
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
    rod(frame,glass,[0,-.143,z-.09],[0,-.141,z-.09],w*.224,w*.224,40);
    for(const s of [-1,1]) {
      box(frame,metal,[s*.098,-.172,z-.005],[.034,.028,.013],.002);
      rod(frame,housing,[s*.098,-.172,z+.002],[s*.098,-.172,z+.007],.006,.005,8);
    }
    this.map.generateMipmaps=false;
    this.map.minFilter=T.LinearFilter;
    const overlay=new T.MeshBasicMaterial({map:this.map,transparent:true,depthWrite:false,toneMapped:false,
      side:T.FrontSide});
    this.screen=rect(frame,overlay,[0,center,z+.003],w,h);
    this.screen.renderOrder=15;
    this.screen.name="collimated image";
    this.screen.userData.live=true;
  }

  update(s:Instruments) {
    this.screen.visible=s.powered;
    if(!s.powered || (this.last>=0 && s.time>=this.last && s.time-this.last<.025))return;
    this.last=s.time;
    const c=this.face;
    const ink=this.mig?green:gold;
    const f=this.focal;
    c.clearRect(0,0,768,576);
    c.save();
    c.lineJoin="round";c.lineCap="round";
    c.shadowColor=this.mig?"#044321":"#512000";
    c.shadowBlur=5;
    c.translate(384,237);
    const line=(...v:number[])=>pen(c,ink,4,...v);
    const sym=(str:string,x:number,y:number,sz=31)=>text(c,str,x,y,sz,ink);
    const x=clamp(f*Math.tan(s.beta*deg),-215,215);
    const y=clamp(f*Math.tan(s.alpha*deg),-85,243);
    {
      sym(String(Math.round(s.cas*(this.mig?3.6:1.94384))), -289,-118,41);
      sym(String(Math.round(s.altitude*(this.mig?1:3.28084))),266,-118,40);
      line(-338,-96,-237,-96);line(198,-96,338,-96);
      for(let label=Math.floor(s.heading/5)*5-10;label<s.heading+10;label+=5){
        const k=(label-s.heading)*17;
        if(Math.abs(k)>172)continue;
        line(k,-160,k,-146);
        if(label%10===0) sym(String(((label+360)%360)/10).padStart(2,"0"),k,-187,30);
      }
      line(-10,-131,0,-143,10,-131);
      c.save();
      c.beginPath();c.rect(-248,-88,496,304);c.clip();
      c.rotate(-s.roll*deg);
      for(let a=-90;a<=90;a+=5) {
        if(Math.abs(a-s.pitch)>10)continue;
        const yy=f*Math.tan((s.pitch-a)*deg);
        const span=a===0?240:148;
        if(a<0)c.setLineDash([19,13]);
        for(const sign of [-1,1]){
          line(sign*86,yy,sign*span,yy);
          if(a && a%10===0) sym(String(Math.abs(a)),sign*184,yy,23);
        }
        c.setLineDash([]);
      }
      c.restore();
      line(-83,0,-37,0,-18,17,0,0,18,17,37,0,83,0);
      arc(c,x,y,19,ink,4);
      line(x-49,y,x-19,y);line(x+19,y,x+49,y);line(x,y-18,x,y-32);
      sym("M "+s.mach.toFixed(2),-277,149,29);
      sym(s.nz.toFixed(1)+" G",-277,199,29);
      sym(modes[s.mode-1][1],-268,274,38);
      sym(Math.max(0,s.range/1000).toFixed(1),255,269,36);
      if(s.mode===1 && s.range>0) {
        const dx=clamp(wrapAngle(s.bearing-s.heading)*23,-211,211);
        line(dx-15,224,dx,207,dx+15,224,dx,241,dx-15,224);
      }
      if(s.mode===3) for(const k of [-1,1]) line(k*38,-136,k*38,-25);
      if(s.mode===4 || s.mode===5) arc(c,0,0,s.mode===4?133:78,ink,4);
      if(s.mode===6) arc(c,0,0,60,ink,3);
      if(s.mode===7) {line(x,y+21,x,242);arc(c,x,256,15,ink,4);}
      if(s.controls.gear>.05)sym(this.mig?"ШАССИ":"GEAR",0,282,27);
      if(s.stalls||s.overload)sym(s.stalls?"α !":"G !",0,-73,36);
    }
    const target=s.tracks.find(t=>t.selected);
    if(target && s.mode>1 && s.mode<7 && s.radar) {
      const xx=clamp(f*Math.tan(clamp(wrapAngle(target.bearing-s.heading),-80,80)*deg),-260,260);
      const yy=clamp(f*Math.tan((s.pitch-target.elevation)*deg),-107,208);
      if(target.locked) arc(c,xx,yy,39,ink,5);
      else line(xx-28,yy-28,xx+28,yy-28,xx+28,yy+28,xx-28,yy+28,xx-28,yy-28);
    }
    c.restore();
    this.map.needsUpdate=true;
  }
}
