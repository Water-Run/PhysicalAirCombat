// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {box,canvas,clamp,color,deg,disc,lerp,rect,ring,rod,tau,texture,unlit,type Paint,type V} from "./geometry";
import {modes,wrapAngle,type Instruments} from "./state";

type Context=CanvasRenderingContext2D;
type Readout=(s:Instruments)=>number;

interface Dial {
  name:string;
  unit:string;
  min:number;
  max:number;
  divisions:number;
  read:Readout;
  labels?:string[];
  yellow?:number;
  red?:number;
  step?:number;
  sweep?:number;
  mechanical?:boolean;
  cyclic?:boolean;
  secondary?:Readout;
}
interface Needle {x:number;y:number;z:number;r:number;dial:Dial;}
const warm="#e6e3c7";
const digital="#a6ff9f";

export function pen(c:Context,ink:string,weight:number,...points:number[]) {
  c.beginPath();
  c.moveTo(points[0],points[1]);
  for(let i=2;i<points.length;i+=2)c.lineTo(points[i],points[i+1]);
  c.lineWidth=weight;c.strokeStyle=ink;c.stroke();
}
export function arc(c:Context,x:number,y:number,r:number,ink:string,weight:number,a=0,b=tau) {
  c.beginPath();c.arc(x,y,r,a,b);c.strokeStyle=ink;c.lineWidth=weight;c.stroke();
}
export function text(c:Context,str:string,x:number,y:number,size:number,ink=warm,align:CanvasTextAlign="center") {
  c.fillStyle=ink;c.font="bold "+size+"px 'Segoe UI',Arial,sans-serif";
  c.textAlign=align;c.textBaseline="middle";c.fillText(str,x,y);
}
function circle(c:Context,x:number,y:number,r:number,ink:string) {
  c.fillStyle=ink; c.beginPath(); c.arc(x,y,r,0,tau); c.fill();
}

function engravedFace(c:Context,d:Dial) {
  c.fillStyle="#0e1111"; c.fillRect(0,0,256,256);
  c.save(); c.translate(128,128);
  const radial=c.createRadialGradient(0,5,10,0,0,120);
  radial.addColorStop(0,"#1d2223");radial.addColorStop(.76,"#111517");radial.addColorStop(1,"#070709");
  c.fillStyle=radial;c.fillRect(-128,-128,256,256);
  const sweep=deg*(d.sweep??298);
  const start=-sweep*.5;
  const graduation=(v:number)=>start+sweep*(v-d.min)/(d.max-d.min)-Math.PI/2;
  if(d.yellow!==undefined) arc(c,0,0,114,"#edc95a",7,graduation(d.yellow),graduation(d.red??d.max));
  if(d.red!==undefined) arc(c,0,0,114,"#f05c39",9,graduation(d.red),graduation(d.max));
  for(let i=0;i<=d.divisions*5;++i) {
    if (i===d.divisions*5 && d.cyclic) continue;
    const theta=start+sweep*i/(d.divisions*5);
    const a=Math.sin(theta),b=-Math.cos(theta), major=i%5===0;
    const u=major?93:105;
    pen(c,warm,major?4:1.65,a*u,b*u,a*116,b*116);
    if(major){
      const value=lerp(d.min,d.max,i/(d.divisions*5));
      const label=d.labels?.[i/5]??String(Math.round(value*(d.step??1)));
      text(c,label,a*78,b*78,label.length>2?15:19);
    }
  }
  text(c,d.name,0,-34,14);
  text(c,d.unit,0,36,12,"#b8beb3");
  if (!d.cyclic) {
    pen(c,"#485354",1,-13,93,13,93);
    text(c,"AC",0,105,9,"#788181");
  }
  const glare=c.createLinearGradient(-75,-125,59,102);
  glare.addColorStop(0,"#e2f4ff32");glare.addColorStop(.36,"#e2f4ff04");
  glare.addColorStop(.84,"#82969704");glare.addColorStop(1,"#d2fdff17");
  c.fillStyle=glare;c.fillRect(-128,-128,256,256); c.restore();
}

function instrumentSet(mig:boolean,chinese=false) {
  const metric=mig||chinese;
  const d:Record<string,Dial> = {};
  const put=(key:string,name:string,unit:string,min:number,max:number,divisions:number,read:Readout,opts:Partial<Dial>={})=>{
    d[key]={name,unit,min,max,divisions,read,...opts};
  };
  put("ias",mig?"СКОРОСТЬ":chinese?"表速":"AIRSPEED",metric?"KM/H ×100":"KNOTS ×100",0,metric?16:8,8,
    f=>f.cas*(metric?.036:.0194384),{mechanical:true,yellow:metric?12:6.4,red:metric?14:7.3});
  put("alt",mig?"ВЫСОТА":chinese?"高度":"ALT",metric?"M ×100":"FT ×100",0,10,10,
    f=>f.altitude*(metric?.01:.0328084)+5,{sweep:360,cyclic:true,mechanical:true,
      labels:["5","6","7","8","9","0","1","2","3","4"],
      secondary:f=>f.altitude*(metric?.001:.00328084)+5});
  put("vsi",mig?"ВАР":chinese?"升降":"VERT",metric?"M/S":"FPM ×1000",-10,10,10,f=>f.climb*(metric?.1:.19685),
    {sweep:284,mechanical:true});
  put("aoa",mig?"УГОЛ":chinese?"迎角":"AOA","α °",-10,40,10,f=>f.alpha,{yellow:metric?22:15,red:metric?26:19});
  put("g",mig?"ПЕРЕГР":chinese?"过载":"ACCEL","G",-4,10,7,f=>f.nz,{red:metric?9:7.3,mechanical:true});
  put("fuel",mig?"ТОПЛ":chinese?"油量":"FUEL",metric?"KG ×100":"LB ×100",0,metric?36:45,9,f=>f.fuel*(metric?.01:.022046));
  put("flaps",mig?"ЗАКР":chinese?"襟翼":"FLAPS","DEG",0,mig?25:40,5,f=>f.controls.flap*(mig?25:40));
  put("volts",mig?"СЕТЬ":chinese?"电压":"DC","V",0,32,8,f=>f.volts,{red:30});
  put("radalt",mig?"РВ":chinese?"无高":"R ALT",metric?"M":"FT",0,10,10,f=>f.agl*(metric?.01:.00328084));
  put("mach",mig?"ЧИСЛО М":chinese?"马赫":"MACH","×10",0,25,5,f=>f.mach*10,{yellow:19,red:23});
  put("clock",mig?"ЧАСЫ":chinese?"时钟":"CLOCK","MIN",0,60,12,f=>30+f.time/60,
    {sweep:360,cyclic:true,mechanical:true,labels:["30","35","40","45","50","55","60","5","10","15","20","25"],
      secondary:f=>30+f.time});
  for (const i of [0,1]) {
    const label=mig?(i===0?" Л":" П"):chinese?(i===0?" 左":" 右"):(i===0?" L":" R");
    put("rpm"+i,(mig?"ОБ":chinese?"转速":"RPM")+label,"%",0,110,11,f=>f.engines[i].n2,{yellow:99,red:104});
    put("egt"+i,(mig?"ТГ":chinese?"排温":"EGT")+label,"°C ×100",0,10,10,f=>f.engines[i].egt*.01,{yellow:7.5,red:8.8});
    put("oil"+i,(mig?"МАС":chinese?"滑油":"OIL")+label,"PSI",0,80,8,f=>f.engines[i].oil,{red:72});
    put("hyd"+i,(mig?"ГИДР":chinese?"液压":"HYD")+label,metric?"KG/CM²":"PSI ×100",0,metric?240:36,6,
      f=>f.pressure[i]*(metric?210:30),{red:metric?225:34});
    put("flow"+i,(mig?"РАСХ":chinese?"耗油":"FLOW")+label,metric?"T/H":"LB/H ×1K",0,10,10,
      f=>f.engines[i].flow*(metric?.001:.0022046));
  }
  return d;
}

function attitude(c:Context,s:Instruments) {
  c.save();c.translate(128,128);
  c.fillStyle="#101414";c.fillRect(-128,-128,256,256);
  c.save();
  c.beginPath();c.arc(0,0,101,0,tau);c.clip();
  c.rotate(-s.roll*deg);
  c.translate(0,clamp(s.pitch,-84,84)*3.17);
  const sky=c.createLinearGradient(0,-90,0,0);
  sky.addColorStop(0,"#305c80");sky.addColorStop(1,"#769bb7");
  c.fillStyle=sky;c.fillRect(-200,-500,400,500);
  const earth=c.createLinearGradient(0,0,0,94);
  earth.addColorStop(0,"#936744");earth.addColorStop(1,"#543c29");
  c.fillStyle=earth;c.fillRect(-200,0,400,500);
  pen(c,"#f6f6db",3,-111,0,111,0);
  for(let k=-90;k<=90;k+=5) {
    if(!k)continue;
    const y=-k*3.17,w=k%10===0?33:18;
    pen(c,"#faf8db",1.9,-w,y,w,y);
    if(k%10===0)text(c,String(Math.abs(k)),48,y,12);
  }
  const shading=c.createRadialGradient(0,-s.pitch*3.17,57,0,-s.pitch*3.17,110);
  shading.addColorStop(0,"#00000000");shading.addColorStop(1,"#00000095");
  c.fillStyle=shading;c.fillRect(-170,-470,340,940);
  c.restore();
  for (const sign of [-1,1]) {
    pen(c,"#202222",15,sign*92,0,sign*38,0,sign*38,17);
    pen(c,"#ffc548",7,sign*92,0,sign*38,0,sign*38,17);
    for(const angle of [0,10,20,30,45,60,90]) {
      const q=sign*angle*deg;
      pen(c,warm,3,103*Math.sin(q),-103*Math.cos(q),118*Math.sin(q),-118*Math.cos(q));
    }
  }
  circle(c,0,0,5,"#ffc548");
  c.save(); c.rotate(-s.roll*deg); pen(c,"#fc973a",6,-6,-90,0,-99,6,-90); c.restore();
  pen(c,"#1e2824",22,-49,82,0,90,49,82);
  pen(c,"#dbded6",13,-49,82,0,90,49,82);
  circle(c,clamp(s.beta*4,-42,42),88,7,"#1c231f");
  c.restore();
}

function compass(c:Context,s:Instruments) {
  c.save(); c.translate(128,128);
  c.fillStyle="#0b1012";c.fillRect(-128,-128,256,256);
  c.save();c.rotate(-s.heading*deg);
  for(let n=0;n<72;++n) {
    const major = n%6===0;
    pen(c,warm,major?3.5:1.6,0,-117,0,major?-101:-108);
    if(major)text(c,["N","3","6","E","12","15","S","21","24","W","30","33"][n/6],0,-82,20);
    c.rotate(5*deg);
  }
  c.rotate(s.bearing*deg);
  pen(c,"#ffca63",4,0,-100,0,-57);
  pen(c,"#ffca63",4,-9,-82,0,-99,9,-82);
  pen(c,"#ffca63",4,0,50,0,106);
  arc(c,0,0,56,"#b7bbae75",2);
  c.restore();
  pen(c,"#fff9da",5,0,-43,0,35);pen(c,"#fff9da",5,-33,-13,33,-13);
  pen(c,"#fff9da",4,-12,29,12,29);pen(c,"#ff9e32",5,-7,-122,0,-106,7,-122);
  c.restore();
}

function radar(c:Context,s:Instruments,mig:boolean) {
  const ink=mig?"#89e08a":"#7ce4cd";
  c.fillStyle="#0a1414";c.fillRect(0,0,256,256);
  if(!s.powered || !s.radar) return;
  c.save();
  const grad=c.createRadialGradient(128,137,12,128,128,178);
  grad.addColorStop(0,"#163d30");grad.addColorStop(1,"#081411");
  c.fillStyle=grad;c.fillRect(0,0,256,256);
  for(let i=0;i<5;++i) {
    const y=34+i*46;
    pen(c,ink+"7d",1,17,y,239,y);
    pen(c,ink+"5a",1,20+54*i,34,20+54*i,218);
    text(c,String((4-i)*10),9,y,9,ink);
  }
  for (let k=0;k<21;k++) pen(c,ink,1,20+10.8*k,218,20+10.8*k,k%5===0?228:222);
  const sweep=128+s.scanAngle*1.8;
  const trail=c.createLinearGradient(sweep-19,0,sweep,0);
  trail.addColorStop(0,ink+"00");trail.addColorStop(1,ink+"60");
  c.fillStyle=trail;c.fillRect(sweep-19,34,19,184);
  pen(c,ink,1.5,sweep,34,sweep,217);
  c.shadowBlur=5;c.shadowColor=ink;
  for(const t of s.tracks) {
    const x=128+wrapAngle(t.bearing-s.heading)*1.8, y=218-t.distance*.0046;
    if(x<20 || x>236 || y<34 || y>218)continue;
    if (t.friendly) pen(c,ink,2,x-6,y+5,x,y-4,x+6,y+5);
    else pen(c,digital,4,x-5,y,x+5,y);
    if(t.selected) {
      c.lineWidth=t.locked?3:1.6;c.strokeStyle=ink;c.strokeRect(x-11,y-11,22,22);
    }
  }
  text(c,modes[s.mode-1]?.[1]??"NAV",22,16,15,ink,"left");
  text(c,"40 KM",234,16,14,ink,"right");
  text(c,"−60       0       +60",128,239,13,ink);
  c.shadowBlur=0;
  c.fillStyle="#020e0d45";
  for(let i=0;i<256;i+=3)c.fillRect(0,i,256,1);
  c.restore();
}

function navigation(c:Context,s:Instruments) {
  c.fillStyle="#081815"; c.fillRect(0,0,256,256);
  if(!s.powered)return;
  const ink="#87ff9b";
  c.save();
  c.translate(128,135);
  c.shadowBlur=3;c.shadowColor=ink;
  arc(c,0,0,87,ink+"8e",1.6);arc(c,0,0,44,ink+"4c",1);
  c.save();c.rotate(-s.heading*deg);
  for(let i=0;i<36;i++){
    if(i%3===0)text(c,["N","3","6","E","12","15","S","21","24","W","30","33"][i/3],0,-101,12,ink);
    pen(c,ink,1.5,0,-88,0,i%3===0?-79:-84);
    c.rotate(10*deg);
  }
  c.rotate(s.bearing*deg);
  pen(c,ink,1.5,-6,-80,0,-88,6,-80);
  c.setLineDash([7,4]);pen(c,ink,1,0,63,0,-80);c.restore();
  pen(c,ink,3,-13,1,0,-5,13,1);pen(c,ink,3,0,-12,0,12);
  c.restore();
  text(c,"NAV",14,17,16,ink,"left");
  text(c,(s.range/1852).toFixed(1)+" NM",242,17,16,ink,"right");
  text(c,"FUEL "+Math.round(s.fuel*2.20462),10,238,14,ink,"left");
  text(c,"N2 "+Math.round(s.engines[0].n2)+"%",244,238,14,ink,"right");
}

// Place a window of the common face atlas on a real recessed dial.
function assignUV(geometry:T.BufferGeometry,index:number,cols:number,rows:number) {
  const uv=geometry.getAttribute("uv");
  for(let v=0;v<uv.count;++v) {
    const x=uv.getX(v),y=uv.getY(v);
    uv.setXY(v,(index%cols+.006+x*.988)/cols,1-(Math.floor(index/cols)+.994-y*.988)/rows);
  }
}

export class Instruments3D {
  private readonly dials:Record<string,Dial>;
  private readonly needles:Needle[]=[];
  private readonly brass:Paint=color("#53524c",.47,.65);
  private readonly bezel:Paint=color("#191e21",.43,.27);
  private readonly dark:Paint=color("#101518",.61,.15);
  private readonly screws:Paint=color("#999c91",.34,.53);
  private readonly painted:T.MeshBasicMaterial;
  private readonly moving:T.MeshBasicMaterial;
  private readonly pages=canvas(512,512);
  private readonly clockwork:T.InstancedMesh;
  private readonly temp=new T.Object3D();
  private readonly lens=new T.MeshBasicMaterial({color:0xb0e1e1,transparent:true,opacity:.038,depthWrite:false});
  private last=-1;

  constructor(private readonly panel:T.Group,private readonly mig:boolean,chinese=false,eagle=false){
    this.dials=instrumentSet(mig,chinese);
    if(eagle){
      this.dials.fuel.max=150;
      this.dials.fuel.divisions=10;
      this.dials.flow0.max=this.dials.flow1.max=44;
      this.dials.flow0.divisions=this.dials.flow1.divisions=11;
    }
    const sheet=canvas(6*256,4*256);
    Object.values(this.dials).forEach((dial,i)=>{
      sheet.save();
      sheet.translate((i%6)*256,Math.floor(i/6)*256);engravedFace(sheet,dial);sheet.restore();
    });
    this.painted=new T.MeshBasicMaterial({map:texture(sheet),toneMapped:false});
    const cells=texture(this.pages);
    cells.generateMipmaps=false;cells.minFilter=T.LinearFilter;
    this.moving=new T.MeshBasicMaterial({map:cells,toneMapped:false});
    this.moving.name="primary";
    this.painted.name="engraving";
    const shape=new T.Shape();
    shape.moveTo(-.028,-.196);shape.lineTo(-.039,.563);shape.lineTo(-.021,.834);
    shape.lineTo(0,.925);shape.lineTo(.021,.834);shape.lineTo(.039,.563);shape.lineTo(.028,-.196);
    shape.closePath();
    this.clockwork=new T.InstancedMesh(new T.ShapeGeometry(shape),unlit("#ffffff"),40);
    this.clockwork.frustumCulled=false;
    this.clockwork.name="mechanical needles";
    panel.add(this.clockwork);
  }

  fastener(pos:V,r=.0036) {
    rod(this.panel,this.screws,[pos[0],pos[1],pos[2]-.0015],pos,r,r,8);
    box(this.panel,this.dark,[pos[0],pos[1],pos[2]+.0004],[r*1.65,r*.352,.0008]).rotation.z=pos[0]*101.2;
  }

  dial(name:string,x:number,y:number,r:number,z=0) {
    const f=this.panel;
    const outer=r*1.196;
    box(f,this.dark,[x,y,z],[2*outer,2*outer,.018],.009);
    rod(f,this.bezel,[x,y,z+.004],[x,y,z+.023],r*1.195,r*1.084,36);
    ring(f,this.brass,[x,y,z+.024],r*1.054,.0023,40);
    ring(f,this.dark,[x,y,z+.026],r*1.018,.0019,40);
    for(const sign of [-1,1]) for(const side of [-1,1])
      this.fastener([x+sign*r*.959,y+side*r*.959,z+.0103],r*.073);
    const index=Object.keys(this.dials).indexOf(name);
    const animated=["adi","hsi"].indexOf(name);
    if (animated<0 && index<0) throw Error("Unknown dial "+name);
    const face=disc(f,animated<0?this.painted:this.moving,[x,y,z+.0236],r,40);
    assignUV(face.geometry,animated<0?index:animated,animated<0?6:2,animated<0?4:2);
    disc(f,this.lens,[x,y,z+.0273],r,28);
    if (index>=0) {
      const d=this.dials[name];
      this.needles.push({x,y,z:z+.0241,r,dial:d});
      const pointers=this.panel.userData.pointers??=[];
      pointers.push({key:name,x,y,z:z+.0241,r,lo:d.min,hi:d.max,
        sweep:d.sweep??298,cyclic:!!d.cyclic,mech:!!d.mechanical,dual:!!d.secondary});
      rod(f,this.dark,[x,y,z+.0247],[x,y,z+.0271],r*.099,r*.081,16);
      disc(f,this.screws,[x,y,z+.0272],r*.036,10);
    }
  }

  scope(x:number,y:number,w:number,z=0,nav=false,round=false){
    const f=this.panel;
    box(f,this.dark,[x,y,z+.006],[w+.044,w+.04,.062],.014);
    box(f,this.bezel,[x,y,z+.037],[w+.018,w+.018,.021],.011);
    if(round)disc(f,this.dark,[x,y,z+.04795],w*.55,52);
    const screen=round?disc(f,this.moving,[x,y,z+.0481],w*.5,64):
      rect(f,this.moving,[x,y,z+.0481],w,w);
    assignUV(screen.geometry,nav?3:2,2,2);
    box(f,this.dark,[x,y+w*.5+.016,z+.05],[w+.033,.008,.043],.003);
    for(const s of [-1,1]){
      box(f,this.dark,[x+s*(w*.5+.012),y,z+.049],[.011,w+.008,.022],.004);
      for(const v of [-1,1])this.fastener([x+s*(w*.5+.016),y+v*(w*.5+.011),z+.039]);
    }
    if(round)disc(f,this.lens,[x,y,z+.049],w*.5,64);
    else rect(f,this.lens,[x,y,z+.049],w,w);
  }

  update(s:Instruments,brightness:number) {
    const c=this.pages;
    if(s.time-this.last>=1/18 || s.time<this.last || s.time===0 || this.last<0){
      this.last=s.time;
      attitude(c,s);
      c.save(); c.translate(256,0); compass(c,s);c.restore();
      c.save(); c.translate(0,256); radar(c,s,this.mig);c.restore();
      if(!this.mig){ c.save(); c.translate(256,256); navigation(c,s);c.restore(); }
      this.moving.map!.needsUpdate=true;
    }
    const light=clamp(brightness,.08,1.);
    this.painted.color.setScalar(light);
    this.moving.color.setScalar(s.powered?Math.max(.8,light):light*.55);
    let count=0;
    for(const {dial,x,y,z,r} of this.needles) {
      const setNeedle=(value:number,minor:boolean)=>{
        const raw=(value-dial.min)/(dial.max-dial.min);
        const t=dial.cyclic?raw-Math.floor(raw):clamp(raw);
        const angle=(.5-t)*(dial.sweep??298)*deg;
        this.temp.position.set(x,y,z+(minor?.00024:0));
        this.temp.rotation.z=angle;
        this.temp.scale.set(r*(minor?1.38:1),r*(minor?.68:1),1);
        this.temp.updateMatrix();
        this.clockwork.setMatrixAt(count,this.temp.matrix);
        this.clockwork.setColorAt(count,new T.Color(minor?"#e9a154":"#fff7dc").multiplyScalar(light));
        ++count;
      };
      setNeedle(dial.mechanical||s.powered?dial.read(s):dial.min,false);
      if(dial.secondary) setNeedle(dial.mechanical||s.powered?dial.secondary(s):dial.min,true);
    }
    this.clockwork.count=count;
    this.clockwork.instanceMatrix.needsUpdate=true;
    if(this.clockwork.instanceColor) this.clockwork.instanceColor.needsUpdate=true;
  }
}
