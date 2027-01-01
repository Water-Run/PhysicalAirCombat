// SPDX-License-Identifier: GPL-3.0-or-later
// Single-seat production aircraft. The windscreen frame lifts with the
// bubble, unlike the side-opening development and dual-seat airframes.
import * as T from "three";
import {flightCrew,retainers} from "./flight_crew";
import {lerp,mesh,surface,batch,box,bulb,canvas,color,disc,group,line,loft,quad,rect,ring,rod,sectionPoint,station,
  texture,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import type {Animate} from "./mechanics";
import {BARREL,ChingKuoFinish,label,live} from "./chingkuo_finish";
import shell from "../../data/shells/F-CK-1A.json";
import fleet from "../../data/fleet.json";

const profile=fleet["F-CK-1A"];
const eye:V=[0,profile.eye_m[2],profile.eye_m[0]];
const crown=smoothLoft(shell.hood as Station[],6);
const rows:Station[]=crown.map(([z,w,y,top])=>[z,w,2*y-top,top]);
const arc:[number,number]=[-Math.PI*.5,Math.PI*.5];
const pin:V=[0,.641,-2.081];
const bow=-4.291,end=-2.098;

export function idfCanopy(parent:T.Group,p:ChingKuoFinish,inside:boolean):Animate{
  const sill=group(parent,"pressure rail",inside?[0,-eye[1],-eye[2]]:[0,0,0]);
  const axis=group(sill,inside?"canopy arch":"canopy hinge",pin);
  const hood=group(axis,"one-piece hood",[0,-pin[1],-pin[2]]);
  const pane=p.canopy.clone();
  if(inside){pane.side=T.BackSide;pane.opacity=.063;}
  const sections=[...rows.filter(r=>r[0]<end),station(rows,end)];
  const clear=loft(hood,pane,sections,48,arc);
  const pos=clear.geometry.attributes.position;
  const rake=(z:number,y:number)=>z+.36*Math.max(0.,y-.31)*Math.max(0.,1.-Math.abs(z-bow)*.936);
  const pt=(r:Station,a:number):V=>{
    const [x,y,z]=sectionPoint(r,a);
    return [x,y,rake(z,y)];
  };
  for(let i=0;i<pos.count;i++)pos.setZ(i,rake(pos.getZ(i),pos.getY(i)));
  clear.geometry.computeVertexNormals();
  for(const z of [bow,end]){
    const arr=Array.from({length:41},(_,i)=>pt(station(rows,z),arc[0]+Math.PI*i/40));
    line(hood,p.black,arr,z===bow?.019:.016,10,2);
    line(hood,inside?p.cockpit:p.upper,arr.map(([x,y,v])=>[x*1.02,y+.005,v+.008]),
      z===bow?.017:.016,11,2);
  }
  for(const s of [-1,1]){
    const rail:V[]=sections.map(q=>pt(q,s*Math.PI*.5));
    const seal=inside?p.cockpit:p.pale;
    if(!inside)retainers(hood,rail,s,.016);
    line(hood,p.black,rail,.015,9,1);
    line(hood,seal,rail.map(([x,y,z])=>[x*1.018,y-.008,z]),.018,10,2);
    if(!inside){
      // A tapered return under the one-piece hood. The previous tube
      // ended above the forebody, leaving a see-through gap at its tip.
      const fillet=group(sill,"pressure shell return");
      const xyz:number[]=[],tex:number[]=[],tri:number[]=[];
      const body=smoothLoft(shell.barrel as Station[],5);
      for(let j=0;j<crown.length;j++){
        const [z,w,y]=crown[j],r=station(body,z);
        const foot=sectionPoint(r,s*1.065);
        const row:V[]=[
          [s*Math.min(.229,w*.73),y-.189,z],[s*(w-.021),y-.028,z],
          [s*(w+.013),y-.031,z],[s*(w+.027),y-.062,z],
          [lerp(s*w,foot[0],.75),lerp(y,foot[1],.64),z],
          [foot[0]*.983,foot[1]-.015,z]];
        for(const [i,a] of row.entries()){
          xyz.push(...a);tex.push((z-BARREL[0])/(BARREL[1]-BARREL[0]),.5-s*(.093+.0151*i));
          if(j&&i){const k=j*row.length+i;tri.push(k-7,k-1,k,k-7,k,k-6);}
        }
      }
      if(s<0)tri.reverse();
      mesh(fillet,surface(xyz,tex,tri),p.hull);
      const start=rail[0];
      bulb(hood,seal,[start[0],start[1]-.008,start[2]],[.019,.018,.018],13);
      // The outer edge of the pressure sill needs a smooth return
      // below the moving windshield, including the front point.
      const ahead=rail.slice(0,15);
      for(let n=0;n<ahead.length-1;n++){
        const a=ahead[n],b=ahead[n+1];
        const q=(v:V):V=>[0,v[1]-.022,v[2]];
        const f=(v:V):V=>[v[0]*.899,v[1]-.031,v[2]];
        quad(sill,p.cockpit,[q(a),f(a),f(b),q(b)]);
      }
      const rim=rail.slice(2,-2).map(([x,y,z])=>[x*.992,y-.041,z] as V);
      line(fillet,p.dark,rim,.006,7,1);
    }
    const bearing=group(sill,"hood trunnion",[s*.155,pin[1]-.079,pin[2]+.027]);
    box(bearing,p.steel,[0,0,0],[.046,.121,.034],.009);
    for(const k of [0,1,2]){
      const z=-4.541+k*.89;
      const h=pt(station(rows,z),s*Math.PI*.5);
      box(hood,p.blueMetal,[h[0],h[1]+.012,h[2]],[.033,.021,.116],.006);
      for(const d of [-.041,.041])
        rod(hood,p.chrome,[h[0],h[1]+.012,h[2]+d],[h[0]+.019*s,h[1]+.012,h[2]+d],.005,.005,8);
    }
    if(inside){
      const collar=group(hood,"mirror support",[s*.159,.706,-4.037]);
      collar.rotation.order="YXZ";
      collar.rotation.y=-s*.132;collar.rotation.x=.114;collar.rotation.z=-s*.212;
      box(collar,p.black,[0,0,0],[.119,.058,.011],.012);
      box(collar,p.blueMetal,[0,0,.009],[.106,.046,.006],.009);
    }
  }
  if(!inside){
    // Fixed contour fills the leading plinth; leave the moving lower
    // edge free to lift. The open end of the bow turns onto the glazing.
    loft(sill,p.upper,smoothLoft([[-5.523,.019,.124,.176],[-5.405,.094,.162,.239],
      [-5.332,.112,.162,.258],[-5.164,.162,.128,.263],[-5.052,.205,.107,.248]],4),32);
    line(hood,p.black,[[-.046,.283,-5.348],[0,.285,-5.349],[.046,.283,-5.348]],.012,9,3);
  }
  rod(axis,p.blueMetal,[-.118,0,0],[.118,0,0],.013,.013,24);
  return state=>{axis.rotation.x=state.canopy*.72;};
}

export function idfPilot(front:T.Group,p:ChingKuoFinish){
  const pit=group(front,"pilot tub",eye);
  // The pan is 0.64 m below the eye. Keep the floor under it, above the
  // nose wheel bay, and the side walls outside the elbows.
  box(pit,p.cavity,[0,-.673,.069],[.669,.05,1.807],.02);
  for(const s of [-1,1]){
    box(pit,p.cockpit,[s*.292,-.471,.104],[.066,.381,1.338],.022);
  }
  optics(pit,p);
  flightCrew(pit,"F-CK-1A");
}

function placard(parent:T.Group,text:string,at:V,w:number,h:number,faceUp=false){
  const plate=rect(parent,label(text,Math.ceil(34*w/h),34,"#23282b","#e4e2d6",27),at,w,h);
  if(faceUp)plate.rotation.x=-Math.PI*.5;
}
function indicator(parent:T.Group,p:ChingKuoFinish,key:string,at:V,r:number,text:string,limit:number,n=5){
  const dial=group(parent,"instrument "+key,at);
  rod(dial,p.black,[0,0,-.011],[0,0,.009],r*1.107,r*1.12,34);
  ring(dial,p.blueMetal,[0,0,.008],r*1.045,.002,38);
  const face=canvas(256,256);face.fillStyle="#161a1e";face.fillRect(0,0,256,256);
  face.translate(128,128);face.textAlign="center";face.textBaseline="middle";
  for(let i=0;i<=n*5;i++){
    const a=(i/(n*5)-.5)*Math.PI*1.5;
    face.fillStyle=i>=n*5-1?"#ec673c":"#e6e6dd";
    face.save();face.rotate(a);face.fillRect(-1.42,-121,2.84,i%5===0?19:10);face.restore();
    if(i%5===0){
      face.font="bold 18px IBM Plex Sans, Noto Sans SC";
      face.fillText(String(Math.round(limit*i/(n*5))),Math.sin(a)*84,-Math.cos(a)*84);
    }
  }
  face.fillStyle="#e9e4d4";face.font="bold 21px IBM Plex Sans, Noto Sans SC";face.fillText(text,0,57,101);
  const ink=live(new T.MeshStandardMaterial({map:texture(face),roughness:.555}),"engraving");
  disc(dial,ink,[0,0,.0092],r,36);
  const glass=p.canopy.clone();glass.opacity=.049;
  disc(dial,glass,[0,0,.0144],r,36);
  dial.userData.pointers=[{key,x:0,y:0,z:.011,r,lo:0,hi:limit,
    mech:["ias","alt","g"].includes(key),cyclic:false,sweep:270,dual:false}];
}
// Positions below were read off "AIDC F-CK-1A (cockpit).jpg" (Jozef Tóth, 2008,
// Wikimedia Commons, CC BY-SA 3.0), a single-seat A model with its original
// displays. 0.95 mm per pixel makes the round gauges three inches across.
// The later upgraded cockpit replaced this whole wall and does not apply.
const px=(x:number,y:number):[number,number]=>[(x-477)*.00095,.014+(293-y)*.00095];

function display(parent:T.Group,p:ChingKuoFinish,key:string,at:V){
  const unit=group(parent,"multifunction "+key,at);
  box(unit,p.black,[0,0,0],[.150,.152,.043],.006);
  box(unit,p.cavity,[0,0,.022],[.131,.131,.009],.009);
  const surface=live(color("#112824",.166,.216),key);
  rect(unit,surface,[0,0,.027],.124,.124);
  const cover=p.canopy.clone();cover.opacity=.064;
  rect(unit,cover,[0,0,.028],.125,.125);
  // Five light keys on each edge with an arrow pointing at the screen.
  for(let side=0;side<4;side++){
    const bank=group(unit,"display edge");
    bank.rotation.z=side*Math.PI/2;
    for(let k=-2;k<3;k++){
      const x=k*.0212;
      box(bank,p.pale,[x,.0692,.0235],[.0112,.0092,.006],.0014);
      for(const d of [-1,1])box(bank,p.black,[x+d*.0014,.0688,.0268],[.0044,.0011,.0004]).rotation.z=d*.95;
      if(k<2)box(bank,p.dark,[x+.0106,.0692,.0225],[.0016,.0104,.006]);
    }
    rod(bank,p.blueMetal,[.0692,.0702,.019],[.0692,.0702,.0235],.0024,.0024,8);
  }
}
// Vertical scale with a pointer that slides, as on the AOA and climb strips.
function strip(parent:T.Group,p:ChingKuoFinish,key:string,at:V,text:string,lo:number,hi:number,every:number){
  const unit=group(parent,"instrument "+key,at);
  box(unit,p.dark,[0,0,0],[.036,.088,.012],.003);
  box(unit,p.black,[0,0,.006],[.028,.072,.003],.002);
  const c=canvas(110,280);c.fillStyle="#0e1114";c.fillRect(0,0,110,280);
  c.fillStyle="#e6e4da";c.textAlign="right";c.textBaseline="middle";c.font="bold 21px IBM Plex Sans, Noto Sans SC";
  const n=Math.round((hi-lo)/every);
  for(let i=0;i<=n;i++){
    const y=266-252*i/n;
    c.fillRect(66,y-1.2,18,2.4);
    c.fillText(String(Math.abs(lo+every*i)),60,y);
  }
  for(const [i,q] of [...text].entries())c.fillText(q,24,58+i*24);
  rect(unit,live(new T.MeshStandardMaterial({map:texture(c),roughness:.6}),"engraving"),[0,0,.0078],.0262,.0668);
  unit.userData.pointers=[{key,x:.0088,y:0,z:.0084,r:.0085,lo,hi,mech:key==="vsi",cyclic:false,dual:false,sweep:0,slide:.0601}];
  for(const s of [-1,1])rod(unit,p.blueMetal,[0,s*.0395,.005],[0,s*.0395,.0068],.0022,.0022,8);
}
function screws(parent:T.Group,p:ChingKuoFinish,w:number,h:number,z:number){
  for(const x of [-w,w])for(const y of [-h,h]){
    rod(parent,p.blueMetal,[x,y,z],[x,y,z+.0016],.0026,.0026,10);
    box(parent,p.cavity,[x,y,z+.0017],[.0038,.0007,.0003]).rotation.z=x*40+y*17;
  }
}

function panel(root:T.Group,p:ChingKuoFinish){
  const backing=group(root,"instrument wall",[0,-.369,-.683]);
  backing.rotation.x=-.102;
  const plate=color("#74777a",.63,.16);
  // The gunmetal wall carries the displays. Knees fit on either side of the
  // central pedestal, so nothing but the two display cases reaches below it.
  box(backing,plate,[0,.105,-.047],[.560,.170,.047],.012);
  box(backing,p.black,[0,-.012,-.057],[.540,.100,.040],.010);
  box(backing,p.black,[0,.233,-.089],[.42,.044,.231],.014);
  for(const s of [-1,1]){
    const [x]=px(s<0?288:655,293);
    display(backing,p,s<0?"primary":"rpm_pair",[x,.014,.004]);
    // Padded sill from the glare shield down to the side of the canopy.
    const [ax,ay]=px(s<0?268:688,122),[bx,by]=px(s<0?92:856,306);
    const frame=group(backing,"panel cheek",[(ax+bx)*.5,(ay+by)*.5,-.006]);
    frame.rotation.z=Math.atan2(by-ay,bx-ax);
    const span=Math.hypot(bx-ax,by-ay);
    box(frame,p.black,[0,0,0],[span,.034,.062],.014);
    for(let j=0;j<8;j++)box(frame,p.cavity,[(j-3.5)*span/9,0,.0305],[.0014,.026,.002]);
    // Master caution box on the left coaming, lamp test box on the right.
    const [gx,gy]=px(s<0?313:638,84);
    const guard=group(backing,"warning lamp",[gx,gy,-.060]);
    box(guard,p.dark,[0,0,0],[.077,.066,.05],.006);
    screws(guard,p,.034,.029,.025);
    rod(guard,p.steel,[-.016*-s,-.004,.025],[-.016*-s,-.004,.032],.009,.009,18);
    rod(guard,p.chrome,[-.016*-s,-.004,.03],[-.016*-s,.004,.050],.0034,.0026,10);
    bulb(guard,p.pale,[-.016*-s,.004,.052],[.005,.005,.005],12);
    if(s>0){
      rod(guard,p.steel,[.021,-.004,.025],[.021,-.004,.034],.0105,.0095,20);
      disc(guard,p.orange,[.021,-.004,.0343],.0085,20);
    }else{
      box(guard,p.black,[.025,0,.027],[.020,.050,.006],.002);
      for(const [i,ink] of [p.port,p.starboard,p.orange].entries()){
        const y=.015-.015*i;
        if(i===1)ring(guard,ink,[.025,y,.0304],.0036,.0007,20);
        else for(const d of [-1,1])box(guard,ink,[.025+d*.0024,y,.0304],[.0062,.0012,.0004]).rotation.z=d*(i?.9:-.9);
      }
    }
  }
  // Integrated control panel: five round mode keys, digits and ten functions.
  const [kx,ky]=px(477,200);
  const data=group(backing,"keypad",[kx,ky,-.001]);
  box(data,p.black,[0,0,0],[.200,.140,.052],.005);
  screws(data,p,.0935,.0635,.026);
  const ink=(text:string,at:V,w:number,h:number,light=false)=>{
    rect(data,label(text,Math.ceil(44*w/h),44,light?"#8d908c":"#191c1f",light?"#e9e8df":"#e6e4da",30),at,w,h);
  };
  const cols=[-.0510,-.0270,-.0030,.0290,.0530];
  for(const [i,x] of cols.entries()){
    rod(data,p.dark,[x,.0475,.025],[x,.0475,.0335],.0090,.0084,24);
    ring(data,p.blueMetal,[x,.0475,.0338],.0082,.0008,24);
    ink(["A-A","A-G","NAV","A-S","SJ"][i],[x,.0475,.0340],.0118,.0068);
    if(i)box(data,p.dark,[(cols[i-1]+x)*.5,.0475,.029],[.0014,.0188,.007]);
  }
  const grid=[["1","2","3","COMM","IFF"],["4","5","6","STPT","FIX"],["7","8","9","CRUS","FLT"],["CLR","0","ENTR","LIST","RTN"]];
  for(const [j,row] of grid.entries())for(const [i,text] of row.entries()){
    const at:V=[cols[i],.0240-.0225*j,.0290];
    if(j===3&&(i===0||i===2))rod(data,p.steel,[at[0],at[1],.024],[at[0],at[1],.0322],.0086,.0082,22);
    else box(data,p.steel,at,[.0176,.0172,.0072],.0022);
    ink(text,[at[0],at[1],.0329],.0126,.0080,true);
  }
  // Rocker and three ribbed thumb wheels.
  box(data,p.pale,[-.0805,.0240,.0275],[.0118,.0245,.006],.0016);
  for(const [x,y] of [[-.0925,-.022],[.0890,.030],[.0890,-.022]]){
    const drum=group(data,"thumb wheel",[x,y,.0215]);
    rod(drum,p.well,[-.0052,0,0],[.0052,0,0],.0215,.0215,30);
    for(let k=0;k<17;k++){
      const a=-1.35+k*.169;
      box(drum,p.steel,[0,Math.sin(a)*.0216,Math.cos(a)*.0216],[.0100,.0012,.0008]).rotation.x=-a;
    }
  }
  ink("ICP",[-.0750,.0510,.0264],.0160,.0068);
  ink("GAIN",[-.0735,-.0235,.0264],.0150,.0062);
  ink("BRT",[.0745,.0300,.0264],.0125,.0062);ink("BRT",[.0745,-.0220,.0264],.0125,.0062);
  // HUD row below the keypad: warning reset and six toggles.
  const [hx,hy]=px(477,294);
  const row=group(backing,"HUD controls",[hx,hy,-.001]);
  box(row,p.black,[0,0,0],[.190,.0405,.052],.004);
  box(row,p.dark,[-.0640,.002,.028],[.0225,.0225,.007],.002);
  rect(row,label("WARN RESET",96,34,"#15181a","#8d8f88",16),[-.0640,.002,.0317],.0195,.0070);
  const marks=[["VAH","OFF"],["FPM","OFF"],["NORM","DRIFT"],["CAS","GS"],["DAY","NIGHT"],["TEST","ON"]];
  for(const [i,[top,low]] of marks.entries()){
    const x=-.0365+i*.0238;
    for(const [q,y] of [[top,.0118],[low,-.0112]] as const)
      rect(row,label(q,80,30,"#191c1f","#e6e4da",24),[x,y,.0265],.0172,.0064);
    ring(row,p.steel,[x,.0006,.0266],.0040,.0011,16);
    const throwUp=i===5?-1:i>1?1:0;
    rod(row,p.chrome,[x,.0006,.0262],[x,.0006+throwUp*.0045,.0390],.0014,.0021,9);
  }
  // Standby attitude and total fuel to the right, a blank plate to the left.
  const aux=(x:number,y:number,w:number,h:number)=>{
    const g=group(backing,"instrument plate",[...px(x,y),-.018]);
    box(g,plate,[0,0,0],[w,h,.014],.004);screws(g,p,w*.5-.006,h*.5-.006,.007);
    return g;
  };
  const right=aux(653,184,.124,.066);
  const well=(parent:T.Group,x:number,y:number,r:number)=>{
    rod(parent,p.black,[x,y,-.004],[x,y,.0125],r*1.13,r*1.10,36);
    ring(parent,p.blueMetal,[x,y,.0126],r*1.05,.0016,38);
  };
  well(right,-.0340,0,.0275);
  const spare=disc(right,live(color("#10191f"),"idf standby horizon"),[-.0340,0,.0135],.0275,44);
  spare.name="standby horizon";
  rod(right,p.steel,[-.0085,-.0235,.007],[-.0085,-.0235,.0190],.0056,.0050,18);
  indicator(right,p,"fuel",[.0315,.002,.0045],.0275,"FUEL LBS",70,7);
  const left=aux(323,184,.092,.066);
  box(left,p.dark,[0,0,.0062],[.074,.050,.003],.002);
  // Central pedestal between the knees, with a rounded foot.
  const stack=group(backing,"standby stack",[0,0,.006]);
  const post=(x0:number,y0:number,w:number,h:number)=>box(stack,plate,[x0,y0,0],[w,h,.040],.006);
  post(0,-.128,.204,.242);
  const foot=[[-.102,-.245],[-.094,-.274],[-.076,-.294],[-.050,-.303],[.050,-.303],[.076,-.294],[.094,-.274],[.102,-.245]];
  for(let i=1;i<foot.length;i++){
    const [a,b]=[foot[i-1],foot[i]];
    if(i<foot.length)quad(stack,plate,[[a[0],a[1],.020],[b[0],b[1],.020],[b[0],-.244,.020],[a[0],-.244,.020]]);
    quad(stack,plate,[[a[0],a[1],-.020],[b[0],b[1],-.020],[b[0],b[1],.020],[a[0],a[1],.020]]);
  }
  const bay=(x:number,y:number,w:number,h:number)=>{
    const g=group(stack,"instrument case",[...px(x,y),.0215]);
    box(g,p.dark,[0,0,0],[w,h,.007],.003);screws(g,p,w*.5-.005,h*.5-.005,.0035);
    return g;
  };
  const speed=bay(427,374,.099,.098);indicator(speed,p,"ias",[0,0,.0045],.0405,"KT x100",10,10);
  rod(speed,p.steel,[.036,-.040,.003],[.036,-.040,.012],.0056,.0052,18);
  const height=bay(528,374,.099,.098);indicator(height,p,"alt",[0,0,.0045],.0405,"ALT 100 FT",600,6);
  rod(height,p.black,[-.039,-.040,.003],[-.039,-.040,.012],.0068,.0062,18);
  const round=(parent:T.Group,tag:string,r:number)=>{
    disc(parent,live(color("#10191f"),tag),[0,0,.0050],r,52);
    ring(parent,p.black,[0,0,.0048],r*1.03,.0022,48);
  };
  const ball=bay(477,470,.094,.094);round(ball,"alpha_g",.0395);
  rod(ball,p.black,[.037,-.036,.003],[.037,-.036,.0125],.0066,.0062,18);
  box(ball,p.pale,[.037,-.036,.0127],[.0016,.0080,.0004]);
  strip(stack,p,"aoa",[...px(405,470),.0225],"AOA",-5,30,5);
  strip(stack,p,"vsi",[...px(551,470),.0225],"VVI",-6,6,2);
  const compass=bay(478,572,.096,.090);round(compass,"powerplant",.0400);
  const [vx,vy]=px(399,573);
  disc(stack,p.well,[vx,vy,.0212],.0215,32);
  rod(stack,p.steel,[vx,vy,.021],[vx,vy,.029],.0095,.0085,18);
  box(stack,p.steel,[vx,vy,.0335],[.0105,.0480,.0100],.005);
  const mode=bay(554,570,.040,.080);
  for(const [y,r,text] of [[.0145,.0100,"MODE"],[-.0190,.0070,"HDG"]] as const){
    rod(mode,p.dark,[0,y,.003],[0,y,.0150],r,r*.86,22);
    box(mode,p.pale,[0,y+r*.42,.0153],[.0013,r*.8,.0004]);
    rect(mode,label(text,80,26,"#23282b","#e4e2d6",21),[0,y+r+.0060,.0038],.0190,.0056);
  }
  // Left auxiliary panel: engine masters, jettison and master arm.
  const hazard=(parent:T.Group,x:number,y:number,w:number,h:number,z:number)=>{
    const c=canvas(256,Math.round(256*h/w));c.fillStyle="#d9b820";c.fillRect(0,0,256,c.canvas.height);
    c.strokeStyle="#17181a";c.lineWidth=17;
    for(let i=-6;i<16;i++){c.beginPath();c.moveTo(i*37,c.canvas.height+9);c.lineTo(i*37+c.canvas.height+18,-9);c.stroke();}
    rect(parent,new T.MeshStandardMaterial({map:texture(c),roughness:.6}),[x,y,z],w,h);
  };
  const arm=group(backing,"stores auxiliary panel",[-.290,-.006,.026]);arm.rotation.y=.42;
  box(arm,p.black,[0,0,0],[.068,.168,.022],.005);screws(arm,p,.029,.079,.011);
  for(const x of [-.0155,.0155])box(arm,p.dark,[x,.058,.011],[.0265,.021,.006],.002);
  hazard(arm,0,.0145,.064,.043,.0113);
  box(arm,p.black,[0,.0145,.0112],[.0555,.0345,.0009]);
  hazard(arm,-.0110,-.0485,.043,.040,.0113);
  const lever=(x:number,y:number)=>{
    ring(arm,p.steel,[x,y,.0120],.0052,.0014,18);
    rod(arm,p.chrome,[x,y,.0110],[x,y-.0080,.0270],.0018,.0026,10);
    bulb(arm,p.steel,[x,y-.0085,.0285],[.0048,.0048,.0048],12);
  };
  lever(-.0155,.0180);lever(.0155,.0180);lever(.0190,-.0290);
  rod(arm,p.stripe,[-.0140,-.0500,.0110],[-.0140,-.0500,.0170],.0138,.0132,24);
  rod(arm,p.steel,[-.0140,-.0500,.0165],[-.0140,-.0500,.0225],.0085,.0070,20);
  for(const [text,x,y] of [["L ENG",-.0155,.0310],["R ENG",.0155,.0310],["ARM",.0190,-.0170],["JETTISON",-.0110,-.0245]] as const)
    rect(arm,label(text,92,24,"#191c1f","#dcd49a",19),[x,y,.0119],.0235,.0061);
  // Right auxiliary panel: three columns of caution legends.
  const lights=group(backing,"caution lights",[.300,-.004,.026]);lights.rotation.y=-.42;
  box(lights,plate,[0,0,0],[.080,.176,.018],.005);
  for(let i=0;i<3;i++)for(let j=0;j<9;j++)
    box(lights,p.dark,[(i-1)*.0232,.0665-.0166*j,.0092],[.0219,.0153,.0044],.0009);
  rect(lights,live(color("#192428"),"idf caution matrix"),[0,.0001,.01156],.0696,.1494);
  screws(lights,p,.0338,.0814,.0094);
}

function optics(root:T.Group,p:ChingKuoFinish){
  const optic=group(root,"head up optics");
  box(optic,p.black,[0,-.088,-.672],[.22,.063,.207],.018);
  rod(optic,p.dark,[0,-.081,-.643],[0,-.051,-.643],.068,.063,36);
  ring(optic,p.bronze,[0,-.051,-.643],.058,.004,40).rotation.x=Math.PI/2;
  disc(optic,p.canopy,[0,-.048,-.643],.054,38).rotation.x=-Math.PI/2;
  const glass=live(p.canopy.clone(),"combiner");
  glass.color.set("#8db5a5");glass.opacity=.169;
  const pane=rect(optic,glass,[0,.017,-.579],.243,.176);
  pane.rotation.x=-.205;pane.userData.optics=[.184,.138,.008,.101,.077];
  for(const s of [-1,1]){
    rod(optic,p.black,[s*.124,-.105,-.556],[s*.124,.106,-.598],.008,.006);
    rod(optic,p.cockpit,[s*.124,.076,-.592],[s*.087,-.086,-.741],.005);
    rod(optic,p.blueMetal,[s*.119,-.072,-.573],[s*.138,-.072,-.573],.013,.013,14);
    box(optic,p.dark,[s*.123,-.109,-.623],[.052,.067,.132],.013);
  }
}

function pan(root:T.Group,p:ChingKuoFinish){
  const shell_=group(root,"cockpit tub");
  box(shell_,p.cavity,[0,-.968,.136],[1.06,.052,.859],.023);
  box(shell_,p.cockpit,[0,-.724,-.664],[1.013,.043,.763],.014);
  box(shell_,p.black,[0,-.858,-.307],[.983,.285,.047],.017);
  box(shell_,p.cockpit,[0,-.461,.549],[.93,1.154,.098],.037);
  box(shell_,p.black,[0,.016,.371],[.384,.245,.256],.034);
  box(shell_,p.cavity,[0,-.559,-1.026],[1.023,.875,.062],.031);
  box(shell_,p.black,[0,-.164,-.88],[.77,.077,.311],.036);
  for(const s of [-1,1]){
    const lining:V[]=crown.map(([z,w,lo])=>[s*w,lo-eye[1]-.017,z-eye[2]]);
    const surface=p.cockpit.clone();surface.side=T.DoubleSide;
    for(let j=1;j<lining.length;j++){
      const a=lining[j-1],b=lining[j];
      const c:V=[s*.525,-.376,b[2]],d:V=[s*.525,-.376,a[2]];
      quad(shell_,surface,[a,b,c,d]);
      quad(shell_,surface,[d,c,[s*.525,-1.044,b[2]],[s*.525,-1.044,a[2]]]);
    }
    line(shell_,p.hose,lining,.008,11,2);
    const pipe:V[]=[[.219*s,-.67,-.763],[.247*s,-.663,-.63],[.411*s,-.571,-.573],
      [.477*s,-.426,-.461],[.451*s,-.356,.21]];
    line(shell_,p.hose,pipe,.017,11,3);
    for(let k=0;k<4;k++){
      const z=-.344+.169*k;
      box(shell_,p.blueMetal,[s*.457,-.369,z],[.05,.055,.022],.007);
      rod(shell_,p.chrome,[s*.441,-.353,z],[s*.441,-.337,z],.005,.004,9);
    }
    box(shell_,p.cockpit,[s*.383,-.757,-.089],[.264,.4,1.192],.023);
    box(shell_,p.cockpit,[s*.383,-.548,.155],[.264,.122,.691],.02);
    box(shell_,p.black,[s*.181,-.715,-.618],[.191,.032,.571],.012);
    for(let i=0;i<13;i++)box(shell_,p.blueMetal,[s*.181,-.695,-.867+i*.042],[.18,.011,.021],.003);
    const pedal=group(shell_,"rudder pedal",[s*.181,-.694,-.727]);
    rod(pedal,p.steel,[0,0,0],[0,.179,.021],.039,.021,16);
    box(pedal,p.cockpit,[0,.172,.026],[.163,.183,.045],.014);
    for(let i=0;i<2;i++)box(pedal,p.cavity,[0,.192+i*.042,.049],[.106,.031,.004],.007);
    for(let j=0;j<4;j++)rod(pedal,p.steel,[-.075,.109+j*.014,.052],[.075,.109+j*.014,.052],.007);
  }
}

function controls(root:T.Group,p:ChingKuoFinish){
  const throttle=group(root,"engine quadrant",[-.322,-.542,-.071]);
  box(throttle,p.dark,[0,0,0],[.18,.18,.369],.021);
  for(let i=0;i<2;i++){
    const x=(i-.5)*.069;
    box(throttle,p.black,[x,.092,0],[.039,.016,.292],.007);
    const lever=group(throttle,"throttle lever",[x,-.023,0]);
    lever.userData.engine=i;
    rod(lever,p.steel,[0,0,0],[0,.19,0],.009,.013,11);
    box(lever,p.black,[0,.208,0],[.066,.079,.107],.018);
    for(let j=0;j<5;j++)box(lever,p.cockpit,[0,.192+j*.01,.054],[.047,.003,.003]);
    bulb(lever,i?p.orange:p.stripe,[0,.231,-.042],[.009,.009,.009],14);
    const selector=group(root,"switch engine"+i,[-.448+.067*i,-.408,-.542]);
    rod(selector,p.blueMetal,[0,0,0],[0,.046,0],.006,.005,10);
    bulb(selector,p.strut,[0,.047,0],[.007,.009,.008],13);
  }
  for(let i=0;i<7;i++)box(throttle,p.pale,[-.078,.094,(i-3)*.042],[.01,.005,.002]);
  const stick=group(root,"stick pivot",[.316,-.514,-.156]);
  rod(stick,p.cavity,[0,.01,0],[0,.072,0],.053,.038,16);
  rod(stick,p.black,[0,.071,0],[-.008,.191,-.011],.032,.028,19);
  box(stick,p.black,[-.011,.226,-.022],[.092,.103,.09],.025);
  const hat=group(stick,"trim hat",[.006,.241,.023]);
  rod(hat,p.well,[0,0,0],[0,.004,.019],.013,.017,14);
  ring(hat,p.chrome,[0,.004,.019],.014,.002,19);
  bulb(stick,p.stripe,[-.033,.248,.022],[.013,.013,.01],17);
  bulb(stick,p.dark,[-.027,.212,.022],[.016,.014,.011],15);
  box(root,p.black,[.334,-.466,.048],[.166,.059,.213],.021);
  const deck=group(root,"engine instruments",[.351,-.442,-.456]);
  deck.rotation.x=-.956;
  // Oil and hydraulic pressure above, then speed, turbine temperature, fuel
  // flow windows and nozzle position, left engine beside the right one.
  const face=color("#74777a",.63,.16);
  box(deck,face,[0,-.018,0],[.158,.356,.056],.012);
  for(let i=0;i<2;i++){
    const x=(i-.5)*.067;
    indicator(deck,p,"oil"+i,[x*.78,.139,.031],.0165,"OIL",120,4);
    indicator(deck,p,"hyd"+i,[x*.78,.099,.031],.0165,"HYD",40,4);
    indicator(deck,p,"rpm"+i,[x,.049,.031],.0285,"PERCENT",110,11);
    indicator(deck,p,"egt"+i,[x,-.017,.031],.0285,"EGT x100",12,6);
    box(deck,p.dark,[x,-.071,.030],[.049,.034,.008],.003);
    rect(deck,live(color("#17221d"),i?"idf flow right":"idf flow left"),[x,-.071,.0343],.034,.0215);
    indicator(deck,p,"noz"+i,[x,-.122,.031],.0230,"NOZ POS",100,5);
  }
  const under=group(root,"gear console",[-.355,-.464,-.5]);
  under.rotation.x=-.892;
  box(under,p.cockpit,[0,-.019,0],[.181,.27,.057],.014);
  for(const [i,[x,y]] of [[0,.059],[-.023,.033],[.023,.033]].entries()){
    disc(under,live(color("#293732"),"gear leg "+i),[x,y,.031],.009,16);
    ring(under,p.dark,[x,y,.0306],.0099,.0016,16);
  }
  placard(under,"GEAR",[.014,.093,.031],.061,.015);
  const gear=group(under,"undercarriage lever",[.029,-.068,.034]);
  rod(gear,p.blueMetal,[0,0,0],[0,.018,.111],.006,.009);
  rod(gear,p.dark,[-.019,.018,.111],[.019,.018,.111],.025,.025,21);
  for(const s of [-1,1])disc(gear,p.steel,[s*.019,.018,.111],.015,19).rotation.y=s*Math.PI/2;
  const flap=group(under,"flap selector",[-.048,-.081,.034]);
  rod(flap,p.steel,[0,0,0],[0,.026,.056],.006,.006);
  box(flap,p.well,[0,.026,.061],[.035,.014,.021],.005);
  placard(under,"FLAPS",[-.046,-.121,.029],.051,.014);
  for(const [j,key] of ["pitch trim","roll trim","yaw trim"].entries()){
    const column=group(root,"trim scale",[-.346+.043*j,-.454,-.32]);
    column.rotation.x=-1.36;
    box(column,p.black,[0,0,0],[.036,.101,.009],.005);
    for(let k=-3;k<4;k++)box(column,p.pale,[.012,.012*k,.005],[.007,.001,.002]);
    box(group(column,key,[0,0,.007]),p.orange,[0,0,0],[.018,.003,.003]);
    placard(column,["P","R","Y"][j],[0,.036,.006],.012,.012);
  }
  for(const s of [-1,1]){
    const labels=s<0?["PARK BRK","LIGHTS","NAV","TAXI"]:["PWR","BRT","RADAR","VENT"];
    const keys=s<0?["parking","landingLights","navigationLights","taxiLights"]:["battery","backlight","radar","vent"];
    for(let j=0;j<4;j++){
      const plate=group(root,"switch bank",[s*.391,-.473,.169+.083*j]);
      box(plate,p.black,[0,0,0],[.221,.022,.077],.006);
      placard(plate,labels[j],[-.046,.012,0],.089,.018,true);
      const toggle=group(plate,"switch "+keys[j],[.024,.012,0]);
      rod(toggle,p.chrome,[0,0,0],[0,.03,0],.005,.004);
      bulb(toggle,p.well,[0,.03,0],[.007,.009,.007],13);
      rod(plate,p.cockpit,[.069,.01,0],[.069,.037,0],.014,.014,15);
      box(plate,p.pale,[.069,.037,0],[.003,.003,.016]);
    }
  }
}

export class ChingKuoCockpit {
  readonly root=new T.Group();
  constructor(p=new ChingKuoFinish()){
    this.root.name="F-CK-1A.pit";
    idfCanopy(this.root,p,true);
    pan(this.root,p);
    panel(this.root,p);
    optics(this.root,p);
    controls(this.root,p);
    batch(this.root);
  }
}
