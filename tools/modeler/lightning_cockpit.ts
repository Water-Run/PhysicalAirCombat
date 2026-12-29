// SPDX-License-Identifier: GPL-3.0-or-later
// Lightning F.6. Shared canopy/eye stations, period British instruments.
// Face placement and panel dimensions are visual estimates, in metres.
import * as T from "three";
import {batch,box,bulb,color,disc,group,line,quad,rect,ring,rod,type V} from "./geometry";
import {named} from "./firebird_finish";
import {Lettering,onyx,plastic,grey,knob,steel,red,yellow,fastener,rotary,breaker,dial} from "./deck_fittings";
import {lightningCanopy} from "./lightning_cabin";
import {LightningFinish} from "./lightning_finish";
import shell from "../../data/shells/Lightning-F6.json";

const panel=color("#384047",.72,.253),body=color("#4d5559",.634,.294);
const rubber=color("#181d1f",.831,.07),belt=color("#948266",.79,.066),fabric=color("#646449",.84,.061);

function tub(root:T.Group,ink:Lettering){
  const floor=group(root,"pressure tub");
  box(floor,panel,[0,-.839,-.07],[.753,.044,1.653],.008);
  box(floor,body,[0,-.465,.514],[.691,.702,.068],.021);
  box(floor,panel,[0,-.52,-.83],[.684,.591,.153],.019);
  const [,,eye]=shell.eye;
  for(const sign of [-1,1]){
    const rim=shell.hood.map(([z,w,b])=>[sign*(w-.009),b-shell.eye[1],z-eye] as V);
    line(floor,rubber,rim,.017,9,2);
    for(let i=1;i<rim.length;i++){
      const a=rim[i-1],b=rim[i];
      quad(floor,body,[a,b,[sign*.359,-.811,b[2]],[sign*.359,-.811,a[2]]]);
    }
    line(floor,panel,[[sign*.304,-.357,-.723],[sign*.351,-.317,-.401],
      [sign*.391,-.295,-.061],[sign*.356,-.287,.415]],.015,8,4);
    for(let k=0;k<4;k++){
      const z=-.439+k*.196;
      rod(floor,steel,[sign*.318,-.581,z],[sign*.36,-.343,z],.012,.01,12);
      box(floor,plastic,[sign*.352,-.373,z],[.031,.061,.034],.004);
    }
    const rail=group(floor,"canopy lock",[sign*.341,-.338,-.238]);
    box(rail,grey,[0,0,0],[.033,.05,.098],.006);
    rod(rail,red,[0,0,-.031],[-sign*.041,-.011,.051],.009,.009,12);
    const grip=group(floor,"rudder pedal",[sign*.102,-.716,-.668]);
    grip.userData.side=sign;
    box(grip,grey,[0,0,0],[.128,.114,.021],.009);
    for(let i=-2;i<3;i++)box(grip,rubber,[0,i*.018,.014],[.118,.008,.007]);
    rod(grip,steel,[0,.031,0],[0,.213,-.121],.013,.017,10);
  }
  const seat=group(root,"ejection seat",[0,-.023,0]);
  box(seat,plastic,[0,-.382,.238],[.504,.829,.166],.032);
  box(seat,fabric,[0,-.349,.151],[.436,.622,.097],.023).rotation.x=.1;
  box(seat,rubber,[0,.011,.205],[.312,.201,.106],.027);
  box(seat,fabric,[0,-.663,-.098],[.462,.128,.478],.04);
  for(const s of [-1,1]){
    rod(seat,steel,[s*.211,-.793,.273],[s*.211,.081,.323],.022,.021,13);
    box(seat,belt,[s*.138,-.339,.099],[.044,.556,.015],.006).rotation.x=.1;
    box(seat,steel,[s*.138,-.407,.084],[.053,.039,.017],.003);
    line(seat,yellow,[[s*.021,.09,.117],[s*.05,.145,.123],[s*.119,.139,.144],[s*.127,.093,.166]],.009,7,5);
  }
  ink.mark(seat,"SEAT",[0,-.147,.096],.061,.013);
}

function front(root:T.Group,p:LightningFinish,ink:Lettering){
  const board=group(root,"instrument panel",[0,-.356,-.562]);
  board.rotation.x=-.107;
  box(board,plastic,[0,-.019,-.051],[.616,.424,.131],.026);
  box(board,panel,[0,-.022,.014],[.606,.406,.016],.009);
  box(board,rubber,[0,.178,-.04],[.62,.041,.193],.018);
  box(board,onyx,[0,.173,.051],[.603,.033,.028],.012);
  for(const s of [-1,1]){
    line(board,rubber,[[0,.185,.028],[s*.259,.18,.039],[s*.302,.137,.036],[s*.307,-.126,.026]],.009,9,5);
    for(let j=0;j<5;j++)fastener(board,[s*.292,.122-j*.079,.023]);
    quad(board,plastic,[[0,.184,-.041],[s*.299,.172,-.041],[s*.192,.021,-.431],[0,.09,-.562]]);
  }
  const scope=(x:number,y:number,r:number,key:string,hood=false)=>{
    const unit=group(board,"round aperture "+key,[x,y,.027]);
    rod(unit,onyx,[0,0,-.019],[0,0,.021],r*1.115,r*1.086,44);
    ring(unit,grey,[0,0,.023],r*1.04,.0033,44);
    disc(unit,named(color("#152024"),key),[0,0,.024],r,56);
    if(hood){
      rod(unit,rubber,[0,0,.02],[0,0,.061],r*1.105,r*.979,44,true);
      ring(unit,plastic,[0,0,.061],r*.981,.007,46);
    }
  };
  scope(-.15,.06,.065,"primary",true);
  scope(-.011,.055,.049,"rpm_pair");
  scope(-.011,-.068,.045,"powerplant");
  for(const [n,label]of ["RPM %","TGT x100","FF x1K"].entries()){
    for(let e=0;e<2;e++){
      const x=.166+.082*e,y=.077-.078*n;
      dial(board,label,["rpm","egt","flow"][n]+e,[x,y,.027],.031,0,n===0?110:10,n===0?11:5,true);
    }
  }
  for(const i of [0,1])ink.mark(board,"NO "+(i+1),[.166+i*.082,.129,.024],.061,.013);
  for(const [key,title,x,y,r,lo,hi] of [
    ["kts","KNOTS",.087,.073,.034,0,800],["feet","1000 FT",.088,-.016,.034,0,60],
    ["vsi","VSI",.086,-.108,.032,-8,8],["mach","MACH x10",-.26,.094,.026,0,24],
    ["g","G",-.17,-.066,.029,-4,10],["volts","VOLTS",-.097,-.081,.028,0,36],
    ["fuel","LB x100",.17,-.16,.03,0,120],["hyd0","HYD",.248,-.15,.026,0,30]
  ]as const)dial(board,title,key,[x,y,.028],r,lo,hi,key==="kts"?8:key==="g"?7:key==="vsi"?8:6);
  for(const [i,key]of ["master warning","master caution"].entries()){
    const x=(i-.5)*.061;
    box(board,named(color(i?"#402a11":"#401614"),key),[x,.134,.027],[.056,.026,.009],.003);
    ink.mark(board,i?"CAUTION":"WARN",[x,.134,.032],.047,.012);
  }
  for(const [i,s]of [0,-1,1].entries()){
    const x=-.237+s*.021,y=s===0?-.132:-.158;
    disc(board,onyx,[x,y,.025],.011,18);
    disc(board,named(color("#16271c"),"gear leg "+i),[x,y,.026],.008,18);
  }
  ink.mark(board,"U/C",[-.236,-.186,.025],.044,.014);
  const lever=group(board,"undercarriage lever",[-.166,-.15,.03]);
  rod(lever,steel,[0,0,0],[0,-.036,.064],.006);
  rod(lever,red,[-.019,-.036,.064],[.019,-.036,.064],.015,.015,16);
  for(let i=-2;i<3;i++)rotary(board,[i*.045,-.179,.027],.012,i===2?knob:grey,i*.37);
  // A small reflector and separate projection head. No modern glass HUD.
  const sight=group(root,"fixed optical sight",[0,-.159,-.552]);
  box(sight,rubber,[0,0,0],[.148,.064,.141],.014);
  rod(sight,plastic,[0,.02,0],[0,.049,0],.047,.049,34);
  disc(sight,p.visor,[0,.05,0],.043,40).rotation.x=-Math.PI*.5;
  for(const s of [-1,1]){
    rod(sight,grey,[s*.074,.004,.056],[s*.077,.178,.005],.007,.004,13);
    rod(sight,steel,[s*.071,.01,-.049],[s*.077,.112,.023],.004,.003,9);
    rotary(sight,[s*.041,.001,.071],.009,grey,.31*s);
  }
  const cover=named(p.glass.clone(),"combiner");cover.opacity=.119;
  const glass=rect(sight,cover,[0,.117,.022],.151,.113);
  glass.rotation.x=-.286;glass.userData.optics=[.139,.102,-.042,.073,.055];
}

function controls(root:T.Group,ink:Lettering){
  for(const s of [-1,1]){
    const bank=group(root,"side console",[s*.296,-.58,-.068]);
    box(bank,panel,[0,-.089,0],[.155,.182,.894],.017);
    const rack=group(bank,"control banks",[0,.011,0]);
    rack.rotation.x=-Math.PI/2;
    const words=s<0?["POWER","START","THROTTLES","AIR","PARK"]:["LIGHTS","PANEL","VENT","COM","NAV"];
    for(let j=0;j<5;j++){
      const y=(2-j)*.159;
      box(rack,j%2?grey:plastic,[0,y,0],[.143,.151,.018],.005);
      ink.mark(rack,words[j],[0,y+.053,.011],.096,.014);
      for(const k of [-1,1]){
        const name=s<0?(j===0?(k<0?"battery":"generator"):j===1?"engine"+(k<0?0:1):j===4&&k===1?"parking":""):
          j===0?(k<0?"landingLights":"taxiLights"):j===1?(k<0?"backlight":"navigationLights"):j===2&&k<0?"vent":"";
        if(s<0&&j===2)box(rack,onyx,[k*.029,y-.017,.012],[.019,.093,.009]);
        else if(name)breaker(rack,[k*.029,y-.006,.014],name,knob);
        else rotary(rack,[k*.029,y-.009,.011],.017,grey,j*.71);
        fastener(rack,[k*.058,y-.061,.011]);
      }
    }
  }
  for(let e=0;e<2;e++){
    const lever=group(root,"throttle lever",[-.325+e*.058,-.611,-.068]);
    lever.userData.engine=e;
    rod(lever,steel,[0,0,0],[0,.123,0],.009);
    rod(lever,onyx,[-.021,.132,0],[.021,.132,0],.026,.026,19);
    ink.mark(lever,String(e+1),[0,.132,.027],.018,.015);
  }
  const stick=group(root,"stick pivot",[0,-.801,-.29]);
  rod(stick,grey,[0,0,0],[0,.327,.014],.018,.013,18);
  for(let i=0;i<8;i++)ring(stick,rubber,[0,.017+i*.012,0],.044-i*.002,.008,24).rotation.x=Math.PI/2;
  rod(stick,rubber,[0,.276,.008],[0,.405,.003],.023,.022,16);
  box(stick,plastic,[0,.397,.01],[.085,.062,.057],.012);
  bulb(stick,red,[.023,.427,.019],[.015,.011,.012],10);
  const hat=group(stick,"trim hat",[-.017,.408,.042]);
  rod(hat,knob,[0,0,0],[0,0,.018],.008,.012,14);
  for(const [x,id] of [[-.195,"flap selector"],[.204,"speed brake lever"]] as const){
    const lever=group(root,id,[x,-.566,-.391]);
    box(root,panel,[x,-.59,-.391],[.058,.072,.129],.009);
    box(root,rubber,[x,-.552,-.391],[.022,.009,.109],.003);
    rod(lever,steel,[0,0,0],[0,.079,0],.007);
    box(lever,x<0?knob:yellow,[0,.085,0],[.031,.029,.052],.007);
  }
}

export class LightningCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="Lightning-F6.pit";
    const finish=new LightningFinish(),ink=new Lettering();
    const [x,y,z]=shell.eye;
    lightningCanopy(group(this.root,"cockpit structure",[-x,-y,-z]),finish,[],true);
    tub(this.root,ink);
    front(this.root,finish,ink);
    controls(this.root,ink);
    batch(this.root);
  }
}
