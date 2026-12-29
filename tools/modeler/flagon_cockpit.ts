// SPDX-License-Identifier: GPL-3.0-or-later
// Single-seat Su-15TM cockpit in metres relative to the pilot's eye.
// Panel organisation follows the single-seat photographs and the 1:20
// panel drawing. Labels and control-group locations are a simulation fit.
import * as T from "three";
import {cautions} from "./flagon_dials";
import {batch,box,bulb,disc,group,lerp,line,loft,quad,ring,rod,sectionPoint,station,tau,
  type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import {openWell} from "./bays";
import {eye,glasswork} from "./flagon_canopy";
import {adjuster,fastener,flightPanel,FlagonLabels} from "./flagon_instruments";
import {FlagonPalette} from "./flagon_finish";
import shell from "../../data/shells/Su-15TM.json";

type Panel=FlagonPalette;
const panelBlue="#3d595d";

function guard(parent:T.Group,p:Panel,chart:FlagonLabels,code:string,label:string,q:V,covered=false){
  const [x,y,z]=q;
  const mount=group(parent,"toggle body",q);
  rod(mount,p.steel,[0,0,0],[0,0,.005],.0071,.0067,12);
  ring(mount,p.bare,[0,0,.005],.0063,.00089,16);
  const stem=group(mount,"switch "+code,[0,0,.004]);
  rod(stem,p.silver,[0,0,0],[0,0,.017],.0026,.0036,12);
  rod(stem,covered?p.lever:p.cream,[0,0,.013],[0,0,.019],.0037,.0041,12);
  if(covered){
    for(const d of [-1,1])box(mount,p.lever,[d*.011,0,.011],[.002,.026,.021],.0008);
    rod(mount,p.lever,[-.013,.013,.018],[.013,.013,.018],.0027,.0031,9);
  }
  chart.plate(parent,label,[x,y-.023,z+.001],Math.min(.061,label.length*.0068+.01),.011);
}

function pressureTub(root:T.Group,p:Panel){
  const shellGroup=group(root,"forward pressure shell",[0,-eye[1],-eye[2]]);
  const rows=smoothLoft(shell.barrel as Station[],5);
  // The pilot's camera suppresses the matching outer nose and centre
  // barrel. Preserve the forward tip and aft shoulders during head turns.
  const nose=rows.filter(row=>row[0]<=-8.281);
  loft(shellGroup,p.green,nose,52);
  loft(shellGroup,p.nickel,shell.receiver as Station[],24);
  const metal=loft(shellGroup,p.skin,rows.filter(row=>row[0]>=-8.281&&row[0]<=3.745),82);
  openWell(metal,[[-.374,-.032,-6.703],[.374,1.05,-4.791]]);
  const chine=new T.MeshStandardMaterial({color:"#2b373d",roughness:.799,metalness:.057,side:T.DoubleSide});
  const fairing=rows.filter(row=>row[0]>=-8.017&&row[0]<=-6.589).map(([z,w,b,t,,k])=>
    [z,w+.0015,b,t+.0016,0,k] as Station);
  loft(shellGroup,chine,fairing,32,[-.591,.591]);
  // A sealed opaque tub below the fixed front windshield and side sills.
  const deck=group(root,"pressure tub");
  box(deck,p.blue,[0,-.926,-.224],[.846,.039,1.369],.011);
  box(deck,p.dark,[0,-.571,-.969],[.839,.702,.053],.017);
  box(deck,p.night,[0,-.274,-.91],[.822,.086,.385],.021);
  box(deck,p.face,[0,-.228,-.871],[.797,.031,.297],.013);
  box(deck,p.blue,[0,-.482,.379],[.761,.646,.047],.011);
  box(deck,p.night,[0,-.213,.55],[.627,.147,.382],.02);
  for(const s of [-1,1]){
    const rail:V[]=[];
    for(const [z,w,b] of shell.hood){
      if(z< -6.73||z> -4.691)continue;
      rail.push([s*(w+.002),b-eye[1]-.039,z-eye[2]]);
    }
    line(deck,p.dark,rail,.019,12,4);
    line(deck,p.blue,rail.map(([x,y,z])=>[x-s*.014,y-.024,z]),.013,10,4);
    for(let i=1;i<rail.length;i++){
      const q=rail[i-1],v=rail[i];
      const low=(a:V):V=>[s*.427,-.487,a[2]];
      quad(deck,p.deck,[q,v,low(v),low(q)]);
    }
    box(deck,p.deck,[s*.414,-.622,-.118],[.064,.582,1.192],.011);
    for(let j=0;j<13;j++){
      const z=-.635+j*.074;
      box(deck,p.steel,[s*.414,-.356,z],[.022,.012,.011],.0024);
    }
    const ledge=group(deck,"pressure seal",[s*.365,-.384,-.254]);
    for(let j=0;j<3;j++){
      const x=s*(.031-.009*j),y=.033*j;
      line(ledge,j===0?p.rubber:p.blue,[[x,y,.498],[x,y,.369],[x+.022*s,y-.04,.076],
        [x+.012*s,y-.038,-.326],[x+.012*s,y-.132,-.544]],.0052,8,5);
    }
    const light=group(deck,"instrument lamp",[s*.353,-.295,-.619]);
    light.rotation.y=-s*.63;
    rod(light,p.dark,[0,0,-.038],[0,0,.023],.016,.018,16);
    disc(light,p.cream,[0,0,.024],.013,16);
    for(const y of [-.171,-.103]){
      const handle:V=[s*.408,y,.278];
      rod(deck,p.steel,handle,[s*.387,y,.369],.007,.006,10);
    }
  }
  // Pressure-side returns along the top of the sidewall behind the
  // instrument board conceal the external duct through the glass edge.
  for(const s of [-1,1]){
    const a:V[]=[];
    for(let i=0;i<=17;i++){
      const z=lerp(-6.791,-6.082,i/17),at=sectionPoint(station(rows,z),s*.71);
      a.push([at[0],at[1]-eye[1],at[2]-eye[2]]);
    }
    line(deck,p.blue,a,.012,8,3);
    for(let i=1;i<a.length;i++){
      const q=a[i-1],v=a[i];
      quad(deck,p.face,[q,v,[s*.337,-.235,v[2]],[s*.337,-.235,q[2]]]);
    }
  }
}

function oxygenAndSeat(root:T.Group,p:Panel,chart:FlagonLabels){
  const cradle=group(root,"seat runners");
  const seat=group(root,"ejection seat");
  for(const side of [-1,1]){
    rod(cradle,p.blue,[.212*side,-.728,.121],[.196*side,-.048,.333],.017,.016,18);
    rod(cradle,p.steel,[.194*side,-.718,.111],[.171*side,-.053,.32],.009,.009,12);
    box(seat,p.face,[.192*side,-.591,.006],[.031,.153,.338],.011);
    line(seat,p.belt,[[.109*side,-.143,.267],[.164*side,-.167,.232],
      [.183*side,-.253,.187],[.209*side,-.302,.161]],.016,8,3);
    for(let i=0;i<3;i++){
      const x=.221*side,y=-.348-i*.103;
      bulb(seat,p.steel,[x,y,.251+y*.251],[.012,.013,.013],10);
    }
  }
  box(seat,p.night,[0,-.372,.214],[.399,.573,.102],.021).rotation.x=.173;
  box(seat,p.pad,[0,-.095,.279],[.261,.193,.095],.034).rotation.x=.067;
  box(seat,p.face,[0,.008,.316],[.31,.061,.119],.017);
  box(seat,p.pad,[0,-.675,-.04],[.414,.066,.409],.021);
  for(const s of [-1,1]){
    const tip=group(seat,"release grip",[s*.19,-.531,-.146]);
    const curve=Array.from({length:18},(_,j):V=>{
      const a=j*tau/17;return [s*.002,.027*Math.cos(a),-.04*Math.sin(a)];
    });
    line(tip,p.lever,curve,.0069,8,2);
    for(let k=0;k<3;k++)rod(tip,p.cream,curve[3*k],curve[3*k+1],.007,.007,9);
  }
  const air=group(root,"breathing apparatus",[.327,-.49,.107]);
  box(air,p.jade,[0,0,0],[.075,.101,.097],.011);
  rod(air,p.steel,[0,.051,0],[0,.076,0],.02,.02,18);
  line(air,p.rubber,[[0,.07,0],[-.035,.106,.013],[-.087,.124,-.069],
    [-.094,.107,-.13],[-.121,.126,-.197]],.012,12,5);
  for(let i=0;i<7;i++){
    const z=-.192+i*.009;
    ring(air,p.trim,[-.12+(z+.197)*.34,.126-(z+.197)*.264,z],.012,.00137,13);
  }
  chart.plate(air,"КИСЛОРОД",[0,.006,.0493],.069,.018,undefined,panelBlue);
}

function flyingControls(root:T.Group,p:Panel,chart:FlagonLabels){
  const base=group(root,"control pedestal",[0,-.884,-.318]);
  box(base,p.face,[0,-.012,0],[.157,.053,.153],.011);
  for(let i=0;i<5;i++){
    const g=ring(base,p.rubber,[0,.008+i*.011,0],.065-i*.0045,.007,27);
    g.rotation.x=Math.PI/2;
  }
  const stick=group(base,"stick pivot");
  rod(stick,p.dark,[0,.018,0],[0,.276,.035],.034,.024,22);
  rod(stick,p.steel,[0,.252,.032],[0,.303,.031],.031,.03,22);
  // The asymmetric black grip carries a red pushbutton, ribbed trim
  // control and a forward brake lever. The handle follows the live column.
  const grip=group(stick,"hand grip",[0,.307,.031]);
  rod(grip,p.night,[0,-.013,-.003],[0,.121,-.016],.031,.037,26);
  for(let k=0;k<9;k++){
    const y=.014+.0093*k;
    const q=ring(grip,p.rubber,[0,y,-.005-.098*y],.031+.0034*k/9,.0021,26);
    q.rotation.x=Math.PI*.5-.101;
  }
  box(grip,p.night,[0,.136,-.009],[.102,.063,.071],.018);
  box(grip,p.dark,[.025,.169,-.014],[.059,.031,.064],.009);
  rod(grip,p.alloy,[-.038,.126,.034],[-.038,.126,.044],.019,.018,18);
  bulb(grip,p.lever,[-.038,.126,.046],[.014,.014,.009],14);
  const hat=group(grip,"trim hat",[.022,.158,.026]);
  rod(hat,p.dark,[0,0,0],[0,0,.028],.01,.006,14);
  bulb(hat,p.cream,[0,0,.028],[.013,.013,.009],14);
  for(const d of [-1,1]){
    box(hat,p.steel,[.007*d,0,.035],[.001,.009,.001]);
    rod(grip,p.steel,[.035*d,.096,-.014],[.031*d,.066,-.063],.004,.004,9);
  }
  rod(grip,p.nickel,[-.032,.065,-.066],[.032,.065,-.066],.006,.006,13);
  for(const s of [-1,1]){
    const pedal=group(root,"rudder pedal",[s*.149,-.761,-.753]);
    pedal.userData.side=s;
    rod(root,p.dark,[s*.139,-.899,-.786],[s*.149,-.764,-.768],.012,.014,13);
    box(pedal,p.steel,[0,0,0],[.138,.127,.021],.011);
    for(let j=0;j<8;j++)box(pedal,p.dark,[0,-.048+j*.013,.011],[.112,.005,.006],.001);
    box(pedal,p.night,[0,-.056,.024],[.142,.016,.046],.004);
    for(const x of [-.053,.053])fastener(pedal,p,[x,.05,.012]);
    chart.plate(pedal,s<0?"ЛЕВ":"ПРАВ",[0,.077,0],.048,.013);
  }
}

function controlPanel(main:T.Group,p:Panel,chart:FlagonLabels){
  const gear=group(main,"gear quadrant",[-.337,-.375,.022]);
  box(gear,p.dark,[0,0,-.008],[.145,.085,.018],.005);
  const handle=group(gear,"undercarriage lever",[-.018,.006,.006]);
  rod(handle,p.steel,[0,0,0],[0,-.017,.046],.006,.009,14);
  rod(handle,p.cream,[-.02,-.018,.047],[.02,-.018,.047],.015,.015,20);
  chart.plate(gear,"ШАССИ",[-.024,.029,.003],.069,.013);
  chart.plate(gear,"ВЫП.",[.042,-.018,.003],.039,.011);
  adjuster(gear,p,[.041,.009,.006],.011,.014);
  const emergency=group(main,"emergency gate",[-.371,-.456,.015]);
  rod(emergency,p.steel,[0,0,0],[0,0,.027],.019,.018,18);
  rod(emergency,p.lever,[0,-.023,.029],[0,.023,.029],.008,.008,17);
  chart.plate(emergency,"АВАР.",[0,.037,.003],.046,.011);
  const board=group(main,"three leg indicator",[-.307,-.301,.011]);
  box(board,p.dark,[0,0,-.011],[.126,.073,.021],.006);
  for(const [id,tag,x,y] of [["NOSE","ПЕР",0,.021],["PORT","ЛЕВ",-.031,-.001],
    ["STBD","ПРАВ",.031,-.001],["FLAPS","ЗАКР",-.029,-.022],["BRAKE","ЩИТ",.029,-.022]] as const)
    chart.annunciator(board,p,id,tag,[x,y,.007],.051,.015,2);
  const warning=group(main,"warning strip",[cautions.x,cautions.y,.007]);
  box(warning,p.night,[0,0,-.019],[cautions.width,.196,.039],.009);
  const tags:[string,string,number][]=[
    ["FIRE_L","ПОЖАР Л",0],["FIRE_R","ПОЖАР П",0],["OIL_L","МАСЛО Л",0],["OIL_R","МАСЛО П",0],
    ["HYD_L","ГИДРО I",1],["HYD_R","ГИДРО II",1],["GEN_L","ГЕН Л",1],["GEN_R","ГЕН П",1],
    ["FUEL","ТОПЛИВО",1],["BUS","СЕТЬ",1],["CABIN","КАБИНА",0],["GYRO","ГИРО",1],
    ["JET_L","УПС Л",2],["JET_R","УПС П",2],["BLW","ФОРСАЖ",1],["HOT","ОБОГРЕВ",2],
    ["LIGHT","ФАРЫ",2],["PARK","СТОЯН.",1],["STALL","УГОЛ",0],["G","ПЕРЕГР.",0]
  ];
  for(const [j,[id,label,tint]] of tags.entries()){
    const [x,y]=cautions.at(j);
    chart.annunciator(warning,p,id,label,[x,y,.0045],cautions.tile,.013,tint);
  }
  chart.annunciator(main,p,"HOOD","ФОНАРЬ",[-.275,-.241,.013],.068,.015);
  const release=group(main,"canopy release",[.366,-.561,.047]);
  box(release,p.blue,[0,0,-.017],[.093,.133,.038],.012);
  box(release,p.night,[0,0,.005],[.047,.092,.009],.005);
  const arm=group(release,"switch canopyOpen");
  rod(arm,p.steel,[0,0,0],[0,-.018,.034],.007,.007,11);
  box(arm,p.lever,[0,-.023,.039],[.074,.016,.017],.006);
  chart.plate(release,"ФОНАРЬ",[0,.049,.006],.08,.014);
}

function consolePanels(root:T.Group,p:Panel,chart:FlagonLabels){
  const left=group(root,"left console",[-.327,-.466,-.127]);
  const right=group(root,"right console",[.327,-.466,-.127]);
  for(const [side,owner] of [[-1,left],[1,right]] as const){
    owner.rotation.set(-Math.PI/2+.093,.0,side*.047);
    box(owner,p.blue,[0,0,-.074],[.198,.979,.147],.014);
    for(let j=0;j<6;j++){
      const at=.409-.162*j;
      box(owner,p.night,[0,at,.004],[.178,.151,.016],.006);
      for(const x of [-.077,.077])for(const y of [at-.064,at+.064])
        fastener(owner,p,[x,y,.013]);
    }
    for(const x of [-.092,.092])rod(owner,p.alloy,[x,-.449,.008],[x,.473,.008],.0038,.0038,11);
  }
  for(const [key,text,x] of [["battery","АККУМ.",-.047],["engine0","ЛЕВ.",.0],["engine1","ПРАВ.",.047]] as const)
    guard(left,p,chart,key,text,[x,.408,.014],key!=="battery");
  chart.plate(left,"ЗАПУСК ДВИГАТЕЛЕЙ",[0,.462,.014],.119,.016);
  const throttle=group(root,"power quadrant",[-.321,-.514,-.146]);
  box(throttle,p.face,[0,.027,0],[.159,.066,.36],.017);
  for(const [i,x] of [-.031,.031].entries()){
    box(throttle,p.night,[x,.062,-.026],[.024,.008,.274],.004);
    const lever=group(throttle,"throttle lever",[x,.037,0]);lever.userData.engine=i;
    rod(lever,p.steel,[0,0,0],[0,.126,0],.006,.008,14);
    box(lever,p.dark,[0,.137,0],[.047,.043,.075],.012);
    box(lever,p.trim,[0,.158,0],[.043,.014,.069],.005);
    for(let j=0;j<6;j++)box(lever,p.night,[0,.166,-.023+.0093*j],[.041,.003,.003]);
    const cap=chart.plate(lever,i?"П":"Л",[0,.139,.038],.027,.018);
    cap.rotation.x=-.084;
    for(const s of [-1,1])
      rod(throttle,p.brass,[x+s*.017,.066,-.127],[x+s*.017,.066,.146],.002,.002,8);
  }
  const layout:[number,string][]=[[.246,"РЕЖИМ"],[-.204,"МАЛЫЙ ГАЗ"]];
  for(const [y,lbl] of layout)chart.plate(left,lbl,[0,y,.077],.11,.012);
  const flap=group(root,"flap selector",[-.31,-.452,.15]);
  rod(flap,p.nickel,[0,0,0],[0,.069,0],.005,.007,12);
  box(flap,p.cream,[0,.078,0],[.066,.022,.028],.006);
  const brake=group(root,"speed brake lever",[-.393,-.45,.157]);
  rod(brake,p.steel,[0,0,0],[0,.081,0],.006,.006,13);
  bulb(brake,p.lever,[0,.082,0],[.023,.023,.023],14);
  chart.plate(left,"ЗАКРЫЛКИ    ЩИТКИ",[0,-.352,.016],.143,.013);
  const keys:[string,string][][]=[
    [["backlight","ПРИБ."],["navigationLights","БАНО"],["landingLights","ПОС."],["taxiLights","РУЛ."]],
    [["vent","ВЕНТ."],["windowHeat","СТЕКЛО"],["radar","РЛС"],["lampTest","ТАБЛО"]],
    [["assist","ЛИМИТ"],["level","ГОРИЗ."],["parking","ТОРМОЗ"],["armed","ГЛАВ."]]
  ];
  for(const [j,row] of keys.entries()){
    const y=.399-.162*j;
    for(let k=0;k<4;k++)guard(right,p,chart,row[k][0],row[k][1],[-.058+.039*k,y,.013]);
    chart.plate(right,["ОСВЕЩЕНИЕ","ОБОРУДОВАНИЕ","УПРАВЛЕНИЕ"][j],[0,y+.051,.014],.134,.013);
  }
  for(let j=3;j<6;j++){
    const y=.413-j*.162;
    const labels=[["УКВ","СВЯЗЬ"],["АРК","КУРС"],["КАНАЛ","ЗВУК"]][j-3];
    for(const [i,x] of [-.042,.042].entries()){
      adjuster(right,p,[x,y,.014],.023,.029,i);
      chart.plate(right,labels[i],[x,y+.043,.015],.059,.013,undefined,panelBlue);
      for(let k=0;k<=12;k++){
        const phi=(k-6)*.326;
        const v=box(right,p.cream,[x+.032*Math.sin(phi),y+.032*Math.cos(phi),.0147],[.001,.004,.001]);
        v.rotation.z=-phi;
      }
    }
  }
  for(let j=0;j<3;j++){
    const x=-.377+.047*j;
    const gate=group(root,"breaker guard",[x,-.428,.324]);
    box(gate,p.nickel,[0,0,0],[.038,.021,.066],.005);
    for(const side of [-1,1])box(gate,p.night,[0,.019,side*.014],[.017,.023,.019],.002);
  }
}

export class FlagonCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="Su-15TM cockpit";
    const p=new FlagonPalette(),chart=new FlagonLabels();
    pressureTub(this.root,p);
    glasswork(this.root,p,true);
    const main=flightPanel(this.root,p,chart);
    controlPanel(main,p,chart);
    consolePanels(this.root,p,chart);
    flyingControls(this.root,p,chart);
    oxygenAndSeat(this.root,p,chart);
    batch(this.root);
  }
}
