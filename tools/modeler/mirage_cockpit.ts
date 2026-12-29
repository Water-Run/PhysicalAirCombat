// SPDX-License-Identifier: GPL-3.0-or-later
// Independent 2000-5EI flight deck. Metres from the design eye, right / up /
// aft. The elevated head-level display and the three lower screens are
// distinct apertures. Register legends and other fitted furniture separately
// from live input, pressure, turbine, collimator and instrument channels.
import * as T from "three";
import {batch,box,bulb,canvas,color,disc,group,lerp,line,loft,quad,rect,ring,rod,
  tau,texture,type V,type Station} from "./geometry";
import {Sight} from "./sight";
import {mirageGlass} from "./mirage_glass";
import {MirageFinish,bodyUV} from "./mirage_finish";
import shell from "../../data/shells/Mirage-2000-5.json";

const named=(material:T.MeshStandardMaterial,label:string)=>{
  material.name=label;
  material.userData.dynamic=true;
  return material;
};
const material=(tone:string,rough=.613,metal=.152)=>color(tone,rough,metal);
const charcoal=material("#181d22"),face=material("#2e3539"),lampOff=material("#22272a",.335,.331);
const rubber=material("#101418",.876,.06),grey=material("#59676f"),alloy=material("#737e82",.408,.672);
const white=material("#d7d6c9",.516,.291),pale=material("#b2b8b3"),maroon=material("#8b3328");
const amber=material("#b38238",.394,.163),sand=material("#c2af74"),safety=material("#e5c64e");
const shade=material("#15191e",.916,.023),surround=material("#2b3034",.863,.075);
const masterWarn=named(material("#4a2722",.621),"master warning");
const masterCaut=named(material("#504023",.621),"master caution");
const green=named(material("#224834",.522,.139),"green lights");

class LegendSheet{
  readonly c=canvas(2048,4096);
  readonly material=named(new T.MeshStandardMaterial({map:texture(this.c,8),
    roughness:.759,metalness:.061,side:T.DoubleSide}),"legend");
  readonly ids=new Map<string,number>();
  print(owner:T.Group,label:string,where:V,width:number,height:number,fill="#d9ddcf",base="#242a2e"){
    const key=label+"|"+fill+"|"+base;
    let n=this.ids.get(key);
    if(n===undefined){
      n=this.ids.size;
      if(n>=256)throw Error("Mirage engraving sheet full");
      this.ids.set(key,n);
      const c=this.c,x=(n%4)*512,y=Math.floor(n/4)*64;
      c.fillStyle=base;c.fillRect(x,y,512,64);
      c.fillStyle=fill;c.textAlign="center";c.textBaseline="middle";
      c.font="bold 47px Arial, sans-serif";
      const f=.891*512/c.measureText(label).width;
      c.save();c.translate(x+256,y+34);c.scale(f,1);
      c.fillText(label,0,0);c.restore();
    }
    const glyph=rect(owner,this.material,where,width,height);
    const uv=glyph.geometry.attributes.uv;
    for(let j=0;j<uv.count;j++)uv.setXY(j,((n%4)+.007+.986*uv.getX(j))/4,
      1.-(Math.floor(n/4)+.037+.926*(1.-uv.getY(j)))/64);
    return glyph;
  }
}

function fastener(owner:T.Group,q:V,r=.0035,bright=false){
  const [x,y,z]=q;
  rod(owner,bright?alloy:charcoal,[x,y,z-.0012],[x,y,z+.0012],r,r*.871,10);
  box(owner,rubber,[x,y,z+.00127],[r*1.318,.00065,.00031]).rotation.z=(x+y)*26.;
}
function knob(owner:T.Group,at:V,r:number,depth=.017,red=false){
  const [x,y,z]=at;
  rod(owner,alloy,at,[x,y,z+.003],r*1.13,r*1.093,16);
  rod(owner,red?maroon:charcoal,[x,y,z+.003],[x,y,z+depth],r,r*.964,24);
  for(let k=0;k<11;k++){
    const a=tau*k/11,b=x+Math.cos(a)*r,d=y+Math.sin(a)*r;
    rod(owner,red?maroon:face,[b,d,z+.003],[b,d,z+depth-.002],r*.103,r*.101,5);
  }
  const angle=x*6.1+y*3.7;
  const atMark:V=[x+.486*r*Math.sin(angle),y+.486*r*Math.cos(angle),z+depth+.0005];
  box(owner,white,atMark,[r*.121,r*.716,.0008]).rotation.z=-angle;
}
function toggle(owner:T.Group,at:V,key="",red=false){
  const [x,y,z]=at;
  rod(owner,alloy,[x,y,z-.001],[x,y,z+.003],.0068,.0056,8);
  rod(owner,rubber,[x,y,z+.0029],[x,y,z+.0051],.0043,.004,9);
  const stem=key?group(owner,"switch "+key,[x,y,z+.004]):owner;
  const a:V=key?[0,0,0]:[x,y,z+.004];
  const b:V=key?[0,0,.016]:[x,y+.007,z+.019];
  rod(stem,alloy,a,b,.0025,.0019,8);
  rod(stem,red?maroon:white,b,[b[0],b[1],b[2]+.007],.0036,.0036,10);
  if(key)stem.rotation.x=.487;
}
function faceplate(owner:T.Group,c:LegendSheet,x:number,y:number,z:number,w:number,h:number,title:string){
  box(owner,face,[x,y,z-.006],[w,h,.011],.003);
  for(const s of [-1,1])for(const j of [-1,1])fastener(owner,[x+s*(w*.5-.005),y+j*(h*.5-.005),z],.0029,true);
  if(title)c.print(owner,title,[x,y+h*.5-.008,z+.0004],Math.min(w-.02,.0067*title.length),.01);
}

function display(owner:T.Group,c:LegendSheet,name:string,at:V,edge:number,side=0,top=false){
  const unit=group(owner,"display "+name,at);
  unit.rotation.set(top?-.088:-.143,-side*.152,0,"YXZ");
  const r=edge*.5;
  box(unit,surround,[0,0,-.029],[edge+.061,edge+.064,.062],.009);
  box(unit,face,[0,0,.003],[edge+.049,edge+.049,.01],.004);
  box(unit,rubber,[0,0,.008],[edge+.009,edge+.009,.008],.003);
  rect(unit,named(material("#071817",.376,.144),name),[0,0,.0127],edge,edge);
  for(const sign of [-1,1]){
    for(const k of [-1,1])fastener(unit,[sign*(r+.019),k*(r+.018),.009],.0044,true);
    box(unit,grey,[sign*(r+.003),0,.013],[.0021,edge+.003,.0013]);
    box(unit,grey,[0,sign*(r+.003),.013],[edge+.003,.0021,.0013]);
    for(let j=-2;j<=2;j++){
      const d=.177*edge*j;
      if(!top){
        for(const u of [0,1]){
          const x=u?sign*(r+.014):d,y=u?d:sign*(r+.014);
          box(unit,rubber,[x,y,.012],u?[.013,.018,.008]:[.018,.013,.008],.002);
          box(unit,u?charcoal:face,[x,y,.016],u?[.011,.016,.004]:[.016,.011,.004],.001);
          box(unit,white,[x,y,.0183],u?[.005,.0014,.0005]:[.0014,.005,.0005]);
        }
      }else{
        const x=sign*(r+.018);
        rod(unit,j===2?maroon:rubber,[x,d,.009],[x,d,.021],.0064,.0059,14);
        rod(unit,j===2?maroon:alloy,[x,d,.021],[x,d,.0224],.0049,.0043,12);
      }
    }
  }
  if(top){
    // The eye-level display has a deep, stepped rubber visor. Keep the
    // sight line to the lower edge unobstructed from the design eye.
    for(const sign of [-1,1]){
      box(unit,shade,[sign*(r+.008),0,.024],[.009,edge+.021,.023],.003);
      box(unit,rubber,[sign*(r+.007),0,.034],[.01,edge+.023,.008],.003);
    }
    box(unit,shade,[0,r+.008,.024],[edge+.026,.012,.023],.004);
    line(unit,rubber,[[-r-.015,r-.015,.037],[-r-.008,r+.011,.037],[0,r+.012,.037],
      [r+.008,r+.011,.037],[r+.015,r-.015,.037]],.0048,9,5);
    c.print(unit,"V T M",[0,-r-.013,.01],.037,.009);
    c.print(unit,"BRT",[-r+.019,-r-.013,.01],.021,.008);
    c.print(unit,"CNT",[r-.019,-r-.013,.01],.021,.008);
  }
  return unit;
}

function dial(owner:T.Group,at:V,key:string,legend:string,r:number,lo:number,hi:number,divisions:number,mechanical=false){
  const g=group(owner,"standby "+key,at);
  rod(g,charcoal,[0,0,-.011],[0,0,.006],r*1.17,r*1.149,42);
  ring(g,alloy,[0,0,.006],r*1.086,.00153,42);
  ring(g,rubber,[0,0,.007],r*1.022,.00169,42);
  const face=canvas(256,256);
  face.fillStyle="#16191a";face.fillRect(0,0,256,256);face.translate(128,128);
  face.fillStyle="#e5e4cf";face.textAlign="center";face.textBaseline="middle";face.font="bold 18px Arial";
  const sweep=276;
  for(let j=0;j<=divisions*5;j++){
    const angle=(j/(divisions*5)-.5)*sweep*Math.PI/180;
    face.save();face.rotate(angle);face.fillStyle=j>divisions*5-3?"#cf674d":"#e5e5db";
    face.fillRect(-1.6,-124,j%5?2.3:3.5,j%5?9:18);
    face.restore();
    if(j%5===0){
      const val=lerp(lo,hi,j/(divisions*5));
      face.fillText(String(Math.round(val)),Math.sin(angle)*92,-Math.cos(angle)*92,45);
    }
  }
  face.fillStyle="#b8c4bf";face.fillText(legend,0,49,106);
  const m=named(new T.MeshStandardMaterial({map:texture(face),roughness:.56,metalness:.117}),"engraving");
  disc(g,m,[0,0,.0078],r,40);
  const glass=new T.MeshStandardMaterial({color:"#96bcc9",transparent:true,opacity:.073,
    metalness:.21,roughness:.116,depthWrite:false,side:T.DoubleSide});
  disc(g,glass,[0,0,.014],r,35);
  g.userData.pointers=[{key,x:0,y:0,z:.0099,r,lo,hi,mech:mechanical,cyclic:false,sweep,dual:false}];
  rod(g,alloy,[0,0,.011],[0,0,.013],r*.077,r*.069,14);
}

function glareshield(root:T.Group,p:MirageFinish,c:LegendSheet){
  const deck=group(root,"instrument shell");
  // Curved glare shield over the two lower side monitors. A raised
  // centre hood supports a separate combiner and its objective.
  const path:V[]=[];
  const corner=(t:number,u:number):V=>{
    const d=Math.abs(t);
    const shoulder=1./(1.+Math.exp(-(d-.366)*52));
    const a=-.156-.058*shoulder-.039*Math.pow(d,6);
    const z=-.611+.069*d-.288*u+.084*u*d;
    return [t*(.378-.102*u),a-.027*u-.124*u*u,z];
  };
  for(let j=0;j<=46;j++){
    const t=j/23-1,t0=(j-1)/23-1;
    const lip=corner(t,0);
    path.push(lip);
    if(j===0)continue;
    const forward=(f:number):V=>[.367*f,-.548,-.644+.051*Math.abs(f)];
    quad(deck,grey,[forward(t0),forward(t),lip,corner(t0,0)]);
    for(let i=0;i<7;i++){
      const u=i/7,v=(i+1)/7;
      quad(deck,shade,[corner(t0,u),corner(t,u),corner(t,v),corner(t0,v)]);
    }
  }
  line(deck,rubber,path,.009,10,1);
  line(deck,grey,path.map(([x,y,z])=>[x,y-.011,z-.005]),.0031,7,1);
  for(const side of [-1,1]){
    for(let k=0;k<7;k++){
      const t=side*(.573+.038*k);
      line(deck,charcoal,[corner(t,.14),corner(t,.314),corner(t,.48),corner(t,.632)],.0042,7,1);
    }
    for(const f of [.073,.53,.869]){
      const [x,y,z]=corner(f*side,0);
      fastener(deck,[x,y-.017,z+.001],.0032,true);
    }
    const glare=group(deck,"warning light hood",[side*.18,-.194,-.496]);
    box(glare,charcoal,[0,0,-.018],[.093,.043,.056],.008);
    for(const j of [-1,1]){
      const x=j*.021;
      box(glare,rubber,[x,0,.011],[.039,.032,.008],.004);
      box(glare,j>0?masterWarn:masterCaut,[x,0,.015],[.035,.029,.003],.003);
      c.print(glare,j>0?"WARN":"CAUT",[x,0,.0168],.03,.01,"#dec9ab",j>0?"#452d25":"#4d442c");
    }
  }
  new Sight(deck,"Mirage-2000-5");
  const board=group(deck,"central stack",[0,-.254,-.535]);
  display(board,c,"primary",[0,0,0],.144,0,true);
  display(board,c,"rpm_pair",[0,-.214,.035],.146);
  box(board,face,[0,-.11,.011],[.211,.027,.026],.004);
  for(let j=-3;j<=3;j++){
    const x=.026*j;
    box(board,j===-3?maroon:rubber,[x,-.109,.027],[.022,.019,.01],.002);
    c.print(board,["TST","NAV","INS","RDR","SYS","COM","CHK"][j+3],[x,-.109,.0325],.018,.008);
  }
  for(const side of [-1,1]){
    const pod=group(deck,"side cluster",[side*.223,-.318,-.534]);
    display(pod,c,side<0?"alpha_g":"powerplant",[0,0,0],.143,side);
    const row=group(pod,"standby cluster",[0,-.144,.029]);
    row.rotation.y=-side*.147;
    box(row,grey,[0,0,-.013],[.225,.094,.025],.007);
    for(const j of [-1,1])fastener(row,[.104*j,-.027,.003],.00371,true);
    if(side<0){
      dial(row,[-.072,0,0],"ias","KT ×100",.028,0,8,8,true);
      dial(row,[0,0,0],"alt","FT ×100",.028,0,600,6,true);
      dial(row,[.072,0,0],"vsi","FPM ×100",.027,-60,60,6);
    }else{
      dial(row,[-.072,0,0],"rpm0","RPM %",.027,0,120,6);
      dial(row,[0,0,0],"egt0","°C ×100",.027,0,12,6);
      dial(row,[.072,0,0],"fuel","LB ×100",.028,0,80,8);
    }
    const strip=group(deck,"instrument wing",[side*.353,-.326,-.489]);
    strip.rotation.y=-side*.361;
    box(strip,grey,[0,0,-.018],[.049,.203,.039],.007);
    if(side<0){
      c.print(strip,"GEAR",[0,.088,.002],.033,.01);
      for(const [x,y] of [[0,.061],[-.011,.046],[.011,.046]]){
        disc(strip,rubber,[x,y,.003],.008,15);
        disc(strip,green,[x,y,.0041],.006,15);
      }
      const selector=group(strip,"undercarriage lever",[0,-.04,.014]);
      box(strip,rubber,[0,-.026,.002],[.017,.075,.012],.006);
      rod(selector,alloy,[0,0,0],[0,0,.063],.007,.005);
      rod(selector,p.cream,[-.018,0,.063],[.018,0,.063],.017,.017,22);
      for(const x of [-.011,0,.011])ring(selector,charcoal,[x,0,.063],.017,.001,16).rotation.y=Math.PI/2;
      c.print(strip,"DOWN",[0,-.082,.003],.031,.009);
    }else{
      for(const [k,text]of ["OIL","V DC","HYD"].entries()){
        const y=.074-.065*k;
        dial(strip,[0,y,0],["oil0","volts","hyd0"][k],text,.0182,0,[120,36,36][k],6);
        c.print(strip,text,[0,y-.028,.002],.028,.008);
      }
    }
    const controls=group(deck,"lower switches",[side*.221,-.535,-.478]);
    controls.rotation.set(-.193,-side*.159,0,"YXZ");
    box(controls,charcoal,[0,0,-.014],[.216,.044,.032],.006);
    for(const [k,title]of (side<0?["NAV","AP","ALT","HDG","BRT"]:["ENG","HYD","FUEL","LIM","TEST"]).entries()){
      const x=(k-2)*.039;
      box(controls,rubber,[x,0,.005],[.032,.028,.01],.002);
      c.print(controls,title,[x,.002,.0106],.026,.011);
      box(controls,alloy,[x,-.009,.011],[.008,.001,.002]);
    }
    for(let j=0;j<5;j++){
      const x=side*(.152+.034*j);
      fastener(deck,[x,-.552,-.506],.004);
    }
  }
  // Centre control head and its sloping base behind the stick.
  const digits=group(root,"navigation keypad",[0,-.667,-.525]);
  digits.rotation.x=-.237;
  faceplate(digits,c,0,0,0,.183,.149,"NAVIGATION");
  for(let row=0;row<4;row++)for(let col=0;col<4;col++){
    const text=["1","2","3","N","4","5","6","E","7","8","9","S","CLR","0","ENT","W"][row*4+col];
    const x=(col-1.5)*.038,y=.037-.027*row;
    box(digits,rubber,[x,y,.006],[.032,.022,.014],.003);
    c.print(digits,text,[x,y,.0135],Math.min(.025,text.length*.009),.012);
  }
  for(const s of [-1,1])knob(digits,[s*.054,-.093,.001],.015,.024);
}

function switches(parent:T.Group,c:LegendSheet,s:number){
  const bank=group(parent,"side console",[s*.34,-.486,-.012]);
  bank.rotation.x=-Math.PI/2;
  const layout=s<0?[
    ["POWER",["BAT","GEN","ENG"],["battery","generator","engine0"]],
    ["FUEL",["L","CTR","R"],[]],["TRIM",["RUD","AIL","ELV"],[]],
    ["HYD",["A","EMER","B"],[]],["LIGHTS",["NAV","TAXI","LDG"],["navigationLights","taxiLights","landingLights"]],
    ["PANEL",["FLOOD","INST","TEST"],["","backlight","lampTest"]]
  ] as const:[
    ["COM 1",["VOL","SQL","OFF"],[]],["COM 2",["AUX","VOL","GUARD"],[]],
    ["AIR",["SUP","CAB","TEMP"],[]],["OXY",["MASK","TEST","FLOW"],[]],
    ["NAV",["INS","ATT","HDG"],[]],["SENSORS",["RDR","ALT","TEST"],["radar"]]
  ] as const;
  box(bank,grey,[0,0,-.051],[.188,.957,.097],.012);
  box(bank,charcoal,[s*.082,0,.004],[.021,.883,.025],.009);
  for(const [i,[title,labels,keys]]of layout.entries()){
    const y=.355-.142*i;
    faceplate(bank,c,0,y,.005,.144,.131,title);
    for(const [j,label]of labels.entries()){
      const x=(j-1)*.043;
      if(title==="TRIM"){
        c.print(bank,label,[x,y+.039,.006],.024,.009);
        box(bank,rubber,[x,y-.011,.008],[.024,.081,.005],.002);
        for(let g=-4;g<=4;g++){
          const d=g===0?.022:.006;
          box(bank,white,[x+.011-d*.5,y-.011+g*.009,.011],[d,.00084,.001]);
        }
        const mark=group(bank,["yaw trim","roll trim","pitch trim"][j],[x,y-.011,.013]);
        box(mark,white,[0,0,0],[.019,.004,.002],.0007);
        box(mark,pale,[-.01,0,.001],[.004,.009,.002],.0007);
        continue;
      }
      c.print(bank,label,[x,y+.028,.0058],Math.min(.041,.006*label.length),.01);
      const key=(keys as readonly string[])[j]??"";
      if(key||(i+j)%3!==0)toggle(bank,[x,y+.003,.008],key,label==="EMER");
      else knob(bank,[x,y+.003,.009],.012,.015,j===2);
      for(const q of [-1,1])fastener(bank,[x+.015*q,y-.043,.006],.0023);
      box(bank,shade,[x,y-.032,.008],[.033,.013,.006],.001);
      box(bank,(j+i)%5===2?amber:lampOff,[x,y-.032,.012],[.026,.01,.003],.001);
    }
  }
  if(s<0){
    const quadrant=group(parent,"throttle quadrant",[-.232,-.55,.013]);
    box(quadrant,grey,[0,0,0],[.078,.136,.501],.017);
    for(const sign of [-1,1])box(quadrant,charcoal,[sign*.028,.069,-.01],[.011,.018,.338],.004);
    for(let j=0;j<=17;j++)box(quadrant,white,[-.03,.079,.13-j*.016],[j%4?.006:.013,.002,.001]);
    const lever=group(quadrant,"throttle lever");
    lever.userData.engine=0;
    rod(lever,alloy,[0,.016,0],[0,.152,0],.013,.014,14);
    box(lever,maroon,[0,.161,0],[.125,.034,.068],.012);
    for(let j=-4;j<=4;j++)rod(lever,maroon,[-.056,.177,j*.006],[.056,.177,j*.006],.0019,.0019,7);
    rod(lever,face,[.058,.159,0],[.066,.159,0],.027,.023,16);
    rod(lever,safety,[.064,.158,.006],[.074,.158,.006],.009,.008,10);
    box(lever,rubber,[-.048,.17,-.037],[.026,.023,.018],.006);
    const high=group(quadrant,"flap selector",[-.02,.048,-.191]);
    rod(high,alloy,[0,0,0],[0,.067,0],.0041,.0041,10);
    box(high,pale,[0,.067,0],[.039,.012,.037],.004);
  }else{
    const console=group(parent,"annunciator bank",[.332,-.416,-.362]);
    console.rotation.set(-.79,-.06,0);
    faceplate(console,c,0,0,0,.139,.119,"CAUTIONS");
    for(let j=0;j<4;j++)for(let k=0;k<4;k++){
      const x=(j-1.5)*.028,y=.025-k*.019;
      box(console,charcoal,[x,y,.004],[.027,.018,.009],.002);
      box(console,lampOff,[x,y,.01],[.023,.014,.004],.001);
      const tag=[["OIL","FUEL","FEED","STAL"],["BUS","ELEC","GEN","BATT"],["GYRO","HYD","AIR","GEAR"],["OVER","FIRE","FAN","BRK"]][k][j];
      const lamp=c.print(console,tag,[x,y,.0124],.019,.007,"#ac946c","#201d1b");
      lamp.material=named(c.material.clone(),"delta annunciator "+tag);
    }
    const pressure=group(parent,"standby pressure",[.385,-.328,-.401]);
    pressure.rotation.set(-.529,-.602,0);
    rod(pressure,alloy,[0,0,-.038],[0,0,.005],.041,.039,24);
    dial(pressure,[0,0,.004],"mach","M ×10",.032,0,25,5,true);
  }
}

function inceptor(owner:T.Group){
  const stick=group(owner,"stick pivot",[.003,-.843,-.283]);
  box(stick,charcoal,[0,.011,0],[.103,.065,.155],.018);
  rod(stick,rubber,[0,.032,0],[0,.112,0],.06,.037,19);
  for(let i=0;i<6;i++)ring(stick,charcoal,[0,.047+i*.011,0],.058-i*.003,.004,22).rotation.x=Math.PI/2;
  rod(stick,face,[0,.105,0],[0,.266,.016],.021,.021,18);
  for(const k of [.232,.25,.267])ring(stick,alloy,[0,k,.016],.023,.003,18).rotation.x=Math.PI/2;
  const grip=group(stick,"handgrip",[0,.263,.017]);
  line(grip,charcoal,[[0,0,0],[-.009,.046,0],[-.011,.089,.001],[-.008,.143,-.014]],.028,15,5);
  for(let k=0;k<4;k++)bulb(grip,rubber,[-.009,.038+.018*k,-.018],[.028,.013,.016],13);
  box(grip,charcoal,[0,.15,-.021],[.096,.062,.073],.016);
  bulb(grip,face,[.001,.136,-.012],[.051,.029,.035],18);
  for(const j of [-1,1])fastener(grip,[j*.036,.167,.017],.0025,true);
  rod(grip,maroon,[-.046,.128,-.055],[-.046,.081,-.042],.01,.008,14);
  const hat=group(grip,"trim hat",[.022,.163,.021]);
  rod(hat,rubber,[0,0,0],[0,0,.019],.019,.017,18);
  for(let j=0;j<10;j++){
    const a=tau*j/10;
    box(hat,face,[.014*Math.cos(a),.014*Math.sin(a),.017],[.004,.004,.009],.001);
  }
  for(const [x,y,r,tone] of [[-.031,.165,.013,maroon],[-.009,.131,.009,pale],[.045,.126,.006,amber]] as const)
    rod(grip,tone,[x,y,.014],[x,y,.028],r,r*.95,14);
  for(const s of [-1,1]){
    const pedal=group(owner,"rudder pedal",[s*.151,-.769,-.789]);
    rod(pedal,alloy,[0,-.11,-.081],[0,0,0],.019,.014,12);
    box(pedal,rubber,[0,0,.005],[.111,.119,.021],.008);
    for(let k=-3;k<=3;k++)box(pedal,grey,[0,.014*k,.018],[.092,.003,.008],.001);
    for(const j of [-1,1])box(pedal,alloy,[j*.056,.014,.018],[.012,.084,.045],.003);
  }
}

function tub(root:T.Group,p:MirageFinish,c:LegendSheet){
  box(root,rubber,[0,-.986,-.169],[.914,.063,1.667],.031);
  // The deck replaces the external forward shell in pilot view. Keep a
  // sealed footwell behind the three pressure instruments on each side.
  box(root,p.cockpit,[0,-.672,-.899],[.906,.68,.059],.019);
  box(root,p.rubberBlack,[0,-.541,-.632],[.749,.147,.084],.011);
  for(let j=0;j<7;j++)box(root,p.trim,[(j-3)*.114,-.789,-.847],[.014,.349,.023],.003);
  for(const s of [-1,1]){
    box(root,grey,[s*.439,-.653,-.17],[.046,.663,1.493],.01);
    box(root,shade,[s*.426,-.516,-.364],[.041,.09,.249],.009);
    const rail:V[]=[];
    for(const [z,w,y] of shell.hood)rail.push([s*(w-.008),y-shell.eye[1]-.067,z-shell.eye[2]]);
    line(root,rubber,rail,.031,11,3);
    line(root,alloy,rail.map(([x,y,z])=>[x*.952,y+.023,z]),.007,7,3);
    const section=group(root,"sill rail",[s*.418,-.484,-.027]);
    box(section,alloy,[0,.016,-.003],[.027,.043,.974],.005);
    for(let i=0;i<7;i++){
      const j=.029+i*.014;
      line(root,i===2?p.brass:rubber,[[s*(.341+j*.6),-.699,-.72],[s*(.348+j*.6),-.811,-.638],
        [s*(.345+j*.61),-.889,-.223],[s*(.317+j*.58),-.893,.27]],.006,6,3);
    }
    for(const point of [-.553,-.41,-.255,-.065,.086,.281]){
      const flange=group(root,"sill clip",[s*.418,-.446,point]);
      box(flange,p.wall,[0,0,0],[.027,.044,.034],.004);
      fastener(flange,[.008*s,.009,.018]);
    }
    switches(root,c,s);
  }
  const seat=group(root,"ejection seat");
  box(seat,p.trim,[0,-.797,-.037],[.472,.115,.516],.031);
  box(seat,p.leather,[0,-.707,-.098],[.427,.1,.423],.047);
  box(seat,p.seatPad,[0,-.345,.226],[.433,.661,.094],.034).rotation.x=.224;
  box(seat,p.leather,[0,.016,.249],[.283,.193,.134],.038);
  for(const s of [-1,1]){
    rod(seat,alloy,[s*.19,-.718,.118],[s*.154,.063,.34],.021,.018,15);
    box(seat,rubber,[s*.217,-.491,.047],[.031,.061,.368],.01);
    line(seat,sand,[[s*.131,-.791,.176],[s*.154,-.518,.093],[s*.109,-.314,.122],
      [s*.088,-.077,.189]],.023,9,4);
    rod(seat,amber,[s*.182,-.709,-.243],[s*.182,-.646,-.119],.008,.008,9);
  }
  const loop=Array.from({length:29},(_,k)=>[.065*Math.sin(tau*k/28),-.61+.032*Math.cos(tau*k/28),-.231] as V);
  line(seat,safety,loop,.009,11,1);
  for(let j=0;j<28;j+=2)rod(seat,rubber,loop[j],loop[j+1],.0094,.0094,10);
  const rear=group(root,"aft shelf",[0,-.379,.469]);
  box(rear,face,[0,0,0],[.701,.203,.282],.021);
  for(const s of [-1,1]){
    box(rear,p.wall,[s*.175,.14,.01],[.219,.116,.196],.011);
    for(let j=0;j<6;j++)box(rear,rubber,[s*(.112+.022*j),.199,.004],[.014,.007,.133]);
  }
}

export class MirageCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="Mirage-2000-5.pit";
    const p=new MirageFinish(),c=new LegendSheet();
    mirageGlass(this.root,p,true);
    const nose=group(this.root,"visible radome",[0,-shell.eye[1],-shell.eye[2]]);
    loft(nose,p.body,(shell.barrel as Station[]).filter(q=>q[0]<=-5.193),56,undefined,undefined,bodyUV);
    tub(this.root,p,c);
    glareshield(this.root,p,c);
    inceptor(this.root);
    batch(this.root);
  }
}
