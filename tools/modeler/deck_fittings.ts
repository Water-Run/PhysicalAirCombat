// SPDX-License-Identifier: GPL-3.0-or-later
// Original physical controls for the transport and heavy aircraft. Every
// moving object is a separate hinge; fixed hardware and labels can batch.
import * as T from "three";
import {box,canvas,color,disc,group,line,rect,ring,rod,texture,type V} from "./geometry";
import {named} from "./firebird_finish";

export const onyx=color("#12171b",.697,.128),plastic=color("#23272a",.772,.104);
export const grey=color("#4d555e",.62,.199),steel=color("#72787c",.37,.713);
export const knob=color("#c9c7b9",.527,.139),alum=color("#adb4b3",.353,.797);
export const yellow=color("#e0a444",.416,.192),red=color("#b33222",.515,.16);
export const green=named(color("#378b5c",.318,.086),"green lights");
export const power=()=>named(color("#0e171c",.29,.065),"primary");

export class Lettering{
  private readonly ctx=canvas(2048,2048);
  private readonly ink=named(new T.MeshStandardMaterial({map:texture(this.ctx,8),roughness:.757}),"engraving");
  private readonly labels=new Map<string,[number,number,number]>();
  private x=0;private y=0;
  mark(p:T.Group,t:string,at:V,w:number,h:number,fg="#e9e7da",bg="#343a41"){
    const c=this.ctx,stamp=t+fg+bg;
    if(!this.labels.has(stamp)){
      const width=Math.min(892,Math.max(64,Math.round(t.length*27+18)));
      if(this.x+width>2047){this.x=0;this.y+=52;}
      if(this.y+52>2048)throw Error("Panel inscription atlas full");
      const x=this.x,y=this.y;
      c.fillStyle=bg;c.fillRect(x,y,width,52);
      c.fillStyle=fg;c.textAlign="center";c.textBaseline="middle";
      c.font="bold 36px Arial";c.fillText(t,x+width/2,y+26,width-10);
      this.labels.set(stamp,[x,y,width]);this.x+=width;
    }
    const [x,y,width]=this.labels.get(stamp)!;
    const m=rect(p,this.ink,at,w,h),uv=m.geometry.attributes.uv;
    for(let i=0;i<uv.count;i++)uv.setXY(i,(x+2+uv.getX(i)*(width-4))/2048,1.-(y+2+(1.-uv.getY(i))*48)/2048);
    return m;
  }
}

export function fastener(p:T.Group,at:V,r=.0025){
  const [x,y,z]=at;
  rod(p,steel,[x,y,z-.001],[x,y,z+.0013],r,r*.96,10);
  box(p,onyx,[x,y,z+.0013],[r*1.39,r*.26,.00034]).rotation.z=31*x+46*y+21*z;
}

export function dial(p:T.Group,name:string,key:string,at:V,r:number,lo:number,hi:number,
                     major=6,redline=false,brass=false){
  const g=group(p,"flight instrument "+key,at);
  const ink=canvas(288,288);ink.translate(144,144);
  ink.fillStyle=brass?"#252320":"#10151b";ink.fillRect(-144,-144,288,288);
  ink.textAlign="center";ink.textBaseline="middle";ink.fillStyle="#e3e0cf";
  ink.font="bold 20px Arial";ink.fillText(name,0,51,126);
  const n=major*5,arc=267;
  for(let j=0;j<=n;j++){
    const a=(j/n-.5)*arc*Math.PI/180;
    ink.save();ink.rotate(a);
    ink.fillStyle=redline && j>n-5?"#f05b47":"#e6e9e0";
    ink.fillRect(-1.35,-135,j%5?2.1:3.4,j%5?10:19);
    ink.restore();
    if(j%5===0){
      ink.font="bold 23px Arial";
      ink.fillText(String(Math.round(lo+(hi-lo)*j/n)),95*Math.sin(a),-95*Math.cos(a),51);
    }
  }
  const mat=named(new T.MeshStandardMaterial({map:texture(ink),roughness:.74}),"engraving");
  rod(g,onyx,[0,0,-r*.52],[0,0,.001],1.11*r,1.079*r,36);
  disc(g,mat,[0,0,.0016],r,36);
  ring(g,brass?steel:plastic,[0,0,.0039],1.015*r,.053*r,36);
  disc(g,steel,[0,0,.0046],.109*r,12);
  g.userData.pointers=[{key,x:0,y:0,z:.0036,r,lo,hi,
    mech:["kts","feet","min","vsi","flaps","g"].includes(key),cyclic:false,dual:false,sweep:arc}];
}

export function rotary(p:T.Group,at:V,r:number,mat:T.Material=knob,a=.0){
  const [x,y,z]=at,h=r*1.54;
  rod(p,onyx,[x,y,z-.003],[x,y,z+.004],r*1.16,r*1.11,20);
  rod(p,mat,[x,y,z+.003],[x,y,z+h],r,r*.82,16);
  const flag=mat===knob?onyx:knob;
  box(p,flag,[x+r*.36*Math.sin(a),y+r*.36*Math.cos(a),z+h+.0005],[r*.194,r*.761,.001]).rotation.z=-a;
}

export function breaker(p:T.Group,at:V,id:string,cap:T.Material=knob){
  const [x,y,z]=at;
  rod(p,onyx,[x,y,z-.002],[x,y,z+.003],.008,.008,10);
  if(!id){
    // A static circuit breaker has no individual transformation. Merge
    // its cap and shank into the rack during the offline batch pass.
    const tip=(d:number):V=>[x,y-Math.sin(.46)*d,z+Math.cos(.46)*d];
    rod(p,alum,at,tip(.016),.0029,.0035,8);
    rod(p,cap,tip(.014),tip(.023),.0042,.0049,10);
    return;
  }
  const g=group(p,"switch "+id,at);
  rod(g,alum,[0,0,.0],[0,0,.016],.0029,.0035,10);
  rod(g,cap,[0,0,.014],[0,0,.023],.0042,.0049,12);
}

// The wheel and shaft have independent DOFs. The rim is open at the top.
export function controls(base:T.Group,at:V,side:number,transport:boolean,ink:Lettering){
  const col=group(base,"control column",at);
  rod(col,plastic,[0,0,0],[0,.522,.099],.053,.043,24);
  rod(col,onyx,[0,.501,.095],[0,.562,.101],.056,.061,22);
  box(col,plastic,[0,.55,.114],[.102,.123,.11],.017);
  const hub=group(col,"control wheel",[0,.554,.166]);
  rod(hub,plastic,[0,0,-.061],[0,0,.027],.067,.058,28);
  for(const sign of [-1,1]){
    const arc:V[]=[[0,-.012,0],[sign*.123,-.034,-.008],[sign*.164,-.015,-.007],
      [sign*.173,.065,.022],[sign*.164,.124,.035]];
    line(hub,onyx,arc,.017,10,5);
    rod(hub,plastic,arc[3],arc[4],.021,.024,12);
    box(hub,onyx,[sign*.163,.126,.028],[.053,.045,.048],.011);
    box(hub,sign===side?red:grey,[sign*.166,.151,.037],[.021,.011,.02],.003);
    if(sign===side){
      const hat=group(hub,"trim hat",[sign*.145,.141,.053]);
      for(const t of [-1,1])box(hat,plastic,[t*.006,0,0],[.01,.017,.014],.003);
    }
    const foot=group(base,"rudder pedal",[at[0]+sign*.119,at[1]+.152,at[2]-.249]);
    foot.userData.side=sign;
    box(foot,grey,[0,0,0],[.157,.104,.021],.008);
    for(let i=0;i<6;i++)box(foot,plastic,[0,i*.015-.038,.012],[.142,.006,.006]);
    rod(foot,steel,[0,.001,-.007],[0,.177,-.087],.021);
    for(const k of [-1,1])rod(foot,steel,[k*.064,-.052,.022],[k*.064,.048,.022],.009);
  }
  if(transport){
    box(hub,onyx,[0,-.014,.038],[.105,.139,.017],.008);
    box(hub,grey,[0,.05,.049],[.079,.013,.016],.003);
    for(let j=0;j<5;j++)ink.mark(hub,["FLIGHT","TAXI","TAKE OFF","LANDING","PARK"][j],[0,.03-j*.021,.048],.075,.014,"#dddccc","#242628");
  }else{
    disc(hub,onyx,[0,0,.029],.052,36);
    ink.mark(hub,"52",[0,0,.03],.064,.046,"#d9e9d8","#141819");
    ink.mark(hub,"STRATOFORTRESS",[0,-.025,.031],.076,.009,"#e2e6dc","#141819");
  }
}

export function chair(p:T.Group,x:number,floor:number,z:number,cloth:T.Material,heavy=false){
  const base=group(p,"adjustable flight seat",[x,floor,z]);
  for(const s of [-1,1]){
    box(base,steel,[s*.188,.032,0],[.042,.052,.674],.005);
    rod(base,plastic,[s*.17,.063,0],[s*.17,.316,-.043],.026);
    rod(base,grey,[s*.228,.267,.109],[s*.228,.666,.19],.017);
    box(base,plastic,[s*.254,.689,.046],[.068,.056,.371],.015);
    if(heavy)box(base,red,[s*.254,.718,.041],[.061,.018,.312],.006);
    line(base,plastic,[[s*.149,1.048,.19],[s*.168,.727,.17],[s*.211,.424,.083]],.021,6,4);
  }
  box(base,onyx,[0,.24,.025],[.486,.115,.476],.031);
  box(base,cloth,[0,.361,.015],[.512,.153,.494],.051);
  box(base,cloth,[0,.733,.255],[.483,.712,.154],.052).rotation.x=.105;
  box(base,cloth,[0,1.182,.34],[.318,.248,.159],.048);
  for(const s of [-1,1])rod(base,steel,[s*.087,1.015,.296],[s*.087,1.144,.313],.013);
}

export function gearLever(parent:T.Group,at:V,ink:Lettering){
  const [x,y,z]=at;
  box(parent,onyx,at,[.047,.216,.012],.004);
  ink.mark(parent,"UP",[x,y+.088,z+.007],.031,.012);
  ink.mark(parent,"DN",[x,y-.089,z+.007],.031,.012);
  const handle=group(parent,"undercarriage lever",[x,y,z+.014]);
  rod(handle,alum,[0,0,0],[0,-.054,.111],.009,.009);
  rod(handle,plastic,[-.017,-.054,.111],[.017,-.054,.111],.022,.022,20);
  for(const s of [-1,1])rod(handle,knob,[s*.017,-.054,.111],[s*.019,-.054,.111],.016);
  for(const s of [-1,0,1]){
    const yy=y+.143+(s===0?.019:0.);
    box(parent,onyx,[x+s*.015,yy,z+.007],[.019,.015,.009],.002);
    box(parent,green,[x+s*.015,yy,z+.012],[.011,.008,.002]);
  }
}
