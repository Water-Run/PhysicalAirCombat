// SPDX-License-Identifier: GPL-3.0-or-later
// Flight deck of the TF33-powered model, not the proposed replacement
// cockpit. Four rows of eight independent engine instruments and levers
// follow the physical order of the pods from left to right.
import * as T from "three";
import {batch,box,canvas,color,disc,group,line,mesh,ring,rod,sectionPoint,station,surface,texture,type Station,type V} from "./geometry";
import {pressureHull} from "./strato";
import {StratofortressFinish} from "./strato_finish";
import {named} from "./firebird_finish";
import {Lettering,onyx,plastic,grey,steel,knob,alum,yellow,red,fastener,rotary,controls,
        dial,chair,breaker} from "./deck_fittings";
import fleet from "../../data/fleet.json";
import shell from "../../data/shells/B-52H.json";
import {consolidate,equipmentBay,operator,repeater} from "./strato_operator";

const upper=color("#606869",.568,.392),greyGreen=color("#74817e",.535,.214);
const linen=color("#6a715b",.897,.068),consolePaint=color("#393f3c",.572,.194);
const dark=color("#272a2c",.814,.079),tube=color("#514d44",.515,.731);
const panels=color("#373836",.62,.179),boot=color("#282c2a",.675,.1);
const motors=fleet["B-52H"].engines.map((e,unit)=>({unit,x:e.point[1]})).sort((a,b)=>a.x-b.x);

function undercarriage(panel:T.Group,ink:Lettering){
  // Four twin-wheel body trucks and two outrigger legs. Each lamp reads
  // the corresponding leg, including independent extension and transit.
  const base=group(panel,"gear indication",[-.189,-.153,.115]);
  box(base,plastic,[0,-.012,0],[.157,.196,.023],.006);
  ink.mark(base,"LANDING GEAR",[0,.073,.012],.117,.012);
  for(const [i,[x,y]] of [[-.019,.05],[-.019,.018],[.019,.018],[.019,.05],[-.053,.003],[.053,.003]].entries()){
    rod(base,steel,[x,y,.009],[x,y,.019],.012,.011,14);
    disc(base,named(color("#182b1f"),"strato lamp leg"+i),[x,y,.0195],.0088,16);
  }
  box(base,onyx,[0,-.049,.014],[.019,.086,.011],.005);
  ink.mark(base,"UP",[-.046,-.029,.012],.031,.011);
  ink.mark(base,"DN",[-.046,-.074,.012],.031,.011);
  const handle=group(base,"undercarriage lever",[0,-.05,.022]);
  rod(handle,alum,[0,0,0],[0,-.054,.111],.009,.009);
  rod(handle,plastic,[-.017,-.054,.111],[.017,-.054,.111],.022,.022,20);
  for(const sign of [-1,1])rod(handle,knob,[sign*.017,-.054,.111],[sign*.019,-.054,.111],.016);
}

function centre(p:T.Group,ink:Lettering){
  const panel=group(p,"TF33 engine instrument bank",[0,.778,-17.453]);
  panel.rotation.x=-.127;
  box(panel,greyGreen,[0,0,-.026],[.574,.356,.053],.009);
  for(const sign of [-1,1])box(panel,alum,[sign*.282,.001,.006],[.004,.348,.005]);
  box(panel,dark,[0,.173,.02],[.589,.026,.097],.008);
  for(let k=0;k<4;k++){
    box(panel,k===0?steel:upper,[0,.124-.081*k,.001],[.555,.079,.003],.003);
    const key=["n1","rpm","egt","flow"][k];
    const title=["N1 %","N2 %","EGT x100","FF x1K"][k];
    for(const [n,{unit}] of motors.entries()){
      const x=(n-3.5)*.0675;
      dial(panel,title,key+unit,[x,.125-.081*k,.008],.0297,0,[110,110,10,10][k],k<2?11:5,true,true);
      if(k===3)ink.mark(panel,String(n+1),[x,-.16,.005],.014,.012);
    }
    for(const sign of [-1,1])fastener(panel,[sign*.274,.111-.081*k,.006]);
  }
  const quadrant=group(p,"eight lever pedestal",[0,.594,-16.879]);
  box(quadrant,upper,[0,-.118,.254],[.392,.341,1.17],.035);
  box(quadrant,plastic,[0,.004,-.095],[.409,.21,.517],.048);
  rod(quadrant,dark,[-.177,.054,-.084],[.177,.054,-.084],.122,.122,52);
  for(const [i,{unit}] of motors.entries()){
    const lane=(i-3.5)*.0345;
    const lever=group(quadrant,"throttle lever",[lane,.05,-.084]);
    lever.userData.engine=unit;
    const reach=.197+(i===3||i===4?.071:.011*(3.5-Math.abs(3.5-i)));
    const tip:V=[lane*.136,reach,-.029];
    rod(lever,plastic,[0,.02,0],tip,.009,.007,12);
    rod(lever,steel,[0,.11,-.01],[tip[0],reach-.037,-.025],.004,.005,10);
    box(quadrant,onyx,[lane,.111,.023],[.011,.006,.166],.002);
    rod(lever,knob,[tip[0],reach-.004,.0],[tip[0],reach+.035,-.04],.014,.015,14);
    const label=ink.mark(lever,String(i+1),[tip[0],reach+.013,.003],.021,.021,"#171b1c","#c5bba5");
    label.rotation.x=-.68;
    const rib=lane+.0172;
    rod(quadrant,alum,[rib-.004,.056,-.084],[rib+.004,.056,-.084],.132,.132,30);
    ring(quadrant,grey,[lane,.111,.132],.012,.002,12).rotation.x=-Math.PI/2;
    const cutoff=group(quadrant,"switch engine"+unit,[lane,.111,.132]);
    rod(cutoff,alum,[0,.0,0],[0,.045,0],.0053);
    box(cutoff,i===0||i===7?red:plastic,[0,.051,0],[.018,.02,.031],.004);
  }
  for(const s of [-1,1]){
    const lever=group(quadrant,s<0?"flap selector":"speed brake lever",[s*.167,.081,-.056]);
    rod(lever,tube,[0,0,0],[0,.137,.101],.009);
    box(lever,s<0?knob:yellow,[0,.145,.109],[.042,.029,.071],.009);
    for(let j=0;j<12;j++){
      const a=j*.154-.88;
      box(quadrant,knob,[s*.152,.062+.14*Math.cos(a),-.08+.14*Math.sin(a)],
        [.009,.003,.003]).rotation.x=a;
    }
  }
  const plate=group(quadrant,"throttle markings",[0,.122,.083]);
  plate.rotation.x=-Math.PI/2;
  ink.mark(plate,"CLOSE    THROTTLES    OPEN",[0,0,0],.267,.013,"#eee4cf","#171a18");
  for(const sign of [-1,1]){
    line(quadrant,tube,[[sign*.184,-.129,-.301],[sign*.22,.032,-.322],[sign*.208,.092,-.189],[sign*.207,.089,.169],[sign*.184,.056,.201]],.012,8,4);
    box(quadrant,greyGreen,[sign*.191,-.021,.416],[.017,.144,.549],.007);
  }
  const shelf=group(quadrant,"interphone and trim",[0,.056,.428]);
  shelf.rotation.x=-Math.PI/2;
  box(shelf,consolePaint,[0,0,-.006],[.381,.508,.026],.011);
  for(let i=-1;i<=1;i++)for(let k=0;k<4;k++){
    const x=i*.119,y=.18-k*.125;
    box(shelf,panels,[x,y,.014],[.113,.117,.016],.006);
    for(const sign of [-1,1]){
      rotary(shelf,[x+sign*.027,y+.005,.026],.013,k%2?grey:knob);
      breaker(shelf,[x+sign*.021,y-.031,.025],"",plastic);
    }
    ink.mark(shelf,["TRIM","ICS","RADIO","MONITOR"][k],[x,y+.039,.024],.082,.012);
  }
}

function minuteClock(parent:T.Group,at:V){
  const g=group(parent,"flight instrument clock",at);
  const r=.037,face=canvas(256,256);
  face.translate(128,128);face.fillStyle="#151a1d";face.fillRect(-128,-128,256,256);
  face.textAlign="center";face.textBaseline="middle";face.font="bold 24px Arial";face.fillStyle="#dddccb";
  for(let minute=0;minute<60;minute++){
    const a=minute*Math.PI/30;
    face.save();face.rotate(a);face.fillRect(-1.5,-119,3,minute%5?8:15);face.restore();
    if(minute%5===0)face.fillText(String(minute),83*Math.sin(a),-83*Math.cos(a));
  }
  face.font="bold 18px Arial";face.fillText("MIN",0,43);
  const mat=named(new T.MeshStandardMaterial({map:texture(face),roughness:.706}),"engraving");
  rod(g,onyx,[0,0,-.018],[0,0,.001],.041,.04,32);
  disc(g,mat,[0,0,.0016],r,36);
  ring(g,plastic,[0,0,.0039],r,.0024,32);
  disc(g,steel,[0,0,.0046],.004,14);
  g.userData.pointers=[{key:"clock",x:0,y:0,z:.0036,r,lo:0,hi:60,mech:true,cyclic:true,dual:false,sweep:360}];
}

function pilotPanels(panel:T.Group,sign:number,ink:Lettering){
  // Align each flight director to the airspeed and altitude cluster and
  // leave a separate inset for the inboard monochrome repeater.
  const fascia=group(panel,"pilot instruments",[sign*.606,0,.107]);
  box(fascia,greyGreen,[0,.002,-.004],[.626,.512,.032],.012);
  box(fascia,upper,[sign*.151,.044,.013],[.319,.349,.009],.008);
  repeater(fascia,ink,[-sign*.158,.114,.018],.235,.172,"rpm_pair","NAVIGATION");
  for(let n=0;n<3;n++){
    const x=sign*(.049+n*.102);
    if(n===1){
      const bezel=group(fascia,"flight director",[x,.126,.036]);
      rod(bezel,onyx,[0,0,-.023],[0,0,.008],.051,.051,36);
      disc(bezel,named(color("#143850"),"primary"),[0,0,.01],.045,48);
      ring(bezel,plastic,[0,0,.01],.046,.004,36);
      disc(fascia,named(color("#101815"),"powerplant"),[x,.015,.046],.045,44);
      ring(fascia,plastic,[x,.015,.046],.046,.004,36);
    }else{
      dial(fascia,n?"1000 FT":"KNOTS",n?"feet":"kts",[x,.126,.033],.043,0,n?60:550,n?6:11);
      dial(fascia,n?"VSI":"MACH x10",n?"vsi":"mach",[x,.015,.033],.04,n?-6:0,n?6:12,6);
    }
    dial(fascia,["CABIN PSI","G","HYD x100"][n],["cabin","g","hyd"+(sign<0?0:1)][n],
      [x,-.084,.031],.036,n===1?-2:0,n===0?16:n===1?4:30,6);
    for(const v of [-.134,.177])fastener(fascia,[x+.041,v,.02]);
  }
  for(let k=0;k<3;k++){
    const x=-sign*(.062+k*.094);
    if(k===0){minuteClock(fascia,[x,-.066,.031]);continue;}
    dial(fascia,["","LB x1K","VOLTS"][k],["","heavy_fuel","volts"][k],
      [x,-.066,.031],.037,0,[60,340,36][k],6);
  }
  const status=group(fascia,"system status",[sign*.156,.212,.035]);
  box(status,boot,[0,0,0],[.297,.041,.018],.004);
  for(const [i,key] of ["GEN","HYD","FUEL","GYRO","STALL","FIRE"].entries()){
    const x=sign*(i-2.5)*.048;
    const warning=i>=4;
    box(status,named(color(warning?"#50211f":"#443723"),"strato lamp "+key),[x,0,.009],[.043,.032,.008],.002);
    ink.mark(status,key,[x,0,.0133],.038,.014,"#d7c8a4",warning?"#3b1e1d":"#393322");
  }
  box(fascia,boot,[0,-.191,.023],[.589,.103,.018],.006);
  const labels=sign<0?["PANEL","FLOOD","TRIM","HDG","CABIN","PITCH"]:["TEMP","AUDIO","PANEL","FLOOD","HDG","ROLL"];
  for(const [k,t]of labels.entries()){
    const x=sign*(k-2.5)*.095;
    ink.mark(fascia,t,[x,-.16,.033],.063,.013);
    if(k===1||k===4){
      for(const q of [-1,1])breaker(fascia,[x+q*.019,-.199,.034],k===1&&q<0?"backlight":"",q<0?grey:knob);
    }else rotary(fascia,[x,-.205,.034],.019,k===2?knob:grey,(k-2)*.71);
  }
  for(const k of [-1,1])for(const j of [-1,1])fastener(fascia,[k*.301,j*.243,.013],.0034);
}

function sideShelf(root:T.Group,ink:Lettering,sign:number){
  const ledge=group(root,"side console",[sign*.988,.639,-16.849]);
  ledge.rotation.x=-Math.PI/2;
  box(ledge,upper,[0,0,-.065],[.221,1.168,.121],.016);
  for(let row=0;row<5;row++){
    const y=(row-2)*.22;
    box(ledge,row%2?dark:panels,[0,y,0],[.223,.207,.018],.006);
    const keys=["generator","battery","navigationLights","backlight"];
    const labels=sign<0?["ELECTRIC","AIR","LIGHTS","INTERPHONE","AUX"]:["ELECTRIC","HEAT","LIGHTS","RADIO","AUDIO"];
    ink.mark(ledge,labels[row],[0,y+.078,.011],.14,.015);
    for(let j=0;j<4;j++){
      const x=(j-1.5)*.049;
      if(row===0||row===2||j===3){
        breaker(ledge,[x,y+.019,.012],row===0?keys[j]:"",j===2?knob:grey);
        ink.mark(ledge,row===0?["GEN","BAT","NAV","PANEL"][j]:["A","B","L","R"][j],[x,y-.029,.012],.037,.011);
      }else rotary(ledge,[x,y+.021,.012],.014,j===1?knob:grey,j*.49);
      if(row!==0)breaker(ledge,[x,y-.057,.012],"",j===0?grey:knob);
    }
    for(const k of [-1,1])fastener(ledge,[k*.094,y+.085,.011]);
  }
  line(ledge,alum,[[sign*.104,-.562,.0],[sign*.114,-.571,.043],[sign*.113,.57,.043],[sign*.104,.574,.0]],.008,8,3);
  const liner=group(root,"window service rail",[sign*1.12,.78,-16.702]);
  liner.rotation.y=-sign*Math.PI/2;
  box(liner,greyGreen,[0,0,-.008],[1.344,.235,.036],.013);
  box(liner,panels,[0,.104,.011],[1.302,.016,.024],.005);
  for(const t of [-1,1]){
    box(liner,upper,[t*.317,-.014,.017],[.612,.172,.013],.008);
    for(const r of [-1,1]){
      fastener(liner,[t*.317+r*.283,.054,.024],.004);
      fastener(liner,[t*.317+r*.283,-.083,.024],.004);
    }
    line(liner,tube,[[t*.246,.006,.028],[t*.268,.023,.061],[t*.395,.023,.061],[t*.421,.006,.028]],.006,8,3);
    for(let j=0;j<8;j++)box(liner,boot,[t*(.083+.015*j),-.016,.026],[.008,.057,.004]);
  }
  line(root,tube,[[sign*.9,.482,-17.49],[sign*.927,.498,-17.413],[sign*.944,.452,-17.171],[sign*.972,.552,-16.517]],.013,7,4);
}

function pilots(root:T.Group,ink:Lettering){
  const panel=group(root,"upper instrument panel",[0,.697,-17.585]);
  panel.rotation.x=-.127;
  box(panel,consolePaint,[0,0,-.012],[1.873,.532,.192],.022);
  box(panel,dark,[0,.267,.005],[1.882,.043,.228],.015);
  box(panel,plastic,[0,.289,.079],[.657,.042,.321],.014);
  for(let i=0;i<20;i++)box(panel,grey,[(i-9.5)*.029,.311,.026],[.012,.004,.087],.002);
  for(const sign of [-1,1]){
    box(panel,dark,[sign*.619,.276,.04],[.611,.056,.289],.021).rotation.z=-sign*.032;
    line(panel,onyx,[[sign*.315,.298,.186],[sign*.816,.283,.186],[sign*.908,.26,.177],[sign*.95,.191,.144]],.011,9,4);
    box(panel,dark,[sign*.906,.227,.073],[.081,.082,.099],.013);
    const point=sign<0?shell.eye:shell.crewEyes[0];
    const [x,,z]=point;
    const seat=group(root,sign<0?"ejection seat":"first officer station");
    const base=group(seat,"seat rails",[x,.303,z+.014]);
    base.scale.set(.943,.736,.886);
    chair(base,0,0,0,linen,true);
    for(const k of [-1,1]){
      box(seat,steel,[x+k*.195,.614,z+.269],[.037,.613,.045],.009);
      box(seat,dark,[x+k*.221,.595,z+.274],[.014,.502,.025],.003);
      line(seat,linen,[[x+k*.184,1.224,z+.24],[x+k*.169,1.137,z+.163],[x+k*.138,.774,z+.11]],.016,8,3);
    }
    controls(root,[x,.239,z-.516],sign,false,ink);
    for(let k=0;k<6;k++){
      const y=.329+.028*k;
      box(root,plastic,[x,y,z-.509+.004*k],[.136-.009*k,.023,.144-.01*k],.006);
    }
    const beam=group(panel,"lower switch rail",[sign*.18,-.172,.123]);
    if(sign>0){
      box(beam,boot,[0,0,-.012],[.194,.179,.031],.008);
      for(const k of [-1,1]){
        rotary(beam,[k*.051,.016,.009],.02,grey,k*.63);
        ink.mark(beam,k<0?"TRIM":"LIGHT",[k*.051,.059,.006],.056,.012);
        breaker(beam,[k*.051,-.047,.007],"",knob);
      }
    }
    sideShelf(root,ink,sign);
    pilotPanels(panel,sign,ink);
  }
  undercarriage(panel,ink);
  dial(panel,"FLAPS","flaps",[.046,-.163,.124],.039,0,40,8);
  centre(root,ink);
  consolidate(panel);
}

function shellDetail(root:T.Group,ink:Lettering){
  const z=shell.eye[2];
  // Floor beams surround the access ladder. Both head boxes remain clear.
  const front=z-1.147,back=z+3.775;
  for(const [a,b]of [[front,-15.084],[-14.51,back]])
    box(root,upper,[0,.278,(a+b)/2],[2.287,.054,b-a]);
  for(const s of [-1,1]){
    box(root,upper,[s*.719,.278,-14.797],[.849,.054,.574]);
    box(root,steel,[s*.278,.306,-14.797],[.036,.03,.574]);
  }
  box(root,upper,[0,-.919,z+1.769],[1.922,.074,3.9]);
  // The pressure shell ends in a complete section, including the arc
  // above the aft workstation. A flat rectangle left a view into the sky.
  const close=station(shell.barrel as Station[],z+3.917);
  const points=[0.,.22,close[0]],uv=[.5,.5],indices:number[]=[];
  for(let i=0;i<96;i++){
    const angle=Math.PI*i/48;
    points.push(...sectionPoint(close,angle));
    uv.push(.5+.5*Math.sin(angle),.5+.5*Math.cos(angle));
    indices.push(0,1+i,1+(i+1)%96);
  }
  mesh(root,surface(points,uv,indices),greyGreen);
  for(const sign of [-1,1]){
    box(root,upper,[sign*.749,.622,close[0]-.025],[.049,1.91,.043],.006);
    for(let k=0;k<4;k++)box(root,upper,[sign*.584,.342+k*.344,close[0]-.04],[1.145,.027,.045],.006);
  }
  box(root,greyGreen,[0,-.345,-16.939],[1.89,1.148,.081],.037);
  box(root,upper,[0,.592,-17.785],[1.69,.524,.324],.033);
  equipmentBay(root,ink);
  const system=group(root,"overhead bus panel",[0,1.62,-16.765]);
  system.rotation.x=.5*Math.PI;
  box(system,consolePaint,[0,0,-.029],[.231,.957,.098],.014);
  const legend=["ENGINE START","DC BUS","GENERATOR","LIGHTS","HEAT","OXYGEN"];
  for(let j=0;j<6;j++){
    const y=j*.151-.377;
    box(system,dark,[0,y,.024],[.209,.143,.023],.006);
    for(let k=0;k<5;k++){
      const x=(k-2)*.038;
      if(j===3)rotary(system,[x,y-.012,.036],.012,knob,.42*k);
      else breaker(system,[x,y-.012,.036],"",k===0?grey:knob);
    }
    ink.mark(system,legend[j],[0,y+.042,.037],.137,.015);
    for(const side of [-1,1])fastener(system,[side*.092,y+.045,.037],.0028);
  }
}

export class StratoCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="B-52H.pit";
    const ink=new Lettering(),finish=new StratofortressFinish();
    const [x,y,z]=shell.eye,[dy,dz]=shell.deckShiftYZ;
    const pressure=group(this.root,"pressure lining",[-x,-y-dy,-z-dz]);
    pressureHull(pressure,finish);
    const s=group(this.root,"cockpit structure",[-x,-y,-z]);
    s.userData.motion={crew_yaw_deg:shell.crewYawDeg};
    shellDetail(s,ink);
    pilots(s,ink);
    for(let i=2;i<5;i++)operator(s,ink,shell.crewEyes[i-1] as V,shell.crewYawDeg[i],i);
    batch(this.root);
  }
}
