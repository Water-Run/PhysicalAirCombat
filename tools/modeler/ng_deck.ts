// SPDX-License-Identifier: GPL-3.0-or-later
// Original 737NG dual station cockpit. The captain and first officer
// share the exterior's six window cut lines, floor and seat centres.
import * as T from "three";
import {batch,box,color,disc,group,line,quad,rect,ring,rod,type V} from "./geometry";
import {boeingShell} from "./boeing";
import {Paints} from "./livery";
import {named} from "./firebird_finish";
import {Lettering,onyx,plastic,grey,steel,knob,red,fastener,rotary,controls,
        dial,chair,gearLever,breaker} from "./deck_fittings";
import fleet from "../../data/fleet.json";

const face=color("#535964",.658,.16),trim=color("#747d87",.62,.17),wall=color("#a1a5a7",.78,.062);
const surround=color("#3a424d",.72,.181),shadow=color("#20252a",.739,.195);
const wool=color("#aeaaa0",.939,.023),rubber=color("#26282a",.925,.037);

function screen(p:T.Group,x:number,y:number,w:number,h:number,id:string,offset=.0){
  const frame=group(p,"display unit "+id,[x,y,offset]);
  box(frame,onyx,[0,0,0],[w+.034,h+.034,.043],.011);
  box(frame,plastic,[0,0,.021],[w+.015,h+.017,.009],.004);
  rect(frame,named(color("#0c161e",.37,.04),id),[0,0,.026],w,h);
  for(const a of [-1,1])for(const b of [-1,1])
    fastener(frame,[a*(w*.5+.011),b*(h*.5+.011),.022]);
}

function glareshield(s:T.Group,ink:Lettering){
  const p=group(s,"mode control panel",[0,.282,-15.834]);
  p.rotation.x=-.142;
  box(p,plastic,[0,.064,-.041],[1.53,.024,.233],.011);
  box(p,onyx,[0,.063,.069],[1.57,.038,.046],.015);
  box(p,shadow,[0,-.011,.004],[1.451,.126,.115],.018);
  box(p,face,[0,-.009,.059],[.804,.093,.013],.004);
  const specs:[number,string][]=[[-.354,"COURSE"],[-.214,"IAS / MACH"],[-.084,"HEADING"],
    [.043,"ALTITUDE"],[.151,"VERT SPEED"],[.351,"COURSE"]];
  for(const [j,[x,label]] of specs.entries()){
    ink.mark(p,label,[x,.023,.066],j==0||j==5?.056:.069,.009);
    rotary(p,[x,-.028,.068],.0133,j===2?grey:knob,.29*j);
    for(const edge of [-1,1]){
      const u=x+edge*.028;
      box(p,plastic,[u,-.025,.07],[.018,.017,.011],.002);
      box(p,knob,[u,-.021,.076],[.011,.002,.001]);
    }
    if(j==0||j==5)fastener(p,[x,.029,.067]);
  }
  // One live strip reads route, speed, heading and altitude from the
  // simulation, without pretending to provide a certified autopilot.
  rect(p,named(color("#11151a"),"alerts"),[0,.004,.067],.76,.0195);
  for(const x of [-.294,-.274,-.156,-.131,-.026,-.003,.094,.238,.263,.288]){
    box(p,onyx,[x,-.024,.069],[.018,.024,.011],.002);
    box(p,grey,[x,-.023,.076],[.012,.013,.006],.002);
    box(p,knob,[x,-.016,.077],[.009,.002,.001]);
  }
  for(const side of [-1,1]){
    const efis=group(p,"EFIS control",[.481*side,-.008,.067]);
    box(efis,surround,[0,0,-.005],[.151,.089,.015],.003);
    for(const h of [-1,1]){
      rotary(efis,[h*.046,.019,.003],.014,plastic);
      rotary(efis,[h*.035,-.013,.004],.01,grey);
    }
    for(let i=-3;i<=3;i++)box(efis,plastic,[i*.018,-.035,.005],[.013,.01,.004],.001);
    ink.mark(efis,"MINS    BARO",[0,.021,.005],.054,.009);
    const lock=group(p,"master caution",[.612*side,.002,.063]);
    for(let i=-1;i<=1;i++){
      box(lock,onyx,[i*.037*side,0,0],[.035,.04,.021],.005);
      const words=["FIRE","CAUT","SYS"];
      ink.mark(lock,words[i+1],[i*.037*side,0,.011],.03,.021,"#dddac7",
               ["#811e19","#a26716","#3e3932"][i+1]);
    }
  }
}

function forward(s:T.Group,ink:Lettering){
  const p=group(s,"main instrument panel",[0,.039,-15.94]);
  p.rotation.x=-.181;
  box(p,face,[0,-.043,-.056],[1.614,.437,.139],.034);
  box(p,shadow,[0,.157,-.029],[1.473,.067,.114],.015);
  for(const side of [-1,1]){
    const sub=group(p,"forward display frame",[side*.471,0,.011]);
    box(sub,surround,[0,0,0],[.469,.267,.038],.014);
    for(let k=0;k<2;k++){
      const x=(k===0?.114:-.114)*side;
      screen(sub,x,.004,.191,.195,k===0?"primary":"rpm_pair",.035);
      rotary(sub,[x-.081,-.159,.028],.009,plastic);
      rotary(sub,[x-.046,-.159,.028],.009,plastic);
      ink.mark(sub,k===0?"OUTBD":"INBD",[x-.062,-.181,.027],.049,.009);
      ink.mark(sub,k===0?"PFD":"ND",[x+.061,-.163,.027],.026,.011);
    }
    for(const j of [-1,0,1]){
      const x=side*(.627+.048*j);
      box(p,onyx,[x,.158,.034],[.042,.034,.017],.004);
      ink.mark(p,["AP","A/T","FMC"][j+1],[x,.158,.044],.035,.015,"#e0cbc2","#4f3125");
    }
    const skirt=group(p,"side panel",[side*.752,-.012,.009]);
    skirt.rotation.y=-side*.317;
    box(skirt,face,[0,0,0],[.118,.349,.054],.007);
    dial(skirt,"CLOCK","clock",[0,.063,.031],.04,0,60,12);
    rotary(skirt,[0,-.031,.03],.018,knob);
    breaker(skirt,[0,-.105,.029],"panelLights");
    ink.mark(skirt,"PANEL",[0,-.071,.03],.052,.013);
    for(let k=-2;k<=2;k++)fastener(p,[side*.706,k*.08,.021]);
    const warning=group(p,"panel warning row",[side*.414,.16,.037]);
    for(let j=-2;j<=2;j++)box(warning,plastic,[j*.026,0,0],[.02,.012,.015],.002);
  }
  screen(p,0,.0,.191,.195,"powerplant",.031);
  gearLever(p,[.169,-.014,.024],ink);
  dial(p,"KTS","kts",[-.17,.092,.029],.035,0,450,9);
  const gyro=group(p,"standby horizon",[-.17,.0,.021]);
  rod(gyro,onyx,[0,0,0],[0,0,.024],.046,.045,42);
  disc(gyro,named(color("#253a49"),"tape"),[0,0,.025],.038,48);
  ring(gyro,plastic,[0,0,.026],.04,.003,44);
  dial(p,"1000 FT","feet",[-.17,-.092,.029],.035,0,50,10);
  dial(p,"FLAPS","flaps",[.161,-.173,.028],.029,0,40,8);
  for(const side of [-1,1])for(let k=0;k<4;k++)
    fastener(p,[.212*side,-.115+k*.081,.015]);
  box(s,shadow,[0,.312,-16.065],[1.45,.061,.373],.019);
  for(const side of [-1,1]){
    box(s,plastic,[.396*side,.323,-16.158],[.58,.049,.29],.014).rotation.y=-side*.314;
    quad(s,shadow,[[.775*side,.312,-15.788],[.789*side,.321,-16.088],
      [-.002*side,.448,-16.572],[-.002*side,.308,-15.769]]);
    rod(s,plastic,[.012*side,.436,-16.549],[.009*side,.324,-15.921],.009,.013);
    // Narrow ventilation slots break up the flat coaming at each pane.
    for(let j=0;j<13;j++){
      const u=.105+.056*j;
      const slot=box(s,rubber,[u*side,.441-u*.15,-16.416+.59*u],[.031,.004,.061],.001);
      slot.rotation.y=-side*.55;
      slot.rotation.z=-side*.147;
    }
    for(let k=0;k<8;k++)box(s,grey,[side*(.137+k*.053),.35,-16.074],[.032,.005,.071]);
  }
  glareshield(s,ink);
}

function console(s:T.Group,ink:Lettering){
  const slope=group(s,"control display stand",[0,-.199,-15.778]);
  slope.rotation.x=-.739;
  box(slope,surround,[0,0,-.07],[.726,.332,.171],.016);
  screen(slope,0,.008,.187,.19,"alpha_g",.023);
  for(const sign of [-1,1]){
    const p=group(slope,"CDU "+sign,[.232*sign,.0,.026]);
    box(p,plastic,[0,0,0],[.19,.273,.025],.009);
    rect(p,named(color("#172623"),"checks"),[0,.053,.015],.139,.101);
    for(const k of [-1,1])for(let i=0;i<6;i++)
      box(p,grey,[k*.081,.091-i*.015,.014],[.013,.009,.006],.001);
    for(let k=0;k<5;k++)for(let j=0;j<8;j++){
      const x=(j-3.5)*.0205, y=-.031-k*.019;
      box(p,grey,[x,y,.014],[.018,.016,.005],.002);
      ink.mark(p,"1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ/*+-"[k*8+j],[x,y,.017],.011,.012);
    }
    for(let j=0;j<6;j++)box(p,onyx,[(j-2.5)*.028,-.012,.015],[.025,.013,.009],.002);
    for(const k of [-1,1])for(const t of [-1,1])fastener(p,[k*.085,t*.127,.014]);
  }
  const base=group(s,"thrust quadrant",[0,-.105,-15.308]);
  box(base,grey,[0,-.231,.124],[.421,.435,.993],.048);
  box(base,plastic,[0,-.042,-.041],[.314,.094,.456],.034);
  for(const side of [-1,1]){
    const wheel=group(base,"pitch trim",[side*.137,-.039,.016]);
    rod(wheel,onyx,[-.018,0,0],[.018,0,0],.158,.158,48);
    for(let k=0;k<20;k++){
      const a=k*Math.PI*.1;
      box(wheel,k%10===0?knob:rubber,[0,Math.cos(a)*.156,Math.sin(a)*.156],[.036,.011,.035],.003).rotation.x=a;
    }
    const x=side*.035,lever=group(base,"throttle lever",[x,.006,.016]);
    lever.userData.engine=side<0?0:1;
    box(lever,trim,[0,.078,0],[.023,.164,.049],.006);
    rod(lever,knob,[-.031,.164,.0],[.031,.164,0],.027,.027,20);
    ink.mark(lever,side<0?"1":"2",[0,.164,.028],.02,.024,"#14202c","#cecabe");
    rod(lever,steel,[0,.116,.012],[0,.208,-.053],.008);
    rod(lever,plastic,[-.024,.208,-.053],[.023,.208,-.053],.013,.013,12);
    const reverser=group(base,"switch engine"+String(side<0?0:1),[side*.044,.002,.173]);
    rod(reverser,red,[0,.0,0],[0,.066,0],.007);
    box(reverser,knob,[0,.058,0],[.04,.025,.017],.004);
    box(base,onyx,[x,.004,-.031],[.023,.009,.301],.002);
  }
  for(const sign of [-1,1]){
    const control=group(base,sign>0?"flap selector":"speed brake lever",[sign*.093,0,.0]);
    rod(control,steel,[0,0,0],[0,.155,.022],.008);
    box(control,knob,[0,.156,.022],[.052,.037,.034],.006);
  }
  const radio=group(base,"aft radio pedestal",[0,-.032,.434]);
  radio.rotation.x=-Math.PI/2;
  box(radio,shadow,[0,0,-.043],[.472,.464,.084],.022);
  for(let j=0;j<4;j++)for(const k of [-1,0,1]){
    const x=k*.153,y=.17-j*.107;
    box(radio,face,[x,y,0],[.149,.103,.01],.003);
    for(const side of [-1,1])rotary(radio,[x+side*.046,y-.022,.005],.0124,k?grey:knob);
    ink.mark(radio,["VHF","ADF","NAV","AUDIO"][j],[x,y+.032,.006],.076,.016,"#ddd7c4","#23292b");
    for(let i=-2;i<=2;i++)box(radio,onyx,[x+i*.021,y+.004,.008],[.013,.013,.006],.001);
  }
}

function ceiling(s:T.Group,ink:Lettering){
  // Local +Z on this board points towards the pilots and downward.
  const frame=group(s,"overhead control assembly",[0,1.006,-15.427]);
  frame.rotation.x=1.302;
  box(frame,trim,[0,0,-.04],[.681,1.2,.129],.021);
  const names=[
    ["FLT CONTROL","ELECTRICAL","FUEL","WINDOW HEAT","HYD PUMPS"],
    ["NAV","GEN DRIVE","SOURCE","PROBE HEAT","AIR COND"],
    ["DISPLAYS","BUS TRANS","BATTERY","WIPER","PACKS"],
    ["FUEL PUMPS","APU","EQUIP COOL","ANTI ICE","BLEED"],
    ["CROSSFEED","GENERATOR","SIGNS","RECIRC","TRIM AIR"],
    ["LANDING","RUNWAY","START","POSITION","LIGHTS"]];
  for(let j=0;j<6;j++)for(let k=0;k<5;k++){
    const x=(k-2)*.128,y=(j-2.5)*.186;
    const p=group(frame,"switch module",[x,y,.033]);
    box(p,face,[0,0,0],[.124,.182,.016],.005);
    ink.mark(p,names[j][k],[0,.069,.009],.096,.013);
    for(const sign of [-1,1]){
      for(const row of [-1,1])fastener(p,[sign*.052,row*.081,.009]);
      for(let i=0;i<2;i++){
        const slot=[["","generator","battery","pitotHeat",""],["fuelPump","","vent","",""]][i];
        const key=j===5?(k===0?"landingLights":k===1?"taxiLights":k===2?"engine"+String(sign<0?0:1):
                  k===3?"navigationLights":"panelLights"):j===2 && sign<0?slot[k]:"";
        if((k+j+i)%5===0)rotary(p,[.031*sign,.021-i*.068,.009],.016);
        else breaker(p,[.029*sign,.019-i*.066,.012],key,knob);
        box(p,shadow,[.03*sign,.044-i*.066,.01],[.043,.013,.004],.001);
      }
    }
  }
}

function pressureShell(s:T.Group,ink:Lettering){
  // Returns from sill to floor, curved roof edges and aft pressure door.
  box(s,rubber,[0,-.602,-15.095],[2.284,.104,2.606]);
  // The door surround meets the return panels behind the sliding
  // windows. Extend the lining beyond both returns and the ceiling lip.
  box(s,wall,[0,.281,-13.955],[2.614,1.952,.113],.021);
  box(s,grey,[0,.213,-14.024],[.683,1.591,.081],.029);
  box(s,wall,[0,.213,-14.069],[.629,1.547,.032],.017);
  box(s,plastic,[.211,.291,-14.098],[.058,.149,.041],.011);
  box(s,grey,[0,1.24,-14.676],[1.746,.126,1.471],.044);
  for(const sign of [-1,1]){
    const x=sign*.443;
    chair(s,x,-.56,-15.168,wool);
    controls(s,[x,-.537,-15.648],sign,true,ink);
    // Complete the side and overhead liners around the six actual panes.
    const rim:V[]=[[sign*.783,.314,-16.078],[sign*1.037,.148,-15.603],
      [sign*1.303,.24,-14.753],[sign*1.307,.225,-14.002]];
    for(let j=1;j<rim.length;j++){
      const a=rim[j-1],b=rim[j];
      quad(s,wall,[a,b,[b[0],-.592,b[2]],[a[0],-.592,a[2]]]);
      rod(s,trim,a,b,.027,.029,12);
    }
    quad(s,wall,[[sign*.702,.834,-15.766],[sign*.951,.856,-15.334],
      [sign*.296,1.216,-14.88],[sign*.293,.912,-15.904]]);
    quad(s,wall,[[sign*.951,.856,-15.334],[sign*1.296,.826,-14.01],
      [sign*.28,1.252,-14.013],[sign*.296,1.216,-14.88]]);
    box(s,trim,[sign*1.054,-.241,-14.889],[.384,.547,1.539],.04);
    box(s,plastic,[sign*1.016,.051,-14.91],[.319,.042,1.24],.015);
    box(s,wall,[sign*1.291,.654,-14.362],[.14,.971,.758],.048);
    // Taper the corner into the bulkhead. This lies wholly aft of the
    // side window, so neither pilot loses the rear edge of the pane.
    quad(s,wall,[[sign*1.192,-.579,-13.998],[sign*1.279,-.579,-14.168],
                 [sign*1.279,1.046,-14.168],[sign*1.192,1.086,-13.998]]);
    rod(s,trim,[sign*1.191,-.569,-14.016],[sign*1.191,1.085,-14.016],.016,.016,12);
    const handle=group(s,"sliding side window lever",[sign*.964,.257,-15.384]);
    rod(handle,plastic,[0,0,0],[-sign*.056,-.011,.049],.014);
    rod(handle,grey,[-sign*.056,-.011,.049],[-sign*.04,.036,.171],.013);
    const side=group(s,"side shelf",[sign*.936,.083,-15.126]);
    side.rotation.x=-Math.PI/2;
    box(side,face,[0,0,0],[.178,.45,.022],.006);
    for(let r=0;r<4;r++){
      rotary(side,[0,.119-r*.068,.013],.021,plastic,.67*r);
      ink.mark(side,["MAP","CHART","PANEL","FLOOD"][r],[-.052*sign,.119-r*.068,.013],.043,.009);
    }
    if(sign<0){
      const arm=group(s,"nose wheel tiller",[-.878,-.035,-15.459]);
      arm.rotation.y=.694;arm.rotation.x=-.31;
      rod(arm,steel,[0,0,0],[0,0,.045],.037,.035);
      line(arm,onyx,[[-.045,-.064,.052],[-.046,.038,.063],[0,.083,.063],
           [.053,.039,.066],[.067,-.036,.061]],.014,10,6);
    }
    // Battery of resettable circuit breakers, modelled as rows of
    // ferrules and caps, behind the corresponding seated observer.
    const cb=group(s,"aft circuit breakers",[sign*.789,.436,-14.034]);
    cb.rotation.y=Math.PI;
    box(cb,plastic,[0,0,.017],[.591,1.091,.069],.019);
    for(let i=0;i<14;i++)for(let j=0;j<10;j++){
      const cx=(j-4.5)*.052,cy=(i-6.5)*.071;
      rod(cb,steel,[cx,cy,.049],[cx,cy,.056],.011,.011,8);
      rod(cb,onyx,[cx,cy,.056],[cx,cy,.071],.009,.009,8);
    }
  }
}

export class NgFlightDeck{
  readonly root=new T.Group();
  constructor(){
    this.root.name="B737-800.pit";
    const [z,x,y]=fleet["B737-800"].eye_m;
    const s=group(this.root,"cockpit structure",[-x,-y,-z]);
    const finish=new Paints("B737-800");
    finish.plain.color.set("#697480");
    boeingShell(s,finish,-16.66,-14.745,true);
    const ink=new Lettering();
    pressureShell(s,ink);
    forward(s,ink);
    console(s,ink);
    ceiling(s,ink);
    batch(this.root);
  }
}
