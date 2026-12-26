// SPDX-License-Identifier: GPL-3.0-or-later
import {screenAttitude} from "./motion.mjs";
import {modes, createHud} from "./hud.mjs";
import {createSky} from "./sky.mjs";

const $ = selector => document.querySelector(selector);
const status = $("#status"), profile = $("#profile"), gyro = $("#gyro");
const power = $("#throttle"), stick = $("#stick"), rudder = $("#rudder");
const keys = new Set();
const clamp = (v, min=-1) => Math.max(min, Math.min(1,v));
const pilot = crypto.getRandomValues(new Uint32Array(4)).join("-");
let bank = null, pedal = null, throttle, motion, gyroTime = 0;
let mode = 1, center = false, lastToast;
let axes = [0,0,0,0], telemetry = null;

function toast(message) {
  $("#toast").textContent = message;
  clearTimeout(lastToast);
  lastToast = setTimeout(() => { $("#toast").textContent = ""; },2300);
}

const config = await fetch("/config").then(r => r.json()).catch(() => {
  status.textContent = "服务未连接";
  throw Error("Cannot read local aircraft registry");
});
for (const id of Object.keys(config.aircraft)) profile.add(new Option(id,id));
const buttons = modes.map(([name,code,title],i) => {
  const button = document.createElement("button");
  button.title = title + " · " + code;
  const n = document.createElement("b");
  n.textContent = i+1;
  button.append(n,name);
  button.onclick = () => select(i+1);
  $("#modes").append(button);
  return button;
});

function select(slot) {
  if (!(config.aircraft[profile.value] & (1 << (slot-1)))) {
    toast(profile.value + " 暂无此模式");
    return;
  }
  mode = slot;
  buttons.forEach((button,i) => button.setAttribute("aria-pressed",mode===i+1));
}
function changeProfile() {
  buttons.forEach((b,i) => b.disabled = !(config.aircraft[profile.value] & (1 << i)));
  select(1);
  center = true;
  motion = null;
}
changeProfile();
profile.onchange = changeProfile;
$("#toggle").onclick = () => {
  $("#modes").hidden = !$("#modes").hidden;
  $("#toggle").setAttribute("aria-expanded",!$("#modes").hidden);
};
$("#source").textContent = config.flightgear ?
  "收到 FlightGear 遥测后接管操纵。等候连接时只显示本地预览。请在模拟器中选择实际机型。" :
  "本地预览按操纵量倾斜视野。空速和高度是仪表样值，未接入飞行模型。";
$("#help").onclick = () => { clearInput(); $("dialog").showModal(); };
$("#fullscreen").hidden = !document.fullscreenEnabled;
$("#fullscreen").onclick = async () => {
  try {
    if (document.fullscreenElement) await document.exitFullscreen();
    else await document.documentElement.requestFullscreen();
  } catch { toast("浏览器未允许全屏"); }
};

function recenter() {
  center = true;
  motion = null;
  if (gyroOn()) toast("已请求校准，请保持握姿");
  else toast("开启陀螺仪后可校准握姿");
}
$("#center").onclick = recenter;
function gyroOn() { return gyro.getAttribute("aria-pressed")==="true"; }
function pose(e) {
  const sample = screenAttitude(e.beta, e.gamma, screen.orientation?.angle ?? window.orientation ?? 0);
  if (sample) {
    motion = [sample.roll, sample.pitch];
    gyroTime = performance.now();
  }
}
function stopGyro() {
  window.removeEventListener("deviceorientation",pose);
  gyro.setAttribute("aria-pressed",false);
  motion = null;
  center = true;
}
gyro.onclick = async () => {
  if (gyroOn()) {
    stopGyro();
    return toast("已切换至摇杆");
  }
  const sensor = window.DeviceOrientationEvent;
  if (!sensor) return toast("此环境没有姿态传感器，请使用摇杆");
  try {
    if (sensor.requestPermission && await sensor.requestPermission() !== "granted") {
      return toast("需要姿态传感器权限");
    }
    window.addEventListener("deviceorientation",pose);
    gyro.setAttribute("aria-pressed",true);
    gyroTime = performance.now();
    recenter();
  } catch { toast("无法启用姿态传感器，请使用摇杆"); }
};
screen.orientation?.addEventListener("change",() => { if (gyroOn()) recenter(); });
window.addEventListener("orientationchange",() => { if (gyroOn()) recenter(); });

function drag(element, onmove, onrelease) {
  let pointer = null;
  element.onpointerdown = e => {
    if (pointer !== null || e.button !== 0) return;
    element.setPointerCapture(pointer = e.pointerId);
    onmove(e);
  };
  element.onpointermove = e => { if (pointer===e.pointerId) onmove(e); };
  element.onlostpointercapture = element.onpointerup = element.onpointercancel = e => {
    if (pointer !== e.pointerId) return;
    pointer = null;
    onrelease();
  };
}
function setThrottle(value) {
  throttle = clamp(value,0);
  const percent = Math.round(100*throttle);
  power.setAttribute("aria-valuenow",percent);
  power.style.setProperty("--value",percent+"%");
  $("#power").textContent = percent + "%";
}
setThrottle(config.flightgear ? 0 : .65);
drag(power,e => {
  const r = $(".rail").getBoundingClientRect();
  setThrottle((r.bottom-e.clientY)/r.height);
},()=>{});
drag(stick,e => {
  const r = $(".ring").getBoundingClientRect();
  bank = [clamp(((e.clientX-r.left)/r.width-.5)*3),clamp(((e.clientY-r.top)/r.height-.5)*3)];
},()=>{bank=null;});
drag(rudder,e => {
  const r = $("#rudder div").getBoundingClientRect();
  pedal = clamp((e.clientX-r.left)/r.width*2-1);
},()=>{pedal=null;});

function clearInput() {
  bank = pedal = motion = null;
  keys.clear();
  center = true;
}
window.addEventListener("blur",clearInput);
document.addEventListener("visibilitychange",clearInput);
window.addEventListener("keydown",e => {
  if (e.ctrlKey || e.altKey || e.metaKey || $("dialog").open) return;
  const k = e.key.toLowerCase();
  if (/^[1-7]$/.test(k)) select(Number(k));
  else if (k==="m" && !e.repeat) $("#toggle").click();
  else if (k==="c" && !e.repeat) recenter();
  else if (["arrowleft","arrowright","arrowup","arrowdown","a","d","w","s"].includes(k)) {
    e.preventDefault();
    keys.add(k);
  }
});
window.addEventListener("keyup",e => keys.delete(e.key.toLowerCase()));
function keyAxis(neg,pos) { return Number(keys.has(pos))-Number(keys.has(neg)); }
function inputs() {
  const x = keyAxis("arrowleft","arrowright"), y = keyAxis("arrowup","arrowdown");
  const now = performance.now();
  if (gyroOn() && now-gyroTime>1800) {
    stopGyro();
    toast("未收到姿态数据，已切回摇杆");
  }
  const frame = {
    pilot, aircraft:profile.value, mode, center,
    motion: now-gyroTime<200 ? motion : null,
    stick: bank ?? (x || y ? [x,y] : null),
    yaw: pedal ?? keyAxis("a","d"), throttle,
  };
  // Send a sensor sample only once, so the native watchdog can expire it.
  motion = null;
  center = false;
  return frame;
}

function indicate(label, live=false) {
  if (status.textContent !== label) status.textContent = label;
  status.classList.toggle("live",live);
}
let pending = false, retry = 0, lastSent = 0;
async function send() {
  pending = true;
  const frame = inputs();
  const cancel = new AbortController();
  const timer = setTimeout(()=>cancel.abort(),750);
  try {
    const response = await fetch("/frame",{method:"POST",signal:cancel.signal,
      headers:{"Content-Type":"application/json"},body:JSON.stringify(frame)});
    if (!response.ok) throw Error(response.status===409 ? "其他窗口控制中" : "服务未连接");
    const data = await response.json();
    if (profile.value!==frame.aircraft) return;
    if (mode===frame.mode && data.mode!==mode) select(data.mode);
    axes = data.axes;
    telemetry = data.telemetry;
    if (telemetry) indicate("FG 遥测", true);
    else indicate(config.flightgear ? "等待 FG · 预览" : "操控预览");
  } catch (err) {
    center = true;
    axes = [0,0,0,0];
    telemetry = null;
    indicate(err.message==="其他窗口控制中" ? err.message : "服务未连接");
    retry = performance.now()+700;
  } finally {
    clearTimeout(timer);
    pending = false;
  }
}
const drawHud = createHud($("#hud"));
const drawSky = createSky($("#sky"));
const knob = $(".ring i"), marker = $("#rudder i");
const header = {};
function measureHeader() {
  const bar = $("header").getBoundingClientRect();
  header.side = Math.max(profile.getBoundingClientRect().right, innerWidth - $(".tools").getBoundingClientRect().left);
  header.mid = (bar.top+bar.bottom)/2;
  header.bottom = bar.bottom;
}
measureHeader();
window.addEventListener("resize",measureHeader);
const sizes = new ResizeObserver(measureHeader);
for (const element of [profile, $(".tools"), $("header")]) sizes.observe(element);
let lastTime = 0;
function render(t) {
  const elapsed = Math.min((t-lastTime)/1000,.1);
  lastTime = t;
  if (keys.has("w") || keys.has("s")) setThrottle(throttle+elapsed*.45*keyAxis("s","w"));
  if (!pending && !document.hidden && t>retry && t-lastSent>=15) { lastSent=t; send(); }
  const [x,y,z] = axes;
  const length = Math.max(1,Math.hypot(x,y));
  knob.style.left = (50+33*x/length)+"%";
  knob.style.top = (50+33*y/length)+"%";
  marker.style.left = (50+50*z)+"%";
  rudder.setAttribute("aria-valuenow", Math.round(z*100));
  // Fixed reference instruments in preview. Only FlightGear integrates flight.
  const view = telemetry ?? {roll:45*x,pitch:22*y,heading:90+25*z,speed:320,altitude:4500};
  if (drawSky) drawSky(view.roll,view.pitch,view.heading,t/1000);
  else {
    $("#sky").style.transform = "rotate("+(-view.roll)+"deg) translateY("+
      (Math.tan(view.pitch*Math.PI/180)*86.6)+"vh) scale(4)";
  }
  drawHud(view,mode,header);
  requestAnimationFrame(render);
}
requestAnimationFrame(render);
