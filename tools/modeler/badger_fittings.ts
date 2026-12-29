// SPDX-License-Identifier: GPL-3.0-or-later
// Crew fittings for the domestic four-seat flight-deck approximation.
import * as T from "three";
import {box,bulb,disc,group,line,rect,ring,rod,type V} from "./geometry";
import type {BadgerPaint} from "./badger_finish";
import {legend} from "./firebird_finish";
import {breaker,fastener,rotary} from "./deck_fittings";

function mark(root:T.Group,text:string,x:number,y:number,z:number,w:number,h=.018){
  const ink=legend(text,Math.max(90,text.length*46),52,"#dce7dc","#243333");
  rect(root,ink,[x,y,z],w,h);
}

export function sidePanel(station:T.Group,p:BadgerPaint,side:number){
  const shelf=group(station,"console bridge",[side*.435,.417,.026]);
  box(shelf,p.console,[0,-.129,0],[.249,.269,1.255],.024);
  box(shelf,p.wall,[side*.131,.069,.035],[.033,.221,1.214],.012);
  const top=group(shelf,"console surface",[0,.012,0]);
  top.rotation.x=-Math.PI/2;
  const labels=side<0?["通风","照明","座舱","侧音","内话","电源"]:["照明","通风","音量","内话","仪表","电源"];
  for(let k=0;k<labels.length;k++){
    const y=(k-2.5)*.196;
    box(top,k%2?p.trim:p.dark,[0,y,0],[.218,.181,.018],.007);
    mark(top,labels[k],0,y+.064,.011,.087);
    for(const s of [-1,1]){
      fastener(top,[s*.089,y+.069,.01],.0032);
      fastener(top,[s*.089,y-.066,.01],.0032);
    }
    if(k===0||k===1||k===5){
      rotary(top,[-.057,y-.013,.011],.018,p.pale,k*.41);
      for(const sign of [-1,1])breaker(top,[.033+sign*.023,y-.01,.01],k===5?(sign<0?"battery":"generator"):"",p.bare);
      line(top,p.steel,[[.003,y-.048,.009],[.003,y-.048,.034],[.077,y-.048,.034],[.077,y-.048,.009]],.0036,7,2);
    }else{
      for(const sign of [-1,1]){
        rotary(top,[sign*.049,y-.016,.01],.021,p.carbon,k*sign*.57);
        for(let i=-2;i<3;i++){
          const a=i*.72;
          box(top,p.pale,[sign*.049+.034*Math.sin(a),y-.016+.034*Math.cos(a),.01],[.003,.008,.002]).rotation.z=-a;
        }
      }
    }
  }
  for(const k of [-1,1]){
    const z=.315*k;
    line(shelf,p.rim,[[side*.112,.122,z-.097],[side*.086,.136,z-.093],[side*.081,.137,z+.09],[side*.114,.121,z+.097]],.008,7,3);
    box(shelf,p.dark,[side*.112,.065,z],[.012,.077,.207],.005);
    for(let j=-4;j<=4;j++)box(shelf,p.rubberSeal,[side*.103,.064,z+j*.019],[.006,.056,.009]);
  }
  line(shelf,p.rubberSeal,[[side*.122,.091,-.511],[side*.107,.114,-.433],[side*.107,.109,-.193],
    [side*.118,.082,-.088],[side*.132,.058,.071]],.009,8,3);
}

export function rearFrame(root:T.Group,p:BadgerPaint,side:number){
  for(const s of [-1,1]){
    const x=s*.349;
    box(root,p.trim,[x,.113,-.653],[.048,.883,.105],.009);
    rod(root,p.rim,[x,.283,-.699],[s*.303,.4,-.403],.016,.012,11);
    box(root,p.dark,[x,.437,-.691],[.054,.105,.136],.008);
    line(root,p.bare,[[x,.655,-.598],[x,.658,-.545],[x,.917,-.545],[x,.927,-.599]],.008,8,3);
    const desk=group(root,"desk controls",[s*.302,.452,-.457]);
    desk.rotation.x=-Math.PI/2;
    box(desk,p.dark,[0,0,0],[.141,.277,.021],.008);
    mark(desk,s===side?"亮度":"音量",0,.106,.014,.081);
    rotary(desk,[0,.042,.012],.025,p.rim,.62*s);
    for(const q of [-1,1]){
      breaker(desk,[q*.027,-.062,.013],"",p.pale);
      fastener(desk,[q*.058,-.118,.012]);
    }
  }
  box(root,p.console,[0,.379,-.499],[.774,.117,.421],.018);
  box(root,p.carbon,[0,.419,-.285],[.701,.052,.047],.018);
  box(root,p.trim,[0,.44,-.47],[.438,.02,.325],.005);
  box(root,p.console,[0,1.031,-.65],[.8,.05,.189],.012);
  box(root,p.dark,[0,.995,-.586],[.706,.032,.073],.008);
  mark(root,side<0?"领航  /  飞行数据":"动力  /  供电",0,1.028,-.553,.223,.024);
  for(const s of [-1,1])for(let i=0;i<5;i++)
    box(root,p.rubberSeal,[s*(.169+i*.039),1.031,-.551],[.029,.013,.01],.002);
  for(let i=0;i<4;i++){
    const z=-.33+i*.162;
    box(root,p.wall,[side*.533,.455,z],[.108,.338,.145],.008);
    box(root,p.rim,[side*.476,.455,z],[.016,.295,.121],.005);
    for(let k=0;k<5;k++)box(root,p.carbon,[side*.46,.533-k*.026,z],[.014,.012,.083]);
  }
  const handle=group(root,"crew interphone",[side*.422,.742,-.377]);
  handle.rotation.y=-side*Math.PI/2;
  box(handle,p.console,[0,0,-.045],[.121,.279,.126],.012);
  for(const s of [-1,1]){
    bulb(handle,p.rubberSeal,[0,s*.095,.036],[.038,.045,.042],14);
    rod(handle,p.black,[0,s*.095,.056],[0,s*.095,.087],.037,.035,14);
  }
  box(handle,p.carbon,[0,0,.072],[.044,.192,.04],.013);
  const coil:V[]=[];
  for(let i=0;i<50;i++)coil.push([.009*Math.sin(i*1.213),-.111-i*.004,.07+.009*Math.cos(i*1.213)]);
  coil.push([.053,-.337,.041],[.084,-.276,-.01]);
  line(handle,p.black,coil,.0037,5,1);
  for(const s of [-1,1]){
    ring(root,p.rim,[s*.29,.573,-.597],.012,.003,16);
    disc(root,p.dark,[s*.29,.573,-.592],.008,12);
  }
}

export function pedestalPanel(root:T.Group,p:BadgerPaint){
  const tray=group(root,"forward console bank",[0,.294,-.452]);
  tray.rotation.x=-Math.PI/2;
  box(tray,p.dark,[0,0,0],[.41,.196,.025],.008);
  for(const [i,text] of ["通信","通风","仪表","照明"].entries()){
    const x=(i-1.5)*.099;
    box(tray,p.console,[x,0,.016],[.094,.174,.011],.004);
    mark(tray,text,x,.055,.023,.067);
    rotary(tray,[x,.004,.026],.019,p.rim,.529*i);
    breaker(tray,[x,-.05,.024],["","vent","backlight","navigationLights"][i],p.bare);
  }
}
