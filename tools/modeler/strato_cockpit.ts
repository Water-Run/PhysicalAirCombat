// SPDX-License-Identifier: GPL-3.0-or-later
// Flight deck of the TF33-powered model, not the proposed replacement
// cockpit. Four rows of eight independent engine instruments and levers
// follow the physical order of the pods from left to right.
import * as T from "three";
import {batch,box,bulb,color,disc,group,line,rect,ring,rod,type V} from "./geometry";
import {pressureHull} from "./strato";
import {StratofortressFinish} from "./strato_finish";
import {named} from "./firebird_finish";
import {Lettering,onyx,plastic,grey,steel,knob,alum,yellow,red,fastener,rotary,controls,
        dial,chair,gearLever,breaker} from "./deck_fittings";
import fleet from "../../data/fleet.json";
import shell from "../../data/shells/B-52H.json";

const upper=color("#4a4f50",.568,.392),greyGreen=color("#74817e",.535,.214);
const linen=color("#697056",.897,.068),consolePaint=color("#393f3c",.572,.194);
const dark=color("#272a2c",.814,.079),tube=color("#514d44",.515,.731);
const panels=color("#373836",.62,.179);
const motors=fleet["B-52H"].engines.map((e,unit)=>({unit,x:e.point[1]})).sort((a,b)=>a.x-b.x);
const strato=() => named(color("#273230",.21,.15),"rpm_pair");

function blackBox(p:T.Group,x:number,y:number,z:number,w:number,h:number,kind:string,ink:Lettering){
  const d=group(p,"repeater "+kind,[x,y,z]);
  box(d,plastic,[0,0,-.039],[w+.04,h+.047,.106],.019);
  box(d,upper,[0,0,.013],[w+.031,h+.037,.015],.006);
  box(d,onyx,[0,0,.018],[w+.008,h+.014,.01],.004);
  rect(d,kind==="rpm_pair"?strato():named(color("#23292b"),kind),[0,0,.024],w,h);
  for(const i of [-1,1])for(const j of [-1,1]){
    fastener(d,[i*(w/2+.008),j*(h/2+.009),.021]);
    rotary(d,[i*(w/2-.009),j*(h/2+.016),.022],.0062,grey);
  }
  ink.mark(d,kind==="primary"?"ATT":"NAVIGATION",[0,-h/2-.012,.022],.084,.009);
}

function centre(p:T.Group,ink:Lettering){
  const panel=group(p,"TF33 engine instrument bank",[0,.778,-17.453]);
  panel.rotation.x=-.127;
  box(panel,greyGreen,[0,0,-.026],[.652,.364,.053],.009);
  for(let k=0;k<4;k++){
    box(panel,k===0?steel:upper,[0,.124-.081*k,.001],[.638,.079,.003],.003);
    const key=["n1","rpm","egt","flow"][k];
    const title=["N1 %","N2 %","EGT","FF"][k];
    for(const [n,{unit}] of motors.entries()){
      const x=(n-3.5)*.077;
      dial(panel,title,key+unit,[x,.125-.081*k,.008],.0317,0,[110,110,10,10][k],k<2?11:5,true,true);
      if(k===3)ink.mark(panel,String(n+1),[x,-.16,.005],.014,.012);
    }
    for(const sign of [-1,1])fastener(panel,[sign*.316,.111-.081*k,.006]);
  }
  const quadrant=group(p,"eight lever pedestal",[0,.594,-16.879]);
  box(quadrant,upper,[0,-.118,.254],[.392,.341,1.17],.035);
  box(quadrant,plastic,[0,.004,-.095],[.409,.21,.517],.048);
  rod(quadrant,dark,[-.177,.054,-.084],[.177,.054,-.084],.122,.122,52);
  for(const [i,{unit}] of motors.entries()){
    const lane=(i-3.5)*.0345;
    const lever=group(quadrant,"throttle lever",[lane,.05,-.084]);
    lever.userData.engine=unit;
    const reach=.215+(3.5-Math.abs(3.5-i))*.0175;
    const tip:V=[lane*.136,reach,-.029];
    rod(lever,steel,[0,.02,0],tip,.009,.007,12);
    rod(lever,knob,[tip[0],reach-.004,.0],[tip[0],reach+.035,-.04],.014,.015,14);
    const label=ink.mark(lever,String(i+1),[tip[0],reach+.013,.003],.021,.021,"#171b1c","#c5bba5");
    label.rotation.x=-.68;
    const rib=lane+.0172;
    rod(quadrant,alum,[rib-.004,.056,-.084],[rib+.004,.056,-.084],.132,.132,30);
    const cutoff=group(quadrant,"switch engine"+unit,[lane,.111,.132]);
    rod(cutoff,alum,[0,.0,0],[0,.045,0],.0053);
    box(cutoff,i===0||i===7?red:plastic,[0,.051,0],[.018,.02,.031],.004);
  }
  for(const s of [-1,1]){
    const lever=group(quadrant,s<0?"flap selector":"speed brake lever",[s*.167,.081,-.056]);
    rod(lever,tube,[0,0,0],[0,.137,.101],.009);
    box(lever,s<0?knob:yellow,[0,.145,.109],[.042,.029,.071],.009);
    for(let j=0;j<12;j++){
      const a=j*.154-.88;
      box(quadrant,knob,[s*.152,.062+.14*Math.cos(a),-.08+.14*Math.sin(a)],
        [.009,.003,.003]).rotation.x=a;
    }
  }
  const shelf=group(quadrant,"interphone and trim",[0,.056,.428]);
  shelf.rotation.x=-Math.PI/2;
  box(shelf,consolePaint,[0,0,-.006],[.381,.508,.026],.011);
  for(let i=-1;i<=1;i++)for(let k=0;k<4;k++){
    const x=i*.119,y=.18-k*.125;
    box(shelf,panels,[x,y,.014],[.113,.117,.016],.006);
    for(const sign of [-1,1]){
      rotary(shelf,[x+sign*.027,y+.005,.026],.013,k%2?grey:knob);
      breaker(shelf,[x+sign*.021,y-.031,.025],"",plastic);
    }
    ink.mark(shelf,["TRIM","ICS","RADIO","MONITOR"][k],[x,y+.039,.024],.082,.012);
  }
}

function pilots(root:T.Group,ink:Lettering){
  const panel=group(root,"upper instrument panel",[0,.681,-17.585]);
  panel.rotation.x=-.127;
  box(panel,consolePaint,[0,0,-.009],[1.956,.596,.204],.022);
  box(panel,dark,[0,.298,.013],[2.008,.061,.324],.021);
  box(panel,plastic,[0,.313,.093],[.744,.032,.36],.011);
  for(let i=0;i<16;i++)box(panel,grey,[(i-7.5)*.042,.331,.033],[.023,.005,.082],.002);
  for(const sign of [-1,1]){
    const x=sign*.494;
    const seat=group(root,sign<0?"ejection seat":"first officer station");
    chair(seat,x,.27,-16.707,linen,true);
    controls(root,[x,.281,-17.218],sign,false,ink);
    const panelWing=group(panel,"pilot instruments",[x,0,.107]);
    box(panelWing,upper,[sign*.144,.036,-.006],[.606,.479,.032],.012);
    blackBox(panelWing,0,.143,.017,.241,.182,"rpm_pair",ink);
    for(let n=0;n<3;n++){
      const x1=sign*(.204+n*.101);
      if(n===1){
        const bezel=group(panelWing,"flight director",[x1,.144,.038]);
        rod(bezel,onyx,[0,0,-.023],[0,0,.008],.053,.053,32);
        disc(bezel,named(color("#143850"),"primary"),[0,0,.01],.046,42);
        ring(bezel,plastic,[0,0,.01],.046,.004,36);
        disc(panelWing,named(color("#101815"),"powerplant"),[x1,.011,.046],.047,36);
        ring(panelWing,plastic,[x1,.011,.046],.048,.004,36);
      }else{
        dial(panelWing,n?"1000 FT":"KNOTS",n?"feet":"kts",[x1,.146,.028],.042,0,n?60:550,n?6:11);
        dial(panelWing,n?"VSI":"MACH",n?"vsi":"mach",[x1,.024,.029],.038,n?-6:0,n?6:12,6);
      }
      dial(panelWing,["CABIN","G","HYD"][n],["cabin","g","hyd"+(sign<0?0:1)][n],
        [x1,-.089,.029],.036,n===1?-2:0,n===0?16:n===1?4:30,6);
      rotary(panelWing,[x1,-.17,.026],.014,plastic);
    }
    for(let k=-1;k<=1;k++){
      dial(panelWing,["CLOCK","FUEL","VOLTS"][k+1],["clock","heavy_fuel","volts"][k+1],
        [k*.089,-.037,.027],.035,0,[60,340,36][k+1],6);
      box(panelWing,dark,[k*.087,-.139,.025],[.078,.104,.038],.005);
      ink.mark(panelWing,["AUX","MAIN","TEST"][k+1],[k*.087,-.108,.045],.052,.013);
      rotary(panelWing,[k*.087,-.155,.048],.015,grey);
    }
    for(let j=0;j<6;j++){
      const x2=sign*(.173+.046*j);
      box(panelWing,onyx,[x2,.241,.034],[.04,.027,.019],.003);
      ink.mark(panelWing,["PWR","GEN","FUEL","HYD","OIL","FIRE"][j],
        [x2,.241,.045],.034,.011,"#efe5d0",j===5?"#792220":"#473b28");
    }
    const ledge=group(root,"window console",[sign*1.048,.659,-16.849]);
    ledge.rotation.x=-Math.PI/2;
    box(ledge,upper,[0,0,-.057],[.261,1.254,.11],.015);
    for(let row=0;row<5;row++){
      const section=group(ledge,"control bank",[0,(row-2)*.213,0]);
      box(section,panels,[0,0,0],[.242,.195,.019],.007);
      for(let j=0;j<4;j++){
        const x1=(j-1.5)*.054;
        rotary(section,[x1,.037,.014],.013,j===2?knob:grey);
        breaker(section,[x1,-.025,.015],row==0?["generator","battery","navigationLights","panelLights"][j]:"");
      }
      ink.mark(section,["AUXILIARY","LIGHTS","ELECTRIC","AIR","COMMS"][row],[0,.074,.012],.122,.014);
    }
    box(root,greyGreen,[sign*1.166,.592,-16.75],[.092,.733,1.511],.027);
  }
  gearLever(panel,[-.268,-.149,.125],ink);
  dial(panel,"FLAPS","flaps",[.268,-.153,.132],.045,0,40,8);
  centre(root,ink);
}

function station(root:T.Group,ink:Lettering,x:number,y:number,z:number,index:number){
  const desk=group(root,"crew station "+index,[x,y,z]);
  // Operator console and the pale rails on the edge of each dark hood.
  const board=group(desk,"station displays",[0,-.259,-.649]);
  board.rotation.x=-.238;
  box(board,consolePaint,[0,0,-.079],[.847,.56,.155],.018);
  for(const sign of [-1,1]){
    blackBox(board,sign*.157,.067,0.,.242,.22,sign<0?"rpm_pair":"powerplant",ink);
    for(let i=0;i<5;i++){
      const at:V=[sign*.353,.177-.076*i,.016];
      if(i%2)breaker(board,at,"");
      else rotary(board,at,.019,grey);
    }
    for(let k=0;k<6;k++){
      const u=sign*(.047+.046*k);
      box(board,onyx,[u,-.116,.0],[.041,.049,.024],.004);
      box(board,k===0?yellow:steel,[u,-.108,.017],[.027,.02,.008],.003);
    }
  }
  ink.mark(board,["NAVIGATION","ROUTE MONITOR","AFT STATION"][index-2],[0,.226,.008],.264,.024);
  const tray=group(desk,"operator keyboard",[0,-.475,-.426]);
  tray.rotation.x=-Math.PI/2;
  box(tray,upper,[0,0,-.018],[.822,.302,.066],.013);
  for(let k=0;k<5;k++)for(let i=0;i<12;i++){
    const point:V=[(i-5.5)*.041,.101-k*.048,.021];
    box(tray,k===4?steel:onyx,point,[.037,.041,.017],.004);
    ink.mark(tray,String.fromCharCode(65+(i+12*k)%26),[point[0],point[1],.03],.015,.016);
  }
  for(const sign of [-1,1]){
    ring(tray,plastic,[sign*.322,0,.016],.047,.007,26);
    bulb(tray,alum,[sign*.322,0,.029],[.036,.036,.036],16);
    for(const v of [-1,1])rotary(tray,[sign*.322,v*.088,.018],.014,knob);
  }
  const support=group(desk,"crew chair",[0,-.885,.062]);
  support.scale.set(.92,.83,.94);
  chair(support,0,0,0,linen,true);
  for(const side of [-1,1]){
    rod(desk,steel,[side*.297,-.718,.262],[side*.297,.172,.34],.024,.019);
    box(desk,greyGreen,[side*.274,-.188,.341],[.067,.714,.055],.013);
    line(desk,tube,[[side*.29,.179,.33],[side*.317,.24,.248],[side*.278,.234,.175]],.011,8,4);
  }
}

function shellDetail(root:T.Group,ink:Lettering){
  const z=shell.eye[2];
  box(root,upper,[0,.278,z+1.314],[2.385,.054,4.922]);
  box(root,upper,[0,-.919,z+1.769],[2.012,.074,3.9]);
  box(root,greyGreen,[0,.15,z+3.917],[2.314,2.171,.081],.021);
  box(root,greyGreen,[0,-.461,-16.812],[2.02,1.76,.136],.049);
  box(root,upper,[0,.604,-18.073],[1.927,.627,.692],.033);
  for(const side of [-1,1]){
    // Side wiring bundles are offset from the two seats on the
    // lower floor. Keep the centre line free for the aisle.
    box(root,panels,[side*.989,-.357,-15.662],[.081,1.19,2.492],.022);
    for(let n=0;n<6;n++){
      const yy=.037+n*.031;
      line(root,n%2?tube:plastic,[[side*.89,yy,-16.729],[side*.9,yy,-16.436],
        [side*.918,yy,-15.141],[side*.91,yy-.166,-14.75]],.012,8,4);
    }
    for(let k=0;k<6;k++){
      const rail=group(root,"rack",[side*.954,.863,-15.814+.407*k]);
      rail.rotation.y=-side*Math.PI/2;
      box(rail,upper,[0,0,-.051],[.408,1.047,.253],.019);
      for(let n=0;n<6;n++){
        const y=(n-2.5)*.166;
        box(rail,panels,[0,y,.069],[.38,.154,.041],.008);
        for(let i=0;i<7;i++)breaker(rail,[(i-3)*.043,y,.093],"",i%3?grey:knob);
        for(const a of [-1,1])fastener(rail,[a*.171,y+.047,.094]);
        ink.mark(rail,["COM","ELECTRICAL","GENERATOR","BATTERY","PANEL","AUXILIARY"][n],[0,y+.046,.092],.199,.018);
      }
    }
  }
  const system=group(root,"overhead bus panel",[0,1.689,-16.792]);
  system.rotation.x=.5*Math.PI;
  box(system,consolePaint,[0,0,-.029],[.272,1.066,.107],.014);
  for(let j=0;j<7;j++){
    box(system,dark,[0,j*.142-.421,.034],[.253,.129,.024],.006);
    for(let k=0;k<6;k++)breaker(system,[(k-2.5)*.038,j*.142-.445,.048],"",knob);
    ink.mark(system,["START","APU","GEN","ELECTRIC","PANEL","HEAT","CABIN"][j],
      [0,j*.142-.39,.049],.14,.018);
  }
}

export class StratoCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="B-52H.pit";
    const ink=new Lettering(),finish=new StratofortressFinish();
    const [x,y,z]=shell.eye;
    const s=group(this.root,"cockpit structure",[-x,-y,-z]);
    pressureHull(s,finish);
    shellDetail(s,ink);
    pilots(s,ink);
    station(s,ink,-.528,-.192,-15.83,2);
    station(s,ink,.528,-.192,-15.83,3);
    station(s,ink,0,1.035,-14.146,4);
    batch(this.root);
  }
}
