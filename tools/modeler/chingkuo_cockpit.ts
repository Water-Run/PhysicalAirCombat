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
  box(pit,p.cavity,[0,-.531,.069],[.669,.123,1.807],.038);
  for(const s of [-1,1]){
    box(pit,p.cockpit,[s*.271,-.405,.104],[.087,.249,1.338],.022);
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
function display(parent:T.Group,p:ChingKuoFinish,key:string,at:V){
  const unit=group(parent,"multifunction "+key,at);
  box(unit,p.black,[0,0,0],[.213,.213,.043],.009);
  box(unit,p.cavity,[0,0,.022],[.168,.168,.009],.009);
  const surface=live(color("#112824",.166,.216),key);
  rect(unit,surface,[0,0,.027],.161,.161);
  const cover=p.canopy.clone();cover.opacity=.064;
  rect(unit,cover,[0,0,.028],.162,.162);
  for(let side=0;side<4;side++){
    const bank=group(unit,"display edge");
    bank.rotation.z=side*Math.PI/2;
    for(let k=-2;k<3;k++){
      const x=k*.03;
      box(bank,p.cockpit,[x,.093,.024],[.018,.014,.01],.002);
      box(bank,p.harness,[x,.093,.03],[.005,.003,.002]);
    }
    rod(bank,p.blueMetal,[.093,.092,.019],[.093,.092,.025],.003,.003,8);
  }
}

function panel(root:T.Group,p:ChingKuoFinish){
  const backing=group(root,"instrument wall",[0,-.369,-.683]);
  backing.rotation.x=-.102;
  box(backing,p.cockpit,[0,-.033,-.039],[.763,.344,.077],.023);
  box(backing,p.black,[0,.172,-.032],[.519,.14,.105],.019);
  box(backing,p.black,[0,.233,-.089],[.42,.044,.231],.014);
  for(const s of [-1,1]){
    const frame=group(backing,"panel cheek",[s*.292,.146,-.056]);
    frame.rotation.z=-s*.77;
    box(frame,p.black,[0,0,0],[.252,.05,.137],.015);
    for(let j=0;j<5;j++)box(frame,p.cockpit,[(j-2)*.042,.026,.013],[.032,.004,.044],.002);
    display(backing,p,s<0?"primary":"rpm_pair",[s*.223,.014,.018]);
    for(let j=0;j<8;j++)box(backing,p.black,[s*.353,.082-j*.021,.008],[.031,.016,.016],.002);
    const guard=group(backing,"warning lamp",[s*.188,.259,-.044]);
    box(guard,p.black,[0,0,0],[.096,.081,.05],.011);
    for(const k of [-1,1])rod(guard,k<0?p.orange:p.stripe,[k*.021,0,.023],[k*.021,0,.037],.009,.008,14);
    placard(guard,s<0?"MASTER":"WARN",[0,.024,.026],.06,.012);
  }
  const data=group(backing,"keypad",[0,.138,.018]);
  box(data,p.cockpit,[0,0,0],[.214,.206,.035],.009);
  const keys=["A-A","A-G","NAV","COM","ILS","1","2","3","LIST","FIX","4","5","6","STPT","IFF",
    "7","8","9","CRS","FLT","RCL","0","ENT","DAY","SET"];
  for(const [j,txt] of keys.entries()){
    const x=(j%5-2)*.035,y=(2-Math.floor(j/5))*.029+.014;
    box(data,p.black,[x,y,.019],[.031,.024,.013],.003);
    placard(data,txt,[x,y,.026],.025,.014);
  }
  placard(data,"V/H     FPM     AUTO     BRT",[0,-.077,.019],.169,.014);
  indicator(backing,p,"fuel",[.159,.157,.029],.032,"100 LB",60,6);
  indicator(backing,p,"g",[-.164,.157,.029],.032,"G",10);
  const stack=group(backing,"standby stack",[0,-.132,.008]);
  box(stack,p.cockpit,[0,-.018,0],[.218,.311,.052],.014);
  indicator(stack,p,"ias",[-.052,.083,.028],.043,"100 KT",10);
  indicator(stack,p,"alt",[.053,.083,.028],.043,"100 FT",650);
  const round=(tag:string,y:number,r:number)=>{
    const at:V=[0,y,.031];
    rod(stack,p.black,[0,y,.019],at,r*1.147,r*1.103,38);
    ring(stack,p.blueMetal,at,r*1.047,.002,40);
    disc(stack,live(color("#10191f"),tag),[0,y,.033],r,48);
  };
  round("alpha_g",-.026,.049);
  round("powerplant",-.123,.036);
  for(const s of [-1,1]){
    box(stack,p.black,[s*.083,-.026,.032],[.029,.079,.009],.004);
    for(let j=0;j<9;j++)box(stack,p.pale,[s*.091,-.052+j*.007,.037],[.006,.001,.002]);
    box(stack,p.orange,[s*.082,-.022,.039],[.014,.003,.001]);
  }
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
  box(deck,p.cockpit,[0,-.025,0],[.191,.364,.056],.018);
  for(let i=0;i<2;i++){
    const x=(i-.5)*.083;
    indicator(deck,p,"rpm"+i,[x,.062,.031],.034,"N2 %",120,6);
    indicator(deck,p,"egt"+i,[x,-.024,.031],.034,"100 C",12,6);
    indicator(deck,p,"oil"+i,[x,-.104,.031],.027,"PSI",120,6);
    indicator(deck,p,"hyd"+i,[x,.129,.031],.023,"100 PSI",40,4);
  }
  placard(deck,"ENGINE   L   /   R",[0,-.157,.03],.153,.015);
  const under=group(root,"gear console",[-.355,-.464,-.5]);
  under.rotation.x=-.892;
  box(under,p.cockpit,[0,-.019,0],[.181,.27,.057],.014);
  const lights=live(color("#3e7a46"),"green lights");
  for(const [x,y] of [[0,.059],[.023,.033],[-.023,.033]])disc(under,lights,[x,y,.031],.009,16);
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
