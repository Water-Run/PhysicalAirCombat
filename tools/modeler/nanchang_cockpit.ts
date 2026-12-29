// SPDX-License-Identifier: GPL-3.0-or-later
// The revised J-12 has a very short, narrow pressure shell. Gauge families
// are taken from our early Chinese cockpit set. Placement, colours and the
// reflector frame are visual estimates for this prototype.
import * as T from "three";
import {batch,box,bulb,color,disc,group,line,quad,rect,ring,rod,type V} from "./geometry";
import {legend,named} from "./firebird_finish";
import {ejectionSeat} from "./mechanics";
import {Paints} from "./livery";
import {nanchangGlazing} from "./nanchang";
import {dial,scope} from "./shenyang_cockpit";
import fleet from "../../data/fleet.json";
import body from "../../data/shells/J-12.json";

const paint=color("#397875",.498,.175),lip=color("#245253",.44,.19);
const alloy=color("#7c8a84",.39,.741),ivory=color("#ddd6b7",.63,.092);
const black=color("#121815",.696,.179),pad=color("#232c26",.894,.068);
const red=color("#a32a20",.38,.22);
const dark=color("#263739",.51,.26),brass=color("#947642",.325,.64);

function placard(parent:T.Group,text:string,pos:V,w:number,top=false){
  const face=legend(text,Math.ceil(41*text.length),52,"#f1edd3","#243335");
  const mark=rect(parent,face,pos,w,.0127);
  if(top)mark.rotation.x=-Math.PI/2;
}
function screw(parent:T.Group,x:number,y:number,z:number){
  rod(parent,alloy,[x,y,z],[x,y,z+.0024],.0028,.0026,8);
  box(parent,black,[x,y,z+.0024],[.004,.0007,.0003]).rotation.z=1.1*Math.cos(41*x+y*27);
}
function grip(parent:T.Group,x:number,y:number,z:number,r=.011){
  rod(parent,black,[x,y,z],[x,y,z+.016],r,r*.93,12);
  disc(parent,pad,[x,y,z+.0165],r*.84,18);
  box(parent,ivory,[x,y+r*.42,z+.017],[r*.13,r*.73,.001]).rotation.z=.45;
}

function frame(root:T.Group){
  // The side rails of the open hull stop against the same hood stations
  // that carry the exterior glass. A second painted canopy would obstruct
  // the view when the pilot opens the hood.
  const shell=group(root,"cockpit tub");
  for(const side of [-1,1]){
    const pts=body.hood.map(q=>[side*(q[1]-.017),.5*(q[2]+q[3])-.839,q[0]+3.083] as V);
    line(shell,black,pts,.019,8,2);
    line(shell,lip,pts.map(([x,y,z])=>[x-.008*side,y-.032,z] as V),.024,10,2);
    for(let n=0;n<pts.length-1;n++){
      const a=pts[n],b=pts[n+1];
      quad(shell,paint,[a,b,[side*.38,-.83,b[2]],[side*.38,-.83,a[2]]]);
      if(n<2)continue;
      rod(shell,dark,[a[0]-.007*side,a[1]-.058,a[2]],[side*.331,-.597,a[2]],.019,.023);
      rod(shell,alloy,[a[0]-.018*side,a[1]-.061,a[2]],[a[0]-.023*side,a[1]-.061,a[2]],.007,.007,12);
    }
    for(let n=0;n<3;n++)line(shell,n===0?pad:lip,[
      [side*.291,-.433-n*.02,-.677],[side*.307,-.394-n*.021,-.427],
      [side*.314,-.391-n*.021,.248],[side*.286,-.421-n*.018,.485]],.006,7,4);
    box(shell,lip,[side*.343,-.679,.043],[.086,.461,1.557],.011);
    const latch=group(shell,"sill latch",[side*.295,-.29,-.228]);
    box(latch,alloy,[0,0,0],[.036,.038,.098],.004);
    for(const dz of [-.036,.036]){
      rod(latch,dark,[-side*.019,0,dz],[-side*.022,0,dz],.007,.006,11);
      box(latch,ivory,[-side*.022,.0,dz],[.001,.0015,.009]);
    }
    line(shell,pad,[[side*.328,-.269,-.491],[side*.309,-.307,-.475],[side*.297,-.343,-.425],[side*.29,-.333,-.263],
      [side*.317,-.335,-.184],[side*.324,-.324,.218],[side*.282,-.427,.405]],.009,7,6);
    for(const z of [-.426,-.126,.089,.245]){
      const clamp=group(shell,"sill hardware",[side*.308,-.342,z]);
      box(clamp,alloy,[0,0,0],[.042,.049,.021],.004);
      rod(clamp,black,[-side*.016,.011,0],[-side*.025,.011,0],.006,.006,8);
      rod(clamp,alloy,[0,.019,0],[side*.027,.084,0],.0065,.0054,9);
    }
    const vent=group(shell,"sidewall vent",[side*.302,-.405,-.386]);
    vent.rotation.y=-side*Math.PI/2;
    box(vent,dark,[0,-.015,0],[.134,.128,.018],.007);
    rod(vent,pad,[0,0,.009],[0,0,.024],.043,.041,21);
    for(let n=-3;n<=3;n++){
      const w=2*Math.sqrt(.00144-n*n*.0001);
      box(vent,alloy,[0,n*.01,.026],[w,.003,.004]).rotation.x=.49;
    }
    placard(vent,"通 风",[0,-.06,.011],.048);
    for(const dx of [-1,1])for(const dy of [-1,1])screw(vent,.054*dx,.052*dy-.015,.01);
    rod(latch,red,[0,0,0],[-side*.035,.012,-.069],.009,.011);
    line(shell,red,[[side*.26,-.471,.088],[side*.259,-.415,.096],
      [side*.26,-.417,.216],[side*.26,-.471,.23]],.011,8,5);
  }
  box(shell,dark,[0,-.893,-.045],[.758,.071,1.72]);
  box(shell,lip,[0,-.535,.563],[.715,.695,.204],.028);
  box(shell,dark,[0,-.559,-.942],[.646,.699,.286],.03);
  box(shell,black,[0,-.289,-.796],[.516,.161,.426],.031);
  // The coaming follows the centre probe fairing rather than ending
  // in a square upright wall above the forward instrument panel.
  for(const s of [-1,1]){
    quad(shell,pad,[[0,-.211,-.659],[s*.262,-.226,-.659],[s*.103,-.243,-1.104],[0,-.24,-1.18]]);
    line(shell,alloy,[[s*.224,-.231,-.64],[s*.232,-.21,-.659],[s*.172,-.221,-.775]],.008,8,3);
  }
  for(let k=-4;k<=4;k++)box(shell,dark,[k*.033,-.208,-.749],[.021,.006,.136],.002);
  for(const sign of [-1,1]){
    const brace=group(shell,"panel support",[sign*.279,-.348,-.564]);
    box(brace,lip,[sign*.004,-.009,-.014],[.029,.036,.032],.003);
    rod(brace,dark,[0,-.007,-.009],[sign*.027,-.149,.051],.009,.012,10);
    box(brace,lip,[sign*.034,-.151,.048],[.047,.029,.057],.004);
    box(brace,black,[sign*.022,-.044,.003],[.036,.074,.033],.004);
    screw(brace,sign*.022,-.022,.019);
    screw(brace,sign*.022,-.066,.019);
  }
  for(const sign of [-1,1]){
    const pedal=group(shell,"rudder pedal",[sign*.103,-.784,-.68]);
    box(pedal,dark,[0,.037,0],[.14,.116,.02],.009);
    for(let j=0;j<6;j++)box(pedal,alloy,[0,j*.014,.016],[.129,.006,.009]);
    rod(pedal,alloy,[0,.074,0],[0,.209,-.104],.015);
  }
}

function instruments(root:T.Group,p:Paints<"J-12">){
  const materials={black,blueSteel:alloy,glass:p.glass,steel:p.steel};
  const plate=group(root,"Nanchang panel",[0,-.396,-.592]);
  plate.rotation.x=-.134;
  box(plate,lip,[0,-.034,-.032],[.594,.461,.07],.027);
  box(plate,paint,[0,-.038,.008],[.571,.434,.021],.016);
  box(plate,black,[0,.178,-.049],[.562,.046,.186],.02);
  box(plate,pad,[0,.183,.031],[.543,.038,.036],.015);
  for(let k=0;k<14;k++)box(plate,lip,[(k-6.5)*.035,.203,-.061],[.022,.004,.049]);
  box(plate,lip,[-.059,-.011,.016],[.306,.347,.008],.009);
  for(const x of [-.272,-.202,.089,.273])for(const y of [-.231,-.036,.149])screw(plate,x,y,.022);
  const flight=group(plate,"pilot flight group",[0,0,.006]);
  scope(flight,materials,"rpm_pair",-.056,.043,.0505);
  scope(flight,materials,"powerplant",-.056,-.081,.046);
  const fields:[string,string,number,number,number,number,number,number][]=[
    ["ias","空速",-.158,.059,.036,0,12,6],["alt","高度",.046,.061,.035,0,180,9],
    ["mach","马赫",-.158,-.035,.034,0,20,5],["vsi","升降",.046,-.035,.035,-12,12,6],
    ["aoa","迎角",-.158,-.129,.032,-10,30,8],["g","过载",.046,-.129,.032,-4,10,7],
    ["rpm0","转速",.146,.069,.035,0,110,11],["egt0","排温",.229,.069,.0305,0,10,5],
    ["fuel","油量",.146,-.023,.034,0,12,6],["oil0","滑油",.229,-.023,.03,0,80,8],
    ["hyd0","液压",.144,-.112,.031,0,240,8],["volts","电压",.229,-.112,.028,0,36,6],
    ["radalt","无线电",-.242,.057,.029,0,10,5],["clock","时钟",-.24,-.024,.028,0,60,12]];
  for(const args of fields)dial(flight,materials,...args);
  for(const x of [-.24,-.179,-.102,.027,.092,.139,.187,.239])grip(plate,x,-.213,.023,.01);
  box(plate,black,[-.24,-.118,.023],[.074,.066,.008],.006);
  for(const [leg,sign] of [0,-1,1].entries()){
    const x=-.24+sign*.019,y=sign===0?-.1:-.132;
    const lamp=named(color("#13251d",.236,.091),"nanchang lamp leg"+leg);
    rod(plate,alloy,[x,y,.026],[x,y,.031],.009,.008,15);
    disc(plate,lamp,[x,y,.0316],.0071,18);
  }
  placard(plate,"起落架",[-.239,-.159,.026],.056);
  placard(plate,"收　放",[-.15,-.183,.028],.051);
  for(const [n,label] of ["供电","开关","校正","配平","通风","应急","灯光","调节"].entries()){
    const x=[-.24,-.179,-.102,.027,.092,.139,.187,.239][n];
    placard(plate,label,[x,-.237,.026],.034);
  }
  box(plate,alloy,[-.106,-.179,.028],[.018,.049,.013],.003);
  const handle=group(plate,"undercarriage lever",[-.106,-.181,.04]);
  rod(handle,alloy,[0,0,0],[0,-.033,.045],.006);
  rod(handle,red,[-.02,-.033,.045],[.02,-.033,.045],.015);
  for(const sign of [-1,1])rod(handle,ivory,[sign*.019,-.033,.045],[sign*.021,-.033,.045],.009);
  // The short coaming carries mechanical light wells and a printed
  // legend. Only indications backed by a simulator channel are fitted.
  box(plate,black,[0,.132,.032],[.538,.037,.019],.004);
  const channels=["FIRE","OIL","GEN","HYD","FUEL","STALL","GYRO","HOOD"];
  const words=["火警","滑油","发电","液压","余油","失速","陀螺","舱盖"];
  for(const [j,key] of channels.entries()){
    const x=(j-3.5)*.065;
    box(plate,dark,[x,.132,.043],[.062,.033,.008],.002);
    box(plate,named(color("#291d13",.36,.077),"nanchang lamp "+key),[x-.018,.132,.048],[.011,.018,.004],.0015);
    placard(plate,words[j],[x+.007,.132,.0478],.035);
  }
  for(const side of [-1,1]){
    line(plate,black,[[side*.275,.153,.002],[side*.281,.133,.034],[side*.281,-.161,.035],[side*.258,-.18,.015]],.004,7,3);
    for(const y of [-.177,.114,.151])screw(plate,side*.267,y,.029);
    for(const x of [.117,.197])screw(plate,side*x,-.172,.026);
  }
}

function reflector(root:T.Group,p:Paints<"J-12">){
  const frame=group(root,"fixed reflector sight");
  box(frame,black,[0,-.166,-.593],[.156,.072,.171],.013);
  box(frame,dark,[0,-.144,-.512],[.148,.047,.023],.006);
  for(const side of [-1,1]){
    box(frame,alloy,[side*.071,-.18,-.51],[.021,.035,.043],.003);
    screw(frame,side*.071,-.181,-.487);
    for(let j=0;j<5;j++)box(frame,ivory,[side*(.036+j*.006),-.156,-.499],[.001,.004,.001]);
    line(frame,black,[[side*.071,-.18,-.59],[side*.112,-.199,-.598],
      [side*.131,-.21,-.672]],.0046,6,4);
  }
  placard(frame,"光　环",[0,-.141,-.499],.058);
  for(const s of [-1,1]){
    grip(frame,.054*s,-.142,-.495,.012);
    rod(frame,dark,[s*.078,-.128,-.488],[s*.081,.038,-.554],.008,.0045);
    rod(frame,alloy,[s*.081,.012,-.544],[s*.063,-.151,-.636],.0038);
    rod(frame,alloy,[s*.069,-.079,-.512],[s*.087,-.079,-.512],.008,.008,14);
  }
  rod(frame,black,[0,-.147,-.557],[0,-.103,-.557],.046,.049,36);
  ring(frame,brass,[0,-.103,-.557],.049,.0028,36).rotation.x=.5*Math.PI;
  disc(frame,p.glass,[0,-.102,-.557],.044,36).rotation.x=-Math.PI*.5;
  const glass=named(p.glass.clone(),"combiner");
  glass.color.set("#9ab6a2");glass.opacity=.134;
  const lens=rect(frame,glass,[0,-.019,-.531],.161,.122);
  lens.rotation.x=-.321;
  lens.userData.optics=[.144,.107,-.034,.078,.055];
}

function consoles(root:T.Group){
  for(const s of [-1,1]){
    const q=group(root,"side console",[s*.299,-.555,-.138]);
    box(q,lip,[0,-.123,0],[.162,.238,.851],.025);
    const labels=s<0?["蓄电池","发电机","点火","通风","停机刹车"]:["仪表灯","航行灯","着陆灯","滑行灯","试车"];
    const switches=s<0?["battery","generator","engine0","vent","parking"]:["backlight","navigationLights","landingLights","taxiLights","runup"];
    for(let k=0;k<labels.length;k++){
      const z=(k-2)*.155;
      box(q,dark,[0,0,z],[.127,.019,.132],.007);
      placard(q,labels[k],[0,.01,z-.042],.062,true);
      for(const t of [-1,1]){
        const toggle=group(q,t===1?"switch "+switches[k]:"contact",[t*.022-.004,.014,z]);
        rod(toggle,alloy,[0,-.005,0],[0,.004,0],.009,.01);
        rod(toggle,alloy,[0,.004,0],[0,.023,0],.002,.0034);
        bulb(toggle,k===2?red:ivory,[0,.025,0],[.005,.008,.005],8);
        rod(q,alloy,[t*.054,.009,z+.049],[t*.054,.012,z+.049],.0027);
      }
      placard(q,"断   通",[.001,.0106,z+.043],.066,true);
      for(const v of [-1,1]){
        line(q,alloy,[[v*.048,.009,z-.028],[v*.048,.042,z-.019],[v*.048,.042,z+.019],[v*.048,.009,z+.028]],.002,6,3);
        for(const d of [-1,1])rod(q,alloy,[v*.055,.008,z+.057*d],[v*.055,.012,z+.057*d],.003,.003,7);
      }
    }
  }
  const quadrant=group(root,"quadrant",[-.219,-.54,-.216]);
  box(quadrant,black,[0,-.021,.002],[.052,.064,.211],.009);
  box(quadrant,alloy,[0,.012,.002],[.045,.004,.184],.004);
  box(quadrant,pad,[0,.015,.002],[.021,.003,.18],.004);
  for(let i=0;i<13;i++)box(quadrant,black,[.016,.015,(i-6)*.013],[i%3?.004:.009,.002,.002]);
  placard(quadrant,"油门",[.001,.013,.098],.034,true);
  const throttle=group(root,"throttle lever",[-.219,-.626,-.216]);
  rod(throttle,alloy,[0,0,0],[0,.175,-.014],.009);
  rod(throttle,black,[-.018,.18,-.017],[.044,.18,-.017],.027,.032,22);
  rod(throttle,red,[.011,.202,-.026],[.011,.214,-.026],.009);
  for(let i=0;i<6;i++)
    rod(throttle,pad,[.003+i*.007,.18,-.017],[.005+i*.007,.18,-.017],.032,.032,18);
  const flaps=group(root,"flap selector",[-.212,-.559,-.388]);
  rod(flaps,dark,[0,0,0],[0,.071,0],.005);
  box(flaps,ivory,[0,.07,0],[.047,.016,.026],.006);
  const stick=group(root,"stick pivot",[0,-.811,-.318]);
  rod(stick,lip,[0,0,0],[0,.25,.038],.022,.014);
  for(let i=0;i<7;i++)ring(stick,pad,[0,.011+i*.013,.002*i],.054-i*.004,.009,22).rotation.x=Math.PI/2;
  rod(stick,black,[0,.234,.032],[0,.389,.021],.025,.019,16);
  for(let i=0;i<9;i++)ring(stick,pad,[0,.256+i*.012,.032-i*.001],.024,.0024,22).rotation.x=Math.PI/2;
  box(stick,dark,[0,.398,.02],[.084,.063,.057],.017);
  box(stick,red,[.023,.431,.015],[.035,.018,.035],.006);
  box(stick,alloy,[0,.389,.05],[.065,.017,.004],.002);
  placard(stick,"配平",[0,.389,.053],.041);
  for(const sign of [-1,1])screw(stick,sign*.032,.403,.049);
  const trim=group(stick,"trim hat",[-.014,.407,.05]);
  rod(trim,black,[0,0,0],[0,0,.011],.011,.009,12);
  disc(trim,ivory,[0,0,.012],.007,12);
  line(stick,alloy,[[-.021,.365,-.018],[-.018,.329,-.046],[-.016,.252,-.026]],.005);
}

export class NanchangCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="J-12.pit";
    const eye=fleet["J-12"].eye_m;
    const deck=group(this.root,"cockpit structure",[-eye[1],-eye[2],-eye[0]]);
    const p=new Paints("J-12","strait",{swatch:"nanchang",body:"145",fin:"",sub:""});
    nanchangGlazing(deck,p,true);
    frame(this.root);
    instruments(this.root,p);
    reflector(this.root,p);
    consoles(this.root);
    ejectionSeat(this.root,p,[0,0,0],false,false);
    batch(this.root);
  }
}
