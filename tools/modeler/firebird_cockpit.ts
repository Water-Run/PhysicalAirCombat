// SPDX-License-Identifier: GPL-3.0-or-later
// Single-seat J-10A. All cockpit devices are relative to the design eye.
// Native screen and switch tags connect to the existing physical state.
import * as T from "three";
import {batch,box,bulb,canvas,color,disc,group,hoop,lerp,line,loft,mesh,rect,ring,rod,smooth,
  sectionPoint,station,surface,texture,type V,type Station} from "./geometry";
import {smoothLoft} from "./sections";
import {Sight} from "./sight";
import {DragonFinish,legend,named} from "./firebird_finish";
import type {Animate} from "./mechanics";
import shell from "../../data/shells/J-10A.json";

const hood=smoothLoft(shell.hood as Station[],5);
const bow=5*shell.hoodBow;
const arc:[number,number]=[-Math.PI*.5,Math.PI*.5];

export function dragonCanopy(parent:T.Group,p:DragonFinish,eye:V,inside:boolean,hull?:Station[]):Animate{
  const base=group(parent,"pressure rail",[-eye[0],-eye[1],-eye[2]]);
  const wind=group(base,"fixed windshield");
  const end=hood.at(-1)!;
  const rear:V=[0,end[3],end[0]];
  const bearing=group(base,inside?"canopy arch":"canopy hinge",rear);
  const bubble=group(bearing,"bubble shell",[0,-rear[1],-rear[2]]);
  const pane=inside?p.cockpitGlass:p.glass;
  // The front bow leans toward the nose at its crown. Its lower ends
  // have to clear the fixed windscreen when the hood rotates rearward.
  const split=hood[bow][0];
  const windStop=station(hood,split-.012),movingStart=station(hood,split+.024);
  const front=[...hood.slice(0,bow),windStop];
  const back=[movingStart,...hood.slice(bow+1)];
  const lean=(object:T.Mesh)=>{
    const geo=object.geometry;
    const pos=geo.attributes.position;
    for(let i=0;i<pos.count;i++){
      const z=pos.getZ(i),y=pos.getY(i);
      const weight=1.-smooth((Math.abs(z-split)-.065)/.53);
      pos.setZ(i,z-.246*(y-.991)*weight);
    }
    geo.computeVertexNormals();
  };
  lean(loft(wind,pane,front,52,arc));
  lean(loft(bubble,pane,back,56,arc));
  lean(hoop(wind,p.frame,windStop,.0195,...arc,44));
  lean(hoop(wind,p.black,[split-.029,...windStop.slice(1)] as Station,.011,...arc,44));
  lean(hoop(bubble,p.black,movingStart,.015,...arc,44));
  hoop(bubble,p.frame,end,.019,...arc,40);
  for(const side of [-1,1]){
    const edge=hood.map(row=>sectionPoint(row,side*Math.PI*.5));
    if(hull){
      const xyz:number[]=[],uv:number[]=[],indices:number[]=[];
      // A rolled sill connects each station of the pressure hoop to the
      // curved fuselage flank. The return flange drops inside the tub.
      for(const [j,[x,y,z]] of edge.entries()){
        const section=station(hull,z);
        const flare=smooth((z-edge[0][2])/.49)*smooth((edge.at(-1)![2]-z)/.221);
        const angle=.197+1.019*flare;
        const foot=sectionPoint(section,side*angle);
        const row:V[]=[[side*Math.min(.306,Math.abs(x)*.92),y-.206,z],
          [x*.968,y-.029,z],[x+side*.019,y-.017,z],
          [lerp(x,foot[0],.61)+side*.015,lerp(y,foot[1],.493),z],
          [foot[0]+side*.003,foot[1],z],[foot[0]*.978,foot[1]-.018,z]];
        for(const [i,pt] of row.entries()){
          xyz.push(...pt);
          uv.push((z+8.43)/14.,.5-side*angle*(.376+i*.156)/(2.*Math.PI));
          const a=j*row.length+i;
          if(i&&j)indices.push(a-7,a-1,a,a-7,a,a-6);
        }
      }
      if(side<0)indices.reverse();
      mesh(base,surface(xyz,uv,indices),p.body);
    }
    line(base,p.slate,edge.map(([x,y,z])=>[x,y-.041,z] as V),.021,10);
    line(base,p.dark,edge.map(([x,y,z])=>[x*.983,y-.029,z] as V),.009,8);
    const sill=back.map(row=>sectionPoint(row,side*Math.PI*.5));
    lean(line(wind,p.frame,front.map(row=>sectionPoint(row,side*Math.PI*.5)),.016,8));
    lean(line(bubble,p.black,sill,.018,8));
    lean(line(bubble,p.frame,sill.map(([x,y,z])=>[x*.978,y+.012,z] as V),.016,8));
    rod(base,p.steel,[side*.072,rear[1]-.007,rear[2]],[side*.183,rear[1]-.007,rear[2]],.021,.021);
    for(const k of [6,11,17,24,31,36]){
      const [x,y,z]=edge[k];
      bulb(base,p.steel,[x*.946,y-.032,z],[.009,.009,.01],8);
    }
    if(inside){
      const guide=group(base,"latch housing");
      for(const k of [18,28,37]){
        const [x,y,z]=edge[k];
        box(guide,p.frame,[x*.883,y-.052,z],[.061,.044,.11],.007);
        rod(guide,p.chrome,[x*.872,y-.066,z-.046],[x*.872,y-.066,z+.046],.009,.009);
      }
      const y=hood[bow][3]-.042;
      const mirror=group(bubble,"canopy mirror",[side*.226,y-.069,hood[bow][0]+.101]);
      mirror.rotation.y=side*.39;
      mirror.rotation.z=-side*.254;
      box(mirror,p.black,[0,0,0],[.121,.052,.017],.011);
      box(mirror,p.chrome,[0,0,.009],[.110,.043,.002],.008);
    }
  }
  box(base,p.frame,[0,.814,-3.578],[.451,.268,.089],.042);
  for(const side of [-1,1]){
    rod(base,p.steel,[side*.168,.871,-3.634],[side*.178,1.081,-3.527],.015,.019);
  }
  return state=>{bearing.rotation.x=.72*state.canopy;};
}

export function dragonSeat(parent:T.Group,p:DragonFinish,eye:V){
  const tube=group(parent,"pressure tub",eye);
  box(tube,p.frame,[0,-.892,-.136],[.68,.039,1.469],.019);
  for(const side of [-1,1]){
    box(tube,p.wall,[side*.318,-.601,-.134],[.038,.568,1.432],.015);
    rod(tube,p.dark,[side*.245,-.9,.244],[side*.249,.091,.389],.023,.017);
  }
  box(tube,p.black,[0,-.308,-.564],[.687,.178,.135],.051).rotation.x=-.135;
  box(tube,p.frame,[0,-.144,-.595],[.276,.044,.124],.012);
  box(tube,p.glass,[0,-.025,-.603],[.249,.176,.005],.001).rotation.x=-.275;
  const chair=group(parent,"ejection seat",eye);
  box(chair,p.black,[0,-.51,.188],[.493,.853,.131],.051).rotation.x=.188;
  box(chair,p.olive,[0,-.421,.098],[.445,.619,.123],.049).rotation.x=.178;
  box(chair,p.frame,[0,-.749,-.106],[.541,.104,.543],.034);
  box(chair,p.seat,[0,-.677,-.109],[.512,.084,.494],.036);
  box(chair,p.black,[0,.021,.27],[.335,.296,.174],.04);
  box(chair,p.olive,[0,.031,.192],[.261,.228,.065],.029);
  line(chair,p.ochre,[[-.09,-.69,-.347],[-.064,-.603,-.365],[0,-.587,-.358],
    [.063,-.603,-.365],[.09,-.69,-.347]],.011,8,3);
  for(const side of [-1,1]){
    rod(chair,p.steel,[side*.209,-.825,.171],[side*.191,.09,.342],.026);
    rod(chair,p.dark,[side*.164,-.718,.25],[side*.164,-.152,.349],.024,.021);
    line(chair,p.ochre,[[.059*side,.114,.221],[.112*side,.17,.236],[.146*side,.147,.239],[.158*side,.076,.219]],.009);
  }
  const crew=group(chair,"crew member");
  bulb(crew,p.seat,[0,-.356,-.013],[.216,.32,.144],20);
  bulb(crew,p.light,[0,-.011,.018],[.136,.156,.16],32);
  const visor=color("#161f27",.196,.43);
  for(const side of [-1,1]){
    bulb(crew,p.dark,[side*.124,-.031,.008],[.024,.068,.053],16);
    rod(crew,p.steel,[side*.135,.019,-.016],[side*.149,.019,-.016],.018,.018,14);
    line(crew,p.black,[[side*.115,-.018,-.034],[side*.088,-.094,-.084],[side*.036,-.121,-.133]],.008);
  }
  const visorXYZ:number[]=[],visorUV:number[]=[],visorTri:number[]=[];
  for(let j=0;j<=9;j++)for(let i=0;i<=32;i++){
    const a=-1.34+2.68*i/32;
    const y=.068-.115*j/9-.018*Math.abs(Math.sin(a));
    const r=Math.sqrt(Math.max(.01,1.-((y+.011)/.159)**2));
    visorXYZ.push(.149*r*Math.sin(a),y,.01-.179*r*Math.cos(a));
    visorUV.push(i/32,j/9);
    const k=j*33+i;
    if(i&&j)visorTri.push(k-34,k-33,k,k-34,k,k-1);
  }
  mesh(crew,surface(visorXYZ,visorUV,visorTri),visor);
  bulb(crew,p.frame,[0,-.078,-.127],[.072,.064,.064],20);
  rod(crew,p.dark,[0,-.116,-.133],[.018,-.123,-.188],.036,.028,16);
  for(let j=0;j<5;j++)rod(crew,p.black,[-.029,-.062-.007*j,-.181],
    [.029,-.062-.007*j,-.181],.002,.002,6);
  line(crew,p.dark,[[.018,-.094,-.175],[.073,-.19,-.214],[.154,-.289,-.193],[.162,-.451,-.134]],.014);
  for(const side of [-1,1]){
    rod(crew,p.seat,[side*.15,-.253,-.023],[side*.221,-.503,-.094],.073,.056);
    rod(crew,p.seat,[side*.221,-.503,-.094],[side*.115,-.487,-.302],.059,.044);
    bulb(crew,p.black,[side*.115,-.49,-.329],[.051,.056,.075],14);
    rod(crew,p.seat,[side*.107,-.578,-.086],[side*.152,-.537,-.454],.075,.07);
    rod(crew,p.olive,[side*.152,-.537,-.454],[side*.130,-.84,-.548],.071,.052);
    box(crew,p.black,[side*.13,-.828,-.609],[.092,.084,.178],.017);
    rod(crew,p.olive,[side*.138,-.149,-.091],[side*.062,-.563,-.156],.024,.028);
    ring(crew,p.steel,[side*.107,-.296,-.147],.025,.004,14);
  }
}

function caption(parent:T.Group,text:string,pos:V,width:number,height:number,angle=0.){
  const material=legend(text,Math.max(106,Math.round(34*width/height)),38);
  rect(parent,material,pos,width,height).rotation.x=angle;
}

function instrument(parent:T.Group,p:DragonFinish,label:string,key:string,x:number,y:number,r:number,hi:number){
  const pod=group(parent,"standby "+key,[x,y,.032]);
  rod(pod,p.frame,[0,0,-.021],[0,0,.008],r*1.119,r*1.116,40);
  ring(pod,p.steel,[0,0,.011],r*1.052,.00135,32);
  const c=canvas(256,256);
  c.fillStyle="#111920";c.fillRect(0,0,256,256);c.translate(128,128);
  c.fillStyle="#dddccf";c.textAlign="center";
  c.font="20px Noto Sans SC";c.fillText(label,0,50);
  for(let i=0;i<=40;i++){
    const a=(i/40-.5)*Math.PI*1.54;
    c.save();c.rotate(a);c.fillRect(-1.3,-120,2.6,i%5?9:17);c.restore();
    if(i%5===0){
      c.font="bold 17px Noto Sans SC";c.fillText(String(Math.round(i*hi/40)),Math.sin(a)*87,-Math.cos(a)*87+6);
    }
  }
  const face=named(new T.MeshStandardMaterial({map:texture(c,8),roughness:.78}),"engraving");
  disc(pod,face,[0,0,.009],r,40);
  pod.userData.pointers=[{key,x:0,y:0,z:.011,r,lo:0,hi,mech:key==="ias"||key==="alt",cyclic:false,sweep:277.2,dual:false}];
  const lens=p.glass.clone();lens.opacity=.073;
  disc(pod,lens,[0,0,.015],r,40);
}

function monitor(parent:T.Group,p:DragonFinish,region:string,loc:V,side:number){
  const panel=group(parent,"display "+region,loc);
  panel.rotation.y=-side*.131;
  const width=.182,half=width*.5;
  box(panel,p.black,[0,0,-.021],[.226,.222,.046],.012);
  box(panel,p.frame,[0,0,.001],[.207,.205,.004],.007);
  const screen=named(color("#15191d",.272,.137),region);
  rect(panel,screen,[0,0,.004],width,width);
  for(const axis of [-1,1]){
    for(let i=0;i<5;i++){
      const x=(i-2)*.034;
      box(panel,p.dark,[axis*(half+.012),x,.008],[.014,.022,.012],.003);
      box(panel,p.dark,[x,axis*(half+.012),.008],[.022,.014,.012],.003);
      box(panel,p.light,[axis*(half+.012),x,.014],[.007,.002,.001]);
      box(panel,p.light,[x,axis*(half+.012),.014],[.002,.006,.001]);
    }
    for(const j of [-1,1]){
      const x=axis*.096,y=j*.096;
      rod(panel,p.steel,[x,y,.005],[x,y,.016],.006,.005,12);
      box(panel,p.black,[x,y,.016],[.001,.007,.001]);
    }
  }
}

export class FirebirdCockpit {
  readonly root=new T.Group();
  constructor(p=new DragonFinish()){
    this.root.name="J-10A.pit";
    dragonCanopy(this.root,p,shell.eye as V,true);
    new Sight(this.root,"J-10A");
    const deck=group(this.root,"forward panel",[0,-.39,-.703]);
    deck.rotation.x=-.155;
    box(deck,p.frame,[0,-.072,-.037],[.748,.561,.079],.028);
    box(deck,p.black,[0,.138,-.028],[.69,.137,.116],.041);
    box(deck,p.black,[0,.189,-.025],[.703,.039,.18],.018);
    for(let j=0;j<9;j++)box(deck,p.cavity,[.054*(j-4),.209,-.056],[.042,.005,.069],.002);
    monitor(deck,p,"rpm_pair",[-.239,.019,.039],-1);
    monitor(deck,p,"powerplant",[.239,.019,.039],1);
    monitor(deck,p,"primary",[0,-.122,.036],0);
    const alerts=named(color("#232628"),"alerts");
    rect(deck,alerts,[0,.034,.042],.209,.046);
    caption(deck,"飞行    电源    复位",[0,.095,.044],.196,.025);
    for(const side of [-1,1]){
      for(let j=0;j<4;j++){
        const x=side*(.025+.024*j);
        box(deck,p.dark,[x,.062,.044],[.017,.014,.016],.003);
        box(deck,p.steel,[x,.062,.053],[.009,.004,.003]);
      }
    }
    instrument(deck,p,"空速","ias",-.299,-.161,.042,16.);
    instrument(deck,p,"高度","alt",-.191,-.161,.042,160.);
    instrument(deck,p,"转速","rpm0",.191,-.161,.042,120.);
    instrument(deck,p,"电压","volts",.299,-.161,.042,32.);
    caption(deck,"起落架",[-.274,-.242,.021],.083,.024);
    const indicator=named(color("#154126"),"green lights");
    for(const [x,y] of [[0.,.008],[-.017,-.008],[.017,-.008]]){
      disc(deck,indicator,[-.184+x,-.249+y,.029],.0065,16);
    }
    const lever=group(deck,"undercarriage lever",[-.274,-.273,.03]);
    rod(lever,p.steel,[0,0,0],[0,-.038,.083],.006,.005);
    rod(lever,p.light,[-.022,-.038,.083],[.022,-.038,.083],.017,.017,24);
    for(const [i,label] of ["pitch trim","roll trim","yaw trim"].entries()){
      const x=.16+.071*i,y=-.258;
      box(deck,p.black,[x,y,.021],[.026,.092,.016],.004);
      for(let j=-3;j<=3;j++)box(deck,p.light,[x-.016,y+j*.012,.031],[.009,.0013,.001]);
      const pointer=group(deck,label,[x,y,.033]);
      box(pointer,p.ochre,[0,0,0],[.026,.004,.003]);
      caption(deck,["俯仰","横滚","航向"][i],[x,y+.064,.031],.059,.019);
    }
    this.rails(p);
    this.controls(p);
    batch(this.root);
  }

  private rails(p:DragonFinish){
    const deck=this.root;
    const sidePanel=color("#34454d",.623,.191);
    box(deck,p.black,[0,-1.042,-.075],[.929,.071,1.778],.019);
    for(const side of [-1,1]){
      const wall=group(deck,"side console",[.376*side,-.618,-.103]);
      box(wall,sidePanel,[0,-.167,0],[.244,.323,1.326],.017);
      box(wall,p.frame,[side*.111,.113,0],[.044,.484,1.35],.012);
      box(wall,p.black,[side*.099,.359,0],[.048,.033,1.45],.009);
      for(let i=0;i<6;i++){
        const z=-.512+i*.202;
        const panel=group(wall,"switch rail",[0,0,z]);
        box(panel,p.black,[0,0,0],[.183,.018,.191],.006);
        const name=side<0?["起动","照明","节流","停车","配平","应急"][i]:
                           ["电源","仪表","座舱","供氧","通风","调节"][i];
        caption(panel,name,[0,.011,-.069],.133,.028,-Math.PI*.5);
        for(const s of [-1,1]){
          for(const v of [-1,1])rod(panel,p.steel,[s*.076,.008,v*.081],[s*.076,.011,v*.081],.003,.003,8);
        }
        if(side<0&&i===2)continue;
        const action=side<0?["engine0","landingLights","","parking","level","taxiLights"][i]:
                           ["powered","backlight","navigationLights","","",""][i];
        if(action){
          const sw=group(panel,"switch "+action,[-.046,.021,.008]);
          rod(sw,p.chrome,[0,0,0],[0,.031,0],.004,.003,10);
          bulb(sw,i===0?p.ochre:p.light,[0,.032,0],[.005,.007,.005],12);
          rod(panel,p.steel,[-.046,.009,.008],[-.046,.024,.008],.01,.009,12);
        }
        for(let j=0;j<3;j++){
          const x=.021+.038*(j%2),v=.009+Math.floor(j*.5)*.041;
          rod(panel,p.frame,[x,.009,v],[x,.021,v],.014,.012,14);
          box(panel,p.light,[x,.021,v-.004],[.002,.002,.009]);
        }
      }
    }
    for(const side of [-1,1]){
      rod(deck,p.steel,[side*.271,-.91,.232],[side*.271,.08,.428],.026,.022,18);
      box(deck,p.seat,[side*.234,-.411,.149],[.122,.607,.152],.046).rotation.x=.175;
    }
    box(deck,p.frame,[0,-.327,.483],[.714,.744,.075],.041);
    box(deck,p.black,[0,.046,.363],[.323,.239,.139],.032);
  }

  private controls(p:DragonFinish){
    const column=group(this.root,"stick pivot",[0,-.964,-.302]);
    rod(column,p.black,[0,0,0],[0,.346,.022],.042,.027,16);
    rod(column,p.dark,[0,.327,.019],[0,.447,.003],.024,.034,22);
    box(column,p.black,[0,.475,-.006],[.094,.069,.087],.024);
    const hat=group(column,"trim hat",[-.019,.498,.027]);
    rod(hat,p.wall,[0,0,0],[0,.009,.012],.009,.014,12);
    for(const side of [-1,1])bulb(column,p.light,[.027,.479+side*.012,.036],[.006,.006,.006],8);
    const rate=group(this.root,"throttle lever",[-.355,-.676,-.207]);
    rate.userData.engine=0;
    rod(rate,p.dark,[0,0,0],[0,.144,0],.012,.016,16);
    box(rate,p.black,[0,.161,0],[.119,.064,.071],.024);
    for(let i=0;i<5;i++)box(rate,p.frame,[0,.144+i*.009,.032],[.092,.003,.007],.001);
    bulb(rate,p.ochre,[.055,.169,.02],[.009,.01,.01],10);
    const flap=group(this.root,"flap selector",[-.287,-.593,-.448]);
    rod(flap,p.steel,[0,0,0],[0,.068,0],.0048,.0046);
    box(flap,p.light,[0,.07,0],[.032,.019,.015],.006);
    for(const side of [-1,1]){
      const pedal=group(this.root,"rudder pedal",[side*.143,-.982,-.704]);
      rod(pedal,p.frame,[0,0,0],[0,.102,.02],.015,.019);
      box(pedal,p.dark,[0,.122,0],[.137,.165,.035],.012).rotation.x=-.23;
      for(let i=0;i<8;i++)box(pedal,p.hub,[0,.067+i*.016,.033-i*.0036],[.117,.003,.008]);
    }
  }
}
