// SPDX-License-Identifier: GPL-3.0-or-later
// Draw engineering measurements, without rescaling axes to force a match.
import {readFileSync,writeFileSync} from "node:fs";
import {createCanvas,GlobalFonts} from "@napi-rs/canvas";
const [input,output]=process.argv.slice(2);
const report=JSON.parse(readFileSync(input,"utf8")),ref=report.reference;
GlobalFonts.registerFromPath("native/fonts/NotoSansSC.ttf","Noto");
GlobalFonts.registerFromPath("native/fonts/IBMPlexMono-Medium.ttf","Plex");
const ink="#102c40",dim="#426077",rule="#d8e2e8",shell="#447399",line="#da4e25",blue="#057689";
let paper,c;
function start(w,h){
  paper=createCanvas(w,h);c=paper.getContext("2d");
  c.fillStyle="#f7fafc";c.fillRect(0,0,w,h);
}
function text(s,x,y,size,color=ink,mono=false,bold=false){
  c.fillStyle=color;
  c.font=(bold?"bold ":"")+size+"px "+(mono?'Plex':'Noto');
  c.fillText(s,x,y);
}
function exportChart() {writeFileSync(output,paper.toBuffer("image/png"));}
function path(points,colour,width=1,close=false){
  c.strokeStyle=colour;c.lineWidth=width;c.lineJoin="round";
  c.beginPath();
  for(const [j,[x,y]] of points.entries()) j?c.lineTo(x,y):c.moveTo(x,y);
  if(close)c.closePath();c.stroke();
}
function key(x,y,s,col){
  path([[x,y-7],[x+41,y-7]],col,5);
  text(s,x+53,y,21);
}
function grid(x,y,w,h,step,off=0){
  for(let i=x+off;i<x+w;i+=step)path([[i,y],[i,y+h]],rule);
  for(let j=y;j<=y+h;j+=step)path([[x,j],[x+w,j]],rule);
}
function projection(name,heading,x,y){
  const {lines,bounds,width:w,height:h}=report.sample[name],ppm=ref.ppm;
  const xy=([u,v])=>[x+ppm*(u-bounds[0]),y+ppm*(bounds[3]-v)];
  grid(x,y,w,h,ppm);
  text(heading,x+6,y+28,20,dim);
  c.fillStyle=shell;
  for(const [j,row]of lines.entries())
    for(let i=0;i<row.length;i+=2)c.fillRect(x+row[i],y+j,row[i+1]-row[i],1);
  const mark=ref.views[name].reference;
  path(mark.map(xy),line,1.9,true);
  for (const p of mark){
    const [cx,cy]=xy(p);
    c.fillStyle=line;c.beginPath();c.arc(cx,cy,2.4,0,Math.PI*2);c.fill();
  }
}
const middleY=ref.datum ? 153+report.sample.side.height : 492;
const bottomY=ref.datum ? middleY+report.sample.top.height+28 : 1408;
const pageH=ref.datum ? bottomY+report.sample.front.height+97 : 1834;
start(1440,pageH);
text(report.id+"   /   三向正交投影",50,58,36,ink,false,true);
key(832,51,"模型投影",shell);key(1045,51,"三视图轮廓采样",line);
text("空机收轮　·　各方向共用 1 m 网格　·　参考点之间以直线连接",52,93,21,dim);
projection("side","侧视",54,126);
projection("top","俯视",54,middleY);
projection("front","正视",54,bottomY);
c.save();
c.translate(0,bottomY-1408);
text("对照基准",991,1476,25,ink,false,true);
text(ref.datum?.[0]??"机长 17.32 m，含空速管",991,1522,21,dim);
text(ref.datum?.[1]??"翼展 11.36 m",991,1559,21,dim);
text("局部偏差未作拉伸补偿",991,1632,21,ink);
text("参考线不含轮胎和标注线",991,1669,21,dim);
text("探头、舵偏和光源另查",991,1706,21,dim);
c.restore();
text(ref.datum ? ref.source : ref.source+"   ·   Wikimedia Commons",54,pageH-40,20,dim);
exportChart();
if(report.sample.section && report.baseline){
  start(1440,797);
  text(report.id+"   /   右主轮舱横截面",47,57,34,ink,false,true);
  key(831,51,"前一版",line);key(1037,51,"当前版",blue);
  text("在参考重心前 0.64 m 处沿机体横向取样。上、下表面均由射线求交，未隐藏起落架。",50,98,21,dim);
  const px=476,pxX=x=>84+(x-.42)*px,pxY=y=>440-y*px;
  grid(84,130,1110,485,47.6);
  for(const x of [.5,1,1.5,2,2.5]){
    path([[pxX(x),130],[pxX(x),620]],"#b2c6d3");
    text(x.toFixed(1),pxX(x)-17,643,18,dim,true);
  }
  for(const y of [-.3,-.1,.1,.3,.5]){
    path([[82,pxY(y)],[1196,pxY(y)]],"#b2c6d3");
    text(y.toFixed(1),22,pxY(y)+6,17,dim,true);
  }
  const plot=(section,col,dash)=>{
    const {wheel:[x,y,z],tyre_extent:[w,h],station,left,right}=section;
    for(const p of ["lower","upper"]){
      const arc=section[p].map((v,i)=>[pxX(left+(right-left)*i/(section[p].length-1)),pxY(v)]);
      c.save();c.beginPath();c.rect(84,128,1110,488);c.clip();
      if(dash)c.setLineDash([7,5]);path(arc,col,3.2);c.restore();
    }
    const halfWidth=Math.sqrt(Math.max(0,w*w/4-(station-z)**2));
    c.save();
    c.beginPath();c.roundRect(pxX(x-halfWidth),pxY(y+h/2),halfWidth*2*px,h*px,.086*px);
    c.fillStyle=col+"14";c.fill();
    if(dash)c.setLineDash([6,5]);c.strokeStyle=col;c.lineWidth=2;c.stroke();c.restore();
    path([[pxX(x)-7,pxY(y)],[pxX(x)+7,pxY(y)]],col,2);
    path([[pxX(x),pxY(y)-7],[pxX(x),pxY(y)+7]],col,2);
    text("轮组包络",pxX(x)-47,pxY(y)+35,19,col);
  };
  plot(report.baseline.section,line,true);plot(report.sample.section,blue,false);
  text("机体上方",1215,166,18,dim);
  text("高度 / m",1215,196,18,dim);
  text("距中线 / m",1213,644,18,dim);
  const delta=report.sample.section.ordinates["1.9"]-report.baseline.section.ordinates["1.9"];
  text("距中线 1.90 m 的下表面",47,710,25,ink,false,true);
  text((delta>=0?"上移 ":"下移 ")+Math.round(Math.abs(delta)*1000)+" mm",362,710,25,blue,false,true);
  text("轮组横向中心",726,710,25,ink,false,true);
  text(report.baseline.section.wheel[0].toFixed(2)+" m  →  "+report.sample.section.wheel[0].toFixed(2)+" m",915,710,25,blue);
  text("圆角框按轮组实测外包尺寸示意。内侧发动机下缘超出本图的局部显示范围。",48,762,19,dim);
  writeFileSync(output.replace(/\.png$/,"-bay.png"),paper.toBuffer("image/png"));
}
