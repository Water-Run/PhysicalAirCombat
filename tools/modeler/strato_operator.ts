// SPDX-License-Identifier: GPL-3.0-or-later
// Lower navigation compartment and rear-facing upper station, TF33 era.
// The screens show the simulator's own flight, system and route data.
import * as T from "three";
import {box,bulb,color,disc,group,line,rect,ring,rod,type V} from "./geometry";
import {named} from "./firebird_finish";
import {Lettering,onyx,plastic,grey,steel,knob,alum,yellow,fastener,rotary,chair,breaker} from "./deck_fittings";

const enamel=color("#69736f",.643,.212),casePaint=color("#414949",.55,.273);
const rail=color("#9a9c8f",.583,.481),cord=color("#242625",.825,.09),canvas=color("#6a6e4a",.893,.015);
const boot=color("#242b29",.701,.081),sill=color("#51564f",.667,.23),dark="#222826";
const paper=color("#cdc4aa",.727,.072);

// Static bezels, cables, screws and printed legends can share one draw per
// material. Actuator groups, separate display surfaces and needles stay live.
export function consolidate(root:T.Group){
  const loose:T.Mesh[]=[];
  const collect=(parent:T.Object3D)=>{
    for(const node of parent.children){
      if(node instanceof T.Mesh){
        if(node.parent!==root && !node.userData.live)loose.push(node);
      }else if(node instanceof T.Group && !node.userData.pointers && !node.userData.motion &&
               !/^(switch |canopy hinge|throttle lever|control column|rudder pedal|undercarriage lever|ejection seat|flap selector|speed brake lever)/.test(node.name)){
        collect(node);
      }
    }
  };
  collect(root);
  root.updateWorldMatrix(true,true);
  const inv=root.matrixWorld.clone().invert();
  for(const m of loose){
    m.geometry.applyMatrix4(inv.clone().multiply(m.matrixWorld));
    m.position.set(0,0,0);m.rotation.set(0,0,0);m.scale.set(1,1,1);m.updateMatrix();
    root.add(m);
  }
}

export function repeater(parent:T.Group,ink:Lettering,at:V,w:number,h:number,channel:string,caption:string){
  const pod=group(parent,"display "+caption,at);
  const u=w/2,v=h/2;
  box(pod,casePaint,[0,0,-.049],[w+.052,h+.066,.124],.018);
  box(pod,rail,[0,0,.01],[w+.048,h+.062,.01],.014);
  box(pod,boot,[0,0,.017],[w+.04,h+.056,.014],.016);
  box(pod,onyx,[0,.002,.025],[w+.011,h+.013,.01],.008);
  rect(pod,named(color("#142a21",.22,.08),channel),[0,.002,.0305],w,h);
  // A real hood projects past the glass. Retaining plates sit outside the aperture.
  box(pod,plastic,[0,v+.013,.047],[w+.039,.011,.072],.004);
  for(const side of [-1,1]){
    box(pod,plastic,[side*(u+.012),.006,.04],[.009,h+.018,.05],.003);
    for(const e of [-1,1])fastener(pod,[side*(u+.014),e*(v+.02),.025],.003);
    rotary(pod,[side*(u-.016),-v-.015,.024],.009,grey,side*.93);
  }
  ink.mark(pod,caption,[0,-v-.015,.025],.119,.013,"#e3e6cd",dark);
}

function keyset(base:T.Group,ink:Lettering,keys:string[][],pitch:number){
  for(const [r,row] of keys.entries())for(const [i,key] of row.entries()){
    const x=(i-(row.length-1)/2)*pitch,y=((keys.length-1)/2-r)*pitch;
    const special=key.length>1,bright=key==="CLR"||key==="ENT";
    box(base,special?steel:onyx,[x,y,.009],[pitch*.89,pitch*.88,.018],.0027);
    ink.mark(base,key,[x,y,.0184],pitch*(special?.78:.5),pitch*.46,bright?"#211e1a":"#e4e6d7",bright?"#c6a368":special?"#49514e":"#1a201e");
  }
}

function keypad(desk:T.Group,ink:Lettering,index:number){
  const tray=group(desk,"recessed keyboard tray",[0,-.428,-.434]);
  tray.rotation.x=-1.29;
  box(tray,casePaint,[0,0,-.027],[.844,.284,.079],.012);
  box(tray,boot,[0,0,.012],[.809,.253,.008],.003);
  const keys=group(tray,"data entry",[index===4?.136:-.144,.005,.016]);
  box(keys,grey,[0,0,-.006],[.429,.209,.017],.005);
  keyset(keys,ink,[
    [..."1234567890"],[..."QWERTYUIOP"],[..."ASDFGHJKL"],[..."ZXCVBNM",",","."],
    ["CLR","-","/","SPC","+","DEL","ENT"]
  ],.038);
  const s=index===4?-1:1;
  const number=group(tray,"numeric keypad",[s*.171,.005,.016]);
  keyset(number,ink,[["7","8","9"],["4","5","6"],["1","2","3"],["-","0","ENT"]],.04);
  ring(tray,casePaint,[s*.317,.021,.023],.044,.008,22);
  bulb(tray,index===2?paper:alum,[s*.317,.021,.03],[.038,.038,.038],16);
  for(const t of [-1,1])rotary(tray,[s*(.316+t*.042),-.075,.016],.014,knob,t*.3);
  for(const t of [-1,1]){
    rod(desk,rail,[t*.40,-.484,-.604],[t*.40,-.589,-.32],.013,.012,9);
    rod(desk,casePaint,[t*.4,-.589,-.32],[t*.4,-.466,-.306],.012,.014,9);
    fastener(tray,[t*.392,-.109,.017]);
  }
  box(tray,boot,[0,-.133,.024],[.731,.027,.043],.012);
}

function rack(desk:T.Group,ink:Lettering,side:number,full:boolean){
  const frame=group(desk,"equipment rack",[side*(full?.685:.538),.017,-.579]);
  frame.rotation.y=-side*(full?.405:1.17);
  const depth=full?.169:.054;
  box(frame,enamel,[0,0,-depth/2],[.337,1.086,depth],.013);
  const captions=full?["POWER","AUDIO","MONITOR","DISPLAY","AUX","SERVICE"]:["COOLING","LIGHTS","POWER","INTERPHONE","AUDIO","CABIN"];
  for(const [k,name]of captions.entries()){
    const h=.436-k*.174;
    box(frame,k===1||k===4?casePaint:boot,[0,h,.009],[.314,.165,.033],.006);
    ink.mark(frame,name,[0,h+.053,.027],.121,.015,"#e4e0ca",dark);
    for(const s of [-1,1]){
      line(frame,rail,[[s*.135,h-.056,.022],[s*.135,h-.056,.051],[s*.135,h+.054,.051],[s*.135,h+.054,.022]],.006,6,2);
      fastener(frame,[s*.103,h+.054,.027]);
    }
    if(k===0||k===5){
      for(let j=-4;j<=4;j++)box(frame,onyx,[j*.024,h-.014,.027],[.013,.066,.007],.002);
    }else{
      rotary(frame,[-.078,h-.012,.026],.022,grey,.42*k);
      for(let j=0;j<3;j++)breaker(frame,[-.018+.044*j,h-.013,.027],"",j===1?knob:grey);
    }
  }
}

function headset(desk:T.Group,at:V){
  const mount=group(desk,"interphone",at);
  box(mount,sill,[0,0,-.028],[.094,.207,.061],.009);
  for(const side of [-1,1]){
    bulb(mount,onyx,[0,side*.073,.032],[.036,.035,.032],11);
    rod(mount,plastic,[0,side*.073,.018],[0,side*.073,.049],.032,.029,12);
  }
  box(mount,boot,[0,0,.044],[.043,.147,.032],.012);
  const cable:V[]=[[0,-.081,.028]];
  for(let i=0;i<53;i++)cable.push([.009*Math.sin(i*1.39),-.09-i*.004,.041+.009*Math.cos(i*1.39)]);
  cable.push([-.026,-.346,.024],[-.056,-.331,.008],[-.063,-.299,-.052]);
  line(mount,cord,cable,.0038,5,1);
}

function workLight(parent:T.Group,x:number,y:number,z:number){
  box(parent,casePaint,[x,y,z],[.287,.043,.059],.006);
  box(parent,named(color("#b3b7ab",.6,.12),"legend"),[x,y-.021,z+.009],[.232,.008,.029],.003);
  for(const side of [-1,1])box(parent,steel,[x+side*.129,y-.012,z+.024],[.016,.031,.013],.002);
}

export function operator(root:T.Group,ink:Lettering,at:V,yaw:number,index:number){
  const desk=group(root,"crew station "+index,at);
  desk.rotation.y=yaw*Math.PI/180;
  const aft=index===4,side=index===2?-1:1;
  const board=group(desk,"console frame",[0,-.151,aft?-.771:-.71]);
  board.rotation.x=-.142;
  box(board,enamel,[0,0,-.106],[.924,.551,.22],.018);
  box(board,boot,[0,0,.001],[.89,.508,.023],.01);
  const channels=aft?["alerts","eagle_repeat"]:index===2?["rpm_pair","checks"]:["tape","alpha_g"];
  const captions=aft?["BUS MONITOR","STATUS"]:index===2?["NAVIGATION","LEG DATA"]:["AIR DATA","FUEL"];
  for(const [k,s]of [-1,1].entries()){
    repeater(board,ink,[s*.173,.037,.015],.266,.217,channels[k],captions[k]);
    for(let j=0;j<4;j++){
      const point:V=[s*.383,.144-.087*j,.023];
      if((j+k+index)%2===0)rotary(board,point,.019,j===0?knob:grey,.5*s*j);
      else breaker(board,point,"");
    }
    box(board,casePaint,[s*.173,-.164,.018],[.313,.088,.037],.004);
    const legends= k===0?["BRT","DIM","PAGE","HOLD","TEST","CLR"]:["SYS","NAV","TIME","DATA","AUX","ENT"];
    for(const [j,name] of legends.entries()){
      const x=s*.173+(j-2.5)*.049;
      box(board,onyx,[x,-.16,.044],[.044,.041,.022],.004);
      ink.mark(board,name,[x,-.161,.0556],.039,.014,"#cee0d2",j===5?"#796943":dark);
    }
    line(board,rail,[[s*.43,-.162,.012],[s*.43,-.162,.071],[s*.43,.162,.071],[s*.43,.162,.012]],.009,7,3);
    rod(desk,steel,[s*.418,-.724,-.753],[s*.418,-.237,-.768],.026,.022,10);
    box(desk,casePaint,[s*.412,-.565,-.725],[.074,.31,.278],.011);
  }
  box(board,casePaint,[0,.223,.024],[.805,.043,.036],.006);
  ink.mark(board,aft?"SYSTEM MONITOR":index===2?"NAVIGATION DATA":"FLIGHT DATA",[0,.222,.043],.156,.016,"#d7d5c4",dark);
  for(const s of [-1,1])for(let i=0;i<10;i++)box(board,onyx,[s*(.13+i*.025),.225,.043],[.012,.02,.004]);
  keypad(desk,ink,index);
  if(aft){
    for(const s of [-1,1]){
      rack(desk,ink,s,true);
      workLight(desk,s*.211,.144,-.697);
      box(desk,casePaint,[s*.211,.144,-.754],[.153,.028,.074],.004);
      line(desk,cord,[[s*.622,.493,-.737],[s*.536,.546,-.777],[s*.464,.546,-.834],[s*.456,.339,-.873],[s*.441,.085,-.826]],.013,7,4);
    }
    headset(desk,[-.858,.001,-.475]);
    box(desk,sill,[0,.321,-.814],[.947,.361,.165],.013);
    for(let bank=0;bank<4;bank++){
      const x=(bank-1.5)*.226;
      box(desk,boot,[x,.317,-.715],[.216,.311,.037],.006);
      ink.mark(desk,["INTERPHONE","DISPLAY","ELECTRIC","COOLING"][bank],[x,.441,-.693],.146,.016);
      for(let j=0;j<4;j++)for(let i=0;i<4;i++)breaker(desk,[x+(i-1.5)*.043,.382-j*.052,-.69],"",j===2?knob:grey);
    }
  }else{
    rack(desk,ink,side,false);
    workLight(desk,0,.201,-.591);
    headset(desk,[side*.496,.033,-.214]);
    for(let k=0;k<3;k++){
      const y=.269+k*.033;
      line(desk,k===0?cord:sill,[[side*.382,y,-.835],[side*.413,y,-.702],[side*.431,y,-.13],[side*.42,y,.28]],.012,7,2);
    }
  }
  const support=group(desk,"crew chair",[0,aft?-.74:-.707,.028]);
  support.scale.set(.93,.825,.92);
  chair(support,0,0,0,canvas,true);
  for(const s of [-1,1]){
    rod(desk,steel,[s*.273,-.697,.203],[s*.273,.189,.299],.021,.018,12);
    box(desk,enamel,[s*.281,-.179,.311],[.056,.73,.065],.012);
    line(desk,yellow,[[s*.272,.166,.32],[s*.301,.209,.265],[s*.266,.207,.194]],.009,7,3);
  }
  consolidate(desk);
}

export function equipmentBay(root:T.Group,ink:Lettering){
  // Frames, service panels and second deck ceiling. Leave a passage behind
  // the lower stations rather than filling it with a repeated breaker wall.
  const bay=group(root,"aft pressure frames");
  for(const side of [-1,1]){
    for(let i=0;i<5;i++){
      const z=-16.522+i*.755;
      box(bay,enamel,[side*1.058,-.305,z],[.08,1.068,.049],.009);
      box(bay,rail,[side*1.019,.181,z],[.154,.077,.046],.004);
      if(i>1)line(bay,enamel,[[side*1.194,.276,z],[side*1.205,1.034,z],[side*1.064,1.452,z],[side*.635,1.781,z],[0,1.86,z]],.038,9,3);
    }
    for(let i=0;i<3;i++){
      const z=-15.402+i*.728;
      const panel=group(bay,"side stowage",[side*1.067,.806,z]);
      panel.rotation.y=-side*Math.PI/2;
      box(panel,enamel,[0,0,-.034],[.701,.877,.15],.015);
      box(panel,sill,[0,0,.047],[.643,.803,.017],.009);
      for(const d of [-1,1])line(panel,steel,[[d*.269,-.163,.058],[d*.269,-.163,.092],[d*.269,.143,.092],[d*.269,.143,.058]],.008,6,2);
      for(let k=0;k<8;k++)box(panel,boot,[0,.277-k*.017,.061],[.343,.009,.006]);
      ink.mark(panel,["INTERPHONE","DISTRIBUTION","AUXILIARY"][i],[0,-.253,.058],.19,.018);
    }
    for(let k=0;k<4;k++){
      const x=side*(.394+k*.041);
      line(bay,k%2?cord:sill,[[x,1.684,-15.92],[x,1.735,-15.633],[x,1.757,-14.38],[x,1.796,-13.21],[x,1.584,-12.897]],.014,6,2);
    }
    for(let i=0;i<4;i++){
      const x=i<2?.544:.661,width=i<2?.89:.658;
      box(bay,rail,[side*x,.145,-16.659+i*.646],[width,.032,.033]);
      box(bay,sill,[side*x,.172,-16.363+i*.646],[width,.055,.586],.009);
    }
    box(bay,enamel,[side*.239,-.29,-14.792],[.039,1.135,.043],.003);
  }
  for(let i=0;i<5;i++)rod(bay,rail,[-.21,-.773+i*.237,-14.792],[.21,-.773+i*.237,-14.792],.016,.016,12);
  for(const side of [-1,1]){
    const x=side*.371;
    box(bay,sill,[x,-.179,-16.725],[.689,.721,.112],.018);
    for(let i=0;i<5;i++)rod(bay,rail,[x-.273,.059-.071*i,-16.649],[x+.273,.059-.071*i,-16.649],.009,.009,8);
    disc(bay,onyx,[x,-.301,-16.655],.068,18);
    ring(bay,steel,[x,-.301,-16.65],.068,.008,22);
  }
  consolidate(bay);
}
