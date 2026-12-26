// SPDX-License-Identifier: GPL-3.0-or-later
import {airports,Atlas,runwayName} from "./atlas";
import {Pilot,byId,hydrate,icon,orbit} from "./input";
import {RemoteRoom} from "./network";
import {cameras,GPU,FlightView,newCamera} from "./render/view";
import {Hangar} from "./render/hangar";
import {clamp} from "./render/geometry";
import type {Livery,PlayerId} from "./render/livery";
import {modes} from "./state";
import {defaultFlight,endings,inhibits,kits,scenarios,seekers,Simulator,stages,weapons,weather,
        type Frame,type FlightEvent,type Settings} from "./simulation";
import profiles from "../data/aircraft.json";

const panes={
  hangar:byId("hangar"),flight:byId("flight"),dialog:byId<HTMLDialogElement>("dialog"),
  content:byId("content"),flyout:byId("flyout"),toast:byId("toast"),
};
const fleet:PlayerId[]=["F-20","MiG-29A"];
const facts={
  "F-20":{role:"单发轻型战斗机",builder:"Northrop",name:"Tigershark",engine:"F404-GE-100"},
  "MiG-29A":{role:"双发制空战斗机",builder:"Mikoyan",name:"Fulcrum A",engine:"RD-33 × 2"},
};
const missions=[
  ["plane","空中开始，自由探索海峡两岸。"],
  ["battery","从断电状态启动发动机，起飞收轮并爬升到离地 180 米。"],
  ["takeoff","发动机已慢车。松开停机刹车，起飞、收轮并爬升。"],
  ["landing","在跑道延长线上开始，减速接地并停稳。"],
  ["people","与两架僚机保持编队，飞行一分钟。"],
  ["target","与僚机共同完成一场模拟拦截。"],
  ["aim","使用练习挂载命中虚构标靶。"],
  ["warning","起飞后模拟右翼根部失效，观察损伤并返场。"],
  ["joystick","近距训练对抗，单人时由电脑驾驶对方飞机。"],
];
const tips:Record<string,string>={
  spawn:"",liftoff:"离地",touchdown:"接地",engine_on:"发动机启动",engine_off:"发动机停车",
  water:"落水",impact:"机体触地",separation:"部件脱落",failure:"故障发生",track:"跟踪建立",
  lost:"跟踪丢失",release:"挂载脱离",proximity:"近距触发",direct:"直接接触",
  surface:"触地",break_lock:"跟踪失效",decoy:"受诱饵影响",structural_loss:"结构失效",outside:"飞出区域",
  landed:"已着陆",complete:"任务完成",scrape:"发生擦碰",collision:"碰撞",flight_fault:"仿真停止",
};
const weatherIcons=["sun","clouds","overcast","rain"];
const phases=["自由飞行","冷机","跑道","进近","编队","拦截","靶场","故障","对抗"];
const partNames=["机身","机鼻","尾段","左翼根","右翼根","左外翼","右外翼","发动机一","发动机二","左平尾","右平尾","左垂尾","右垂尾","前轮","左主轮","右主轮"];
const num=(v:number)=>Math.round(v).toString();
const two=(v:number)=>String(Math.floor(v)).padStart(2,"0");
const fmt=(secs:number)=>two(secs/60)+":"+two(secs%60);
const timeOf=(hour:number)=>two(hour)+":"+two(hour%1*60);
const attr=(el:HTMLElement,value:string)=>{if(el.textContent!==value)el.textContent=value;};
const esc=(s:unknown)=>String(s).replaceAll("&","&amp;").replaceAll("<","&lt;").replaceAll(">","&gt;").replaceAll('"',"&quot;");
const buttons=(...items:string[])=>'<div class="buttons">'+items.join("")+'</div>';
function button(key:string,label:string,ic="",accent=false){
  return '<button class="'+(accent?"primary":"secondary")+'" data-action="'+key+'">'+
     (ic?icon(ic):"")+esc(label)+'</button>';
}
function choice(key:string,title:string,sub:string,ic:string,current=false) {
  return '<button class="choice'+(current?" active":"")+'" data-action="'+key+'" aria-pressed="'+current+'">'+
    icon(ic)+'<span><b>'+esc(title)+'</b><small>'+esc(sub)+'</small></span>'+icon(current?"check":"right")+'</button>';
}
const row=(name:string,html:string)=>'<div class="row"><span>'+name+'</span>'+html+'</div>';
const combo=(key:string,items:string[],value:number)=>'<select aria-label="'+key+'" data-config="'+key+'">'+
  items.map((label,i)=>'<option value="'+i+'"'+(value===i?" selected":"")+'>'+esc(label)+'</option>').join("")+"</select>";
const toggle=(key:string,label:string,on:boolean)=>row('<label for="'+key+'">'+label+'</label>',
  '<input type="checkbox" data-config="'+key+'" id="'+key+'" '+(on?"checked":"")+'>');
const slider=(key:string,label:string,value:number,min:number,max:number,unit:string)=>row(label,
  '<input aria-label="'+label+'" type="range" data-config="'+key+'" min="'+min+'" max="'+max+'" value="'+
  value+'"><strong id="'+key+'-display">'+value+unit+'</strong>');
const select=<T extends HTMLElement=HTMLElement>(query:string)=>document.querySelector<T>(query)!;
function readStore<T>(key:string,base:T):T {
  try {return JSON.parse(localStorage.getItem("ac."+key)??"null")??base;}catch{return base;}
}
function saveStore(key:string,val:unknown){try{localStorage.setItem("ac."+key,JSON.stringify(val));}catch{/* ephemeral */}}

let gpu:GPU,atlas:Atlas,sim:Simulator,hangar:Hangar|undefined,view:FlightView|undefined;
let network:RemoteRoom|undefined,frame:Frame|undefined;
let config:Settings={...defaultFlight,hour:7.5,...readStore<Partial<Settings>>("mission",{})};
if(!fleet.includes(config.aircraft) || !airports[config.runway]) config={...defaultFlight};
let currentConfig={...config};
const prefs={
  quality:1, invert:false,sensitivity:100,trim:0,sound:true,aux:true,leftHand:false,
  ...readStore<Partial<{quality:number;invert:boolean;sensitivity:number;sound:boolean;aux:boolean;leftHand:boolean}>>("prefs",{}),
};
const outfits:Livery[]=["strait","tiger","aluminum"];
let outfit=0,shade=false,paused=false,busy=false;
let timeout=0,drawer="",dialog="",beforeDialog="",lastFrame=0,lastHud=0,remainder=0;
let lastSaved=0,flightStart=0,logSaved=false,timescale=1;
let events:FlightEvent[]=[];
let playback:Frame[]=[], replayAt=-1, replayPlaying=false;
let transition=0;
interface LogItem {plane:string;mission:string;airport:string;date:string;duration:number;end:string;points:number;}
const logs=readStore<LogItem[]>("log",[]);
const pilot=new Pilot((k,v)=>void action(k,v),say);

function say(message:string){
  panes.toast.hidden=false;attr(panes.toast,message);clearTimeout(timeout);
  timeout=window.setTimeout(()=>panes.toast.hidden=true,2900);
}
function showDialog(name:string,title:string,html:string,wide=false){
  dialog=name;
  attr(byId("title"),title);
  panes.content.innerHTML=html;
  panes.dialog.classList.toggle("wide",wide);
  if(!panes.dialog.open)panes.dialog.showModal();
  panes.content.scrollTop=0;
}
function dismiss(){
  if (panes.dialog.open)panes.dialog.close();
  dialog="";
  if(beforeDialog==="pause" && view && paused){beforeDialog="";pauseMenu();}
}
function settings(){
  showDialog("settings","设置",
    row("画面质量",combo("quality",["流畅","均衡","精细"],prefs.quality))+
    slider("sensitivity","摇杆灵敏度",prefs.sensitivity,45,150,"%")+
    toggle("assist","辅助增稳与自动配平",config.assist)+toggle("invert","反转俯仰控制",prefs.invert)+
    toggle("leftHand","交换摇杆与油门位置",prefs.leftHand)+toggle("aux","辅助飞行读数",prefs.aux)+
    toggle("sound","声音",prefs.sound)+
    '<p class="hint">仿真引擎　FlightGear / JSBSim · 120 Hz · '+(sim?.backend??"载入中")+'</p>'+
    buttons(button("credits","资料与许可","book"),button("dismiss","完成","check",true)));
}

function flightPlan(){
  const id=config.aircraft,def=facts[id],s=profiles[id];
  attr(byId("model"),id);attr(byId("role"),def.role);attr(byId("origin"),def.builder);
  attr(byId("subtitle"),def.name);
  attr(byId("counter"),(fleet.indexOf(id)+1)+" / "+fleet.length);
  attr(byId("airport"),runwayName(config.runway));
  attr(byId("mission"),scenarios[config.scenario]);attr(byId("weather"),weather[config.weather]+" · "+timeOf(config.hour));
  attr(byId("loadout"),kits[config.loadout]);attr(byId("fuel"),num(config.fuel*100)+"%");
  byId("fuel-bar").style.width=config.fuel*100+"%";
  byId("specs").innerHTML=[["机长",s.length_m,"m"],["翼展",s.span_m,"m"],["发动机",def.engine,""]]
    .map(([key,n,u])=>"<div><small>"+key+"</small><b>"+n+"</b><em>"+u+"</em></div>").join("");
  if(atlas)atlas.chart(byId<HTMLCanvasElement>("map"),config.runway);
  select('#plan [data-action="weather"] i').outerHTML=icon(weatherIcons[config.weather]);
  saveStore("mission",config);
}
function resize(){
  if(!gpu)return;
  if(view)view.resize();
  else {
    hangar?.resize(byId("stage").clientWidth);
    hangar?.render(true);
  }
}
function showHangar() {
  closeFlyout();
  panes.toast.hidden=true;
  if(panes.dialog.open)panes.dialog.close();
  beforeDialog=dialog="";
  if(view) {
    ++transition;
    logFlight();view.dispose();view=undefined;
  }
  network?.close();network=undefined;
  pilot.active=false;pilot.clear();void pilot.setGyro(false);
  frame=undefined;playback=[];replayAt=-1;
  paused=busy=false;panes.flight.hidden=true;panes.hangar.hidden=false;
  hangar=new Hangar(gpu);
  hangar.select(config.aircraft,outfits[outfit],config.loadout!==3,shade);
  flightPlan();resize();
}
function choosePlane(id:PlayerId) {
  config.aircraft=id;flightPlan();
  hangar?.select(id,outfits[outfit],config.loadout!==3,shade);
  hangar?.render(true);
}
function openMissions() {
  showDialog("missions","选择任务",'<div class="grid">'+missions.map(([ic,hint],i)=>
    choice("task:"+i,scenarios[i],hint,ic,config.scenario===i)).join("")+"</div>",true);
}
function airportList(){
  showDialog("airfields","起降机场",'<canvas id="large-map" width="910" height="622"></canvas>'+
    row("跑道",combo("runway",airports.map((_,i)=>runwayName(i)),config.runway))+
    '<p>高程取自 Mapzen。机场标高为模拟场景整平后的参考值。</p>'+
    buttons(button("dismiss","完成","check",true)),true);
  atlas.chart(byId<HTMLCanvasElement>("large-map"),config.runway);
}
function atmosphere(){
  showDialog("weather","飞行环境",'<div class="grid">'+weather.map((name,i)=>choice("sky:"+i,name,
    ["高能见度","零散积云","低层云幕","强阵风、低能见度"][i],weatherIcons[i],i===config.weather)).join("")+"</div>"+
    row("当地时间",combo("hour",Array.from({length:48},(_,i)=>timeOf(i/2)),Math.round(config.hour*2)))+
    buttons(button("dismiss","完成","check",true)));
}
function stores(){
  const mig=config.aircraft==="MiG-29A";
  const payloads=mig?["R-27R / R-73","R-60M / R-73","练习弹 / 火箭巢 / R-73","仅机炮"]:
    ["AIM-7 / AIM-9M","AIM-9L / AIM-9M","练习弹 / 火箭巢 / AIM-9M","仅机炮"];
  showDialog("stores","挂载与燃油",kits.map((name,i)=>choice("kit:"+i,name,payloads[i],i===3?"plane":"rocket",config.loadout===i)).join("")+
    slider("fuel","内油",Math.round(config.fuel*100),10,100,"%")+
    '<p>挂载与油量会改变质量、惯量和阻力。靶场任务使用练习挂载。</p>'+
    buttons(button("dismiss","完成","check",true)));
}
function guide(){
  const keys=[["方向键或右摇杆","滚转与俯仰，向下拉杆抬头"],["W / S · A / D","增减油门 · 左右方向舵"],
    ["E · Home · Shift","启动 · 停机刹车 · 踩刹车"],["G · F · B","起落架 · 襟翼 · 减速板"],["O · , / .","保持高度航向 · 配平"],
    ["F1–F7 · V","指定镜位或循环视角"],["拖动 · 双指 / 滚轮","转头或环视 · 缩放"],["I · C","开启姿态控制 · 校准握姿"],
    ["1–7 · M","主模式 · 显示/隐藏面板"],["R · T · L","雷达 · 选择航迹 · 跟踪"],["K · Q · 空格","训练武备开关 · 切换 · 释放"],
    ["X · Z","热诱饵 · 箔条"],["N · H · Tab","下一航点 · 返场 · 地图"],["P / Esc · Y","飞行菜单 · 系统面板"]];
  showDialog("help","操控指南",'<p>横握设备，点罗盘图标启用姿态输入。压低右边缘向右滚，上沿往自己带起抬头。拖动摇杆临时接管。仪表随系统变化，座舱开关不可点按。</p>'+
    '<p>冷机可点“启动”自动按序通电，或从系统面板逐台操作。待转速稳定，解除停机刹车后再滑跑。各按钮也有键盘和手柄输入。</p>'+
    keys.map(([key,desc])=>'<div class="key-row"><span>'+desc+'</span><kbd>'+key+'</kbd></div>').join("")+
    buttons(button("dismiss","关闭","check",true)));
}

function flightLog(){
  showDialog("log","飞行记录",logs.length?logs.slice(0,50).map(entry=>
    row("<b>"+esc(entry.plane)+" · "+esc(entry.mission)+"</b><br><small>"+esc(entry.airport)+" · "+esc(entry.date)+"</small>",
        "<span>"+esc(entry.end)+"<br><small>"+fmt(entry.duration)+" · "+entry.points+" 分</small></span>")).join("") :
    '<p>结束一次飞行后，这里会保存机型、任务、时间和结果。记录仅存储在当前设备。</p>'+
    buttons(button("dismiss","返回机库","back")));
}
function logFlight(){
  if(!frame || logSaved || frame.tick<flightStart+36)return;
  logSaved=true;
  logs.unshift({plane:frame.own.id,mission:scenarios[currentConfig.scenario],airport:runwayName(currentConfig.runway),
    date:new Date().toLocaleDateString("zh-CN"),duration:Math.max(0,(frame.tick-flightStart)/120),
    end:frame.objective===1?"任务完成":frame.own.end===0?"返航退出":endings[frame.own.end],points:frame.state.score});
  saveStore("log",logs.slice(0,100));
}
function credits(){
  showDialog("credits","资料与许可",
    '<h3>AirCombat</h3><p>原创程序与机型数据采用 GPL-3.0-or-later。飞行动力学来自 FlightGear 2024.1 的 JSBSim 和 SimGear 支持库。使用 Three.js、Fluent System Icons、Expat 和 nlohmann/json。</p>'+
    '<h3>场景数据</h3><p>© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium. CC BY 4.0.</p>'+
    '<p>Mapzen Terrain Tiles · ETOPO1, NOAA · GMTED2010 and SRTM, USGS. Airport data from OurAirports.</p>'+
    '<p>飞行、气动弹性、传感器、故障与武备均为游戏模拟，精度未经过实机验证。地景不用于现实导航。</p>'+
    buttons(button("dismiss","完成","check",true)));
}
function invite(){
  showDialog("network","多人联机",
    '<p>连接由房主运行的 AirCombat 服务器。浏览器和原生客户端均可加入，不会储存你的角色密钥。</p>'+
    row("服务器",'<input type="text" id="host" autocomplete="off" aria-label="服务器" value="ws://127.0.0.1:8777">')+
    row("身份",'<select id="role-select" aria-label="身份"><option value="pilot">飞行员</option><option value="watch">观察员</option></select>')+
    row("座席",'<select id="seat" aria-label="座席">'+Array.from({length:8},(_,i)=>'<option value="'+i+'">'+(i+1)+'</option>').join("")+'</select>')+
    row("角色密钥",'<input id="credential" aria-label="角色密钥" type="password" autocomplete="off">')+
    '<p class="error" id="join-error"></p>'+buttons(button("dismiss","取消"),button("join","连接房间","connected",true)));
}

async function join(){
  if(busy)return;
  busy=true;
  const input=byId<HTMLInputElement>("credential");
  const id=byId<HTMLSelectElement>("role-select").value;
  const destination=byId<HTMLInputElement>("host").value.trim();
  const slot=+byId<HTMLSelectElement>("seat").value;
  const key=input.value;input.value="";
  const problem=byId("join-error");attr(problem,"正在连接…");
  try{
    const room=await RemoteRoom.connect(destination,key,id,slot,say);
    if(!panes.dialog.open || dialog!=="network"){room.close();return;}
    network=room;
    dismiss();busy=false;
    await enter(room.config,room.frame);
  } catch(err){attr(problem,err instanceof Error?err.message:"联机失败");}
  finally{busy=false;}
}

function flightButtons(){
  const modesEl=byId("mode-panel");
  modesEl.innerHTML=modes.map(([name,,description],i)=>'<button aria-pressed="false" data-action="mode:'+(i+1)+
    '" title="'+description+'"'+(i===4 && frame!.own.id==="F-20"?" disabled":"")+'><small>'+(i+1)+
    '</small><span>'+name+'</span></button>').join("");
  byId("engine-bar").innerHTML='<button data-action="systems" id="n2" title="动力系统"></button>'+
    '<button class="primary" data-cmd="start" id="start-engine">启动</button><button data-cmd="parking" id="park">停机刹车</button>';
  byId("weapon-bar").innerHTML='<button data-cmd="arm" title="训练武备开关">保险</button>'+
    '<button data-cmd="next_weapon" title="切换武备"></button>'+
    '<button data-action="stores_live" id="track-status" title="挂载与观测"></button>';
  panes.flight.classList.remove("minimal");
  byId("collapse").setAttribute("aria-expanded","true");
  panes.flight.classList.toggle("left-hand",prefs.leftHand);
  pilot.inverted=prefs.invert;pilot.sensitive=prefs.sensitivity*.01;
}

function setToggle(q:string,on:boolean){
  for(const b of document.querySelectorAll<HTMLElement>(q))if(b.getAttribute("aria-pressed")!==String(on))
    b.setAttribute("aria-pressed",String(on));
}
function closeFlyout(){drawer="";panes.flyout.hidden=true;panes.flyout.innerHTML="";}
function flyout(type:string){
  if(!frame)return;
  panes.toast.hidden=true;
  if(drawer===type){closeFlyout();return;}
  drawer=type;
  const hw=(command:string,name:string)=>'<button data-cmd="'+command+'">'+name+'</button>';
  const commandList=type==="systems"?
    '<div id="bus"></div><div class="grid">'+hw("power","蓄电池")+hw("start","自动启动")+
    hw("engine1",frame.own.id==="F-20"?"发动机":"左发动机")+(frame.own.id==="F-20"?"":hw("engine2","右发动机"))+
    hw("canopy","座舱盖")+hw("parking","停机刹车")+hw("gear","起落架")+hw("flaps","切换襟翼")+
    hw("airbrake","减速板")+hw("level","平飞保持")+hw("assist","增稳")+hw("lights","飞行读数")+
    hw("home","返场")+hw("waypoint","下一航点")+hw("extinguish1","灭火 1")+
    (frame.own.id==="F-20"?"":hw("extinguish2","灭火 2"))+
    hw("trimDown","配平 −")+hw("trimUp","配平 +")+hw("eject_ask","弹射…")+'</div>':
    type==="view"?'<div class="grid">'+cameras.map((title,k)=>button("view_index:"+k,title)).join("")+
    button("reset_camera","镜位回中","reset")+"</div>":
    '<div id="bus"></div><div class="grid">'+hw("arm","训练开关")+hw("next_weapon","切换武备")+
    hw("radar","雷达")+hw("lock","跟踪")+hw("next_track","选择航迹")+hw("chaff","箔条")+
    hw("flare","热诱饵")+hw("jettison","抛弃外挂")+'</div>';
  panes.flyout.innerHTML='<div class="row"><strong>'+({systems:"飞机系统",view:"选择镜位",stores_live:"挂载与观测"}[type]??"")+
    '</strong><button class="icon" data-action="hide_drawer" title="返回">'+icon("close")+'</button></div>'+commandList;
  panes.flyout.hidden=false;
  hud(frame,true);
}

function hud(f:Frame,force=false){
  const now=performance.now();
  if(!force && now-lastHud<44)return;
  lastHud=now;
  const s=f.state;
  const metric=f.own.id==="MiG-29A";
  const v=s.cas*(metric?3.6:1.94384),alt=s.altitude*(metric?1:3.28084);
  pilot.display(f);
  attr(byId("leg"),"WP "+(s.wp<0?"RTB":two(s.wp+1))+" · "+(s.range/1000).toFixed(1)+" km");
  attr(byId("flight-label"),f.own.id+"  /  "+phases[currentConfig.scenario]+
    (network?" · "+(network.frame?.controlled?"联机":"观战"):"")+(timescale!==1?" · ×"+timescale:""));
  attr(byId("camera"),cameras[pilot.camera.mode]);
  attr(byId("readings"),num(v)+(metric?" km/h":" kt")+"   "+num(alt)+(metric?" m":" ft")+
    "   "+String(Math.round(s.heading)%360).padStart(3,"0")+"°   "+s.nz.toFixed(1)+" G");
  byId("readings").hidden=!prefs.aux;
  const overlay=byId("physiology");
  overlay.style.boxShadow="inset 0 0 "+(10+s.blackout*36)+"vmax "+(s.blackout*.24)+"vmax rgba(0,0,0,"+s.blackout+")";
  overlay.style.backgroundColor=s.redout>.2?"rgba(131,0,0,"+s.redout*.67+")":"rgba(0,0,0,"+s.blackout*.94+")";
  const lock=byId("standing");
  const alerts=[
    network && !network.connected?"连接中断":"",
    network?.frame?.paused?"房间暂停":"",
    s.gLock?"过载意识丧失":s.overload?"过载":"",
    s.engines.some(e=>e.fire>0)?"发动机起火":"",
    s.stalls?"大迎角":"",
    s.lowFuel?"低油量":"",
    s.gearLock===2?"超速，无法放轮":s.gearLock===4?"起落架故障":"",
    s.armed && s.weapon>1 && s.weapon<8 && s.seeker===2?"导引头准备中":"",
    s.level?"平飞保持":"",
    s.parking&&s.throttle>.15?"请解除停机刹车":"",
  ].filter(Boolean);
  attr(lock,alerts.join("   ·   "));lock.hidden=!alerts.length;
  const pilotButtons:Record<string,boolean>={
    power:s.battery,engine1:!!s.engines[0]?.run,engine2:!!s.engines[1]?.run,
    parking:s.parking,gear:s.gearDown,flaps:s.flaps>.05,canopy:f.own.canopy>.5,airbrake:s.airbrake>.5,
    assist:s.assist,level:s.level,arm:s.armed,lights:prefs.aux,radar:s.radar,lock:s.locked,
  };
  for(const el of panes.flight.querySelectorAll<HTMLElement>("[data-cmd]")){
    const key=el.dataset.cmd!;
    if(key in pilotButtons){
      const flag=String(pilotButtons[key]);
      if(el.getAttribute("aria-pressed")!==flag)el.setAttribute("aria-pressed",flag);
    }
  }
  setToggle('[data-action="gyro"]',pilot.gyro);
  for(let m=1;m<=7;++m)setToggle('[data-action="mode:'+m+'"]',s.mode===m);
  const engines=s.engines.map(e=>Math.round(e.n2)+"%").join(" / ");
  attr(byId("n2"),"N₂  "+engines);
  const start=byId<HTMLButtonElement>("start-engine");
  start.hidden=s.engines.every(e=>e.stage===3) || !s.wow;
  const starting=s.engines.some(e=>e.stage===1||e.stage===2);
  attr(start,starting?"启动中":"启动");
  byId("park").hidden=!s.wow && !s.parking;
  const weaponBar=byId("weapon-bar");
  weaponBar.hidden=s.mode===1 && !s.armed;
  attr(weaponBar.querySelector("[data-cmd=arm]")!,s.armed?"解除保险":"保险");
  attr(weaponBar.querySelector("[data-cmd=next_weapon]")!,weapons[s.weapon]??"空架");
  attr(byId("track-status"),s.armed?(seekers[s.seeker]??""):"武备");
  const p=byId("bus");
  if(p && drawer==="systems"){
    const a=s.engines.map((e,i)=>(s.engines.length>1?(i===0?"左":"右"):"发动机")+"  "+stages[e.stage]+"  "+num(e.n2)+"%  "+num(e.egt)+"°C "+inhibits[e.inhibit]);
    attr(p,a.join("\n")+"\n电压 "+s.volts.toFixed(1)+" V   油量 "+num(s.fuel)+" kg\n液压 "+
      s.pressure.map(q=>num(q*100)+"%").join(" / ")+"   配平 "+num(s.trim*100)+"%");
  } else if(p && drawer==="stores_live") {
    attr(p,weapons[s.weapon]+"   "+seekers[s.seeker]+"\n机炮 "+s.rounds+"   热诱饵 "+s.flares+"   箔条 "+s.chaff+
      "\n信号 "+num(s.signal*100)+"%   跟踪 "+num(s.quality*100)+"%\n航迹 "+
      s.tracks.map(x=>(x.friendly?"友":"机")+" "+x.id+" "+(x.distance/1000).toFixed(1)+" km").join("  "));
  }
}

function command(k:string) {
  if(!frame)return;
  const s=frame.state;
  const switches:Record<string,boolean>={
    power:s.battery,engine1:!!s.engines[0]?.run,engine2:!!s.engines[1]?.run,
    parking:s.parking,gear:s.gearDown,canopy:frame.own.canopy>.5,airbrake:s.airbrake>.1,
    level:s.level,assist:s.assist,arm:s.armed,radar:s.radar,lock:s.locked,
  };
  if(k==="lights"){prefs.aux=!prefs.aux;return;}
  if(k==="eject_ask"){
    closeFlyout();pause();
    showDialog("eject","确认弹射",'<p>弹射将结束本次驾驶。</p>'+buttons(button("resume","取消"),button("eject","弹射","alert",true)));
    return;
  }
  if(k==="start") {
    if(!s.wow && s.engines.every(e=>e.stage===3))return;
    pilot.throttle=0;
  }
  if(k==="flaps"){
    const level=s.flaps===0?.5:s.flaps===.5?1:0;
    say("襟翼 "+level*100+"%");pilot.enqueue(k,level);return;
  }
  if(k==="gear" && s.wow){say("轮载保护，起落架不能收起");return;}
  if(k==="trimDown" || k==="trimUp"){
    prefs.trim=clamp(prefs.trim+(k==="trimDown"?-.055:.055),-1);pilot.enqueue("trim",prefs.trim);return;
  }
  if(k.startsWith("extinguish")){
    pilot.enqueue("extinguish",Number(k.at(-1)));return;
  }
  if(k==="canopy" && !s.wow){say("只能在地面开关舱盖");return;}
  pilot.enqueue(k,k in switches?Number(!switches[k]):1);
}

function pretty(e:FlightEvent){
  return (tips[e.key]??e.key)+(e.part>=0 && ["failure","separation","direct","proximity"].includes(e.key)?
    " · "+(partNames[e.part]??"动力单元"):"")+(e.key==="touchdown"?" "+e.value.toFixed(1)+" m/s":"");
}
function pause(){
  if(!view || paused)return;
  panes.toast.hidden=true;
  paused=true;
  pilot.active=false;
  pilot.clear();closeFlyout();
  if(network) network.send({axes:{throttle:pilot.throttle,roll:0,pitch:0,yaw:0,brake:0,center:true,pose:null,trigger:false},buttons:[]});
}
function pauseMenu(){
  if(!frame)return;
  pause();beforeDialog="";
  const end=endings[frame.own.end];
  const recent=events.filter(e=>tips[e.key]).slice(-5).reverse();
  const summary='<p>'+esc(frame.own.id)+" · "+esc(scenarios[currentConfig.scenario])+" · "+fmt(frame.tick/120)+
    " · "+frame.state.score+" 分"+(network?" · 房间仍在运行":"")+"</p>";
  const data=recent.map(e=>row(fmt(e.tick/120),esc(pretty(e)))).join("");
  showDialog("pause",frame.own.end?end:frame.objective===1?"已完成任务":network?"飞行菜单":"已暂停",
    summary+(frame.own.damage.length?'<p>受损部件　'+frame.own.damage.map(d=>
      (partNames[d.id]??"动力单元")+(d.detached?" 脱落":" "+num((1-d.health)*100)+"%")).join("　")+'</p>':"")+
    (data?"<h3>最近事件</h3>"+data:"")+
    buttons(button("resume",frame.own.end?"继续观察":"继续飞行","play",true),button("hangar","返回机库","plane"))+
    '<div class="grid">'+(!network?choice("restart","重新开始","重置本次任务","refresh"):"")+
    choice("replay","回看飞行","最近 "+Math.round(playback.length/10)+" 秒","replay")+
    choice("help","操控指南","触控与键盘","book")+choice("settings","设置","画质与操纵","settings")+
    (!network?choice("time","时间倍率","当前 ×"+timescale,"timer")+
    choice("damage","故障模拟","选择局部损伤","warning"):"")+"</div>");
}
function resume() {
  if(!view)return;
  beforeDialog=dialog="";if(panes.dialog.open)panes.dialog.close();
  replayAt=-1;replayPlaying=false;lastFrame=performance.now();remainder=0;
  lastHud=0;paused=false;pilot.active=true;
  panes.flight.classList.remove("review");byId("strip").innerHTML="";
}
function rewind(){
  if(!frame || playback.length<3)return say("还没有足够的飞行记录");
  panes.dialog.close();dialog="";replayAt=0;replayPlaying=true;
  panes.flight.classList.add("review");
  byId("strip").innerHTML='<button data-action="toggle_replay">'+icon("pause")+'</button><span id="timestamp"></span><input id="seek" type="range" min="0" max="'+
    (playback.length-1)+'" aria-label="回放位置"><button data-action="leave_replay">结束回看</button>';
  byId<HTMLInputElement>("seek").oninput=e=>{
    replayPlaying=false;replayAt=Number((e.currentTarget as HTMLInputElement).value);
  };
}

async function enter(settings:Settings,online?:Frame){
  if(busy || !sim)return;
  busy=true;
  const generation=++transition;
  beforeDialog=dialog="";if(panes.dialog.open)panes.dialog.close();
  paused=true;
  panes.hangar.hidden=true;panes.flight.hidden=true;
  closeFlyout();byId("splash").hidden=false;attr(byId("loading"),"正在准备飞行");
  await new Promise(requestAnimationFrame);
  try {
    if(view){logFlight();view.dispose();view=undefined;}
    if(hangar){hangar.dispose();hangar=undefined;}
    currentConfig={...defaultFlight,...settings};
    const initial=online??sim.start(currentConfig);
    currentConfig.aircraft=initial.state.id as PlayerId;
    frame=initial;
    view=new FlightView(gpu,atlas,currentConfig);
    pilot.clear();pilot.camera=newCamera();pilot.throttle=frame.state.throttle;
    timescale=1;prefs.trim=0;logSaved=false;
    playback=[];events=[];flightStart=lastSaved=frame.tick;
    flightButtons();hud(frame,true);
    view.render(frame,pilot.camera);
    await view.settle();
    if(generation!==transition)return;
    view.render(frame,pilot.camera);
    byId("splash").hidden=true;panes.flight.hidden=false;
    resume();
    say(network?("已加入房间 · 座席 "+(initial.slot+1)):missions[currentConfig.scenario][1]);
    loop(lastFrame);
  } catch(e) {
    byId("splash").hidden=true;showHangar();say(String(e));
    console.error(e);
  } finally {busy=false;}
}

let raf=0;
function loop(now:number) {
  const scene=view;
  if(!scene || !frame)return;
  cancelAnimationFrame(raf);
  raf=requestAnimationFrame(loop);
  const dt=clamp((now-lastFrame)/1000.,0,.25);
  lastFrame=now;
  if(paused && replayAt<0)return;
  try {
    if(replayAt>=0){
      if(replayPlaying)replayAt=Math.min(playback.length-1,replayAt+dt*10);
      if(replayAt>=playback.length-1)replayPlaying=false;
      const sample=playback[Math.floor(replayAt)];
      byId<HTMLInputElement>("seek").value=String(Math.floor(replayAt));
      attr(byId("timestamp"),fmt(sample.tick/120));
      scene.render(sample,pilot.camera);hud(sample);return;
    }
    if(network){
      if(!network.connected){pauseMenu();return;}
      network.send(pilot.sample(dt,frame.state.mode));
      const sample=network.read();
      if(sample)frame=sample;
      else return;
    } else {
      remainder+=dt*120*timescale;
      const steps=Math.floor(remainder);
      if(steps<=0)return;
      remainder-=steps;
      frame=sim.advance(steps,pilot.sample(dt,frame.state.mode));
    }
    if(frame.tick-lastSaved>=12 || !playback.length){
      playback.push(frame);lastSaved=frame.tick;
      if(playback.length>900)playback.shift();
    }
    for(const event of frame.events)if(tips[event.key]){
      if(events.length>320)events.shift();
      events.push(event);
      if(event.key!=="surface" && event.key!=="scrape")say(pretty(event));
    }
    scene.render(frame,pilot.camera);
    hud(frame);
    if(frame.own.end && !logSaved && frame.tick>flightStart+36) {
      logFlight();
      const stamp=transition;
      setTimeout(()=>{if(view && stamp===transition && !paused)pauseMenu();},3200);
    }
  } catch(e){pause();console.error(e);pauseMenu();attr(byId("title"),"仿真已暂停 · "+String(e).slice(0,80));}
}

async function action(key:string,arg?:number){
  if (busy && key!=="dismiss")return;
  const [cmd,n]=key.split(":");
  const index=arg??Number(n);
  if(["settings","help","credits"].includes(cmd) && dialog==="pause")beforeDialog="pause";
  switch(cmd) {
    case "dismiss": if(dialog==="pause" || dialog==="route" || dialog==="eject")resume();else dismiss();break;
    case "hangar":
      if(view){hideNetwork();showHangar();}
      else dismiss();
      break;
    case "missions":openMissions();break;
    case "network":invite();break;
    case "join":await join();break;
    case "log":flightLog();break;
    case "settings":settings();break;
    case "credits":credits();break;
    case "help":guide();break;
    case "airfields":airportList();break;
    case "weather":atmosphere();break;
    case "stores":stores();break;
    case "previous":case "next":choosePlane(fleet[(fleet.indexOf(config.aircraft)+(cmd==="next"?1:-1)+fleet.length)%fleet.length]);break;
    case "reset":hangar?.reset();hangar?.render();break;
    case "paint":outfit=(outfit+1)%outfits.length;choosePlane(config.aircraft);say(["原型涂装","沙漠涂装","金属涂装"][outfit]);break;
    case "inspect":shade=!shade;choosePlane(config.aircraft);say(shade?"打开座舱盖":"关闭座舱盖");break;
    case "fleet":
      showDialog("fleet","选择飞机",fleet.map((id,i)=>choice("aircraft:"+i,id+"   "+facts[id].name,
        facts[id].role+"  ·  "+facts[id].engine,"plane",config.aircraft===id)).join("")+
        '<h3>仅 AI 驾驶</h3><p>F-5E Tiger II</p>');break;
    case "aircraft":choosePlane(fleet[index]);dismiss();break;
    case "task":
      config.scenario=index;
      if(index===6)config.loadout=2;
      if(index===5 || index===8)config.loadout=0;
      flightPlan();dismiss();break;
    case "sky":config.weather=index;flightPlan();atmosphere();break;
    case "kit":config.loadout=index;if(index!==2&&config.scenario===6)config.scenario=0;
      choosePlane(config.aircraft);stores();break;
    case "fly":await enter(config);break;
    case "restart":await enter(currentConfig);break;
    case "pause":
      if(replayAt>=0){void action("leave_replay");break;}
      if(!panes.flyout.hidden){closeFlyout();break;}
      if(paused)resume();else pauseMenu();break;
    case "resume":resume();break;
    case "gyro":await pilot.setGyro(!pilot.gyro);break;
    case "recenter":pilot.center();say(pilot.gyro?"保持握姿，已回中":"尚未启用陀螺仪");break;
    case "time":timescale=timescale===1?2:timescale===2?4:timescale===4?.5:1;pauseMenu();break;
    case "mode":
      if(frame?.own.id==="F-20" && index===5){say("F-20 没有头盔指向设备");break;}
      pilot.enqueue("mode",index);break;
    case "systems":case "view":case "stores_live":flyout(cmd);break;
    case "hide_drawer":closeFlyout();break;
    case "view_index":case "camera_next":case "reset_camera":{
      const mode=cmd==="view_index"?index:cmd==="camera_next"?(pilot.camera.mode+1)%cameras.length:pilot.camera.mode;
      pilot.camera=newCamera(mode);
      closeFlyout();say(cameras[mode]);break;
    }
    case "panel":{
      const folded=panes.flight.classList.toggle("minimal");
      byId("collapse").setAttribute("aria-expanded",String(!folded));closeFlyout();break;
    }
    case "route":
      if(!frame)return;
      pause();
      showDialog("route","航路地图",'<canvas id="large-map" width="940" height="650"></canvas>'+
        row("航点方位",num(frame.state.bearing)+"°")+row("剩余距离",(frame.state.range/1000).toFixed(1)+" km")+
        buttons(button("go_home","返场","landing"),button("go_next","下一航点","next"),button("resume","关闭","check",true)),true);
      atlas.chart(byId<HTMLCanvasElement>("large-map"),currentConfig.runway,frame.own.position,frame.state.waypoint);break;
    case "go_home":case "go_next":resume();pilot.enqueue(cmd==="go_home"?"home":"waypoint");break;
    case "eject":resume();pilot.enqueue("eject");break;
    case "replay":rewind();break;
    case "leave_replay":
      replayAt=-1;panes.flight.classList.remove("review");
      byId("strip").innerHTML="";pauseMenu();break;
    case "toggle_replay":
      if(replayAt>=playback.length-1)replayAt=0;
      replayPlaying=!replayPlaying;
      select('[data-action="toggle_replay"]').innerHTML=icon(replayPlaying?"pause":"play");break;
    case "damage":
      beforeDialog="pause";
      showDialog("damage","模拟故障",'<p>每次注入一次局部故障。后续结果由飞行与结构模型计算，重启任务可以恢复。</p>'+
        choice("inject:3","左翼根 · 变形","检查液压与燃油泄漏","warning")+
        choice("inject:6","右外翼 · 脱落","检查非对称升力","plane")+
        choice("inject:7","发动机 · 失火","检查油温、灭火与推力下降","g")+
        choice("inject:13","前起落架 · 损坏","检查收放状态","landing"));break;
    case "inject":
      if(!network && frame){
        const reply=sim.request<Frame>({op:"fault",part:index,severity:index===6?1.45:index===13?.93:.674,fire:index===7});
        frame=reply;resume();say(partNames[index]+"故障");
      }break;
    case "fullscreen":
      try{if(document.fullscreenElement)await document.exitFullscreen();else await document.documentElement.requestFullscreen();}
      catch{say("当前环境不支持全屏切换");}break;
    default:command(cmd);
  }
}
function hideNetwork(){network?.close();network=undefined;}

function bind(){
  hydrate();
  if(!document.fullscreenEnabled)select('[data-action="fullscreen"]').hidden=true;
  window.addEventListener("resize",resize);
  window.addEventListener("aircombat-pause",()=>{if(view && !paused)pauseMenu();});
  window.addEventListener("aircombat-back",()=>{
    if(panes.dialog.open)void action("dismiss");
    else if(view)void action("pause");
  });
  document.addEventListener("contextmenu",e=>{
    if(!(e.target instanceof HTMLInputElement))e.preventDefault();
  });
  document.addEventListener("click",e=>{
    const b=(e.target as HTMLElement).closest<HTMLButtonElement>("button");
    if (!b || b.disabled)return;
    if(b.dataset.action)void action(b.dataset.action);
    else if(b.dataset.cmd)command(b.dataset.cmd);
  });
  panes.dialog.addEventListener("cancel",e=>{e.preventDefault();void action("dismiss");});
  panes.dialog.addEventListener("input",e=>{
    const box=e.target as HTMLInputElement;
    const name=box.dataset.config;
    if(!name)return;
    const v=Number(box.value);
    switch(name){
      case "runway":
        config.runway=v;atlas.chart(byId<HTMLCanvasElement>("large-map"),v);break;
      case "hour":config.hour=v/2;break;
      case "fuel":config.fuel=v*.01;attr(byId("fuel-display"),v+"%");break;
      case "quality":prefs.quality=v;gpu.quality=v;resize();break;
      case "assist":config.assist=box.checked;if(view)pilot.enqueue("assist",Number(box.checked));break;
      case "leftHand":prefs.leftHand=box.checked;panes.flight.classList.toggle("left-hand",prefs.leftHand);break;
      case "invert":pilot.inverted=prefs.invert=box.checked;pilot.center();break;
      case "aux":prefs.aux=box.checked;break;
      case "sound":prefs.sound=box.checked;break;
      case "sensitivity":prefs.sensitivity=v;pilot.sensitive=v*.01;attr(byId("sensitivity-display"),v+"%");break;
    }
    saveStore("prefs",prefs);flightPlan();
  });
  window.addEventListener("keydown",e=>{
    if(view||panes.dialog.open || busy)return;
    if(e.key==="ArrowRight")void action("next");
    if(e.key==="ArrowLeft")void action("previous");
    if(e.key==="Enter" && (e.target===document.body || e.target===byId("world")))void action("fly");
  });
  document.addEventListener("visibilitychange",()=>{
    if(document.hidden && view && !paused)pauseMenu();
  });
  orbit(byId("stage"),(x,y,z)=>{hangar?.move(x*2.03,y*1.24,z);hangar?.render();},
    ()=>{hangar?.reset();hangar?.render();});
}
async function boot(){
  bind();
  gpu=new GPU(byId<HTMLCanvasElement>("world"));
  if(!localStorage.getItem("ac.prefs") && gpu.software)prefs.quality=0;
  gpu.quality=prefs.quality;
  document.documentElement.classList.toggle("reduce",gpu.software);
  flightPlan();
  attr(byId("loading"),"载入海峡两岸地景");
  atlas=await Atlas.open();
  showHangar();byId("splash").hidden=true;
  sim=await Simulator.open(atlas.bytes);
  byId<HTMLButtonElement>("launch").disabled=false;
  attr(select("#launch span"),"开始飞行");
}
boot().catch(err=>{
  console.error(err);byId("splash").hidden=false;
  attr(byId("loading"),"无法启动 AirCombat。请确认支持 WebGL 2，并通过本地服务打开。\n"+String(err));
});
