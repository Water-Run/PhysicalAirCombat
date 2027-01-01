// SPDX-License-Identifier: GPL-3.0-or-later
// Original ACES-family seat, crew and rear avionics bay. All dimensions
// here are visual fits. The escape sequence uses the dynamics profile.
import * as T from "three";
import {box,bulb,color,group,line,loft,ring,rod,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";

const black=color("#171d21",.724,.135);
const dark=color("#242d32",.552,.236);
const aluminum=color("#889398",.331,.68);
const phosphate=color("#4e5759",.568,.496);
const pack=color("#50553f",.834,.053);
const dry=color("#81816a",.747,.082);
const web=color("#6c7058",.875,.031);
const oxide=color("#3b454a",.436,.468);
const oxygen=color("#405140",.61,.257);
const label=color("#d6d5bc",.719,.065);
const safing=color("#dfae3f",.556,.287);
const visor=color("#121c26",.091,.52);
const helmet=color("#9ea6a8",.428,.165);

export function eagleSeat(parent:T.Group,eye:V,crew=true){
  const chair=group(parent,"ejection seat",eye);
  const rails=group(chair,"catapult carriage");
  const slope=.194;
  for(const s of [-1,1]){
    const x=s*.209;
    const guide:V=[x,-.318,.298];
    box(rails,phosphate,guide,[.043,1.063,.065],.006).rotation.x=slope;
    box(rails,black,[x,-.311,.259],[.028,1.04,.024],.004).rotation.x=slope;
    rod(rails,aluminum,[x,-.839,.283],[x,.153,.475],.011,.011,14);
    for(let k=0;k<4;k++){
      const y=-.675+k*.21;
      const z=.313+.19*(y+.318);
      rod(rails,black,[x-.032,y,z],[x+.032,y,z],.023,.023,12);
      rod(rails,aluminum,[x-.04,y,z],[x+.04,y,z],.009,.009,12);
    }
    box(chair,black,[s*.227,-.583,-.075],[.053,.218,.476],.024);
    box(chair,pack,[s*.227,-.468,-.11],[.048,.051,.286],.012);
    const bottle=group(chair,"survival pack",[s*.245,-.318,.178]);
    rod(bottle,oxygen,[0,-.202,0],[0,.09,0],.034,.034,22);
    bulb(bottle,oxygen,[0,.089,0],[.034,.036,.034],16);
    rod(bottle,aluminum,[0,.112,0],[0,.147,0],.013,.012,16);
    for(const y of [-.146,-.013])rod(bottle,dark,[0,y-.009,0],[0,y+.009,0],.037,.037,20);
    // The F-15 seat has side handles, not a pull loop across the top
    // of the headbox. The yellow grip has separate retaining brackets.
    const release=group(chair,"seat release",[s*.24,-.515,-.202]);
    line(release,safing,[[0,-.097,-.074],[0,.031,-.078],[0,.042,.054],[0,-.091,.064]],.014,10,6);
    for(let k=0;k<4;k++){
      const z=-.054+.027*k;
      rod(release,black,[0,.049,z],[0,.052,z+.011],.014,.014,8);
    }
    for(const z of [-.074,.064])box(release,oxide,[0,-.09,z],[.049,.048,.039],.01);
  }
  box(chair,black,[0,-.383,.216],[.452,.775,.127],.038).rotation.x=slope;
  box(chair,pack,[0,-.397,.112],[.426,.627,.106],.032).rotation.x=slope;
  box(chair,oxide,[0,-.699,-.128],[.477,.14,.566],.033);
  box(chair,web,[0,-.621,-.12],[.453,.107,.51],.049);
  const head=group(chair,"headrest",[0,.026,.279]);
  head.rotation.x=slope;
  box(head,black,[0,.028,.024],[.391,.318,.236],.022);
  box(head,dark,[0,.164,.048],[.398,.054,.221],.011);
  box(head,pack,[0,.017,-.116],[.312,.168,.08],.024);
  for(const s of [-1,1]){
    const x=s*.199;
    box(head,oxide,[x,.031,.014],[.026,.199,.196],.009);
    box(head,label,[s*.217,.025,.012],[.003,.047,.109],.002);
    for(let i=0;i<4;i++)box(head,dark,[s*.219,.01+.009*i,.012],[.001,.002,.094]);
    const corner:V=[s*.169,.183,-.016];
    rod(head,aluminum,corner,[s*.193,.225,.018],.009,.006);
    box(head,dark,[s*.193,.227,.027],[.025,.022,.058],.005);
    rod(head,black,[s*.173,.139,.001],[s*.202,.181,.112],.008,.008);
    for(const z of [-.061,.08])for(const y of [-.034,.104])
      rod(head,aluminum,[x,y,z],[s*.216,y,z],.006,.006,8);
  }
  for(let j=0;j<7;j++)box(head,oxide,[.036*(j-3),.193,.05],[.011,.012,.153],.002);
  if(crew)eaglePilot(chair);
}

function eaglePilot(parent:T.Group){
  const pilot=group(parent,"crew member");
  // Seated centre, upper arms, forearms, knees and ankles are local
  // landmarks. Knees clear the lower console and both feet reach pedals.
  bulb(pilot,pack,[0,-.371,-.039],[.213,.296,.162],22);
  bulb(pilot,web,[0,-.53,-.093],[.212,.121,.16],20);
  rod(pilot,black,[0,-.142,.024],[0,-.081,.016],.083,.088,16);
  for(const s of [-1,1]){
    const shoulder:V=[s*.172,-.2,.003];
    const elbow:V=[s*.247,-.409,-.154];
    const wrist:V=[s<0?-.289:.054,-.401,s<0?-.405:-.396];
    const knee:V=[s*.166,-.445,-.491];
    bulb(pilot,pack,shoulder,[.081,.096,.095],16);
    rod(pilot,pack,shoulder,elbow,.079,.06,14);
    bulb(pilot,pack,elbow,[.061,.061,.063],16);
    rod(pilot,pack,elbow,wrist,.061,.043,14);
    bulb(pilot,black,wrist,[.045,.059,.065],16);
    rod(pilot,pack,[s*.113,-.561,-.102],knee,.095,.079,16);
    rod(pilot,pack,knee,[s*.131,-.827,-.62],.078,.052,14);
    // The knee closes both trouser tubes.
    bulb(pilot,pack,knee,[.081,.081,.081],14);
    box(pilot,black,[s*.132,-.843,-.664],[.097,.118,.188],.03);
    const belt=group(pilot,"shoulder webbing");
    line(belt,dry,[[s*.12,-.119,.192],[s*.145,-.122,-.032],[s*.134,-.19,-.119],
      [s*.098,-.36,-.184],[s*.068,-.508,-.186]],.022,8,4);
    box(belt,aluminum,[s*.132,-.21,-.139],[.056,.059,.017],.004);
    box(belt,black,[s*.132,-.21,-.149],[.039,.037,.01],.002);
    for(const j of [0,1,2])rod(belt,web,[s*.197,-.297-j*.024,-.055],[s*.191,-.315-j*.024,-.118],.007);
  }
  box(pilot,oxide,[0,-.5,-.192],[.127,.07,.025],.009);
  const shell=group(pilot,"flight helmet",[0,-.005,.021]);
  const sections:Station[]=[[-.139,.066,-.052,.064],[-.115,.098,-.077,.103],[-.044,.135,-.109,.14],
    [.035,.141,-.124,.143],[.097,.107,-.087,.124],[.138,.056,-.041,.091],[.146,.004,.003,.026]];
  loft(shell,helmet,smoothLoft(sections,4),38);
  bulb(shell,visor,[0,.018,-.089],[.134,.08,.089],36);
  for(const s of [-1,1]){
    bulb(shell,dark,[s*.122,-.04,.024],[.024,.066,.059],16);
    rod(shell,phosphate,[s*.104,-.012,-.109],[s*.124,.025,.025],.006,.011);
    rod(shell,aluminum,[s*.141,-.043,0],[s*.15,-.043,0],.011,.011,12);
    line(shell,black,[[s*.12,-.054,.024],[s*.096,-.081,-.076],[s*.06,-.093,-.122]],.008);
    box(shell,label,[s*.113,.067,.047],[.006,.041,.046],.004).rotation.z=-s*.5;
  }
  bulb(shell,oxygen,[0,-.066,-.127],[.074,.069,.074],20);
  rod(shell,oxide,[0,-.081,-.151],[0,-.117,-.193],.048,.035,20);
  const path:V[]=[[0,-.121,-.19],[.031,-.162,-.234],[.146,-.192,-.217],[.2,-.275,-.163],[.18,-.353,-.166]];
  line(shell,oxygen,path,.017,12,7);
  const hose=new T.CatmullRomCurve3(path.map(v=>new T.Vector3(...v)));
  for(let i=1;i<27;i++){
    const t=i/28;
    const p=hose.getPointAt(t),a=hose.getTangentAt(t);
    const loop=ring(shell,black,p.toArray() as V,.018,.0021,12);
    loop.quaternion.setFromUnitVectors(new T.Vector3(0,0,1),a);
  }
}

export function aftBay(parent:T.Group){
  const bay=group(parent,"avionics bay");
  const floor=color("#9aa7a8",.536,.292);
  box(bay,floor,[0,.654,-5.118],[.694,.054,1.32],.009);
  box(bay,dark,[0,.862,-5.708],[.708,.454,.046],.017);
  for(const s of [-1,1]){
    const shelf=group(bay,"rack",[s*.187,.676,-5.162]);
    for(const x of [-.139,.139])rod(shelf,phosphate,[x,0,-.491],[x,0,.467],.012,.012,12);
    for(const z of [-.326,-.12,.096,.305]){
      const h=.223+.028*Math.sin(z*12.);
      box(shelf,dark,[0,h/2,z],[.23,h,.182],.013);
      box(shelf,black,[0,h,z],[.208,.016,.153],.004);
      for(let i=-4;i<=4;i++)box(shelf,oxide,[.02*i,h+.013,z],[.006,.011,.131],.001);
      for(const x of [-.09,.09])rod(shelf,aluminum,[x,h+.008,z-.054],[x,h+.008,z+.054],.005,.005,8);
      box(shelf,label,[0,h+.021,z-.021],[.062,.004,.029]);
    }
    for(let i=0;i<3;i++){
      const x=s*(.317-.018*i);
      line(bay,i===1?phosphate:black,[[x,.974,-5.669],[x,.844,-5.459],
        [x,.833,-5.123],[x,.903,-4.87],[x,.968,-4.718]],.009,8,5);
    }
    for(let j=0;j<8;j++)rod(bay,oxide,[s*.337,.856,-5.56+.106*j],[s*.342,.896,-5.56+.106*j],.017);
  }
  for(let k=0;k<4;k++){
    const loc:V=[0,.972,-5.566+.264*k];
    rod(bay,aluminum,[-.34,loc[1],loc[2]],[.34,loc[1],loc[2]],.008);
  }
}
