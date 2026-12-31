// SPDX-License-Identifier: GPL-3.0-or-later
// J-8I: fixed three-piece windscreen and rear-hinged hood. The instrument
// and switch layout is a period-informed interpretation, not a surveyed tub.
import * as T from "three";
import {flightCrew,retainers} from "./flight_crew";
import {batch,box,bulb,canvas,color,disc,group,hoop,line,loft,quad,rect,ring,rod,sectionPoint,station,
        texture,type Station,type V} from "./geometry";
import {screen,ShenyangFinish} from "./shenyang_finish";
import {smoothLoft} from "./sections";
import type {Animate} from "./mechanics";
import fleet from "../../data/fleet.json";
import shell from "../../data/shells/J-8I.json";

const profile=fleet["J-8I"];
const pilot:V=[0,profile.eye_m[2],profile.eye_m[0]];
const crown=smoothLoft(shell.hood as Station[],6);
const rows:Station[]=crown.map(([z,w,lo,hi])=>[z,w,2*lo-hi,hi]);
const bow=-6.694,rake=.36,frontEnd=bow-.028,hoodStart=bow+.028,hoodEnd=-5.371;
// The crown of the rear bow turns on a transverse journal. Setting it
// below the seal would cause the top of the hood to sweep into the spine.
const hingeAxis:V=[0,1.281,-5.327];
const returnEnd=-5.343,sealStart=-5.340;
const spineFront=shell.spine[0] as Station;
const arc:[number,number]=[-Math.PI/2,Math.PI/2];

function named(m:T.MeshStandardMaterial,name:string){
  m.name=name;m.userData.dynamic=true;return m;
}
export function finbackCanopy(carrier:T.Group,p:ShenyangFinish,inside:boolean):Animate{
  const shell=group(carrier,"canopy sill",inside?[0,-pilot[1],-pilot[2]]:[0,0,0]);
  const front=group(shell,"fixed windshield");
  const pin=hingeAxis;
  const hinge=group(shell,inside?"canopy arch":"canopy hinge",pin);
  const hood=group(hinge,"hood frame",[0,-pin[1],-pin[2]]);
  const shade=p.glass.clone();
  if(inside){shade.opacity=.073;shade.side=T.BackSide;}
  const pane=(parent:T.Group,r:Station[],lo:number,hi:number)=>{
    const piece=loft(parent,shade,r,32,[lo,hi]);
    // Rake each arch without altering the common edge of the two panes.
    const a=piece.geometry.attributes.position;
    for(let i=0;i<a.count;i++){
      const z=a.getZ(i);
      a.setZ(i,z-rake*Math.max(0.,a.getY(i)-.611)*Math.max(0.,1.-Math.abs(z-bow)));
    }
    piece.geometry.computeVertexNormals();
  };
  const frontRows=[...rows.filter(r=>r[0]<frontEnd),station(rows,frontEnd)];
  const rearRows=[station(rows,hoodStart),...rows.filter(r=>r[0]>hoodStart&&r[0]<hoodEnd),
    station(rows,hoodEnd)];
  const bend=(r:Station,a:number):V=>{
    const v=sectionPoint(r,a);
    v[2]-=rake*Math.max(0.,v[1]-.611)*Math.max(0.,1.-Math.abs(v[2]-bow));
    return v;
  };
  const frame=(node:T.Group,z:number,thick:number)=>{
    const row=station(rows,z);
    const loop=Array.from({length:41},(_,i)=>bend(row,arc[0]+i*Math.PI/40));
    line(node,p.dark,loop,thick+.005,9,1);
    const outer:V[]=loop.map(([x,y,v])=>[x*1.035,y+.009,v]);
    line(node,inside?p.cockpit:p.plain,outer,thick,11,1);
  };
  pane(front,frontRows,-.466,.466);
  pane(hood,rearRows,...arc);
  for(const s of [-1,1]){
    const edge:[number,number]=s<0?[arc[0],-.466]:[.466,arc[1]];
    pane(front,frontRows,...edge);
    line(front,p.dark,frontRows.map(r=>bend(r,s*.466)),.017,9,1);
    line(front,inside?p.cockpit:p.plain,frontRows.map(r=>bend(r,s*.466)).map(([x,y,z])=>[x,y+.011,z]),.013,9,1);
    for(const [q,section] of [[front,frontRows],[hood,rearRows]] as const){
      const bottom=section.map(r=>bend(r,s*Math.PI*.5));
      const rail:V[]=bottom.map(([x,y,z])=>[inside?x*1.077:x,y,z]);
      if(!inside)retainers(q,rail,s,.038);
      line(q,p.dark,rail,inside?.011:.023,10,1);
      line(q,inside?p.cockpit:p.plain,rail.map(([x,y,z])=>[x*1.041,y-.013,z]),inside?.013:.024,10,1);
    }
    for(const z of [-6.418,-5.759]){
      const u=bend(station(rows,z),s*Math.PI*.5);
      box(hood,p.blueSteel,u,[.059,.052,.103],.009);
      rod(hood,p.steel,[u[0],u[1]+.019,z-.051],[u[0],u[1]+.019,z+.051],.012);
    }
    // Fixed sill follows the skin below the rail. The glazing and
    // its seals clear this raised lip as the hood unlocks.
    const skirt=group(shell,"sill skirt");
    const apron:Station[]=crown.map(([z,w,low])=>{
      // The exterior skirt sits under the skin. Its inboard edge
      // cannot run across the instrument panel in the eye model.
      const half=inside?Math.min(.03,w*.1):Math.min(.074,w*.22);
      return [z,half,low-.188,low-.041,s*(inside?Math.max(.383,w+.019):w-.036),.48];
    });
    loft(skirt,inside?p.cockpit:p.plain,apron,22);
    if(!inside){
      for(let i=6;i<crown.length;i+=4){
        const [z,w,lo]=crown[i];
        bulb(skirt,p.steel,[s*(w+.036),lo-.063,z],[.004,.004,.004],8);
      }
    }
    const support=group(shell,"hood bearing");
    const trunnion=group(support,"trunnion",[s*.052,pin[1],pin[2]]);
    rod(trunnion,p.blueSteel,[-.018,0,0],[.018,0,0],.014,.014,20,true);
    for(const x of [-.016,.016])
      ring(trunnion,p.bright,[x,0,0],.013,.0017,20).rotation.y=Math.PI/2;
    rod(support,p.steel,[s*.062,pin[1]-.075,-5.296],[s*.052,pin[1]-.009,pin[2]],.019,.011);
    rod(hinge,p.steel,[s*.086,0,0],[s*.097,-.005,-.044],.01,.012);
    rod(hinge,p.steel,[s*.074,0,0],[s*.098,0,0],.013,.013,16);
    if(inside){
      // Both mirrors ride on the moving bow. Use the same raked
      // section as the hood frame, never a floating rectangle in eye space.
      const socket=bend(station(rows,hoodStart),s*.586);
      const tip:V=[socket[0]-s*.018,socket[1]-.022,socket[2]+.033];
      rod(hood,p.blueSteel,socket,tip,.009,.007,12);
      bulb(hood,p.steel,tip,[.012,.012,.012],12);
      const mirror=group(hood,"mirror housing",tip);
      mirror.rotation.z=-s*.463;
      mirror.rotation.y=-s*.19;
      box(mirror,p.black,[0,0,0],[.126,.056,.015],.009);
      box(mirror,p.blueSteel,[0,0,.009],[.113,.044,.004],.006);
      for(let index=0;index<11;index++){
        const b=bend(station(rows,hoodStart),s*(index*.124+.108));
        const end:V=[b[0]*.981,b[1]-.009,b[2]+.024];
        rod(hood,p.steel,b,end,.0045,.0038,9);
        box(hood,p.black,end,[.005,.001,.001]).rotation.z=index;
      }
    }
  }
  frame(front,frontEnd,.016);
  frame(hood,hoodStart,.018);
  frame(hood,hoodEnd,.023);
  rod(hinge,p.steel,[-.101,0,0],[.101,0,0],.009,.009,24);
  const trailing=station(rows,returnEnd);
  const fair=(z:number):Station=>{
    const [_,w,low,high]=station(rows,z);
    return [z,w+.003,low-.002,high+.002];
  };
  // The movable return ends at the gasket. Follow the same sections in
  // both cockpit models so the eye view sees the back of the real rim.
  const surround=inside?p.cockpit:p.plain;
  loft(hood,surround,[fair(hoodEnd-.013),fair(hoodEnd),fair(returnEnd)],48,arc);
  hoop(hood,p.dark,trailing,.0026,...arc,48);
  const aft=group(shell,"rear bulkhead");
  const mating:Station=[sealStart,trailing[1],trailing[2],trailing[3]];
  const through:Station=[sealStart+.009,trailing[1],trailing[2],trailing[3]-.003];
  loft(aft,p.dark,[mating,through],48,arc);
  loft(aft,surround,[through,spineFront],48,arc);
  const cap=disc(aft,inside?p.cockpit:p.dark,[0,(mating[2]+mating[3])*.5,sealStart+.002],1.,64);
  cap.rotation.y=Math.PI;
  cap.scale.set(mating[1],(mating[3]-mating[2])*.5,1.);
  for(const s of [-1,1]){
    // Rounded feet close the junction between the transverse frame and
    // the moving longitudinal seals. The stationary return starts aft
    // of the split, preserving clearance as the canopy lifts.
    const shoe=(z:number,w:number):Station=>{
      const [_,x,lo,hi]=station(rows,z),y=(lo+hi)*.5;
      return [z,w,y-.037,y+.008,s*(x+(inside?.02:.012)),.62];
    };
    loft(hood,surround,[shoe(hoodEnd-.02,.018),shoe(hoodEnd,.023),shoe(returnEnd,.021)],22);
    loft(aft,p.dark,[shoe(sealStart,.02),shoe(through[0],.019)],22);
    loft(aft,surround,[shoe(through[0],.019),shoe(spineFront[0],.007)],22);
    const edge=(r:Station,d:number):V=>[s*r[1],(r[2]+r[3])*.5-d,r[0]];
    const side=[edge(through,0),edge(spineFront,0),edge(spineFront,.121),edge(through,.095)] as [V,V,V,V];
    if(s<0)side.reverse();
    quad(aft,surround,side);
    box(aft,p.cockpit,[s*.19,.802,sealStart-.007],[.122,.149,.017],.008);
    for(let j=0;j<5;j++)box(aft,p.dark,[s*.19,.769+j*.017,sealStart-.017],[.086,.008,.004]);
  }
  return state=>{hinge.rotation.x=state.canopy*.72;};
}

export function exteriorCockpit(front:T.Group,p:ShenyangFinish){
  const sill=group(front,"cockpit sill",pilot);
  box(sill,p.cavity,[0,-.619,-.081],[.667,.052,1.612],.021);
  for(const s of [-1,1]){
    box(sill,p.cockpit,[.301*s,-.527,-.045],[.065,.292,1.462],.018);
    box(sill,p.dark,[.287*s,-.383,-.095],[.075,.031,1.318],.011);
  }
  flightCrew(sill,"J-8I");
  optical(sill,p);
}

function legend(parent:T.Group,text:string,pos:V,width:number,height:number,top=false){
  const m=screen(text,Math.ceil(39*width/height),39,"#202b2a","#e0e1cf",30);
  const mark=rect(parent,named(m,"legend"),pos,width,height);
  if(top)mark.rotation.x=-Math.PI/2;
}

const dialUnits:Record<string,string>={
  ias:"×100 km/h",alt:"×100 m",mach:"×0.1",vsi:"×10 m/s",g:"g",aoa:"°",
  fuel:"×100 kg",volts:"V",rpm:"%",egt:"×100 °C",hyd:"bar",oil:"×10 kPa",radalt:"×100 m",clock:"min",
};
export function dial(parent:T.Group,p:Pick<ShenyangFinish,"black"|"blueSteel"|"glass"|"steel">,key:string,text:string,x:number,y:number,r:number,
              low:number,high:number,major=6){
  const unit=group(parent,"dial "+key,[x,y,.021]);
  rod(unit,p.black,[0,0,-.027],[0,0,.0085],r*1.143,r*1.103,44);
  ring(unit,p.blueSteel,[0,0,.009],r*1.052,.0019,44);
  const face=canvas(320,320);face.fillStyle="#131a18";face.fillRect(0,0,320,320);face.translate(160,160);
  face.textAlign="center";face.textBaseline="middle";
  face.fillStyle="#edecd8";face.font="bold 22px Noto Sans SC";face.fillText(text,0,61,125);
  face.font="bold 18px Noto Sans SC";face.fillStyle="#c1cec6";
  face.fillText(dialUnits[key.replace(/[01]$/,"")],0,87,124);
  const clock=key==="clock",count=5*major;
  const sweep=clock?360:270;
  for(let i=0;i<=count;i++){
    if(clock&&i===count)break;
    const a=(i/count-.5)*Math.PI*sweep/180;
    face.save();face.rotate(a);face.fillStyle=!clock && i>=count-2?"#e76649":"#edead4";
    face.fillRect(-1.6,-151,3.2,i%5===0?22:11);face.restore();
    if(i%5===0){
      face.font="bold 22px Noto Sans SC";face.fillStyle="#efeddf";
      const value=Math.round(low+i/count*(high-low));
      face.fillText(String(clock?(value+30)%60:value),Math.sin(a)*106,-Math.cos(a)*106);
    }
  }
  const ink=named(new T.MeshStandardMaterial({map:texture(face),roughness:.64}),"engraving");
  disc(unit,ink,[0,0,.0094],r,48);
  const cap=p.glass.clone();cap.opacity=.048;
  disc(unit,cap,[0,0,.0155],r,48);
  for(const s of [-1,1])for(const t of [-1,1]){
    const at:V=[s*r*.96,t*r*.96,.004];
    rod(unit,p.steel,[at[0],at[1],0],at,.0024,.0025,8);
  }
  unit.userData.pointers=[{key,x:0,y:0,z:.011,r,lo:low,hi:high,mech:clock||["ias","alt","g","vsi"].includes(key),
    cyclic:clock,sweep,dual:false}];
}

export function scope(parent:T.Group,p:Pick<ShenyangFinish,"black"|"blueSteel"|"glass">,tag:string,x:number,y:number,r:number){
  const mount=group(parent,"scope "+tag,[x,y,.015]);
  rod(mount,p.black,[0,0,-.033],[0,0,.019],r*1.177,r*1.117,52);
  ring(mount,p.blueSteel,[0,0,.022],r*1.069,.003,52);
  const m=named(color("#101d15",.271,.246),tag);
  disc(mount,m,[0,0,.023],r,64);
  const glass=p.glass.clone();glass.opacity=.049;
  disc(mount,glass,[0,0,.026],r,54);
  if(tag==="primary"){
    const hood=group(mount,"rubber scope hood");
    const cone=new T.CylinderGeometry(r*1.003,r*1.116,.062,52,1,true,-1.83,3.66);
    cone.rotateX(Math.PI*.5);
    meshScope(hood,cone,p.black);
  }
}
function meshScope(parent:T.Group,geo:T.BufferGeometry,material:T.Material){
  const body=new T.Mesh(geo,material);body.position.z=.052;parent.add(body);
}

function optical(parent:T.Group,p:ShenyangFinish){
  const frame=group(parent,"optical sight");
  box(frame,p.black,[0,-.146,-.593],[.192,.059,.203],.016);
  box(frame,p.cockpit,[0,-.118,-.657],[.151,.022,.103],.008);
  const collar=group(frame,"collimator cradle",[0,-.141,-.498]);
  box(collar,p.dark,[0,0,0],[.167,.054,.031],.009);
  box(collar,p.blueSteel,[0,0,.016],[.109,.043,.01],.005);
  for(const side of [-1,1]){
    rod(collar,p.blueSteel,[side*.073,0,.002],[side*.073,0,.03],.013,.013,20);
    rod(collar,p.steel,[side*.073,0,.03],[side*.073,0,.032],.01,.009,16);
    box(collar,p.black,[side*.073,0,.033],[.013,.002,.002]).rotation.z=side*.74;
    rod(collar,p.steel,[side*.042,.014,.02],[side*.042,.014,.023],.003,.003,8);
  }
  legend(collar,"瞄  准", [0,.002,.022],.067,.018);
  const sight=named(p.glass.clone(),"combiner");
  sight.color.set("#8aaa9c");sight.opacity=.16;
  const lens=rect(frame,sight,[0,-.019,-.522],.211,.154);
  lens.rotation.x=-.252;lens.userData.optics=[.161,.121,-.035,.093,.068];
  for(const side of [-1,1]){
    rod(frame,p.dark,[side*.103,-.176,-.471],[side*.107,.054,-.541],.0075,.0045);
    rod(frame,p.blueSteel,[side*.107,.009,-.528],[side*.089,-.157,-.68],.0049);
    rod(frame,p.steel,[side*.097,-.089,-.511],[side*.121,-.089,-.511],.013,.013);
  }
  rod(frame,p.dark,[0,-.135,-.556],[0,-.104,-.556],.057,.054,40);
  ring(frame,p.brass,[0,-.104,-.556],.052,.004,40).rotation.x=Math.PI/2;
  disc(frame,p.glass,[0,-.102,-.556],.049,40).rotation.x=-Math.PI/2;
}

// The inside view masks the outer skin to avoid a duplicate windscreen.
// Form the fixed tub and the two returns at the base of the real canopy.
function pressureTub(root:T.Group,p:ShenyangFinish){
  const tub=group(root,"cockpit tub");
  box(tub,p.cavity,[0,-.692,-1.04],[1.061,.761,.084],.021);
  box(tub,p.dark,[0,-.306,-.921],[.947,.176,.324],.046);
  box(tub,p.black,[0,-.228,-.874],[.884,.052,.294],.023);
  for(const s of [-1,1]){
    const rim:V[]=crown.map(([z,w,y])=>[s*w*1.085,y-pilot[1]-.048,z-pilot[2]]);
    const outer=rim.map(([,y,z])=>[s*.51,Math.max(-.39,y-.045),z] as V);
    const bottom=rim.map(([,,z])=>[s*.51,-1.059,z] as V);
    for(let i=1;i<rim.length;i++){
      const ledge=[rim[i-1],rim[i],outer[i],outer[i-1]];
      const wall=[outer[i-1],bottom[i-1],bottom[i],outer[i]];
      if(s<0){ledge.reverse();wall.reverse();}
      quad(tub,p.dark,ledge as [V,V,V,V]);
      quad(tub,p.cavity,wall as [V,V,V,V]);
    }
    line(tub,p.cockpit,rim,.013,11,1);
    box(tub,p.dark,[s*.436,-.536,-.756],[.152,.434,.248],.018);
    box(tub,p.black,[s*.439,-.336,-.744],[.139,.06,.252],.016);
    const vent=group(tub,"defroster outlet",[s*.419,-.385,-.617]);
    vent.rotation.y=-s*.319;
    rod(vent,p.black,[0,0,-.026],[0,0,.012],.036,.039,24);
    ring(vent,p.blueSteel,[0,0,.015],.032,.004,28);
    for(let k=-2;k<=2;k++)box(vent,p.steel,[0,.009*k,.016],[.052,.002,.005]);
    const conduit:V[]=[[s*.435,-.716,-.827],[s*.471,-.513,-.599],[s*.451,-.414,-.532],
      [s*.455,-.403,-.303],[s*.445,-.397,-.119],[s*.463,-.415,.342]];
    line(tub,p.black,conduit,.018,9,3);
    for(let i=0;i<3;i++){
      const z=-.369+i*.182;
      box(tub,p.blueSteel,[s*.464,-.408,z],[.058,.055,.021],.006);
      rod(tub,p.bright,[s*.44,-.386,z],[s*.44,-.376,z],.004,.003,9);
    }
    line(tub,p.steel,[[s*.195,-.72,-.909],[s*.201,-.787,-.914],[s*.209,-.869,-.946]],.018,9,4);
    for(let i=0;i<9;i++)box(tub,p.dark,[s*(.105+i*.032),-.196,-.905],[.019,.017,.111],.005);
    box(tub,p.cockpit,[s*.305,-.879,-.949],[.16,.191,.136],.015);
  }
}

export class ShenyangCockpit{
  readonly root=new T.Group();
  constructor(p=new ShenyangFinish()){
    this.root.name="J-8I.pit";
    pressureTub(this.root,p);
    finbackCanopy(this.root,p,true);
    optical(this.root,p);
    const main=group(this.root,"forward panel",[0,-.413,-.653]);
    main.rotation.x=-.139;
    box(main,p.cockpit,[0,-.039,-.031],[.784,.534,.092],.034);
    box(main,p.black,[0,.222,-.018],[.721,.053,.212],.021);
    for(let i=0;i<13;i++)box(main,p.dark,[(i-6)*.043,.251,-.039],[.026,.004,.096],.002);
    for(const s of [-1,1])for(let k=0;k<3;k++)rod(main,p.steel,[s*.372,.157-k*.206,.014],[s*.372,.157-k*.206,.027],.0045,.004,9);
    // Panel joints, rubber bezels and the hood of the centre CRT.
    for(const s of [-1,1]){
      const x=s*.228;
      for(let k=0;k<8;k++){
        const yy=.164-.053*k;
        rod(main,p.blueSteel,[x,yy,.015],[x,yy,.019],.004,.0033,8);
        box(main,p.black,[x,yy,.0194],[.005,.0012,.001]).rotation.z=s*k;
      }
      box(main,p.dark,[s*.36,-.009,.018],[.004,.333,.006],.001);
      for(const y of [-.135,.015,.135]){
        const v=group(main,"panel isolator",[s*.367,y,.021]);
        rod(v,p.dark,[0,0,0],[0,0,.008],.011,.01,12);
        rod(v,p.bright,[0,0,.008],[0,0,.009],.006,.005,10);
        box(v,p.black,[0,0,.01],[.009,.0015,.001]).rotation.z=y*19.;
      }
      box(main,p.black,[s*.065,.19,.026],[.063,.023,.015],.003);
      const cap=group(main,"sight dimmer",[s*.062,.191,.036]);
      rod(cap,p.blueSteel,[0,0,0],[0,0,.012],.011,.009,14);
      box(cap,p.plain,[0,.004,.013],[.0015,.008,.001]);
      legend(main,s<0?"亮度":"光圈",[s*.093,.19,.035],.031,.012);
    }
    for(const x of [-.295,-.16,.167,.285]){
      box(main,p.black,[x,.185,.025],[.061,.018,.01],.002);
      legend(main,x<-.2?"空速":x<0?"姿态":x<.2?"左发":"右发",[x,.185,.031],.051,.014);
    }
    scope(main,p,"primary",0,.086,.079);
    scope(main,p,"rpm_pair",-.158,.092,.054);
    scope(main,p,"powerplant",-.157,-.049,.053);
    dial(main,p,"ias","空速",-.293,.107,.049,0,18);
    dial(main,p,"alt","高度",-.293,-.027,.052,0,240);
    dial(main,p,"mach","马赫",-.292,-.159,.043,0,25,5);
    dial(main,p,"vsi","升降",-.157,-.18,.043,-12,12);
    dial(main,p,"g","过载",-.058,-.056,.038,-4,10,7);
    dial(main,p,"aoa","迎角",.055,-.056,.038,-10,40,5);
    dial(main,p,"fuel","油量",-.05,-.158,.04,0,60);
    dial(main,p,"volts","电压",.055,-.158,.039,0,36);
    for(let i=0;i<2;i++){
      const x=.172+.121*i,prefix=i?"右":"左";
      dial(main,p,"rpm"+i,prefix+"转速",x,.134,.045,0,120);
      dial(main,p,"egt"+i,prefix+"排温",x,.02,.045,0,12);
      dial(main,p,"hyd"+i,prefix+"液压",x,-.096,.045,0,240);
      dial(main,p,"oil"+i,prefix+"油压",x,-.208,.039,0,80,4);
    }
    legend(main,"起落架",[-.247,-.224,.021],.073,.02);
    const lights=named(color("#286c32"),"green lights");
    for(const [x,y] of [[0,.009],[.015,-.007],[-.015,-.007]])disc(main,lights,[-.235+x,-.249+y,.019],.006,16);
    const gear=group(main,"undercarriage lever",[-.263,-.251,.03]);
    rod(gear,p.blueSteel,[0,0,0],[0,-.03,.068],.005,.007);
    rod(gear,p.plain,[-.021,-.033,.068],[.021,-.033,.068],.016,.016,20);
    for(const [i,id] of ["pitch trim","roll trim","yaw trim"].entries()){
      const x=-.151+i*.092;
      legend(main,["俯仰","横滚","航向"][i],[x,-.225,.024],.069,.016);
      box(main,p.black,[x,-.271,.021],[.043,.083,.008],.003);
      for(let j=-3;j<4;j++)box(main,p.plain,[x+.015,-.268+j*.011,.026],[.008,.001,.001]);
      box(group(main,id,[x,-.268,.029]),p.caution,[0,0,0],[.026,.003,.003]);
    }
    this.console(p);
    batch(this.root);
  }
  private console(p:ShenyangFinish){
    const column=group(this.root,"stick pivot",[0,-.927,-.311]);
    rod(column,p.black,[0,0,0],[0,.283,.018],.041,.024,16);
    for(let i=0;i<6;i++)ring(column,p.dark,[0,.05+i*.021,0],.054-i*.003,.011,28).rotation.x=Math.PI/2;
    rod(column,p.dark,[0,.27,.018],[0,.405,0],.029,.038,22);
    box(column,p.black,[0,.431,-.013],[.104,.076,.091],.028);
    const hat=group(column,"trim hat",[-.021,.451,.026]);
    rod(hat,p.steel,[0,0,0],[0,.015,.019],.009,.014,13);
    bulb(column,p.warning,[.026,.441,.034],[.012,.012,.006],14);
    for(let i=0;i<2;i++){
      const lever=group(this.root,"throttle lever",[-.385+.064*i,-.771,-.12]);
      lever.userData.engine=i;
      rod(lever,p.bright,[0,0,0],[0,.167,0],.011,.015,14);
      box(lever,p.black,[0,.171,0],[.057,.066,.079],.016);
      for(let j=0;j<4;j++)box(lever,p.steel,[0,.155+j*.01,.041],[.047,.002,.006]);
      bulb(lever,i?p.caution:p.warning,[0,.188,-.031],[.009,.009,.009],12);
    }
    const flap=group(this.root,"flap selector",[-.324,-.665,-.431]);
    rod(flap,p.steel,[0,0,0],[0,.051,.009],.006);
    box(flap,p.plain,[0,.061,.01],[.042,.023,.016],.006);
    box(this.root,p.black,[0,-1.041,-.104],[.977,.042,1.804],.021);
    for(const side of [-1,1]){
      box(this.root,p.dark,[.164*side,-1.006,-.52],[.189,.023,.806],.009);
      for(let i=0;i<10;i++)box(this.root,p.blueSteel,[.164*side,-.993,-.73+i*.049],[.158,.006,.009],.002);
      rod(this.root,p.steel,[side*.249,-.99,-.678],[side*.249,-.709,-.671],.012);
    }
    // Low shoulder shelf, tapered anti-glare pad and two head box rails.
    box(this.root,p.cockpit,[0,-.552,.478],[.696,.817,.078],.025);
    box(this.root,p.dark,[0,-.118,.403],[.288,.365,.123],.032);
    box(this.root,p.black,[0,-.044,.327],[.265,.217,.064],.026);
    for(const s of [-1,1]){
      rod(this.root,p.steel,[s*.116,-.36,.349],[s*.116,.038,.367],.012,.013,14);
      box(this.root,p.blueSteel,[s*.133,-.122,.333],[.029,.172,.036],.008);
      for(const y of [-.167,-.073])rod(this.root,p.steel,[s*.133,y,.315],[s*.133,y,.31],.005,.005,12);
    }
    for(const s of [-1,1]){
      const ped=group(this.root,"rudder pedal",[s*.152,-.988,-.753]);
      rod(ped,p.steel,[0,0,0],[0,.147,.015],.018);
      box(ped,p.black,[0,.144,0],[.132,.166,.03],.011);
      for(let j=0;j<9;j++)box(ped,p.steel,[0,.078+j*.016,.016],[.114,.003,.006]);
      const shelf=group(this.root,"side console",[s*.37,-.693,.061]);
      box(shelf,p.cockpit,[0,-.21,0],[.245,.422,1.308],.019);
      box(shelf,p.dark,[s*.109,.126,0],[.047,.338,1.285],.015);
      box(shelf,p.cockpit,[s*.105,.299,0],[.054,.024,1.264],.007);
      for(let j=0;j<6;j++){
        const panel=group(shelf,"switch rail",[0,0,-.532+j*.205]);
        box(panel,p.dark,[0,0,0],[.181,.018,.191],.006);
        const tag=s<0?["左起动","右起动","油门","驻车","襟翼","导航灯"][j]:
          ["电源","仪表灯","雷达","着陆灯","滑行灯","通风"][j];
        legend(panel,tag,[0,.011,-.07],.112,.021,true);
        const action=s<0?["engine0","engine1","","parking","","navigationLights"][j]:
          ["battery","backlight","radar","landingLights","taxiLights","vent"][j];
        if(!action)continue;
        const toggle=group(panel,"switch "+action,[-.043,.016,-.001]);
        rod(toggle,p.bright,[0,0,0],[0,.039,-.007],.005,.004,11);
        bulb(toggle,j<2?p.caution:p.plain,[0,.037,-.007],[.006,.008,.008],10);
        for(let k=0;k<3;k++){
          const z=(1-k)*.042;
          rod(panel,p.black,[.047,.01,z],[.047,.027,z],.015,.012);
          box(panel,p.plain,[.047,.027,z],[.002,.002,.015]);
        }
      }
    }
  }
}
