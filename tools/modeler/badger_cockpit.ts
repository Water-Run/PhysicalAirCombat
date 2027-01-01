// SPDX-License-Identifier: GPL-3.0-or-later
// Dual flight stations. The six-screen layout is a family approximation.
// Screen contents, hands and both columns are driven by native telemetry.
import {harness} from "./harness";
import * as T from "three";
import {box,bulb,canvas,color,disc,group,line,mesh,rect,ring,rod,sectionPoint,station as sectionAt,surface,texture,type Station,type V} from "./geometry";
import {named,legend} from "./firebird_finish";
import type {BadgerPaint} from "./badger_finish";
import shape from "../../data/shells/H-6N.json";
import {pedestalPanel,rearFrame,sidePanel} from "./badger_fittings";

function caption(parent:T.Group,label:string,pos:V,w:number,h:number){
  const plate=legend(label,Math.max(112,Math.ceil(w*38/h)),42,"#e7e8d8","#273433");
  rect(parent,plate,pos,w,h);
}
function dial(parent:T.Group,p:BadgerPaint,face:string,key:string,at:V,r:number,max:number){
  const d=group(parent,"standby "+key,at);
  rod(d,p.trim,[0,0,-.011],[0,0,.012],r*1.094,r*1.087,32);
  const c=canvas(256,256);c.translate(128,128);
  c.fillStyle="#101819";c.fillRect(-128,-128,256,256);
  c.fillStyle="#e3e6da";c.textAlign="center";
  c.font="bold 18px Noto Sans SC";c.fillText(face,0,44);
  for(let i=0;i<=40;i++){
    const a=(i/40-.5)*Math.PI*1.444;
    c.save();c.rotate(a);c.fillRect(-1.3,-122,2.6,i%5?9:17);c.restore();
    if(i%5===0){
      c.font="bold 16px Arial";c.fillText(String(Math.round(max*i/40)),Math.sin(a)*85,-Math.cos(a)*85+6);
    }
  }
  const mat=named(new T.MeshStandardMaterial({map:texture(c,6),roughness:.75}),"engraving");
  disc(d,mat,[0,0,.013],r,36);
  ring(d,p.steel,[0,0,.014],r*.998,.00121,36);
  d.userData.pointers=[{key,x:0,y:0,z:.016,r,lo:0,hi:max,mech:key==="ias"||key==="alt",
    dual:false,cyclic:false,sweep:259.92}];
  const glass=p.glass.clone();glass.opacity=.055;
  disc(d,glass,[0,0,.021],r,36);
}
function display(parent:T.Group,p:BadgerPaint,slot:string,label:string,x:number,active:boolean){
  const d=group(parent,"display "+slot,[x,.0,.043]);
  box(d,p.rubberSeal,[0,0,-.012],[.256,.265,.035],.011);
  box(d,p.black,[0,0,.009],[.241,.249,.008],.004);
  const screen=active?named(color("#18302e",.214,.093),slot):p.rubberSeal;
  rect(d,screen,[0,0,.014],.208,.208);
  if(!active)return;
  for(const sign of [-1,1]){
    for(let key=0;key<6;key++){
      const offset=(key-2.5)*.035;
      box(d,p.console,[sign*.113,offset,.017],[.013,.023,.009],.003);
      box(d,p.pale,[sign*.113,offset,.022],[.006,.002,.001]);
      box(d,p.console,[offset,sign*.115,.017],[.024,.014,.009],.003);
      box(d,p.pale,[offset,sign*.115,.022],[.007,.002,.001]);
    }
    for(const edge of [-1,1]){
      rod(d,p.rim,[edge*.114,sign*.115,.014],[edge*.114,sign*.115,.023],.005,.004,10);
      box(d,p.black,[edge*.114,sign*.115,.023],[.001,.005,.001]);
    }
  }
  caption(d,label,[0,.143,.014],.162,.021);
  rod(d,p.carbon,[.102,-.147,.006],[.102,-.147,.024],.013,.011,16);
  box(d,p.pale,[.102,-.14,.024],[.002,.007,.001]);
}
function yoke(station:T.Group,p:BadgerPaint){
  const column=group(station,"control column",[0,-.298,-.461]);
  rod(column,p.console,[0,0,.005],[0,.768,-.056],.043,.033,28);
  for(let j=0;j<9;j++){
    const q=.009+.013*j;
    rod(column,p.rubber,[0,q,-.099*q],[0,q+.01,-.099*q],.061-.0017*j,.057-.0017*j,20);
  }
  rod(column,p.wall,[0,.744,-.06],[0,.8,-.071],.043,.044,20);
  rod(column,p.steel,[0,.792,-.064],[0,.792,.044],.025,.023,22);
  const wheel=group(column,"control wheel",[0,.792,.036]);
  box(wheel,p.carbon,[0,0,.016],[.092,.076,.052],.016);
  box(wheel,p.dark,[0,0,.046],[.058,.041,.012],.007);
  for(const side of [-1,1]){
    line(wheel,p.rubberSeal,[[side*.029,-.014,.019],[side*.102,-.063,.034],
      [side*.144,-.048,.048],[side*.15,.02,.046],[side*.139,.083,.023]],.0148,13,3);
    rod(wheel,p.carbon,[side*.15,-.02,.046],[side*.144,.059,.036],.0171,.019,18);
    box(wheel,p.black,[side*.137,.079,.027],[.049,.042,.049],.009);
    bulb(wheel,side<0?p.maroon:p.trim,[side*.132,.088,.054],[.009,.009,.006]);
    box(wheel,p.pale,[side*.142,.058,.054],[.016,.002,.001]);
  }
}
function pedals(station:T.Group,p:BadgerPaint){
  for(const side of [-1,1]){
    const pedal=group(station,"rudder pedal",[side*.156,-.277,-.828]);
    rod(pedal,p.rim,[0,.009,.016],[0,.117,-.009],.018,.021,13);
    rod(pedal,p.steel,[-.056,.12,.011],[.056,.12,.011],.012,.012,16);
    box(pedal,p.bare,[0,.161,-.005],[.119,.154,.029],.011).rotation.x=-.218;
    for(let j=0;j<7;j++)box(pedal,p.dark,[0,.118+.016*j,.023-j*.0037],[.091,.005,.003]);
  }
}
function chair(station:T.Group,p:BadgerPaint,inside:boolean,command=false){
  const anchor=group(station,command?"ejection seat":"seat frame",[0,shape.eye[1],.045]);
  const root=group(anchor,"armature",[0,-shape.eye[1],-.045]);
  box(root,p.rim,[0,-.128,.044],[.411,.291,.382],.031);
  box(root,p.canvasSeat,[0,.08,.041],[.476,.133,.491],.042);
  box(root,p.canvasSeat,[0,.47,.305],[.486,.794,.128],.044).rotation.x=.098;
  box(root,p.rubber,[0,.953,.37],[.312,.234,.136],.035);
  for(const side of [-1,1]){
    box(root,p.rim,[side*.23,.474,.342],[.025,.839,.042],.008).rotation.x=.098;
    box(root,p.trim,[side*.248,.328,.149],[.051,.049,.338],.013);
    line(root,p.lining,[[side*.149,.824,.248],[side*.138,.497,.205],
      [side*.163,.236,.182],[side*.163,.168,-.081]],.022,7,1);
  }
  for(const s of [-1,1]){
    rod(root,p.steel,[s*.212,-.24,.291],[s*.212,.914,.393],.019,.015,12);
    for(let k=0;k<5;k++)box(root,p.dark,[s*.232,.078+.178*k,.293+.019*k],[.024,.046,.037],.005);
    box(root,p.trim,[s*.248,.351,.093],[.053,.021,.187],.006);
  }
  // Both front eye points must be unobstructed when the view changes seats.
  if(inside)return;
  // Four positions are a documented K-family approximation. Only the
  // left front chair and occupant are released by the player command.
  const head=group(station,command?"crew member":"seated crew",[0,shape.eye[1],.045]);
  const crew=group(head,"flight suit",[0,-shape.eye[1],-.045]);
  const trunk=bulb(crew,p.canvasSeat,[0,.497,.096],[.211,.351,.156]),thighs:T.Mesh[]=[];
  bulb(crew,p.cream,[0,.959,.065],[.102,.141,.119]);
  bulb(crew,p.grey,[0,1.021,.099],[.127,.149,.147]);
  bulb(crew,p.dark,[0,1.025,-.019],[.119,.047,.083]);
  for(const side of [-1,1]){
    const rootX=side*.172;
    rod(crew,p.canvasSeat,[rootX,.687,.072],[side*.221,.426,-.047],.056,.063,18);
    rod(crew,p.canvasSeat,[side*.221,.426,-.047],[side*.156,.412,-.315],.062,.047,18);
    // Shoulder, elbow and knee close the ends of the sleeves and trouser legs.
    bulb(crew,p.canvasSeat,[rootX,.687,.072],[.057,.057,.057]);
    bulb(crew,p.canvasSeat,[side*.221,.426,-.047],[.063,.063,.063]);
    bulb(crew,p.canvasSeat,[side*.15,.174,-.359],[.077,.077,.077]);
    bulb(crew,p.rubber,[side*.149,.412,-.348],[.052,.049,.063]);
    bulb(crew,p.trim,[side*.116,.963,.06],[.023,.059,.047]);
    thighs.push(rod(crew,p.canvasSeat,[side*.122,.183,.025],[side*.15,.174,-.359],.074,.077,16));
    rod(crew,p.canvasSeat,[side*.15,.174,-.359],[side*.158,-.199,-.667],.066,.054,16);
    box(crew,p.rubber,[side*.158,-.218,-.69],[.099,.136,.224],.029);
  }
  harness(crew,trunk,thighs,{webbing:p.wall,metal:p.bare},{back:.241,pan:.147,half:.016});
  bulb(crew,p.rubber,[0,.951,-.041],[.064,.059,.056]);
  line(crew,p.trim,[[.015,.934,-.061],[.045,.865,-.092],[.179,.774,-.117],
    [.204,.626,-.033],[.238,.377,-.091]],.012,9,3);
}

function keyboard(root:T.Group,p:BadgerPaint){
  // One legend atlas for the keycaps. The legends identify controls
  // only and do not synthesize frequency, heading or mission data.
  const c=canvas(640,480);
  c.textAlign="center";
  c.textBaseline="middle";
  c.font="bold 40px Noto Sans SC";
  const lines=[["航路","1","2","3","定位"],["修正","4","5","6","高度"],
    ["时间","7","8","9","速度"],["航向","−","0",".","距离"],["取消","←","→","清除","确认"]];
  for(const [j,row] of lines.entries())for(const [i,label] of row.entries()){
    const x=i*128,y=j*96;
    c.fillStyle=i===0||i===4?"#353f44":"#243139";
    c.fillRect(x,y,128,96);
    c.fillStyle="#e8ebcf";c.fillText(label,x+64,y+48,111);
  }
  const paint=new T.MeshStandardMaterial({map:texture(c,6),roughness:.82,metalness:.057});
  for(let i=0;i<5;i++)for(let j=0;j<5;j++){
    const x=-.163+.079*i,z=.137+.061*j;
    box(root,p.trim,[x,.3,z],[.071,.022,.048],.006);
    const key=rect(root,paint,[x,.3115,z],.06,.039);
    key.rotation.x=-Math.PI/2;
    const uv=key.geometry.attributes.uv;
    for(let k=0;k<uv.count;k++)uv.setXY(k,(i+.016+.968*uv.getX(k))/5,
      1.-(j+.984-.968*uv.getY(k))/5);
  }
}

function centreConsole(root:T.Group,p:BadgerPaint,z:number){
  const console=group(root,"centre console",[0,.114,z-.081]);
  box(console,p.console,[0,0,0],[.471,.536,1.202],.04);
  box(console,p.carbon,[0,.274,-.064],[.447,.027,1.035],.011);
  for(const [index,side] of [-1,1].entries()){
    const x=side*.046;
    box(console,p.black,[x,.291,-.112],[.071,.013,.343],.006);
    const lever=group(console,"throttle lever",[x,.292,-.112]);
    lever.userData.engine=index;
    rod(lever,p.rim,[0,0,0],[0,.174,0],.013,.015,14);
    rod(lever,p.black,[-.036,.18,0],[.036,.18,0],.029,.029,20);
    box(lever,p.pale,[0,.2,.023],[.038,.003,.005]);
    for(let j=0;j<9;j++)box(console,p.pale,[side*.092,.293,-.248+.033*j],
      [j%2?.011:.021,.002,.004]);
  }
  const flap=group(console,"flap selector",[.168,.289,-.206]);
  rod(flap,p.bare,[0,0,0],[0,.134,0],.012,.012,12);
  box(flap,p.pale,[0,.133,0],[.059,.037,.085],.013);
  pedestalPanel(console,p);
  keyboard(console,p);
  for(const [i,label] of ["慢车","巡航","额定"].entries()){
    const tab=group(console,"quadrant index",[.124,.295,.012-i*.126]);
    tab.rotation.x=-Math.PI/2;
    caption(tab,label,[0,0,.002],.041,.019);
  }
  for(let i=0;i<6;i++)for(const s of [-1,1]){
    const x=s*.208,z=-.5+i*.18;
    rod(console,p.steel,[x,.286,z],[x,.294,z],.004,.004,10);
    box(console,p.black,[x,.295,z],[.006,.001,.001]).rotation.y=i*.436;
  }
  const trim=group(console,"pitch trim",[-.169,.294,-.171]);
  rod(trim,p.trim,[-.021,.017,0],[.021,.017,0],.097,.097,32);
  ring(trim,p.bare,[-.021,.017,0],.089,.007,28).rotation.y=Math.PI/2;
}
export function flightCrew(parent:T.Group,p:BadgerPaint,inside:boolean){
  const root=group(parent,"flight deck");
  const z=shape.eye[2];
  box(root,p.lining,[0,-.34,z+.49],[1.928,.07,3.083]);
  box(root,p.console,[0,-.027,z-.955],[1.94,.638,.102],.042);
  box(root,p.black,[0,.678,z-.951],[1.905,.173,.121],.047);
  for(const side of [-1,1]){
    box(root,p.lining,[side*1.164,.163,z-.004],[.056,.912,1.763],.024);
    box(root,p.trim,[side*1.097,.648,z-.326],[.1,.082,1.142],.021);
  }
  // A curved pressure frame closes the upper corners behind the crew.
  const end=sectionAt(shape.barrel as Station[],z+1.919);
  const positions=[0.,.133,end[0]],uv=[.5,.5],indices:number[]=[];
  for(let i=0;i<88;i++){
    const angle=Math.PI*i/44;
    positions.push(...sectionPoint(end,angle));
    uv.push(.5+.5*Math.sin(angle),.5+.5*Math.cos(angle));
    indices.push(0,i+1,(i+1)%88+1);
  }
  mesh(root,surface(positions,uv,indices),p.lining);
  for(const side of [-1,1]){
    box(root,p.console,[side*.339,.494,z+1.885],[.051,1.582,.058],.008);
    box(root,p.wall,[side*.789,.422,z+1.885],[.644,1.206,.042],.008);
    line(root,p.trim,[[side*.463,.086,z+1.847],[side*.468,.119,z+1.772],[side*.468,.697,z+1.772],[side*.463,.718,z+1.847]],.012,9,3);
  }
  box(root,p.console,[0,1.374,z+.277],[.474,.117,1.653],.038);
  for(const [idx,sign] of [-1,1].entries()){
    const lateral=sign*Math.abs(shape.eye[0]);
    const station=group(root,idx===0?"captain":"second pilot",[lateral,0,z]);
    chair(station,p,inside,idx===0);
    const back=group(root,"rear station",[lateral,0,z+1.31]);
    chair(back,p,inside);
    const board=group(back,"rear display bank",[0,.247,0]);
    if(inside){
      rearFrame(back,p,sign);
      const tray=group(back,"rear data terminal",[0,.151,-.736]);
      keyboard(tray,p);
    }
    box(board,p.console,[0,.175,-.69],[.756,.142,.114],.012);
    box(board,p.trim,[0,.502,-.682],[.764,.493,.108],.029);
    for(const flank of [-1,1]){
      box(board,p.carbon,[flank*.179,.534,-.615],[.329,.273,.057],.014);
      box(board,p.dark,[flank*.179,.534,-.583],[.283,.236,.01],.006);
      if(inside){
        // Repeater arrangement is an estimate. The pages use actual
        // aircraft state, including the power dependency.
        const region=sign<0?(flank<0?"checks":"tape"):(flank<0?"alpha_g":"eagle_repeat");
        const page=named(color("#131917",.363,.097),region);
        rect(board,page,[flank*.179,.534,-.576],.235,.232);
        for(const k of [-1,1])for(let j=0;j<6;j++){
          box(board,p.rim,[flank*.179+k*.13,.443+j*.034,-.575],[.013,.022,.01],.002);
          box(board,p.pale,[flank*.179+k*.13,.443+j*.034,-.569],[.007,.002,.001]);
        }
      }
      for(let j=-2;j<=2;j++){
        const x=flank*.179+j*.057;
        box(board,p.rim,[x,.359,-.613],[.051,.031,.025],.004);
        if(inside)caption(board,["选择","增加","减小","复位","确认"][j+2],[x,.359,-.6],.037,.014);
      }
    }
    const panel=group(station,"instrument board",[0,.512,-.842]);
    panel.rotation.x=-.126;
    box(panel,p.console,[0,-.028,-.019],[.918,.558,.112],.021);
    box(panel,p.black,[0,.266,-.051],[.918,.042,.327],.019);
    box(panel,p.carbon,[0,.254,.092],[.915,.031,.037],.009);
    display(panel,p,"primary","姿态     空速",-.28,inside);
    display(panel,p,"rpm_pair","航向     航路",0,inside);
    display(panel,p,"powerplant","发动机   左     右",.28,inside);
    if(inside){
      yoke(station,p);
      pedals(station,p);
      for(const [key,title,x,hi] of [["ias","空速",-.333,12],["alt","高度",-.229,160],
          ["rpm0","左转速",.22,120],["rpm1","右转速",.33,120]] as const)
        dial(panel,p,title,key,[x,-.209,.049],.042,hi);
      const lights=named(color("#2b3429"),"alerts");
      // Put the annunciator strip above the screen. The yoke concealed
      // the centre of the strip on the lower standby-instrument row.
      box(panel,p.dark,[0,.181,.054],[.238,.057,.012],.004);
      rect(panel,lights,[0,.181,.061],.206,.046);
      box(panel,p.trim,[0,-.205,.042],[.262,.07,.016],.007);
      for(let n=0;n<5;n++){
        const x=(n-2)*.048;
        rod(panel,p.carbon,[x,-.207,.049],[x,-.207,.077],.015,.013,14);
        box(panel,p.pale,[x,-.201,.078],[.002,.009,.002]);
      }
      for(let j=0;j<14;j++){
        const x=.057*(j-6.5);
        if(Math.abs(x)<.134)continue;
        box(panel,p.trim,[x,.192,.049],[.039,.031,.012],.003);
        box(panel,p.pale,[x,.192,.056],[.012,.002,.002]);
      }
      // Glare shield, demister slots, frame fasteners and the raised
      // legends are geometry so their occlusion follows the pilot eye.
      for(let j=0;j<22;j++){
        const x=(j-10.5)*.038;
        box(panel,p.carbon,[x,.288,-.049],[.025,.003,.109],.001);
        box(panel,p.rubberSeal,[x,.29,-.049],[.016,.002,.091],.0008);
      }
      for(const edge of [-1,1]){
        for(let j=0;j<6;j++){
          const x=edge*.435,y=.146-.078*j;
          rod(panel,p.rim,[x,y,.032],[x,y,.041],.005,.005,10);
          box(panel,p.black,[x,y,.042],[.007,.001,.001]).rotation.z=.721*j;
        }
        const outlet=group(station,"demister",[edge*.329,.808,-1.025]);
        outlet.rotation.x=-1.15;
        box(outlet,p.trim,[0,0,0],[.245,.043,.045],.008);
        for(let k=-6;k<=6;k++)box(outlet,p.black,[k*.016,0,.024],[.009,.027,.003]);
      }
      sidePanel(station,p,sign);
    }
  }
  if(!inside)return;
  centreConsole(root,p,z);
  const central=group(root,"gear pedestal",[0,.514,z-.823]);
  box(central,p.console,[0,0,0],[.218,.583,.126],.024);
  const lever=group(central,"undercarriage lever",[.026,-.027,.081]);
  rod(lever,p.bare,[0,0,0],[0,-.113,.035],.013,.014,14);
  rod(lever,p.pale,[-.032,-.118,.038],[.032,-.118,.038],.035,.035,24);
  caption(central,"起 落 架",[0,.146,.065],.142,.031);
  for(const [i,[x,y]] of [[0,.093],[-.041,.059],[.041,.059]].entries()){
    const lamp=named(color("#15231e"),"gear leg "+i);
    rod(central,p.carbon,[x,y,.061],[x,y,.069],.021,.019,19);
    disc(central,lamp,[x,y,.07],.012,19);
  }
  box(central,p.rubber,[.026,-.043,.067],[.024,.128,.009],.004);
  caption(central,"收",[-.041,.012,.067],.017,.017);
  caption(central,"放",[-.041,-.107,.067],.017,.017);
  const overhead=group(root,"overhead switch rack",[0,1.298,z-.057]);
  overhead.rotation.x=Math.PI*.5;
  box(overhead,p.console,[0,-.117,-.016],[.472,.783,.04],.011);
  box(overhead,p.dark,[0,.154,.004],[.458,.122,.011],.004);
  for(const s of [-1,1]){
    box(overhead,p.rim,[s*.227,-.143,.006],[.009,.63,.01]);
    for(let j=0;j<6;j++)rod(overhead,p.dark,[s*.226,.1-j*.109,.01],[s*.226,.1-j*.109,.015],.0035,.0035,10);
    line(root,p.trim,[[s*.224,1.357,z+.564],[s*.492,1.354,z+.541],[s*.642,1.185,z+.57],[s*.697,1.014,z+.606]],.016,7,3);
    line(root,p.rubberSeal,[[s*.187,1.408,z+.77],[s*.212,1.446,z+1.11],[s*.308,1.396,z+1.796],[s*.371,1.173,z+1.847]],.012,7,4);
  }
  for(const [j,label] of ["电源","左发","右发","发电机","着陆灯","滑行灯"].entries()){
    const x=(j-2.5)*.074;
    caption(overhead,label,[x,.177,.011],.067,.022);
    const action=["battery","engine0","engine1","generator","landingLights","taxiLights"][j];
    const toggle=group(overhead,"switch "+action,[x,.133,.009]);
    rod(toggle,p.bare,[0,0,0],[0,0,.031],.006,.009,10);
    bulb(toggle,p.pale,[0,0,.033],[.01,.01,.011]);
    for(let i=0;i<7;i++){
      const y=-.078-.065*i;
      box(overhead,p.black,[x,y,.003],[.057,.044,.012],.006);
      for(const side of [-1,1]){
        const xx=x+side*.016;
        rod(overhead,p.rim,[xx,y,.009],[xx,y,.015],.011,.009,12);
        rod(overhead,p.trim,[xx,y,.015],[xx,y,.026],.007,.007,12);
        box(overhead,p.pale,[xx,y,.026],[.007,.001,.001]);
      }
    }
    for(const side of [-1,1]){
      const a=x+side*.03;
      rod(overhead,p.steel,[a,.105,.006],[a,.105,.03],.004);
      rod(overhead,p.steel,[a,.149,.006],[a,.149,.03],.004);
      rod(overhead,p.steel,[a,.105,.03],[a,.149,.03],.004);
    }
  }
}
