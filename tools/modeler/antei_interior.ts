// SPDX-License-Identifier: GPL-3.0-or-later
// Two separate crew decks and a freight cabin. Station coordinates follow
// the shared structural, supply and crew cards, in metres from the datum.
import * as T from "three";
import installations from "../../data/installations.json";
import fit from "../../data/shells/An-22.json";
import fleet from "../../data/fleet.json";
import {box,bulb,canvas,disc,foil,group,hoop,lerp,line,quad,ring,rod,sectionPoint,
  station,texture,type Rib,type Station,type V} from "./geometry";
import type {AnteiFinish} from "./antei_finish";

const spec=fleet["An-22"];

const plates=new Map<number,T.MeshStandardMaterial>();
function dialPlate(kind:number,full:number){
  const found=plates.get(kind);if(found)return found;
  const units=new Map([[1,"°C"],[6,"об/мин"],[7,"кг/ч"],[8,"км/ч"],[9,"м"]]);
  const divisor=kind===9?1000:kind===6||kind===7?100:1;
  const c=canvas(256,256);
  c.translate(128,128);c.fillStyle="#192025";c.fillRect(-128,-128,256,256);
  c.fillStyle="#d6dfda";c.textAlign="center";c.font="bold 22px Arial";
  if(kind===6||kind===1){
    c.beginPath();c.arc(0,0,119,-.373,.28);c.strokeStyle="#e9b647";c.lineWidth=6;c.stroke();
    c.beginPath();c.arc(0,0,119,.28,.789);c.strokeStyle="#bc4e48";c.stroke();
  }
  for(let j=0;j<=50;j++){
    c.save();c.rotate(-Math.PI*.75+Math.PI*1.5*j/50);
    c.fillRect(j%5?-1.5:-3,-115,j%5?3:6,j%5?9:19);
    if(j%10===0){
      c.translate(0,-78);c.rotate(Math.PI*.75-Math.PI*1.5*j/50);
      c.fillText(String(kind<0?j/5:Math.round(j*full/(50*divisor))),0,8,52);
    }
    c.restore();
  }
  c.fillStyle="#c8cac9";c.font="bold 16px Arial";c.fillText(units.get(kind)??"СЕТЬ",0,47);
  if(divisor>1)c.fillText("× "+divisor,0,66);
  c.fillStyle="#d3b048";c.fillRect(-16,79,32,4);
  const material=new T.MeshStandardMaterial({map:texture(c),roughness:.473,metalness:.068});
  plates.set(kind,material);
  return material;
}

function instrument(owner:T.Group,p:AnteiFinish,pos:V,r:number,kind=-1,full=1,engine=0){
  disc(owner,dialPlate(kind,full),pos,r,30);
  ring(owner,p.wall,pos,r*1.046,r*.097,23);
  if(kind<0){
    box(owner,p.cream,[pos[0],pos[1]+.24*r,pos[2]+.002],[.052*r,.823*r,.002]).rotation.z=.604;
    return;
  }
  const needle=group(owner,"engine gauge",pos);
  needle.userData.engine=engine;
  needle.userData.motion={kind,full};
  box(needle,p.offwhite,[0,.381*r,.002],[.067*r,.925*r,.002]);
  disc(needle,p.brass,[0,0,.004],.118*r,12);
}

// The upper and lower sleeves share their elbow. The hand is driven by
// the same column and yoke as the two station controls, not a pilot clip.
function grip(parent:T.Group,p:AnteiFinish,s:number,station:number){
  const lengths=[.327,.363];
  const shoulder:V=[s*.157,-.162,.062],elbow:V=[s*.245,-.423,-.115];
  const rest:V=[s*.157,-.377,-.412];
  for(const segment of [0,1,2]){
    const groupNode=group(parent,"yoke grip",segment===0?shoulder:segment===1?elbow:rest);
    groupNode.userData.motion={segment,shoulder,lengths,station,grip:[s*.157,.006,0.]};
    groupNode.userData.side=s;
    if(segment===2){
      bulb(groupNode,p.face,[0,0,0],[.042,.047,.047],12);
      for(let k=0;k<4;k++)bulb(groupNode,p.face,[0,.029-k*.019,-.031],[.031,.011,.018],8);
      bulb(groupNode,p.face,[-s*.024,.006,.011],[.019,.026,.028],9);
      continue;
    }
    const end=lengths[segment],r=segment?.054:.067;
    groupNode.quaternion.setFromUnitVectors(new T.Vector3(0,1,0),new T.Vector3(...(segment?rest:elbow)).sub(groupNode.position).normalize());
    rod(groupNode,p.jacket,[0,0,0],[0,end-.024,0],r,r-.012,15);
    bulb(groupNode,p.jacket,[0,0,0],[r,r,r],10);
    if(segment){
      rod(groupNode,p.trim,[0,end-.06,0],[0,end-.029,0],.046,.045,16);
      rod(groupNode,p.face,[0,end-.028,0],[0,end,0],.039,.035,12);
    }else{
      for(let i=0;i<3;i++)rod(groupNode,p.brass,[0,.058+i*.014,0],[0,.064+i*.014,0],.068,.067,16);
    }
  }
}

function operator(root:T.Group,p:AnteiFinish,index:number,eye:V){
  const chair=group(root,"crew station",eye);
  chair.userData.slot=index;
  const left=index===4,right=index===5,nav=index===2;
  if(left||right)chair.rotation.y=left?1.03:-1.03;
  const legs=nav?.82:left||right?.786:index===3?.927:.956;
  box(chair,p.wall,[0,-.583,.028],[.465,.103,.463],.018);
  box(chair,p.upholstery,[0,-.518,.024],[.477,.092,.457],.036);
  box(chair,p.upholstery,[0,-.211,.244],[.457,.656,.093],.032).rotation.x=.086;
  box(chair,p.dark,[0,.049,.219],[.32,.193,.126],.048);
  for(const s of [-1,1]){
    rod(chair,p.steel,[s*.202,-legs,.084],[s*.202,-.54,.087],.032,.034);
    box(chair,p.trim,[s*.244,-.377,.161],[.039,.043,.144],.014);
    line(chair,p.steel,[[s*.207,.075,.275],[s*.207,-.521,.253],[s*.207,-.62,-.181]],.013,8,2);
  }
  const person=group(chair,"crew member");
  person.userData.slot=index;
  bulb(person,p.jacket,[0,-.285,.077],[.193,.24,.133],14);
  rod(person,p.face,[0,-.139,.046],[0,-.071,.037],.068,.062);
  bulb(person,p.face,[0,-.023,.012],[.087,.119,.107],17);
  bulb(person,p.face,[0,-.034,-.086],[.016,.026,.028],9);
  bulb(person,p.trim,[0,.035,.042],[.096,.083,.103],16);
  line(person,p.wall,[[-.091,.005,0],[-.065,.109,.021],[0,.122,.021],[.065,.109,.021],[.091,.005,0]],.01,7,2);
  line(person,p.dark,[[-.117,.011,-.022],[-.119,-.058,-.062],[-.037,-.067,-.113]],.006,7,2);
  for(const s of [-1,1]){
    bulb(person,p.dark,[s*.035,.001,-.086],[.011,.007,.007],7);
    bulb(person,p.panel,[s*.091,-.001,.009],[.032,.059,.047],10);
    if(index<2)grip(person,p,s,index);
    else{
      const hand:V=[s*.166,-.394,-.332];
      rod(person,p.jacket,[s*.157,-.162,.062],[s*.214,-.371,-.048],.063,.058,12);
      rod(person,p.jacket,[s*.214,-.371,-.048],hand,.059,.042,12);
      bulb(person,p.face,hand,[.047,.041,.056],9);
    }
    rod(person,p.jacket,[s*.1,-.437,.048],[s*.141,-.461,-.329],.079,.068,12);
    rod(person,p.jacket,[s*.141,-.461,-.329],[s*.141,-legs,-.393],.062,.053,11);
    bulb(person,p.dark,[s*.14,-legs-.034,-.428],[.061,.052,.106],10);
    line(person,p.cream,[[s*.126,-.118,.142],[s*.154,-.155,-.031],[s*.107,-.334,-.058],
      [s*.058,-.466,-.061]],.014,6,2);
  }
  const ox=group(root,"oxygen station",[eye[0],eye[1]+(nav?.416:.299),eye[2]+.236]);
  ox.userData.slot=1;
  box(ox,p.cream,[0,0,0],[.144,.037,.146],.012);
}

function flightDeck(nose:T.Group,p:AnteiFinish){
  const upper=group(nose,"pressurised flight deck");
  const [x,y,z]=fit.eye;
  box(upper,p.panel,[0,.62,z+1.727],[3.669,.049,5.237]);
  box(upper,p.panel,[0,.62,z-.997],[2.926,.049,.427]);
  box(upper,p.teal,[0,1.027,z+4.218],[4.172,1.697,.099]);
  const fascia=group(upper,"main instrument panel",[0,y-.529,z-.703]);
  box(fascia,p.panel,[0,0,-.108],[2.553,.531,.214],.041);
  box(fascia,p.teal,[0,-.415,-.113],[2.563,.333,.096],.013);
  box(fascia,p.dark,[0,.255,-.109],[2.471,.061,.191],.029);
  for(const [j,e] of [2,0,1,3].entries()){
    const gx=(j-1.5)*.162;
    instrument(fascia,p,[gx,.153,.004],.067,6,1000,e);
    instrument(fascia,p,[gx,0,.004],.067,1,1000,e);
    instrument(fascia,p,[gx,-.153,.004],.067,7,4000,e);
  }
  for(const s of [-1,1]){
    for(let k=-2;k<=2;k++){
      const gx=s*(.769+k*.163);
      for(const r of [-1,0,1]){
        const kind=k===-1&&r===1?8:k===0&&r===1?9:k===-2&&r===0?6:-1;
        if(kind<0 && (k===2 || (k===-2&&r===-1))){
          for(const d of [-1,1])for(const row of [-1,1]){
            const at:V=[gx+d*.026,.157*r+row*.031,.005];
            box(fascia,d<0?p.wall:p.trim,at,[.036,.042,.021],.003);
            box(fascia,row>0?p.cream:p.rim,[at[0],at[1]+.006,.022],[.019,.01,.016]);
          }
        }else instrument(fascia,p,[gx,.157*r,.004],k===0?.071:k===1?.061:.063,kind,kind===9?12000:1000,s<0?0:1);
      }
    }
    // Two linked columns and wheels. Rotation follows the recorded
    // physical actuator outputs, including loss of hydraulic authority.
    const column=group(upper,"linked column",[s*Math.abs(x),.671,z-.362]);
    column.userData.slot=s<0?0:1;
    rod(column,p.teal,[0,0,0],[0,.668,-.064],.049,.032,17);
    ring(column,p.trim,[0,.669,-.06],.064,.017,20);
    const wheel=group(column,"linked yoke",[0,.667,-.05]);
    wheel.userData.slot=s<0?0:1;
    line(wheel,p.dark,[[-.147,.052,0],[-.162,-.027,0],[-.142,-.095,.02],
      [0,-.049,.008],[.142,-.095,.02],[.162,-.027,0],[.147,.052,0]],.019,9,3);
    rod(wheel,p.wall,[0,0,0],[0,-.047,.017],.026,.031,11);
    for(const d of [-1,1]){
      box(wheel,p.brass,[.148*d,.054,0],[.025,.012,.026],.005);
      box(upper,p.wall,[s*Math.abs(x)+d*.112,.733,z-.682],[.159,.189,.028],.014).rotation.x=-.57;
    }
  }
  const console=group(upper,"engine controls",[0,.959,z-.221]);
  box(console,p.panel,[0,0,0],[.506,.463,.908],.019);
  box(console,p.trim,[0,.235,-.21],[.346,.062,.431],.023);
  for(const [k,e] of [2,0,1,3].entries()){
    const lx=(k-1.5)*.065;
    box(console,p.cavity,[lx,.269,-.204],[.019,.011,.272]);
    const handle=group(console,"turboprop lever",[lx,.238,-.207]);
    handle.userData.engine=e;
    rod(handle,p.steel,[0,0,0],[0,.192,0],.009,.008,9);
    rod(handle,p.cream,[-.026,.192,0],[.026,.192,0],.025,.026,11);
  }
  for(let j=-3;j<=3;j++)for(let k=0;k<4;k++){
    const point:V=[j*.055,.236,.065+k*.051];
    rod(console,k%2?p.brass:p.gear,point,[point[0],.259,point[2]],.012,.011,7);
  }
  const overhead=group(upper,"overhead panel",[0,2.021,z-.165]);
  box(overhead,p.panel,[0,0,0],[.573,.053,.718],.014).rotation.x=-.251;
  for(let ax=-3;ax<=3;ax++)for(let row=0;row<4;row++){
    const az=-.23+row*.116,ay=az*.257;
    rod(overhead,row>1?p.light:p.brass,[ax*.072,ay-.021,az],[ax*.072,ay-.059,az],.012,.014,8);
  }
  const nav=group(nose,"lower navigation deck");
  box(nav,p.teal,[0,-1.227,-20.166],[1.558,.044,2.251]);
  box(nav,p.trim,[0,-.631,-19.112],[2.252,1.497,.068]);
  for(const s of [-1,1]){
    const side=group(nav,"navigator equipment",[s*.75,-.227,-21.246]);
    side.rotation.y=-s*.928;
    box(side,p.panel,[0,0,-.079],[.54,.698,.147],.018);
    for(const i of [-1,0,1])for(const j of [-1,0,1])
      instrument(side,p,[.162*i,.153*j,0],.059,i===0&&j===1?9:-1,12000);
    box(side,p.teal,[0,-.357,.089],[.597,.039,.348],.012);
    const rack=group(upper,"electrical panel",[s*1.917,1.324,-16.841]);
    rack.rotation.y=-s*1.383;
    box(rack,p.wall,[0,0,-.078],[.981,.641,.149],.026);
    for(let j=-2;j<=2;j++){
      instrument(rack,p,[j*.153,.13,0],.064);
      for(let k=0;k<4;k++)box(rack,k===0?p.cream:p.trim,[.152*j,-.016-.054*k,.001],[.084,.027,.021],.003);
    }
  }
  for(const [j,point] of [fit.eye,...fit.crewEyes].entries())operator(j===2?nav:upper,p,j,point as V);
}

function cargoBay(parts:T.Group[],p:AnteiFinish){
  // The crane and rollers stop at the raised forward service platform,
  // leaving the nose-wheel pocket clear beneath the crew compartment.
  // The aft pressure door is represented shut.
  const front=-11.667,back=9.919,width=4.4;
  for(const [id,a,b] of [[0,front,back]]){
    const room=group(parts[id],"cargo deck");
    const length=b-a,center=.5*(a+b);
    box(room,p.zinc,[0,-2.129,center],[width-.563,.076,length]);
    box(room,p.cream,[0,2.222,center],[3.147,.053,length]);
    for(let j=0;j<12;j++){
      const z=a+length*(j+.5)/12;
      box(room,p.wall,[0,2.167,z],[.649,.049,.509],.023);
      box(room,p.offwhite,[0,2.132,z],[.614,.035,.479],.018);
    }
    for(const s of [-1,1]){
      box(room,p.gear,[s*1.227,2.148,center],[.159,.126,length]);
      box(room,p.wall,[s*1.227,2.07,center],[.083,.032,length]);
      const corners=[[1.83,-2.083],[2.192,-1.646],[2.201,1.717],[1.545,2.201]];
      const n=39;
      for(let j=0;j<n;j++){
        const z0=lerp(a,b,j/n),z1=lerp(a,b,(j+1)/n);
        for(let u=1;u<corners.length;u++){
          const [a0,b0]=corners[u-1],[a1,b1]=corners[u];
          const pt=(x:number,h:number,z:number):V=>[s*x,h,z];
          quad(room,u===1?p.bare:p.cream,[pt(a0,b0,z0),pt(a0,b0,z1),pt(a1,b1,z1),pt(a1,b1,z0)]);
        }
        box(room,p.gear,[s*2.186,.029,z0],[.031,3.338,.044]);
        rod(room,p.bare,[s*1.558,2.17,z0],[s*2.186,1.712,z0],.024,.023,8);
        if(j%3===1){
          box(room,p.zinc,[s*2.111,.547,z0],[.13,1.777,1.471],.013);
          for(let r=-2;r<=2;r++)box(room,p.light,[s*2.033,.546+.297*r,z0],[.026,.013,1.469]);
        }
      }
      for(const y of [-1.67,-.781,1.604])box(room,p.teal,[s*2.135,y,center],[.108,.097,length]);
      for(const t of [-1,1])rod(room,p.wall,[s*1.943,1.819+.083*t,a],[s*1.943,1.819+.083*t,b],.024,.024,10);
      for(let j=0;j<10;j++){
        const z=lerp(a,b,(j+.5)/10);
        box(room,p.wall,[s*2.157,-1.244,z],[.051,.829,1.913],.027);
        box(room,p.seat,[s*2.097,-1.17,z],[.117,.656,1.806],.037);
        for(let k=-2;k<=2;k++){
          const zz=z+k*.347;
          box(room,p.bare,[s*2.033,-1.14,zz],[.022,.577,.039]);
          ring(room,p.rim,[s*2.023,-.846,zz],.033,.007,12).rotation.y=Math.PI*.5;
        }
        for(const t of [-1,1]){
          const zz=z+t*.771;
          rod(room,p.teal,[s*1.967,-1.973,zz],[s*2.047,-1.347,zz],.048,.036,10);
          rod(room,p.rim,[s*1.907,-1.956,zz],[s*2.083,-1.956,zz],.064,.063,11);
        }
      }
      for(const x of [.433,1.263,1.712]){
        box(room,p.bare,[s*x,-2.081,center],[.092,.022,length]);
        for(let z=a+.312;z<b-.064;z+=.556){
          box(room,p.wall,[s*x,-2.064,z],[.064,.022,.085]);
          rod(room,p.silver,[s*x-.033,-2.044,z],[s*x+.033,-2.044,z],.017,.017,7);
        }
      }
    }
    for(const z of [a+.066,b-.066]){
      box(room,p.wall,[0,0,z],[3.41,4.096,.079]);
      for(const s of [-1,1])box(room,p.zinc,[s*1.918,.031,z],[.465,3.388,.103]);
      for(let k=-3;k<=3;k++)box(room,p.gear,[.493*k,0,z],[.047,3.971,.158]);
    }
    box(room,p.trim,[0,.116,a+.177],[1.135,2.343,.111],.062);
    box(room,p.zinc,[0,.119,a+.244],[.943,2.176,.036],.037);
    box(room,p.brass,[.314,.139,a+.286],[.143,.053,.041],.011);
    for(const s of [-1,1]){
      box(room,p.panel,[s*1.225,.45,a+.169],[.526,.824,.063],.024);
      for(let j=0;j<5;j++)for(let k=0;k<4;k++)
        box(room,k===0?p.brass:p.bare,[s*(1.069+.081*k),.182+j*.123,a+.206],[.041,.086,.027],.004);
    }
  }
  for(const s of [-1,1])for(const z of [-6.8,4.2]){
    const trolley=group(parts[0],"overhead hoist",[s*1.227,2.008,z]);
    box(trolley,p.zinc,[0,-.093,0],[.332,.203,.621],.031);
    rod(trolley,p.dark,[-.115,-.217,0],[.115,-.217,0],.071,.071,14);
    for(const d of [-1,1])rod(trolley,p.trim,[d*.036,-.217,0],[d*.036,-.437,0],.009,.009,8);
    ring(trolley,p.brass,[0,-.49,0],.053,.014,17);
  }
  const gate=group(parts[0],"ramp bearings");
  rod(gate,p.steel,[-1.614,-2.134,9.886],[1.614,-2.134,9.886],.074,.074,22);
  for(const s of [-1,1]){
    rod(gate,p.zinc,[s*1.639,-2.103,9.483],[s*1.639,-2.012,9.927],.121,.121,18);
  }
}

function hullFrames(parts:T.Group[],rows:Station[],p:AnteiFinish){
  const [a,b]=fit.seams;
  for(const [id,lo,hi] of [[1,-18.023,a],[0,a,b],[2,b,32.712]]){
    const frame=group(parts[id],"internal frames");frame.userData.internals=true;
    for(let z=lo+.139;z<hi;z+=.556){
      const r=station(rows,z);
      const aperture=z> -16.36&&z< -11.73?2.692:Math.PI;
      hoop(frame,p.zinc,[z,r[1]-.147,r[2]+.166,r[3]-.166,0,r[5]],.032,-aperture,aperture,34);
    }
    for(let i=-4;i<=4;i++){
      const stations:V[]=[];
      for(let k=0;k<=18;k++){
        const z=lerp(lo,hi,k/18),r=station(rows,z);
        stations.push(sectionPoint([z,r[1]-.18,r[2]+.185,r[3]-.185,0,r[5]],.593*i));
      }
      line(frame,p.wall,stations,.021,6,1);
    }
  }
  const plan=spec.plan,ribs=plan.ribs;
  for(const [j,s] of [-1,1].entries()){
    for(const [part,start,end] of [[3+j,0,plan.division],[5+j,plan.division,ribs.length-1]]){
      const frame=group(parts[part],"wing box");frame.userData.internals=true;
      const at=(r:number[],u:number):V=>[s*r[0],r[3],lerp(r[1],r[2],u)];
      for(let i=start;i<end;i++){
        const a=ribs[i],b=[...ribs[i+1]],n=Math.ceil((b[0]-a[0])/.67);
        if(i+1===ribs.length-1)b[0]-=.094;
        for(const t of (start?[.178,.613]:[.178,.423,.613]))
          rod(frame,p.bare,at(a,t),at(b,t),Math.min(.097,a[4]*.169),Math.min(.073,b[4]*.154),12);
        for(let k=0;k<n;k++){
          const station=a.map((v,u)=>lerp(v,b[u],k/n));
          rod(frame,p.wall,at(station,.159),at(station,.636),.029,.023,9);
        }
      }
    }
    const fin=group(parts[11+j],"fin spars");fin.userData.internals=true;
    for(const [h,z,e,x] of fit.fin.slice(1,-1))rod(fin,p.zinc,[s*x,h,lerp(z,e,.204)],[s*x,h,lerp(z,e,.552)],.036,.029);
  }
}

function wingFuel(g:T.Group,p:AnteiFinish,anchor:V){
  const {ribs,wet_box:wet}=spec.plan;
  const section=(x:number):Rib=>{
    let k=1;while(k<ribs.length-1&&ribs[k][0]<x)k++;
    const a=ribs[k-1],b=ribs[k],t=(x-a[0])/(b[0]-a[0]);
    const rib=a.map((v,j)=>lerp(v,b[j],t)) as Rib;
    rib[4]*=wet.depth_fraction;
    return rib;
  };
  const side=Math.sign(anchor[0]);
  const span=[wet.inner_m,...ribs.map(r=>r[0]).filter(x=>x>wet.inner_m&&x<wet.outer_m),wet.outer_m];
  const boundary={front:wet.front,rear:wet.back,pivot:anchor,uvScale:spec.span_m*.5};
  foil(g,p.zinc,span.map(section),side,boundary);
  for(let j=1;j<5;j++){
    const x=lerp(wet.inner_m,wet.outer_m,j/5);
    const plates=[section(x-.017),section(x+.017)];
    for(const row of plates)row[4]+=.028;
    foil(g,p.bare,plates,side,boundary);
  }
}

export function interior(parts:T.Group[],rows:Station[],p:AnteiFinish){
  flightDeck(parts[1],p);
  cargoBay(parts,p);hullFrames(parts,rows,p);
  for(const [name,carrier,center,half] of installations["An-22"]){
    const id=carrier as number,label=name as string;
    const g=group(parts[id],label,center as V);
    g.userData.internals=true;
    const [x,y,z]=half as V;
    if(label==="tank1"||label==="tank2"){
      // The pickup has a local installation box. The integral wing
      // volume itself follows the wet spar limits, taper and anhedral.
      wingFuel(g,p,center as V);
    }else if(label.startsWith("generator")){
      rod(g,p.steel,[0,0,-z],[0,0,z],x,y,17);
      for(const t of [-.72,0,.72])ring(g,p.brass,[0,0,z*t],x,.011,17);
    }else{
      box(g,label.startsWith("tank")?p.zinc:p.wall,[0,0,0],[2*x,2*y,2*z],.034);
      for(const s of [-1,1])box(g,p.bare,[s*.69*x,0,0],[.027,2*y+.018,2*z+.016]);
    }
  }
}
