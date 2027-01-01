// SPDX-License-Identifier: GPL-3.0-or-later
// Original painted insignia. Positions use the existing UV charts. Codes are
// representative unless a particular aircraft is identified in the catalogue.
import {tau} from "./geometry";
type Sheet=CanvasRenderingContext2D;
type Nation="ru"|"ua"|"cn"|"us"|"de"|"tw"|"gr"|"no"|"fr";
type Scheme={nation:Nation,code:string,paints:string[],flash?:string,tail?:string,bare?:boolean};
function coat(nation:Nation,code:string,colours:string,flash?:string,tail?:string):Scheme{
  return {nation,code,paints:colours.split(" ").map(s=>"#"+s),flash,tail};
}
// Upper base, two sprayed tones, underside, service stripe, stencil.
export const squadron:Record<string,Record<number,Scheme>>={
  "MiG-29A":{
    2:coat("ru","27","a8b7b8 718e89 8b9e9e c2cacf b52a27 394448"),
    3:coat("ua","57","a5afb8 536375 798a9a c8d0d4 244881 324050"),
    4:coat("cn","11269","b8c4cc 8094a4 9caebd ced5da ad372b 303f51"),
    5:coat("us","015","a19e96 686f73 818889 bfc1bf 884134 222e38","#ac432f","ED"),
    6:coat("de","29+10","89969f 72818e 909da8 b4bfc7 374048 273439")
  },
  "J-12":{
    1:coat("cn","24168","918664 485d48 6c7656 b3c9ce ad3528 2e3933"),
    2:coat("cn","10352","dddcd4 cfd0cb e5e4de d7d8d3 b12e23 415044","#aa352a"),
    // Fictional light fighter in field service. No prototype number,
    // squadron colours or display bands. One small insignia per fin face.
    3:{...coat("cn","","b7bdbf adb3b5 c2c6c5 b5babc a8aeaf 414749"),bare:true}
  },
  "J-7G":{
    1:coat("cn","61352","b59f7d 766955 9c8460 c2ced4 b3362d 3d3d3c"),
    2:coat("cn","52168","a4baca 6786a4 889fb4 c7d4dd b13529 394b62")
  },
  "F-20":{
    1:coat("tw","1801","a5aeb6 7a8795 9ba6ae c2c9cb 525e6b 343e49","#2e527e"),
    2:coat("tw","1816","8aa5b7 455f79 70889e bdcbd1 2d4c69 253848","#daac48")
  },
  "F-5A":{
    1:coat("gr","691","84a1b2 436583 668397 c7cac8 214f7a 303c4b","#325987"),
    2:coat("no","207","bcc2c5 a7afb1 c7cdce c6ccce b1262f 253345","#cd492a")
  },
  "F-15C":{
    1:coat("us","067","738598 515f72 8293a4 9cabb8 293649 263443","#355d83","ZZ"),
    2:coat("us","031","b9a47e 725842 967959 cac6b6 393631 302d29","#b7382a","WA")
  }
};
function circle(c:Sheet,r:number,col:string){
  c.beginPath();c.arc(0,0,r,0,tau);c.fillStyle=col;c.fill();
}
function star(c:Sheet,r:number,col:string,points=5){
  c.beginPath();
  for(let i=0;i<2*points;i++){
    const v=i*Math.PI/points-Math.PI*.5,d=r*(i%2?.399:1);
    c.lineTo(Math.cos(v)*d,Math.sin(v)*d);
  }
  c.closePath();c.fillStyle=col;c.fill();
}
export function insignia(c:Sheet,nation:Nation,x:number,y:number,r:number,muted=false){
  const white=muted?"#b9c3ca":"#f4f3eb",blue=muted?"#536272":"#163e79",red=muted?blue:"#b82429";
  c.save();c.translate(x,y);c.scale(r,r);
  switch(nation){
    case "ru":
      star(c,1.07,red);star(c,1,white);star(c,.85,red);break;
    case "ua":
      circle(c,1,"#13539a");circle(c,.617,"#f4c827");break;
    case "cn":
      c.fillStyle="#f2b63f";c.fillRect(-1.96,-.285,3.92,.57);
      c.fillStyle=red;c.fillRect(-1.91,-.225,3.82,.45);
      star(c,1,"#f2b63f");star(c,.874,red);
      c.font="bold 35px Noto Sans SC";c.textAlign="center";c.fillStyle="#ffda67";
      c.scale(.01,.01);c.fillText("八一",0,15);break;
    case "us":
      c.fillStyle=blue;c.fillRect(-1.82,-.425,3.64,.85);
      c.fillStyle=white;c.fillRect(-1.71,-.313,3.42,.626);
      c.fillStyle=red;c.fillRect(-1.71,-.1,3.42,.2);
      circle(c,1,blue);star(c,.91,white);break;
    case "de":
      for(const [size,ink] of [[1,white],[.91,"#22282c"]] as const){
        c.save();c.scale(size,size);c.fillStyle=ink;
        for(let i=0;i<4;i++){
          c.beginPath();c.moveTo(-.185,0);c.quadraticCurveTo(-.203,-.62,-.419,-1);
          c.lineTo(.419,-1);c.quadraticCurveTo(.203,-.62,.185,0);c.fill();c.rotate(tau/4);
        }
        c.restore();
      }
      break;
    case "tw":
      circle(c,1,blue);star(c,.857,white,12);circle(c,.435,blue);circle(c,.372,white);break;
    case "gr":case "fr":
      circle(c,1,nation==="gr"?blue:red);circle(c,.683,white);circle(c,.35,blue);break;
    case "no":
      circle(c,1,blue);circle(c,.86,white);circle(c,.67,red);
      c.beginPath();c.moveTo(-.9,-.17);c.lineTo(.89,0);c.lineTo(-.9,.17);c.fillStyle=white;c.fill();
      c.beginPath();c.moveTo(-.92,-.1);c.lineTo(.64,0);c.lineTo(-.92,.1);c.fillStyle=blue;c.fill();
  }
  c.restore();
}

// A small set of large, smooth shapes with a narrow overspray. Repeat the
// pattern on the two fins. No change to the fastener or metal relief seeds.
export function camouflage(c:Sheet,p:string[],cylindrical:boolean,phase=0,digital=false){
  const {width:w,height:h}=c.canvas;
  c.save();c.fillStyle=p[0];c.fillRect(0,0,w,h);
  if(digital){
    // Correlated steps keep contiguous, stencil-sized blocks on curved panels.
    const dx=Math.round(w/(cylindrical?64:34)),dy=Math.round(h/32);
    for(let i=0;i*dx<w;i++)for(let j=0;j*dy<h;j++){
      const a=.35*i+phase,b=j*.43;
      const v=Math.sin(a+1.6*Math.cos(b))+.59*Math.cos(b+a)+.45*Math.cos(2*a-b)+.32*Math.sin(i*13+j*7);
      c.fillStyle=v>.62?p[1]:v>-.16?p[2]:v<-.98?"#cbd3d9":p[0];c.fillRect(i*dx,j*dy,dx,dy);
    }
  }else{
    const count=cylindrical?8:5;
    for(let i=0;i<count;i++){
      c.save();c.translate(w*(i+.24)/count,h*(.49+Math.sin(i*2.4+phase)*(cylindrical?.19:.32)));
      c.scale(w*(cylindrical?.134:.196),h*.29);c.rotate(i*1.93+phase);
      c.beginPath();
      for(let k=0;k<128;k++){
        const a=tau*k/128,d=1+.21*Math.sin(3*a+i)+.119*Math.cos(5*a-i);
        c.lineTo(d*Math.cos(a),d*Math.sin(a));
      }
      c.closePath();c.fillStyle=c.strokeStyle=p[i%2+1];
      c.globalAlpha=.19;c.lineWidth=.052;c.stroke();c.lineWidth=.024;c.stroke();
      c.globalAlpha=1;c.fill();c.restore();
    }
  }
  if(cylindrical){
    const wash=c.createLinearGradient(0,0,0,h);
    for(const v of [0,.185,.24,.76,.815,1])wash.addColorStop(v,p[3]+(v===.24||v===.76?"00":"ff"));
    c.fillStyle=wash;c.fillRect(0,0,w,h);
  }
  c.restore();
}

export function finMarks(c:Sheet,id:string,scheme:Scheme){
  const {width:w,height:h}=c.canvas,{nation,code,paints,flash,tail}=scheme;
  if(flash){
    c.fillStyle=flash;c.fillRect(.91*w,0,.09*w,h);
    c.fillStyle="#edede5";c.fillRect(.892*w,0,.01*w,h);
  }
  c.save();c.translate(w*(id==="J-7G"?.625:.649),h*.5);c.rotate(-tau/4);
  c.scale(id==="J-7G"?.59:id==="J-12"?.52:id==="F-15C"?.96:.758,-1);
  c.textAlign="center";c.textBaseline="middle";
  const text=(s:string,y:number,px:number,ink:string)=>{
    c.fillStyle=ink;c.font="bold "+px+"px Arial";c.fillText(s,0,y);
  };
  if(nation==="de"){
    ["#202326","#b6262c","#edbe38"].forEach((ink,i)=>{c.fillStyle=ink;c.fillRect(-80,-57+i*33,160,33);});
    text("JG 73",96,39,paints[5]);
  }else if(nation==="ua"){
    c.beginPath();c.moveTo(-84,-112);c.lineTo(84,-112);c.lineTo(84,46);
    c.quadraticCurveTo(84,99,0,124);c.quadraticCurveTo(-84,99,-84,46);c.closePath();c.fillStyle="#174681";c.fill();
    c.lineWidth=10;c.strokeStyle="#f4c727";c.stroke();
    for(const s of [-1,1]){
      c.beginPath();c.moveTo(0,-85);c.lineTo(0,4);c.lineTo(s*30,39);c.lineTo(s*55,39);
      c.lineTo(s*55,-62);c.lineTo(s*34,-23);c.lineTo(s*34,3);c.lineTo(0,80);c.stroke();
    }
  }else if(nation==="us"){
    text(tail!,0,130,paints[5]);text("AF  "+code,124,63,paints[5]);
  }else if(nation==="tw"){
    for(let i=0;i<7;i++){
      c.fillStyle=i%2?"#e7e5da":"#24477a";c.fillRect(-135,-136+i*18,270,18);
    }
    text(code,100,83,paints[5]);
  }else{
    insignia(c,nation,0,0,scheme.bare?58:nation==="cn"?94:121);
    if(nation==="gr"||nation==="no")text(code,177,68,paints[5]);
  }
  c.restore();
}
