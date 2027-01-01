// SPDX-License-Identifier: GPL-3.0-or-later
// Civil identification paint in metres and on the existing 737 charts.
// All graphics are original paths. Photo references and dates are listed
// in docs/aircraft30.md. No photograph or airline image is a source asset.
import {clamp,station,tau,type Station} from "./geometry";
import shape from "../../data/shells/B737-800.json";

type Context=CanvasRenderingContext2D;
export const registrations=["B-1348","B-5743","B-5350","B-1791","0119","VP-738"];
const tailPaint=["#c7092c","#138cc5","#09203f","#ecedec","#edf0ed","#162f50"];
const blue="#10284d",red="#bb2433",gold="#dfab47",orange="#e95d17";

function path(c:Context,ink:string,points:number[][],width=0){
  c.beginPath();
  for(const [j,p] of points.entries()){
    if(j===0)c.moveTo(p[0],p[1]);
    else if(p.length===2)c.lineTo(p[0],p[1]);
    else c.bezierCurveTo(p[0],p[1],p[2],p[3],p[4],p[5]);
  }
  if(width){c.lineWidth=width;c.strokeStyle=ink;c.stroke();}
  else{c.closePath();c.fillStyle=ink;c.fill();}
}

function dot(c:Context,x:number,y:number,r:number,ink:string){
  c.beginPath();c.arc(x,y,r,0,tau);c.fillStyle=ink;c.fill();
}

function kapok(c:Context){
  c.lineCap="round";c.lineJoin="round";
  const blossom=[[0,.96],[-.48,.85,-.44,.24,-.56,-.03],[-.58,-.15,-.73,-.14,-.693,.011],
    [-.934,.134,-1.082,-.27,-.839,-.498],[-.638,-.654,-.366,-.548,-.233,-.362],
    [-.192,-.463,-.11,-.548,0,-.548],[.11,-.548,.192,-.463,.233,-.362],
    [.366,-.548,.638,-.654,.839,-.498],[1.082,-.27,.934,.134,.693,.011],
    [.73,-.14,.58,-.15,.56,-.03],[.44,.24,.48,.85,0,.96]];
  path(c,"#fffdfa",[...blossom,[0,.96]],.083);path(c,"#bd1432",blossom);
  for(const i of [-1,1]){
    c.save();c.scale(i,1);
    path(c,"#fffdfa",[[0,.68],[.15,.424,.23,.395,.401,.541]],.046);
    path(c,"#fffdfa",[[.226,.456],[.242,.222,.138,-.148,.233,-.362]],.045);
    path(c,"#fffdfa",[[.027,-.47],[.022,-.619,.198,-.672,.31,-.738]],.04);
    dot(c,.29,-.72,.125,"#fffdfa");dot(c,.29,-.72,.091,"#bd1432");
    c.restore();
  }
  path(c,"#fffdfa",[[0,.62],[0,-.84]],.047);
  dot(c,0,-.842,.13,"#fffdfa");dot(c,0,-.842,.09,"#bd1432");
}

function shandong(c:Context){
  dot(c,0,0,.976,"#fcf9ec");
  const dark=tailPaint[2];
  path(c,dark,[[-.78,.536],[-.01,.493,-.454,-.542,.069,-.96],[.672,-1.07,.978,-.502,1.,-.06],
    [1.,.35,.69,.708,.379,.755],[.136,.645,-.384,.689,-.78,.536]]);
  c.lineCap="round";
  for(let i=0;i<3;i++){
    const x=-.442+i*.222,y=-.807+.17*i;
    path(c,"#fffdf2",[[x,.565],[x+.344,.163,x+.077,y+.317,x+.515,y]],.059);
  }
}

function eastern(c:Context){
  path(c,"#b00c26",[[.979,-.79],[.56,-.744,.14,-.565,-.144,-.121],
    [-.392,.265,-.114,.625,.388,.842],[-.176,.797,-.643,.546,-.911,-.046],
    [-.734,-.011,-.69,.015,-.582,-.102],[-.203,-.787],[-.179,-.821,-.069,-.848,.979,-.79]]);
  path(c,"#122b58",[[1.05,-.216],[.13,-.247,-.245,-.041,-.211,.282],
    [-.152,.456,.293,.496,.716,.524],[.173,.348,.128,.273,.236,.115],[.382,-.031,.815,-.138,1.05,-.216]]);
}

// Checkerboard with a counterchanged border. The fictional VIP aircraft
// keeps the stock cabin window spacing, doors and 737-800 wing geometry.
function checker(c:Context){
  const crimson="#bb1d36",white="#f9f6ec";
  for(let i=0;i<2;i++)for(let j=0;j<2;j++){
    c.fillStyle=i===j?crimson:white;c.fillRect(i-1,j-1,1,1);
    c.fillStyle=i===j?white:crimson;c.fillRect(i?0:-.83,j?0:-.83,.83,.83);
  }
}

export function pennant(c:Context,ink:string,light:string,r=1){
  c.save();c.scale(r,r);
  path(c,ink,[[-1,.47],[-.24,.07,.35,-.74,.93,-.93],[.46,-.46,.31,.14,.28,.59],[.04,.22,-.38,.32,-1,.47]]);
  path(c,light,[[-.91,.65],[-.27,.4,.27,.44,.86,.82],[.12,.66,-.39,.67,-.91,.65]]);
  path(c,light,[[-.22,.12],[.17,-.12,.44,-.52,.64,-.63],[.26,-.11],[-.22,.12]]);
  c.restore();
}

// Original operator devices. All are centred on the same local origin,
// with scale calibrated separately for each fin, wing or fuselage stamp.
export function airlineMark(c:Context,operator:string,ink:string,accent:string,r=1){
  c.save();c.scale(r,r);
  switch(operator){
    case "POLAR   FREIGHT":
    case "北辰航空":
      if(operator==="POLAR   FREIGHT"){
        dot(c,0,0,.84,ink);dot(c,0,0,.73,"#faf6eb");
      }
      for(let i=0;i<8;i++){
        const length=i%2?.547:1;
        path(c,ink,[[0,-length],[-.19,0],[0,.08]]);
        path(c,accent,[[0,-length],[.19,0],[0,.08]]);
        c.rotate(tau/8);
      }
      dot(c,0,0,.097,accent);
      break;
    case "HORIZON   CARGO":
      dot(c,0,0,.89,ink);
      path(c,accent,[[-.82,.15],[-.63,-.44,.37,-.92,.73,-.38],[.31,-.62,-.34,-.12,-.82,.15]]);
      path(c,"#faf6eb",[[-1.13,.45],[-.51,.51,.53,-.12,1.19,-.11],[.11,.33,-.16,.79,-1.13,.45]]);
      break;
    case "海岸航空":
      path(c,ink,[[-1,-.49],[-.72,-.56,-.31,-.45,0,-.07],[.37,-.55,.65,-.68,1,-.62],
        [.63,-.34,.35,-.16,.02,.31],[-.41,-.17,-.61,-.27,-1,-.49]]);
      path(c,accent,[[-1,.63],[-.42,.18,.35,.83,1,.36],[.31,1,-.37,.44,-1,.63]]);
      break;
    case "VOLGA EXPRESS":
      for(const side of [-1,1]){
        c.save();c.scale(side,1);
        path(c,ink,[[0,.74],[-1,-.66],[-.65,-.66],[0,.23]]);
        path(c,accent,[[0,.04],[-.48,-.66],[-.25,-.66],[0,-.31]]);
        c.restore();
      }
      break;
    case "AURORA":
      for(let i=0;i<3;i++){
        c.save();c.translate(0,i*.26);
        path(c,i===1?accent:ink,[[-1,.32],[-.43,-1.23,-.15,.65,.96,-.91],
          [.02,.97,-.43,-.82,-1,.32]]);
        c.restore();
      }
      break;
    default:throw Error("No device for "+operator);
  }
  c.restore();
}

export function airlinerTail(c:Context,slot:number,winglet=false){
  const w=c.canvas.width,h=c.canvas.height;
  c.fillStyle=tailPaint[slot];c.fillRect(0,0,w,h);
  c.save();
  if(winglet){c.translate(w*.487,h*.523);c.scale(.55,1);c.rotate(-Math.PI*.5);c.scale(175,175);}
  else{
    const z=[0,18.05,18.051,17.948,18.09,18][slot],y=[0,5.23,5.235,5.136,5.63,5.28][slot];
    const r=[0,1.425,1.383,1.756,.85,1.78][slot];
    c.translate(w*(z-10.94)/9.91,h*(1.-(y-1.68)/7.85));
    c.scale(w*r/9.91,h*r/7.85);
  }
  if(slot===1)kapok(c);
  if(slot===2)shandong(c);
  if(slot===3)eastern(c);
  if(slot===4){
    if(winglet)c.scale(.65,.65);
    path(c,"#bd243b",[[-5,3.4],[4,.98],[4,2.59],[-5,4.79]]);
    checker(c);
  }
  if(slot===5)pennant(c,"#d6af68","#f8f3dd");
  c.restore();
}

// One feather drawn in its local tangent frame, repeated along both
// sides at the forward and aft cabin stations of the 2019 display.
function feather(c:Context,x:number,y:number,dx:number,dy:number,r:number){
  const l=Math.hypot(dx,dy);
  c.save();c.translate(x,y);c.rotate(Math.atan2(dy,dx));
  path(c,orange,[[0,0],[.31*l,2,.67*l,-r,l,-r],[l+r*1.27,-r,l+r*.94,r,l,r],[l*.67,r*.8,l*.36,6,0,0]]);
  path(c,red,[[0,0],[.33*l,-.06*r,.75*l,-r*1.79,l*1.19,-r*1.27]],2.9);
  for(const [scale,ink] of [[.83,red],[.691,"#f5ecd6"],[.567,blue],[.366,"#446e96"]] as const){
    c.save();c.translate(l,0);c.scale(1.22,.87);dot(c,0,0,scale*r,ink);c.restore();
  }
  c.restore();
}

function plumage(c:Context,x:(u:number)=>number,s:number){
  c.save();c.translate(x(.163),0);c.scale(-s,1);
  path(c,orange,[[0,-156],[-41,-89,-72,78,42,102],[185,110,272,-49,694,-8],
    [467,-76,212,33,78,24],[21,24,-33,-.4,0,-156]]);
  path(c,red,[[36,39],[206,80,315,-97,692,-21],[438,-79,293,73,78,89]]);
  path(c,"#8ba62b",[[59,84],[183,132,339,14,493,65],[304,43,216,168,59,84]]);
  path(c,blue,[[52,84],[108,149,191,117,241,108],[147,157,107,167,52,84]]);
  dot(c,0,-156,8,orange);dot(c,-2,-158,2.2,blue);
  path(c,"#719cbc",[[-95,84],[-144,137,-149,15,-213,3],[-252,-5,-272,44,-246,51],
    [-218,57,-239,33,-221,23],[-169,9,-182,127,-95,84]],7.);
  c.restore();
  c.save();c.translate(x(.78),0);c.scale(-s,1);
  for(const [u,v,dx,dy,r] of [[-683,-14,136,1,28],[-528,37,184,4,29],[-434,-16,193,-3,22],
    [-397,17,158,94,24],[-311,9,193,68,27],[-113,-75,174,-150,34],[-92,-49,221,-131,37],
    [-119,-15,151,-31,27],[-61,7,207,38,25],[-38,21,117,106,18]])
      feather(c,u,v,dx,dy,r);
  c.restore();
}

export function airlinerBody(c:Context,slot:number){
  const w=c.canvas.width,h=c.canvas.height;
  const first=shape.barrel[0][0],length=39.47;
  for(const s of [-1,1]){
    c.save();c.translate(0,h*(s<0?.25:.75));c.scale(1,s);
    if(s===1){c.translate(w,0);c.scale(-1,1);}
    const x=(u:number)=>s===1?w*(1-u):w*u;
    const y=(u:number,height:number)=>{
      const [, ,lo,hi,,p]=station(shape.barrel as Station[],first+u*length);
      const d=clamp((2*height-lo-hi)/(hi-lo),-1,1);
      return h*(Math.acos(Math.sign(d)*Math.pow(Math.abs(d),1/p))/tau-.25);
    };
    const title=(text:string,a:number,b:number,v:number,font:string,tone:string)=>{
      c.save();c.font=font;c.textAlign="center";c.textBaseline="middle";c.fillStyle=tone;
      const str=s>0&&/[\u3400-\u9fff]/.test(text)?[...text].reverse().join(""):text;
      c.translate(x((a+b)*.5),v);c.scale((b-a)*w/c.measureText(str).width,1.);
      c.fillText(str,0,0);c.restore();
    };
    const zh='700 78px "Noto Sans SC","Microsoft YaHei",sans-serif';
    const en='600 73px Arial,sans-serif';
    const line=(hi:number,lo:number,end:number,ink:string)=>{
      const trace=(u:number,v:number)=>[x(u),y(u,v-.195*Math.exp(-u*17))];
      const edge=Array.from({length:364},(_,j)=>(j/363.)**1.75*end);
      path(c,ink,[...edge.map(u=>trace(u,hi)),...edge.reverse().map(u=>trace(u,lo))]);
    };
    if(slot===1){
      line(.194,.039,.804,"#2181b2");line(.04,-.018,.803,gold);
      line(-.016,-.548,.772,"#112450");line(-.547,-.601,.767,gold);line(-.601,-.728,.731,"#155995");
      title("中国南方航空",.176,.324,-153,zh,"#121f30");
      title("CHINA SOUTHERN",.342,.48,-153,en,"#132032");
      title("BOEING 737-800",.662,.73,26,"italic bold 22px Arial","#f9f9f2");
    }else if(slot===2){
      path(c,"#ed5317",[[x(.101),-87],[x(.144),34,x(.18),-128,x(.257),-42],
        [x(.212),-126,x(.165),-26,x(.119),-131]]);
      title("SDA",.158,.269,-65,"italic 900 217px Arial, sans-serif","#0f253b");
      title("山东航空公司",.297,.461,-153,zh,"#161e2d");
      title("SHANDONG AIRLINES",.485,.682,-153,en,"#161e2d");
      title("BOEING 737-800",.723,.79,26,"italic bold 33px Arial","#26374a");
    }else if(slot===4){
      line(-.124,-.349,.837,"#b62236");
      line(-.411,-.475,.833,"#b62236");
      title(s<0?"RZECZPOSPOLITA POLSKA":"REPUBLIC OF POLAND",.177,.501,-159,"600 68px serif","#323942");
      c.save();c.translate(x(.104),23);c.scale(15,24);checker(c);c.restore();
    }else if(slot===5){
      line(-.42,-2.45,.806,tailPaint[5]);
      line(-.323,-.397,.812,"#cd9d51");
      for(const [offset,col] of [[0,"#162f50"],[18,"#d3ae6d"],[26,"#162f50"]] as const)
        path(c,col,[[x(.075),128+offset],[x(.4),60+offset,x(.744),192+offset,x(.859),-395],
          [x(1),-395],[x(1),381],[x(.803),381],[x(.78),48+offset,x(.38),131+offset,x(.075),128+offset]]);
      c.save();c.translate(x(.187),-143);c.scale(33,48);pennant(c,"#162f50","#c1974d");c.restore();
    }else{
      plumage(c,x,s);
      title("中国东方航空",.266,.39,-161,zh,red);
      title("CHINA EASTERN",.416,.583,-161,"bold 73px Arial",blue);
      title("云南公司",.609,.685,-154,zh,red);
    }
    if(slot<3){
      path(c,tailPaint[slot],[[x(.676),-389],[x(.727),-316,x(.807),-216,x(.948),-295],
        [x(1.01),-383],[x(1.01),-391]]);
    }
    title(registrations[slot],slot===3?.696:.708,slot===3?.743:.762,-137,"bold 45px Arial","#192637");
    for(let i=0;i<63;i++){
      const at=x(.062+i*.0149);
      c.fillStyle=i%5?"#253b4c12":"#253b4c21";c.fillRect(at,-384,1,768);
    }
    for(const u of [.1285,.807])title("EXIT",u-.004,u+.004,-147,"bold 9px Arial","#692b21");
    c.restore();
  }
}
