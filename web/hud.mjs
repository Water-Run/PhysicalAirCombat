// SPDX-License-Identifier: GPL-3.0-or-later
// Panel symbology only. No sensor contacts or inferred flight-path vector.
export const modes = [
  ["导航", "NAV", "导航"], ["搜索", "A/A", "对空搜索"],
  ["垂扫", "V/S", "垂直扫描"], ["轴向", "BST", "轴向截获"],
  ["头瞄", "HMS", "头盔指向"], ["导引", "SKR", "导引头"],
  ["对地", "A/G", "对地"],
];

const rad = Math.PI / 180;
const headingText = value => String((Math.round(value) + 360) % 360).padStart(3, "0");

export function createHud(canvas) {
  const c = canvas.getContext("2d");
  const mint = "#a2ffcf", shade = "#002c27";
  function line(...points) {
    c.beginPath();
    c.moveTo(points[0], points[1]);
    for (let n = 2; n < points.length; n += 2) c.lineTo(points[n], points[n+1]);
    stroke();
  }
  function stroke() {
    c.strokeStyle = "rgba(1,39,37,.58)";
    c.lineWidth = 3;
    c.stroke();
    c.strokeStyle = mint;
    c.lineWidth = 1.5;
    c.stroke();
  }
  function circle(x,y,r) {
    c.beginPath();
    c.arc(x,y,r,0,Math.PI*2);
    stroke();
  }
  function text(str,x,y,size=15,align="center") {
    c.textAlign = align;
    c.font = "bold " + size + "px Consolas, 'Liberation Mono', monospace";
    c.strokeStyle = shade;
    c.lineWidth = 2.6;
    c.strokeText(str,x,y);
    c.fillStyle = mint;
    c.fillText(str,x,y);
  }
  function box(x,y,w,h) {
    c.fillStyle = "rgba(0,37,34,.5)";
    c.fillRect(x-w/2,y-h/2,w,h);
    c.beginPath();
    c.rect(x-w/2,y-h/2,w,h);
    stroke();
  }
  function compass(heading, y, spacing, width) {
    for (let i = Math.floor(heading)-22; i <= heading+22; i++) {
      const x = (i - heading)*spacing;
      if (Math.abs(x)>width) continue;
      if (i%10===0) text(headingText(i), x, y-20, 14);
      line(x,y, x,y-(i%5===0 ? 10 : 4));
    }
    line(-6,y+10,0,y+3,6,y+10);
    box(0,y+26,52,25);
    text(headingText(heading),0,y+27,19);
  }
  function tape(value, step, side, x, h, title) {
    const x0 = side*x, cx = side*(x+49);
    text(title,cx,-h-23,15);
    for (let i = Math.floor(value/step)-5; i <= value/step+5; i++) {
      const y = (value/step-i)*h/5;
      if (Math.abs(y)>h+1 || Math.abs(y)<25 || (title==="KT" && i<0)) continue;
      line(x0,y, x0+side*(i%2===0 ? 15 : 7),y);
      if (i%2===0) text(i*step, x0+side*22, y, 14, side>0 ? "left" : "right");
    }
    line(x0+side*10,-6,x0,0,x0+side*10,6);
    box(cx,0,76,32);
    text(Math.round(value),cx,1,21);
  }
  function attitude({pitch,roll},height,width) {
    c.save();
    c.beginPath();
    c.rect(-width,-height*.28,width*2,height*.50);
    c.clip();
    c.rotate(-roll*rad);
    const f = height / (2*Math.tan(30*rad));
    const r = Math.min(width*.56,118);
    for (let angle = -90; angle<=90; angle+=5) {
      if (Math.abs(pitch-angle)>35) continue;
      const y = f*Math.tan((pitch-angle)*rad);
      for (const side of [-1,1]) {
        if (angle===0) {
          line(side*57,y,side*width*.94,y);
          continue;
        }
        if (angle<0) c.setLineDash([7,5]);
        line(side*r*.5,y,side*r,y);
        c.setLineDash([]);
        line(side*r,y,side*r,y+Math.sign(angle)*6);
        text(Math.abs(angle),side*(r+18),y,14);
      }
    }
    c.restore();
  }
  function symbol(mode,h) {
    line(-44,0,-17,0,-8,9,0,0,8,9,17,0,44,0);
    if (mode===2) {
      for (const d of [-1,1]) line(80*d,65,113*d,65,113*d,42);
    }
    if (mode===3) {
      for (const d of [-1,1]) line(28*d,-h*.14,28*d,-19);
    }
    if (mode===4 || mode===5 || mode===6) {
      if (mode===5) c.setLineDash([5,5]);
      circle(0,0,mode===4 ? 56 : 31);
      c.setLineDash([]);
      if (mode===6) circle(0,0,46);
    }
    if (mode===7) {
      line(0,20,0,55);
      circle(0,70,15);
    }
  }
  return function draw(state, mode, header) {
    const w = canvas.clientWidth, h = canvas.clientHeight;
    const dpr = Math.min(window.devicePixelRatio,2);
    if (canvas.width!==Math.round(w*dpr) || canvas.height!==Math.round(h*dpr)) {
      canvas.width = Math.round(w*dpr);
      canvas.height = Math.round(h*dpr);
    }
    const scale = Math.min(1.3,Math.max(.72,h/750),w/485);
    const height = h/scale, width = w/scale;
    const x = Math.min(width*.24, height*.41, 337);
    c.setTransform(scale*dpr,0,0,scale*dpr,w*dpr/2,h*dpr/2);
    c.clearRect(-width/2,-height/2,width,height);
    c.textBaseline = "middle";
    c.lineJoin = "round";
    attitude(state,height,x-15);
    symbol(mode,height);
    const room = (w/2 - header.side - 12)/scale;
    const lower = room < 86;
    const y = -height/2 + (lower ? header.bottom/scale+36 : Math.max(40,header.mid/scale+10));
    const range = lower ? 170 : Math.min(235,room-5);
    compass(state.heading,y,Math.max(7,range/22),range);
    const span = Math.min(117,height*.148);
    tape(state.speed,10,-1,x,span,"KT");
    tape(state.altitude,100,1,x,span,"FT");
    text(modes[mode-1][1], x+49, span+27, 18);
  };
}
