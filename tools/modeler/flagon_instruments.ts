// SPDX-License-Identifier: GPL-3.0-or-later
// Analogue dial faces, engraved legends, the three circular apertures
// and the reflector glass on the Su-15TM. No baked needle or flight data.
import * as T from "three";
import {box,bulb,canvas,color,disc,group,mesh,rect,ring,rod,tau,texture,type V} from "./geometry";
import {gauges,gyros,tube,consoleZ,type Dial} from "./flagon_dials";
import type {FlagonPalette} from "./flagon_finish";

const ground="#20282b",ivory="#e6e5d3";
type Panel=FlagonPalette;
function live(m:T.MeshStandardMaterial,name:string){
  m.userData.dynamic=true;m.name=name;return m;
}
function UV(node:T.Mesh,x:number,y:number,w:number,h:number,sizeX:number,sizeY:number){
  const q=node.geometry.attributes.uv;
  for(let i=0;i<q.count;i++)
    q.setXY(i,(x+q.getX(i)*w)/sizeX,1-(y+(1-q.getY(i))*h)/sizeY);
}
// One high-resolution sheet for the whole cockpit, including the
// lettering on the lights. Each light retains a separate material tag.
export class FlagonLabels{
  private readonly w=3072;
  private readonly h=3072;
  private readonly ctx=canvas(this.w,this.h);
  private readonly slots=new Map<string,number>();
  private readonly pigment=live(new T.MeshStandardMaterial({map:texture(this.ctx,8),
    color:"#ffffff",roughness:.722,metalness:.046,side:T.DoubleSide}),"engraving");
  constructor(){
    const c=this.ctx;
    c.fillStyle=ground;c.fillRect(0,0,this.w,this.h);
    c.textAlign="center";c.textBaseline="middle";
  }
  plate(parent:T.Group,msg:string,at:V,w:number,h:number,ink=ivory,bg=ground){
    const token=msg+"|"+ink+"|"+bg;
    let slot=this.slots.get(token);
    if(slot===undefined){
      slot=this.slots.size;this.slots.set(token,slot);
      if(slot>=240)throw Error("Su-15TM legend sheet overflow");
      const c=this.ctx,x=384*(slot%8),y=1152+64*Math.floor(slot/8);
      c.fillStyle=bg;c.fillRect(x,y,384,64);
      c.fillStyle=ink;c.font="bold 45px Arial, sans-serif";
      const ratio=w/h;
      c.save();c.translate(x+192,y+34);
      c.scale(Math.min(342/Math.max(1,c.measureText(msg).width),5.84/ratio),1);
      c.fillText(msg,0,0);c.restore();
    }
    const item=rect(parent,this.pigment,at,w,h);
    UV(item,(slot%8)*384+4,1152+64*Math.floor(slot/8)+3,376,58,this.w,this.h);
    return item;
  }
  annunciator(parent:T.Group,p:Panel,name:string,text:string,at:V,w:number,h:number,tint=0){
    const [x,y,z]=at;
    box(parent,p.night,[x,y,z-.002],[w+.0035,h+.0035,.007],.0019);
    const color=["#cbb3a1","#d2c9af","#b1ccaf"][tint];
    const bg=["#3c2924","#393320","#203931"][tint];
    const piece=this.plate(parent,text,[x,y,z+.0019],w,h,color,bg);
    piece.material=live(this.pigment.clone(),"flagon lamp "+name);
  }
  dial(parent:T.Group,p:Panel,d:Dial,index:number){
    const c=this.ctx,px=index%8*384,py=Math.floor(index/8)*384;
    const unit=group(parent,"dial "+d.key,[d.x,d.y,.004]);
    const r=d.radius,clock=d.key==="clock";
    const a0=-d.sweep*Math.PI/360,arc=-2*a0;
    const red=d.key.startsWith("rpm")?100:d.key==="g"?6.5:d.key==="mach"?21.6:Infinity;
    c.save();c.translate(px+192,py+192);
    const face=c.createRadialGradient(-39,-76,19,0,0,194);
    face.addColorStop(0,"#202828");face.addColorStop(1,"#0d1215");
    c.fillStyle=face;c.fillRect(-192,-192,384,384);
    if(!clock){
      c.font="bold 22px Arial, sans-serif";c.fillStyle=ivory;
      c.fillText(d.label,0,68,178);
      c.fillStyle="#b4c4b5";c.font="bold 19px Arial, sans-serif";c.fillText(d.units,0,92,128);
    }else{
      c.fillStyle=ivory;c.font="bold 24px Arial";c.fillText(d.label,0,-68,112);
    }
    if(Number.isFinite(red)){
      const a=a0+arc*(red-d.lo)/(d.hi-d.lo);
      c.strokeStyle="#c9462a";c.lineWidth=7;c.beginPath();c.arc(0,0,180,a-Math.PI/2,a0+arc-Math.PI/2);c.stroke();
    }
    const steps=d.sectors*(d.cycles?5:d.sectors>=10?5:10);
    const step=d.cycles?5:d.sectors>=10?5:10;
    for(let j=0;j<=(d.cycles?steps-1:steps);j++){
      const t=a0+arc*j/steps,number=d.lo+(d.hi-d.lo)*j/steps;
      const major=j%step===0;
      c.save();c.rotate(t);
      c.fillStyle=number>=red?"#f97845":"#e3e9d5";
      c.fillRect(major?-2.56:-1.38,-177,major?5.12:2.76,major?26:j%5?10:16);
      c.restore();
      if(major){
        const value=d.cycles?(Math.round(number)+d.sectors/2)%d.sectors:Math.round(number);
        c.fillStyle=number>=red?"#f4814d":"#f6f1de";
        c.font="bold "+(d.sectors>=10?24:29)+"px Arial";
        c.fillText(String(clock&&!value?12:value),Math.sin(t)*128,-Math.cos(t)*128,51);
      }
    }
    if(d.dual){
      c.fillStyle="#f0bd67";c.font="bold 16px Arial, sans-serif";
      c.fillText(d.key==="egtPair"?"П":d.key.startsWith("rpm")?"НД":clock?"Ч":"II",0,41,88);
    }
    c.restore();
    box(unit,p.night,[0,0,-.005],[r*2.22,r*2.22,.017],.006);
    rod(unit,p.dark,[0,0,.003],[0,0,.013],r*1.112,r*1.041,40);
    ring(unit,p.steel,[0,0,.012],r*1.06,.0017,36);
    ring(unit,p.night,[0,0,.0148],r*1.008,.0021,44);
    const plate=disc(unit,this.pigment,[0,0,.0141],r,48);
    UV(plate,px+2,py+2,380,380,this.w,this.h);
    const pane=p.lens.clone();pane.opacity=.037;
    disc(unit,pane,[0,0,.019],r*.997,48);
    rod(unit,p.nickel,[0,0,.015],[0,0,.018],r*.104,r*.092,20);
    disc(unit,p.night,[0,0,.0182],r*.051,16);
    for(const s of [-1,1])for(const k of [-1,1])fastener(unit,p,[s*r*.966,k*r*.966,.0044],.0026);
    unit.userData.pointers=[{key:d.key,x:0,y:0,z:.0161,r,lo:d.lo,hi:d.hi,
      sweep:d.sweep,mech:d.mechanical,cyclic:d.cycles,dual:d.dual}];
  }
}
export function fastener(parent:T.Group,p:Panel,at:V,r=.0032){
  const [x,y,z]=at;
  rod(parent,p.steel,[x,y,z-.0007],[x,y,z+.0012],r,r*.927,10);
  box(parent,p.night,[x,y,z+.0013],[r*1.36,r*.243,.00025]).rotation.z=14.76*x+43.41*y;
}
export function adjuster(parent:T.Group,p:Panel,q:V,r:number,depth=.015,tone=0){
  const [x,y,z]=q,m=[p.night,p.cream,p.lever,p.jade][tone];
  rod(parent,p.steel,q,[x,y,z+.003],r*1.152,r*1.12,20);
  rod(parent,m,[x,y,z+.003],[x,y,z+depth],r,r*.961,21);
  for(let j=0;j<11;j++){
    const a=tau*j/11;
    const rib=box(parent,m,[x+r*.973*Math.sin(a),y+r*.973*Math.cos(a),z+depth*.55],[r*.117,r*.128,depth*.793]);
    rib.rotation.z=-a;
  }
  const index=box(parent,tone===1?p.dark:p.cream,[x,y+r*.536,z+depth+.0004],[.0013,r*.61,.00074]);
  index.rotation.z=.115;
}
function gyro(parent:T.Group,p:Panel,key:string,x:number,y:number,r:number){
  const dial=group(parent,"round "+key,[x,y,.003]);
  box(dial,p.dark,[0,0,-.005],[r*2.26,r*2.26,.018],.006);
  rod(dial,p.night,[0,0,0],[0,0,.011],r*1.133,r*1.064,52);
  ring(dial,p.steel,[0,0,.011],r*1.082,.0023,36);
  ring(dial,p.night,[0,0,.014],r*1.029,.0027,42);
  const screen=live(color("#202823",.218,.155),key);
  disc(dial,screen,[0,0,.0142],r,64);
  const glass=p.lens.clone();glass.opacity=.045;
  disc(dial,glass,[0,0,.0172],r,54);
  for(const a of [-1,1])for(const b of [-1,1])
    fastener(dial,p,[a*.996*r,b*.996*r,.005]);
  adjuster(dial,p,[r*.945,-r*.918,.012],.0064,.011);
}
function viewer(parent:T.Group,p:Panel,chart:FlagonLabels){
  const viewer=group(parent,"round scope",[tube.x,tube.y,.0]);
  const r=tube.r;
  box(viewer,p.face,[0,.002,-.044],[.179,.175,.104],.01);
  box(viewer,p.night,[0,0,.015],[.159,.168,.015],.006);
  for(const a of [-1,1])for(const b of [-1,1])fastener(viewer,p,[a*.073,b*.075,.022]);
  rod(viewer,p.blue,[0,0,-.096],[0,0,.072],.083,.077,52,true);
  const screen=live(color("#132117",.239,.118),"primary");
  disc(viewer,screen,[0,0,.047],r,72);
  const clear=p.lens.clone();clear.opacity=.065;
  disc(viewer,clear,[0,0,.05],r,64);
  for(const [i,t] of [.026,.039,.061,.095,.123,.163,.182].entries()){
    const q=.082-t*.077;
    ring(viewer,i<3?p.alloy:p.rubber,[0,0,t],q,.0038,46);
  }
  // The soft eyepiece has a shorter lower lip to leave the centre dials
  // visible when the pilot moves down and toward the panel.
  const boot=new T.CylinderGeometry(.077,.067,.124,60,10,true);
  boot.rotateX(-Math.PI/2);
  const pos=boot.attributes.position;
  for(let i=0;i<pos.count;i++){
    const x=pos.getX(i),y=pos.getY(i),z=pos.getZ(i);
    const fraction=(z+.062)/.124;
    const fold=1.003+.017*Math.sin(fraction*11*Math.PI);
    pos.setXYZ(i,x*fold,y*fold,z-.031*fraction*Math.max(0.,-y/.067));
  }
  boot.computeVertexNormals();
  mesh(viewer,boot,p.rubber,[0,0,.126]);
  for(const side of [-1,1]){
    adjuster(viewer,p,[side*.09,-.054,.016],.011,.021);
    chart.plate(viewer,side<0?"ЯРК":"ФОК",[side*.093,-.078,.013],.038,.013);
  }
  box(viewer,p.dark,[0,.078,.035],[.098,.013,.021],.004);
}

function combiner(parent:T.Group,p:Panel,chart:FlagonLabels){
  const sight=group(parent,"reflector glass");
  const frame=group(sight,"visor bracket",[0,.075,-.643]);
  rod(frame,p.steel,[0,0,-.037],[0,.036,.047],.012,.013,20);
  box(frame,p.face,[0,.009,.018],[.087,.043,.103],.006);
  box(frame,p.night,[0,.006,.073],[.079,.035,.018],.004);
  adjuster(frame,p,[0,.009,.082],.011,.012);
  for(const s of [-1,1]){
    rod(sight,p.steel,[s*.066,.057,-.588],[s*.042,.083,-.621],.004,.006,11);
    rod(sight,p.dark,[s*.071,.042,-.602],[s*.071,-.052,-.582],.0034,.0044,10);
    rod(sight,p.nickel,[s*.069,.037,-.607],[s*.069,.037,-.576],.006,.006,12);
    bulb(sight,p.night,[s*.066,-.051,-.582],[.008,.005,.007],10);
  }
  chart.plate(frame,"К-10Т",[-.019,-.006,.084],.025,.009);
  const m=live(p.lens.clone(),"combiner");m.opacity=.115;m.color.set("#bdcdb4");
  const pane=rect(sight,m,[0,-.004,-.591],.141,.101);
  pane.rotation.x=-.207;
  pane.userData.optics=[.116,.086,-.006,.086,.057];
  const projector=group(sight,"reflector drum",[-.041,-.097,-.623]);
  rod(projector,p.dark,[0,-.073,0],[0,0,0],.033,.03,27);
  ring(projector,p.brass,[0,0,0],.029,.0028,32).rotation.x=Math.PI/2;
  disc(projector,p.lens,[0,.001,0],.028,32).rotation.x=-Math.PI/2;
}
export function flightPanel(root:T.Group,p:Panel,chart:FlagonLabels){
  const main=group(root,"instrument panel",[0,0,consoleZ]);
  box(main,p.night,[0,-.369,-.046],[.543,.318,.091],.018);
  box(main,p.dark,[0,-.366,-.009],[.519,.297,.017],.007);
  box(main,p.night,[-.072,-.541,-.018],[.217,.165,.041],.018);
  for(const s of [-1,1]){
    box(main,p.face,[s*.339,-.401,-.032],[.168,.237,.063],.016);
    box(main,p.night,[s*.337,-.421,.001],[.162,.193,.007],.003);
    for(let j=0;j<3;j++)fastener(main,p,[s*.255,-.236-.121*j,.006]);
    rod(main,p.steel,[s*.416,-.511,-.014],[s*.409,-.341,-.069],.009,.009,13);
  }
  box(main,p.night,[-.117,-.157,-.024],[.202,.109,.047],.011);
  box(main,p.night,[.188,-.162,-.017],[.085,.111,.043],.009);
  for(const [j,d] of gauges.entries())chart.dial(main,p,d,j);
  for(const g of gyros)gyro(main,p,g.key,g.x,g.y,g.r);
  viewer(main,p,chart);
  combiner(root,p,chart);
  chart.plate(main,"ПРИБОРЫ",[-.154,-.116,.004],.081,.012);
  for(let k=0;k<4;k++){
    const x=-.191+k*.043;
    adjuster(main,p,[x,-.155,.008],k===0?.013:.009,.018,k===1?1:0);
    chart.plate(main,["СВЕТ","КРЕН","ТАНГ","АРР"][k],[x,-.188,.004],.033,.011);
  }
  chart.plate(main,"Р-П",[-.085,-.497,.005],.041,.014);
  // A pale stripe is visible down the lower centre of the real panel.
  box(main,p.white,[.043,-.561,.005],[.009,.092,.001]);
  for(const [i,name] of ["pitch trim","roll trim","yaw trim"].entries()){
    const y=-.562,x=.094+i*.046;
    box(main,p.wall,[x,y,-.014],[.038,.104,.028],.005);
    box(main,p.night,[x,y,.001],[.019,.093,.003]);
    for(let t=-4;t<=4;t++)box(main,p.cream,[x-.011,y+.01*t,.003],[.006,.0008,.0011]);
    box(group(main,name,[x,y,.006]),p.brasspaint,[0,0,0],[.016,.004,.003]);
    chart.plate(main,["ТАНГ","КРЕН","КУРС"][i],[x,y+.058,.004],.036,.012);
  }
  return main;
}
