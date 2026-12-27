// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import { canvas, color, randomSource, texture, unlit } from "./geometry";

export type AircraftId="F-20"|"F-5E"|"MiG-29A";
/** AI 机队外模的涂装参数：色板名、机身与垂尾字样。省略时沿用各机既有写法。 */
/** Airliner marks on the unwrapped fuselage; stations are model z, heights model y. */
export interface LinerMarks {
  /** Fuselage sections as [z, centre y, half height], used to place marks on the skin. */
  profile:[number,number,number][];
  /** Nose and tail z of the fuselage loft (the u limits of its texture). */
  limits:[number,number];
  /** Cheatline as [z0, z1, y0, y1]. */
  band:[number,number,number,number];
  /** Door outlines as [z0, z1, y0, y1]. */
  doors:[number,number,number,number][];
  /** Window rows as [z0, z1, count, y0, y1]; the first and last window sit on z0 and z1. */
  windows:[number,number,number,number,number][];
  /** Title position and size as [z, y, pixels]. */
  title:[number,number,number];
}
export interface FleetMarks {swatch:keyof typeof swatches; body:string; fin:string; sub:string; size?:number; liner?:LinerMarks}
export type ExteriorId=AircraftId|"F-15C"|"F-5A"|"J-7G"|"B737-800"|"A340-313"|"A380-841"|"B737-200"|"J-12"|"F-2A"|"Su-17M4"|"Su-22M4"|"Su-15TM"|"MiG-29M"|"FA-18A";
export type PlayerId=Exclude<AircraftId,"F-5E">|"J-7G"|"F-15C";
type Context = CanvasRenderingContext2D;
type Sheet = "body"|"wing"|"fin"|"tail"|"intake"|"shoulder";
export type Livery="strait"|"tiger"|"aluminum";
const swatches={
  nanchang: ["#c8cbd0","#c6c9cd","#d4d7d8","#dadcdd","#a92924","#27313b"],
  eagle: ["#8595a9","#75889e","#98a9bd","#aebacc","#344e68","#223549"],
  fulcrum: ["#93a5a7","#657a80","#aebdbe","#c7d0cc","#b32420","#273437"],
  shark: ["#8b9296","#888f93","#8d9394","#a7acac","#4b545a","#222b2e"],
  freedom: ["#b6c3c8","#b3bdc1","#c9d0d1","#d2d8d7","#bc3532","#1e3140"],
  chengdu: ["#c4cbd0","#b3bbc2","#cfd6da","#dfe4e7","#c63327","#283847"],
  liner: ["#eff2f5","#dfe6ec","#f7f9fb","#c7d0d8","#1f5b99","#1a2f46"],
  tiger: ["#c7cfd0","#778fa1","#a3b2bc","#dbe0dd","#cb451e","#243242"],
  desert: ["#b0a081","#605844","#79684f","#e2d5bb","#cf3d27","#302f28"],
  aluminum: ["#bac2c5","#9ea5a9","#cad1d2","#e1e4e5","#e57523","#24313d"],
};

function mark(c:Context,x:number,y:number,size:number,ink:string,transparent=false) {
  c.save();
  c.translate(x,y);
  c.scale(size/100,size/100);
  c.fillStyle=ink;
  c.beginPath();
  c.moveTo(-73,-4);c.lineTo(-31,-4);c.lineTo(-31,-15);c.lineTo(31,-15);
  c.lineTo(31,-4);c.lineTo(73,-4);c.lineTo(60,7);c.lineTo(-60,7);c.closePath();c.fill();
  c.beginPath(); c.arc(0,0,36,0,Math.PI*2); c.fill();
  c.lineWidth=4; c.strokeStyle=transparent?"#899394":"#e6e9de";c.stroke();
  c.fillStyle=c.strokeStyle;
  c.beginPath(); c.moveTo(0,-25);c.lineTo(23,16);c.lineTo(0,7);
  c.lineTo(-23,16);c.closePath();c.fill(); c.restore();
}

function starBar(c:Context,x:number,y:number,r:number){
  c.save();c.translate(x,y);
  c.fillStyle="#cc9434";c.fillRect(-1.88*r,-.236*r,3.76*r,.472*r);
  c.fillStyle="#a5221d";c.fillRect(-1.83*r,-.195*r,3.66*r,.39*r);
  for(const [f,ink] of [[1,"#ded7c4"],[.92,"#dcb142"],[.81,"#ac201d"]] as const){
    c.fillStyle=ink;c.beginPath();
    for(let j=0;j<10;j++){
      const a=-Math.PI*.5+j*Math.PI*.2,rad=f*r*(j%2?.412:1.);
      const u=rad*Math.cos(a),v=rad*Math.sin(a);
      if(j)c.lineTo(u,v);else c.moveTo(u,v);
    }
    c.closePath();c.fill();
  }
  c.restore();
}

function wear(c:Context,random:()=>number) {
  const w=c.canvas.width,h=c.canvas.height;
  const image=c.getImageData(0,0,w,h);
  const data=image.data;
  for(let i=0;i<data.length;i+=4) {
    const value=(random()-.5)*11;
    data[i]+=value; data[i+1]+=value; data[i+2]+=value;
  }
  c.putImageData(image,0,0);
}

function scheme(c:Context,colors:string[],random:()=>number,type:Sheet) {
  const w=c.canvas.width,h=c.canvas.height;
  c.fillStyle=colors[0]; c.fillRect(0,0,w,h);
  for(let row=0;row<2;++row) {
    c.fillStyle=colors[row===0 ? 2 : 1];
    for(let i=0;i<7;++i) {
      const x=(random()-.08)*w,y=random()*h,r=h*(.12+.27*random());
      c.beginPath();
      c.moveTo(x+r,y);
      for(let a=1;a<=9;++a) {
        const t=a*Math.PI*2/9;
        const q=r*(.48+random()*.9);
        const dx=Math.cos(t)*q,dy=Math.sin(t)*q;
        c.quadraticCurveTo(x+dx,y+dy,x+dx*.65-dy*.31,y+dy*.65+dx*.31);
      }
      c.closePath(); c.fill();
    }
  }
  if(type==="body" || type==="intake"){
    const grad=c.createLinearGradient(0,0,0,h);
    grad.addColorStop(0, colors[3]);
    grad.addColorStop(.135,colors[3]);
    grad.addColorStop(.205,colors[3]+"00");
    grad.addColorStop(.795,colors[3]+"00");
    grad.addColorStop(.865,colors[3]);
    grad.addColorStop(1,colors[3]);
    c.fillStyle=grad; c.fillRect(0,0,w,h);
  }
}

function seam(c:Context,x1:number,y1:number,x2:number,y2:number,strong=false) {
  const length=Math.hypot(x2-x1,y2-y1);
  c.save(); c.translate(x1,y1);c.rotate(Math.atan2(y2-y1,x2-x1));
  c.fillStyle=strong ? "#1a242a9d" : "#17263044";
  c.fillRect(0,-1,length,strong?2.6:1.25);
  c.fillStyle="#ffffff4a"; c.fillRect(0,1,length,.85);
  c.fillStyle="#0b172679";
  for(let i=5; i<length; i+=9) c.fillRect(i,4,1.2,1.2);
  c.restore();
}
function service(c:Context,x:number,y:number,w:number,h:number) {
  c.strokeStyle="#2431365d"; c.lineWidth=1.2;
  c.beginPath();c.roundRect(x,y,w,h,Math.min(h*.18,8));c.stroke();
  c.fillStyle="#132026ae";
  for(const u of [x+4,x+w-5]) for(const v of [y+4,y+h-5]) c.fillRect(u,v,1.9,1.9);
  c.fillRect(x+w*.32,y+6,w*.36,1.5);
  c.fillStyle="#f2e6d3af";c.fillRect(x+w*.32,y+8,w*.36,1.1);
}
function lettering(c:Context,text:string,x:number,y:number,size:number,ink:string,outline="") {
  c.font="900 "+size+"px Arial, sans-serif";c.textAlign="center";c.textBaseline="middle";
  if (outline) {c.strokeStyle=outline;c.lineWidth=Math.max(1,size*.066);c.strokeText(text,x,y);}
  c.fillStyle=ink;c.fillText(text,x,y);
}
function warning(c:Context,x:number,y:number,s:number) {
  c.save(); c.translate(x,y); c.scale(s,s);
  c.strokeStyle="#a63020";c.lineWidth=2.8;c.fillStyle="#e0ded3a0";
  c.beginPath();c.moveTo(0,20);c.lineTo(-22,-16);c.lineTo(22,-16);c.closePath();c.fill();c.stroke();
  c.fillStyle="#a83922";
  for (let j=0;j<4;++j)c.fillRect(-11+j*2,-11+j*4,22-j*4,2);
  c.restore();
}

// Civil finish. The doors, cabin lights and exits are separate physical
// borders in the loft, so this layer only carries paint and service marks.
function narrowBody(c:Context,type:Sheet,side:number){
  const w=c.canvas.width,h=c.canvas.height;
  const ocean="#113b66",water="#047895",ice="#4dcec8";
  c.fillStyle="#e5e9ec";c.fillRect(0,0,w,h);
  if(type==="body"){
    for(const s of [-1,1]){
      c.save();c.translate(0,h*(s<0?.25:.75));c.scale(1,s);
      if(s===1){c.translate(w,0);c.scale(-1,1);}
      const x=(u:number)=>s===1?w*(1-u):w*u;
      c.lineWidth=1;
      for(let i=0;i<63;i++){
        const at=x(.062+i*.0149);
        c.strokeStyle=i%5?"#253b4c12":"#253b4c28";
        c.beginPath();c.moveTo(at,-385);c.lineTo(at,385);c.stroke();
      }
      // Sweep the lower livery up to meet the fin fillet. Keep it below
      // the window belt and taper both ends around the pressure shell.
      const stripe=(a:number,b:number,tint:string)=>{
        c.fillStyle=tint;c.beginPath();c.moveTo(x(.086),53.);
        c.bezierCurveTo(x(.124),a,x(.326),a,x(.585),a);
        c.bezierCurveTo(x(.74),a,x(.837),a-23,x(.937),-191.+.38*a);
        c.bezierCurveTo(x(.843),b,x(.771),b,x(.586),b);
        c.bezierCurveTo(x(.28),b,x(.143),b,x(.086),53.);
        c.fill();
      };
      stripe(36,85,ocean);stripe(23,34,ice);
      c.save();c.translate(x(.265),-134);c.scale(.94,1.);
      lettering(c,"STRAIT AIR",0,0,56,ocean);c.restore();
      lettering(c,"B-3872",x(.737),-127,24,ocean);
      lettering(c,"737-800",x(.087),12,11,"#354958");
      for(const u of [.1285,.807]){
        lettering(c,"EXIT",x(u),-147,7,"#822e29");
        c.strokeStyle="#9a3e39";c.lineWidth=1.2;
        c.beginPath();c.moveTo(x(u),-140);c.lineTo(x(u),-134);c.stroke();
      }
      if(s===1)for(const [u,v,b] of [[.215,189,105],[.712,165,97]]){
        c.strokeStyle="#354c62b0";c.lineWidth=1.6;
        c.beginPath();c.roundRect(x(u)-b*.5,v-64,b,128,8);c.stroke();
        c.fillStyle="#364554";c.fillRect(x(u)-9,v-19,18,4);
        c.fillStyle="#a9b1b9";c.fillRect(x(u)-7,v-18,14,2);
      }
      c.restore();
    }
  }else if(type==="fin"){
    const gradient=c.createLinearGradient(0,0,w,h);
    gradient.addColorStop(0,water);gradient.addColorStop(1,ocean);
    c.fillStyle=gradient;c.fillRect(0,0,w,h);
    for(const [offset,ink] of [[0,"#eff6f7"],[119,ice]] as const){
      c.fillStyle=ink;c.beginPath();c.moveTo(10,910+offset);
      c.bezierCurveTo(422,904+offset,690,485+offset,986,106+offset);
      c.bezierCurveTo(812,526+offset,541,931+offset,10,958+offset);
      c.fill();
    }
    for(let i=1;i<8;i++)seam(c,0,i*h/8,w,i*h/8);
  }else if(type==="wing" || type==="tail"){
    c.fillStyle="#bbc5cc";c.fillRect(0,0,w,h);
    const top=type==="wing";
    // Chord UVs are shared across the moving and stationary pieces.
    c.fillStyle="#818f99";c.fillRect(0,h*.271,w*.924,h*.533);
    c.fillStyle="#d2d6db";c.fillRect(0,h*.878,w,h*.076);
    c.fillStyle="#727e87";c.fillRect(0,h*.955,w,h*.045);
    for(let k=0;k<6;k++){
      const x=w*(.246+k*.094);
      c.fillStyle="#414951";c.fillRect(x,h*.267,w*.091,h*.231);
      c.fillStyle="#a0aab2";c.fillRect(x+2,h*.269,w*.091-4,h*.226);
      c.fillStyle="#718594";c.fillRect(x+7,h*.279,w*.081,h*.021);
    }
    c.strokeStyle="#4454626b";c.lineWidth=1.6;
    for(let k=1;k<28;k++)seam(c,w*k/28,0,w*k/28,h,k%4===0);
    for(const a of [.13,.36,.65,.79,.90])seam(c,0,h*a,w,h*a);
    if(top){
      c.save();c.translate(.655*w,.633*h);c.scale(side,1.85);
      lettering(c,"B-3872",0,0,34,"#374350");c.restore();
    }
  }
  return new T.MeshStandardMaterial({map:texture(c),roughness:.392,metalness:.184,side:T.DoubleSide});
}

function surfacePaint(type:Sheet,palette:string[],id:ExteriorId,side=1,marks?:FleetMarks) {
  const mig=id==="MiG-29A", shark=id==="F-20";
  const main=type==="body", fin=type==="fin";
  const w=main ? 3072 : type==="shoulder"?2048:1024,h=main ? 1536 : 1024;
  const r=randomSource(22371+(mig ? 32:0)+type.length*7317+side);
  const c=canvas(w,h);
  if(id==="B737-800")return narrowBody(c,type,side);
  if(id==="F-15C"){
    c.fillStyle=palette[0];c.fillRect(0,0,w,h);
    for(let i=0;i<9;++i){
      const x=w*r(),y=h*r();
      const gradient=c.createRadialGradient(x,y,.06*h,x,y,h*(.18+.21*r()));
      gradient.addColorStop(0,palette[i%2?1:2]);
      gradient.addColorStop(.78,palette[i%2?1:2]+"cd");
      gradient.addColorStop(1,palette[0]+"00");
      c.fillStyle=gradient;c.fillRect(0,0,w,h);
    }
    if(type==="body"||type==="intake"){
      const shade=c.createLinearGradient(0,0,0,h);
      for(const f of [0,.15,.29,.71,.85,1])shade.addColorStop(f,palette[3]+(f>=.29&&f<=.71?"00":"ff"));
      c.fillStyle=shade;c.fillRect(0,0,w,h);
    }
  }else scheme(c,palette,r,type);
  // UV x points aft on the fuselage; transverse surfaces have span as U.
  const cols=main ? 27 : type==="shoulder"?21:fin ? 7 : 11, rows=main ? 14 : 9;
  for(let i=0;i<cols;++i) {
    const x=Math.round(w*i/cols), dx=Math.round(w*(i+1)/cols)-x;
    seam(c,x,0,x,h);
    for(let j=0;j<rows;++j) {
      const y=Math.round(h*j/rows),dy=Math.round(h*(j+1)/rows)-y;
      c.fillStyle=r()<.5 ? "#16232d05" : "#f9f8e805";
      c.fillRect(x,y,dx,dy);
      if(j%3===0 || r()<.43) seam(c,x,y,x+dx,y);
      if(r()<.32) service(c,x+11,y+11,dx*(.26+r()*.47),dy*(.21+r()*.39));
      if(r()<.27) {
        c.fillStyle="#1d2e3d86";c.fillRect(x+6,y+dy-9,33,2);c.fillRect(x+6,y+dy-14,19,2);
        c.fillRect(x+6,y+dy-19,23,2);
      }
    }
  }
  if (main) {
    for(const s of [-1,1]) {
      c.save();c.translate(0,h*(s<0?.25:.75));c.scale(1,s);
      // The right side is mirrored in longitudinal UV space.
      if(s===1) {c.translate(w,0);c.scale(-1,1);}
      const x=(f:number)=> w*(s===1?1-f:f);
      c.save(); c.translate(x(id==="J-12"?.107:mig?.23:shark?.206:.228),shark?72:0);c.scale(.75,1);
      if(marks?.liner){
        c.restore();
        const L=marks.liner;
        const px=(z:number)=>x((z-L.limits[0])/(L.limits[1]-L.limits[0]));
        const py=(z:number,y:number)=>{
          let j=0;
          while(j<L.profile.length-2&&L.profile[j+1][0]<z)++j;
          const a=L.profile[j],b=L.profile[j+1],u=Math.min(1,Math.max(0,(z-a[0])/(b[0]-a[0])));
          const cy=a[1]+(b[1]-a[1])*u,ry=a[2]+(b[2]-a[2])*u;
          return h*(Math.acos(Math.min(1,Math.max(-1,(y-cy)/ry)))/(2*Math.PI)-.25);
        };
        const [b0,b1,by0,by1]=L.band;
        c.fillStyle=palette[4];c.beginPath();
        for(let i=0;i<=32;++i){const z=b0+(b1-b0)*i/32;if(i)c.lineTo(px(z),py(z,by0));else c.moveTo(px(z),py(z,by0));}
        for(let i=32;i>=0;--i){const z=b0+(b1-b0)*i/32;c.lineTo(px(z),py(z,by1));}
        c.closePath();c.fill();
        c.strokeStyle="#263b4d";c.lineWidth=3.5;
        for(const [z0,z1,y0,y1] of L.doors){
          c.beginPath();c.moveTo(px(z0),py(z0,y0));c.lineTo(px(z1),py(z1,y0));
          c.lineTo(px(z1),py(z1,y1));c.lineTo(px(z0),py(z0,y1));c.closePath();c.stroke();
        }
        for(const [z0,z1,count,y0,y1] of L.windows){
          const zc=(z0+z1)/2,ww=Math.abs(px(z1)-px(z0))/Math.max(1,count-1)*.4;
          const hh=Math.abs(py(zc,y1)-py(zc,y0));
          for(let k=0;k<count;++k){
            const z=z0+(z1-z0)*(count>1?k/(count-1):.5);
            c.fillStyle="#162838";c.beginPath();
            c.roundRect(px(z)-ww/2,py(z,(y0+y1)/2)-hh/2,ww,hh,Math.min(ww,hh)*.3);c.fill();
            c.strokeStyle="#c4ced6";c.lineWidth=1.5;c.stroke();
          }
        }
        const [tz,ty,ts]=L.title;
        c.save();c.translate(px(tz),py(tz,ty));lettering(c,marks.body,0,0,ts,palette[4]);c.restore();
        c.restore();
        continue;
      }
      if(id==="J-12"){
        lettering(c,"01",0,0,174,palette[4]);
        c.restore();starBar(c,x(.772),0,117);
        for(const f of [.388,.46,.524])service(c,x(f),36,95,76);
        c.restore();continue;
      }
      if(mig) mark(c,0,0,81,palette[5]);
      else if (shark) lettering(c,"F-20  Tigershark",0,0,47,"#f4f7f7","#3e4449");
      else if(id==="F-5A")lettering(c,"A  15",0,0,87,"#142632","#e7e8e6");
      else if(id==="J-7G")lettering(c,"81034",0,0,82,"#b92b24","#e8ebee");
      else lettering(c,marks?.body??"05",0,0,marks?.size??129,"#192d40","#e8eee8");
      c.restore();
      warning(c,x(.273),-43,.96);
      c.fillStyle="#faca3a";
      c.fillRect(x(.325)-42,2,86,13);
      lettering(c,"RESCUE",x(.325),9,11,"#2f352f");
      lettering(c,"NO STEP",x(.325),34,12,palette[5]);
      for(let i=0;i<3;++i) service(c,x(.37)+i*36,43,31,32);
      c.strokeStyle=palette[4];c.lineWidth=3;c.strokeRect(x(.151)-32,-26,64,52);
      c.fillStyle=palette[5];c.fillRect(x(.152)-15,-12,29,5);
      for(let k=0;k<17;++k){
        c.fillStyle="#14242d9a";c.fillRect(x(.411)+4*k,-90,2.1,38);
      }
      c.restore();
    }
    c.fillStyle="#3d434c55";c.fillRect(w*.94,0,w*.06,h);
    if(shark) for(const s of [-1,1]){
      c.save(); c.translate(w*.897,h*(s<0?.25:.75));c.scale(-s*1.04,s*1.185);
      lettering(c,"| 82-0062",0,0,31,palette[5]);c.restore();
    }
  } else if(type==="fin"&&id==="J-12"){
    seam(c,0,h*.351,w*.79,h*.47,true);
    c.fillStyle="#595c61";c.fillRect(.974*w,0,.026*w,h);
  } else if(type==="fin"&&id==="F-15C"){
    c.fillStyle=palette[5];c.fillRect(.959*w,0,.041*w,h);
    c.fillStyle="#a2b8c7";c.fillRect(.954*w,0,.005*w,h);
    c.save();c.translate(.615*w,h*.5);c.rotate(-Math.PI*.5);c.scale(.959,-1);
    lettering(c,"AC",0,0,132,"#1d2938");
    lettering(c,"124",32,151,91,"#24303c");
    lettering(c,"AF",-82,124,31,"#27313e");
    lettering(c,"85",-82,159,31,"#27313e");
    c.strokeStyle="#1b2534ab";c.lineWidth=2;
    c.beginPath();c.moveTo(-71,71);c.lineTo(105,71);c.stroke();
    c.restore();
    c.save();c.translate(.813*w,.46*h);c.scale(.59,.52);
    c.rotate(-Math.PI*.5);mark(c,0,0,113,palette[4]);c.restore();
  } else if (type==="fin") {
    // A swept identification band and original unit insignia.
    c.fillStyle=palette[5];c.fillRect(.94*w,0,.06*w,h);
    if(!shark) {
      c.fillStyle=palette[4];c.fillRect(.88*w,0,.034*w,h);
      c.fillStyle="#e9eded";c.fillRect(.92*w,0,.012*w,h);
    }
    c.save();c.translate(.672*w,.5*h);c.rotate(-Math.PI*.5);
    c.scale(.78,-1);if(!shark&&id!=="F-15C"&&!marks?.liner)mark(c,0,0,179,palette[5]);c.restore();
    const airliner=!!marks?.liner;
    c.save();c.translate(w*(airliner?.430:.469),h*(airliner?.284:.5));c.rotate(-Math.PI*.5);c.scale(airliner?.64:.82,-1);
    const ink=shark?"#e5eaea":palette[5];
    lettering(c,mig?"217":shark?"F-20":id==="F-5A"?"015":id==="J-7G"?"7G":marks?.fin??"085",0,0,shark?139:88,ink);
    const sub=id==="F-5A"?"F-5A":id==="J-7G"?"PLAAF":marks?.sub??"AC   /   07";
    if(!shark&&sub)lettering(c,sub,0,68,28,ink);c.restore();
    seam(c,0,h*.24,w*.7,h*.24,true);
  } else if(type==="wing" || type==="tail") {
    c.fillStyle=palette[0];c.fillRect(w*.966,0,w*.034,h);
    c.fillStyle=palette[5];c.fillRect(w*.957,0,.002*w,h);
    if(type==="wing"&&id==="J-12"){
      c.save();c.translate(w*.743,h*(.5+1.48/5.2));c.scale(1.,3.596/5.2);
      starBar(c,0,0,82);c.restore();
    }else if(type==="wing"){
      c.save();c.translate(w*.665,h*(mig?.624:.689));c.scale(side,mig?.943:.717);
      if(!shark)mark(c,0,0,146,palette[5]);
      c.restore();
      c.strokeStyle="#38484eb8";c.lineWidth=3;c.strokeRect(.22*w,.308*h,.254*w,.42*h);
      for(let k=0;k<5;++k) {
        const u=.4+k*.132;
        c.save(); c.translate(u*w,.261*h);c.scale(side,1.42);
        lettering(c,"NO STEP",0,0,10,palette[5]);c.restore();
      }
    }
    for (const amount of [.2,.78,.88]) seam(c,0,h*amount,w,h*amount,true);
  } else if(type==="intake") {
    c.fillStyle=palette[5];
    c.fillRect(w*.006,0,3,h);
    if(mig) for (const s of [-1,1]) {
      c.save();c.translate(w*.185,h*(s<0?.25:.75));c.scale(-s*.374,s);
      lettering(c,"08",0,0,146,"#283f63","#c6d3d6");c.restore();
    }
    for (let i=0;i<12;++i){
      c.fillStyle="#202a35b4";c.fillRect(w*.56+i*10,h*.28,5,h*.09);
      c.fillRect(w*.56+i*10,h*.63,5,h*.09);
    }
  }
  wear(c,r);
  const map=texture(c,8);
  return new T.MeshStandardMaterial({map,bumpMap:map,bumpScale:.0019,roughness:shark?.389:.605,metalness:shark?.385:.21,side:T.DoubleSide});
}

function gearCover(base:string,nose:boolean,polished:boolean){
  const w=nose?160:320,h=nose?640:416;
  const c=canvas(w,h);
  const random=randomSource(nose?733:901);
  c.fillStyle=base;
  c.fillRect(0,0,w,h);
  c.strokeStyle="#14243484";c.lineWidth=2.4;
  c.beginPath();c.roundRect(1,1,w-2,h-2,6);c.stroke();
  c.strokeStyle="#e8eef382";c.lineWidth=.9;
  c.beginPath();c.roundRect(3,3,w-6,h-6,5);c.stroke();
  for(const s of [-1,1]){
    const x=s<0?8:w-8;
    for(let j=12;j<h-6;j+=18){
      c.fillStyle="#0e1c294f";c.fillRect(x-1,j-1,2,2);
      c.fillStyle="#eef4f890";c.fillRect(x-1,j+1,2,1);
    }
  }
  for(const z of [.18,.79]){
    service(c,w*.375,z*h,w*.25,22);
    for(const x of [.16,.84]){
      c.strokeStyle="#23314487";c.lineWidth=1.3;
      c.beginPath();c.arc(w*x,z*h+10,3.8,0,Math.PI*2);c.stroke();
      c.fillStyle="#24364194";c.fillRect(w*x-2,z*h+9.5,4,1);
    }
  }
  seam(c,5,h*.67,w-5,h*.67);
  if(!nose)service(c,w*.66,h*.45,64,45);
  wear(c,random);
  const map=texture(c,8);
  return new T.MeshStandardMaterial({map,bumpMap:map,bumpScale:.0012,
    roughness:polished?.414:.42,metalness:polished?.469:.36,side:T.DoubleSide});
}

export class Paints<I extends ExteriorId=AircraftId> {
  readonly body: T.MeshStandardMaterial;
  readonly intake:T.MeshStandardMaterial;
  readonly shoulder:T.MeshStandardMaterial;
  readonly tail:T.MeshStandardMaterial;
  readonly fins:T.MeshStandardMaterial[];
  readonly wings:T.MeshStandardMaterial[];
  readonly plain:T.MeshStandardMaterial;
  readonly stripe:T.MeshStandardMaterial;
  readonly belly:T.MeshStandardMaterial;
  readonly covers:T.MeshStandardMaterial[];
  readonly radome:T.MeshStandardMaterial;
  readonly black=color("#14191e",.74,.22);
  readonly rubber=color("#202326",.96,.03);
  readonly steel=color("#6c747a",.32,.79);
  readonly chrome=color("#c4d1d9",.18,.86);
  readonly darkMetal=color("#414447",.44,.69);
  readonly heat=color("#716454",.42,.73);
  readonly cavity=color("#080b10",.95,.06);
  readonly frame=color("#3c4648",.47,.43);
  readonly strut=color("#c3c5b9",.61,.35);
  readonly seat=color("#4c5744",.9,.025);
  readonly harness=color("#877953",.91,.1);
  readonly yellow=color("#f1bd35",.5,.2);
  readonly red=color("#bb3b29");
  readonly port=unlit("#ff3b2f");
  readonly starboard=unlit("#10ff91");
  readonly light=unlit("#fff6c8");
  readonly glass=new T.MeshStandardMaterial({color:"#426570",transparent:true,opacity:.56,
    metalness:.61,roughness:.08,envMapIntensity:1.47,side:T.FrontSide,depthWrite:false});
  readonly shine=new T.MeshBasicMaterial({color:"#b2e0ea",transparent:true,opacity:.16,
    depthWrite:false,side:T.DoubleSide});
  constructor(readonly id:I,style:Livery="strait",marks?:FleetMarks){
    const mig=id==="MiG-29A";
    const p=style==="strait" ? swatches[marks?.swatch??(mig?"fulcrum":id==="F-20"?"shark":id==="F-5A"?"freedom":id==="J-7G"?"chengdu":id==="B737-800"?"liner":"tiger")] : swatches[style==="tiger"?"desert":"aluminum"];
    this.body=surfacePaint("body",p,id,1,marks);
    this.intake=surfacePaint("intake",p,id,1,marks);
    this.shoulder=mig?surfacePaint("shoulder",p,id,1,marks):this.body;
    this.tail=surfacePaint("tail",p,id,1,marks);
    this.fins=[-1,1].map(s=>surfacePaint("fin",p,id,s,marks));
    this.wings=[-1,1].map(s=>surfacePaint("wing",p,id,s,marks));
    if(id==="F-5A"||id==="F-15C"||id==="J-12")for(const sheet of [this.body,this.intake,...this.wings,...this.fins,this.tail]){
      sheet.roughness=.414;sheet.metalness=.469;
    }
    this.plain=color(p[0]);
    this.stripe=color(p[4]);
    this.belly=color(p[3]);
    this.covers=(id==="MiG-29A"||id==="J-7G"||id==="J-12"||id==="F-20"||id==="F-5A"||id==="F-15C"||id==="B737-800")?
      [true,false].map(nose=>gearCover(p[3],nose,id==="F-5A")):[this.belly,this.belly];
    this.radome=color(mig ? "#5d5e64" : id==="F-20"?"#a1a6aa":id==="F-15C"?"#667888":"#30393f",.516,.24);
  }
}
