// SPDX-License-Identifier: GPL-3.0-or-later
import * as T from "three";
import {j7Glazing} from "./chengdu_glass";
import {batch,box,bulb,canvas,clamp,color,disc,group,line,mesh,quad,randomSource,
        rect,ring,rod,sectionPoint,surface,texture,unlit,type Paint,type Station,type V} from "./geometry";
import {crownProfile} from "./crown";
import {glazing as hoods} from "./sections";
import type {PlayerId} from "./livery";
import {Instruments3D,text} from "./instruments";
import {Sight} from "./sight";
import {eagleCanopy} from "./eagle_canopy";
import {aftBay,eagleSeat} from "./eagle_seat";
import fleet from "../../data/fleet.json";
import type {Instruments} from "./state";

type Indicator=(s:Instruments)=>boolean;
type FrameUpdate=(s:Instruments)=>void;
const signs=[-1,1];

class Trim {
  readonly shell:T.MeshStandardMaterial;
  readonly rubber=color("#191b1b",.914,.031);
  readonly panel=color("#303336",.772,.14);
  readonly black=color("#101419",.77,.096);
  readonly ink=color("#e1e4d9",.534,.07);
  readonly alloy=color("#939789",.454,.664);
  readonly steel=color("#6e777a",.375,.672);
  readonly blue=color("#446577",.816,.173);
  readonly leather=color("#463e32",.898,.04);
  readonly red=color("#c0351b",.52,.2);
  readonly orange=color("#de702a",.563,.07);
  readonly yellow=color("#efad2c",.532,.16);
  readonly stripes:T.MeshStandardMaterial;
  readonly cable=color("#2d2b29",.651,.276);
  readonly knob=color("#46494b",.6,.276);
  readonly words:T.MeshBasicMaterial;
  private readonly plates=canvas(2048,1024);
  private next=0;
  private readonly slots=new Map<string,number>();

  constructor(readonly mig:boolean,readonly chinese=false,readonly eagle=false){
    this.shell=color(mig?"#75868b":chinese?"#5e767b":"#a8adb0",.524,.31);
    const noise=canvas(512,512);
    const bytes=noise.createImageData(512,512);
    const rand=randomSource(4644);
    for(let i=0;i<bytes.data.length;i+=4){
      const grey=135+rand()*91;
      bytes.data.set([grey,grey,grey,255],i);
    }
    noise.putImageData(bytes,0,0);
    for (let i=0;i<380;++i) {
      noise.strokeStyle="#efeaeb8a";
      const a=rand()*512,b=rand()*512;
      noise.beginPath();noise.moveTo(a,b);noise.lineTo(a-3+rand()*12,b-1+rand()*3);noise.stroke();
    }
    const grit=texture(noise);
    grit.colorSpace=T.NoColorSpace;
    for (const m of [this.shell,this.panel,this.black,this.rubber,this.knob,this.leather]){
      m.bumpMap=grit;
      m.bumpScale=m===this.leather?.004:.0014;
      m.roughnessMap=grit;
      m.userData.dynamic=true;
    }
    const strip=canvas(512,64);
    strip.fillStyle="#efb125";strip.fillRect(0,0,512,64);
    strip.fillStyle="#1f1b16";
    for(let i=0;i<9;i++){
      strip.beginPath();strip.moveTo(i*64-38,0);strip.lineTo(i*64-2,0);
      strip.lineTo(i*64+34,64);strip.lineTo(i*64-2,64);strip.fill();
    }
    this.stripes=new T.MeshStandardMaterial({map:texture(strip),roughness:.7,metalness:.14});
    this.words=new T.MeshBasicMaterial({map:texture(this.plates,8),toneMapped:false});
    this.words.name="legend";
  }

  plate(parent:T.Group,str:string,pos:V,w:number,h:number,fg="#d9ddce",bg="#1b1f22") {
    const key=str+fg+bg;
    let slot=this.slots.get(key);
    if(slot===undefined) {
      slot=this.next++;
      if(slot>=128) throw Error("Cockpit placard atlas full");
      this.slots.set(key,slot);
      const c=this.plates;
      c.save();c.translate(slot%8*256,Math.floor(slot/8)*64);
      c.fillStyle=bg; c.fillRect(0,0,256,64);
      const size=Math.min(46, Math.round(380/Math.max(3,str.length)));
      c.save();c.translate(128,32);
      c.scale(Math.min(4*h/w,245/(.69*size*str.length)),1);
      text(c,str,0,0,size,fg);c.restore();
      c.restore();this.words.map!.needsUpdate=true;
    }
    const plane=rect(parent,this.words,pos,w,h);
    const uv=plane.geometry.attributes.uv;
    for(let i=0;i<4;++i){
      uv.setXY(i,(slot%8+.007+uv.getX(i)*.986)/8,
        1-(Math.floor(slot/8)+.973-.946*uv.getY(i))/16);
    }
    return plane;
  }
}

function screw(g:T.Group,p:Trim,x:number,y:number,z:number,r=.0033) {
  rod(g,p.steel,[x,y,z-.0025],[x,y,z],r*1.19,r,8);
  box(g,p.black,[x,y,z+.0003],[r*1.6,r*.294,.0007]).rotation.z=x*70.37-y*89.2;
}

function moduleBox(g:T.Group,p:Trim,x:number,y:number,z:number,w:number,h:number,m:Paint=p.panel) {
  box(g,p.black,[x,y,z-.009],[w+.003,h+.003,.013],.003);
  box(g,m,[x,y,z-.004],[w,h,.008],.0023);
  for(const a of signs)for(const b of signs)screw(g,p,x+a*(w*.5-.006),y+b*(h*.5-.006),z+.0019,.0029);
}

function knob(g:T.Group,p:Trim,x:number,y:number,z:number,r=.011,light=false) {
  const m=light?p.ink:p.knob;
  rod(g,p.black,[x,y,z],[x,y,z+.004],r*1.21,r*1.21,16);
  rod(g,p.steel,[x,y,z+.004],[x,y,z+.01],r*1.053,r*.898,12);
  rod(g,m,[x,y,z+.009],[x,y,z+.024],r,r*.98,14);
  rod(g,light?p.ink:p.panel,[x,y,z+.024],[x,y,z+.0257],r*.91,r*.783,16);
  const rot=x*318.1+y*83.39;
  box(g,light?p.black:p.ink,[x-r*.439*Math.sin(rot),y+r*.439*Math.cos(rot),z+.026],
    [.0017,r*.932,.0009]).rotation.z=rot;
}

function toggle(g:T.Group,p:Trim,x:number,y:number,z:number,reversed=false,guard=false) {
  rod(g,p.black,[x,y,z],[x,y,z+.003],.008,.008,10);
  rod(g,p.alloy,[x,y,z+.003],[x,y,z+.006],.0061,.0054,6);
  rod(g,p.steel,[x,y,z+.006],[x,y+(reversed?-.009:.009),z+.023],.0018,.0031,7);
  bulb(g,p.alloy,[x,y+(reversed?-.009:.009),z+.023],[.0035,.0042,.0041],7);
  if (guard) {
    box(g,p.red,[x,y+.012,z+.014],[.016,.007,.033],.002);
    box(g,p.red,[x,y+.004,z+.029],[.017,.017,.006],.001);
  }
}

function keypad(g:T.Group,p:Trim,x:number,y:number,z:number) {
  const cols=p.mig?4:5,dx=p.mig?.017:.022;
  const w=p.mig?.178:.153;
  moduleBox(g,p,x,y,z,w,.135,p.black);
  const names=["1","2","3","A","4","5","6","B","7","8","9","C","CLR","0","ENT","D"];
  for(let j=0;j<4;++j) for(let i=0;i<cols;++i){
    const u=x+(i-1.5)*dx-(p.mig?.045:.016)+(i===4?.008:0);
    const v=y+.043-j*.022;
    box(g,p.knob,[u,v,z+.006],[dx*.835,.018,.011],.0025);
    const str=i===4?["COM","IFF","NAV","RTN"][j]:names[j*4+i];
    p.plate(g,str,[u,v,z+.0117],str.length===1?.012:.014,.012);
  }
  if(p.mig){
    for(let i=0;i<4;++i){
      const v=y+.043-i*.022;
      box(g,p.black,[x+.037,v,z+.004],[.076,.02,.01]);
      p.plate(g,["КАНАЛ","МАРШР","ВОЗВР","ПОСАД"][i],[x+.037,v,z+.0095],.068,.016,"#bb8f62","#281d17");
    }
  }
  knob(g,p,x-.048,y-.047,z,.009,!p.mig);
  knob(g,p,x+.048,y-.047,z,.008);
  p.plate(g,p.mig?"ЯРК  •  СЕТКА":"BRT    SYM",[x,y-.045,z+.002],.065,.017);
}

function display(g:T.Group,p:Trim,d:Instruments3D,x:number,y:number,w:number,nav=false){
  d.scope(x,y,w,.007,nav);
  const r=w*.5+.015;
  if(!p.mig) {
    for (const side of signs)for(let i=-2;i<=2;++i){
      const a=i*w*.18;
      for(const [xx,yy] of [[a,r*side],[r*side,a]]) {
        box(g,p.black,[x+xx,y+yy,.062],[.015,.014,.012],.002);
        box(g,p.ink,[x+xx,y+yy,.069],[.009,.009,.005],.0012);
      }
    }
    for(const side of signs)knob(g,p,x+r*side,y-r,.048,.006);
  } else {
    knob(g,p,x,y-w*.5-.018,.038,.009);
    toggle(g,p,x+w*.3,y-w*.5-.018,.034);
    p.plate(g,"ЯРК",[x-w*.22,y-w*.5-.018,.048],.029,.011);
  }
}

function wiring(root:T.Group,p:Trim,side:number){
  for(let i=0;i<3;++i) {
    const offset=.013*i;
    line(root,i===0?p.rubber:i===1?p.cable:p.knob,[
      [side*(.19+offset),-.127,-.724],[side*(.243+offset),-.161,-.759],
      [side*(.335+offset),-.227,-.691],[side*(.352+offset),-.311,-.588],
      [side*(.347+offset),-.383,-.561],[side*(.33+offset),-.466,-.572],
    ],.0053,6,4);
  }
  for(const [w,y,z] of [[.22,-.136,-.736],[.282,-.18,-.718],[.36,-.298,-.589]] as V[]){
    box(root,p.steel,[w*side,y,z],[.048,.012,.017],.004).rotation.z=side*-.374;
  }
}

// The early flight decks place their detailed inner windscreen bow a
// little aft of the outer metalwork, immediately ahead of the mirrors.
// Blend its inner seal into the exterior canopy sections. The last arc,
// side rails and hinge meet the spine at the exterior hinge station.
function slidingHood(root:T.Group,frame:T.Group,p:Trim,path:V[],glass:T.Material){
  const id=p.mig?"MiG-29A":"F-20";
  const [ez,ex,ey]=fleet[id].eye_m;
  const {hood:rows,hinge}=crownProfile(hoods[id]);
  const zEnd=rows.at(-1)![0];
  const pin:V=[hinge[0]-ex,hinge[1]-ey,hinge[2]-ez];
  const axis=group(root,"canopy arch",pin);
  const hood=group(axis,"sliding canopy",[-pin[0],-pin[1],-pin[2]]);
  const jamb=(s:number):V=>[s*.418,-.27,-.466];
  const edge:V[]=[jamb(-1),...path,jamb(1)];
  const count=edge.length;
  const arc=([z,w,sill,top]:Station,i:number)=>{
    const shape:Station=[z-ez,w,2*sill-top-ey,top-ey,-ex,.927];
    return sectionPoint(shape,(2*i/(count-1)-1)*1.549);
  };
  const sheets=rows.map(row=>{
    const fade=((zEnd-row[0])/(zEnd-rows[0][0]))**2;
    return edge.map(([x,y,z],i):V=>{
      const ref=arc(rows[0],i),v=arc(row,i);
      return [v[0]+fade*(x-ref[0]),v[1]+fade*(y-ref[1]),v[2]+fade*(z+.047-ref[2])];
    });
  });
  const verts:number[]=[],uv:number[]=[],tri:number[]=[];
  for(const [j,row] of sheets.entries()){
    for(const [i,point] of row.entries()){
      verts.push(...point);
      uv.push(j/(sheets.length-1),1-i/(count-1));
      if(!j||!i)continue;
      const n=j*count+i,k=n-count;
      tri.push(k-1,n-1,n,k-1,n,k);
    }
  }
  mesh(hood,surface(verts,uv,tri),glass);
  const first=sheets[0],rear=sheets.at(-1)!;
  line(hood,p.rubber,first,.009,8,1);
  line(hood,p.shell,rear,.017,10,1);
  line(hood,p.rubber,rear.map(([x,y,z])=>[x*.984,y-.005,z-.018]),.011,8,1);
  // Closed aft pressure frame and two friction pads sit on the fixed
  // deck. The upper rim and both side seals move with the glass.
  const back=group(root,"rear pressure frame");
  const lid=rear.map(([x,y,z]):V=>[x*.983,y-.009,z+.033]);
  line(back,p.panel,lid,.014,8,1);
  for(let i=1;i<lid.length;i++){
    const a=lid[i-1],b=lid[i];
    quad(back,p.panel,[a,b,[b[0],-.337,b[2]],[a[0],-.337,a[2]]]);
    if(i%4===2)screw(back,p,a[0]*.942,a[1]-.011,a[2]-.004,.004);
  }
  for(const side of signs){
    const i=side<0?0:count-1;
    const foot=sheets.map(row=>row[i]);
    line(hood,p.shell,foot,.018,9,1);
    line(hood,p.rubber,foot.map(([x,y,z])=>[x-side*.011,y+.013,z]),.009,8,1);
    const sill=foot.map(([x,y,z]):V=>[x,y-.026,z]);
    line(root,p.black,sill,.01,8,1);
    for(let j=1;j<sill.length;j++){
      const a=sill[j-1],b=sill[j];
      const lower=(v:V):V=>[side*.43,-.344,v[2]];
      quad(root,p.shell,side<0?[a,b,lower(b),lower(a)]:[b,a,lower(a),lower(b)]);
      if(j%4===0){
        const start:V=[b[0]-side*.004,b[1]-.01,b[2]];
        rod(root,p.steel,start,[start[0]-side*.009,start[1],start[2]],.005,.004,8);
      }
    }
    const journal:V=[pin[0]+side*.05,pin[1],pin[2]];
    rod(back,p.steel,journal,[journal[0],pin[1]-.037,pin[2]+.065],.012,.016,16);
    rod(hood,p.alloy,[pin[0]+side*.012,pin[1],pin[2]],journal,.012,.012,16);
    rod(back,p.black,[side*.313,-.301,.517],[side*.31,sill.at(-1)![1]-.04,pin[2]+.063],.018,.016,12);
    // The curved end post closes the lower corner left by the fan of
    // triangles on the existing front pane.
    const corner=path[side<0?0:path.length-1];
    const sillFront:V[]=[[side*.13,-.208,-1.259],[side*.299,-.226,-.93],
      [side*.377,-.26,-.664],jamb(side)];
    const toe:V=[corner[0]*.28,-.203,-1.292+Math.abs(corner[0])*.246];
    const face=[toe,...sillFront,corner];
    mesh(frame,surface(face.flat(),[0,1,0,0,.4,0,.7,0,1,0,1,1],
      [0,1,2,0,2,5,2,3,5,3,4,5]),glass);
  }
}

// The eyebrow and forward windscreen surround are physical extrusions. Their
// positions are relative to the eye; the cockpit camera may pan independently.
function windshield(root:T.Group,p:Trim) {
  if(p.eagle){
    const [z,x,y]=fleet["F-15C"].eye_m;
    const assembly=eagleCanopy(root,p.shell,[x,y,z]);
    aftBay(assembly.base);
    eagleSeat(root,[0,0,0],false);
    for(const side of signs){
      const cheek:V[]=[[0,-.161,-.739],[side*.174,-.164,-.713],
        [side*.282,-.194,-.701],[side*.359,-.242,-.659],[side*.432,-.31,-.621]];
      line(root,p.rubber,cheek,.015,9,5);
      for(let j=1;j<cheek.length;j++){
        const a=cheek[j-1],b=cheek[j];
        const behind=(v:V):V=>[v[0]*.69,v[1]-.083,v[2]-.68];
        quad(root,p.black,[a,b,behind(b),behind(a)]);
        quad(root,p.rubber,[a,b,[b[0],-.4,-.765],[a[0],-.4,-.765]]);
      }
      const rack=group(root,"coaming equipment",[side*.267,-.179,-.805]);
      rack.rotation.z=-side*.261;
      box(rack,p.black,[0,0,0],[.18,.039,.186],.009);
      for(let j=0;j<8;j++)box(rack,p.knob,[-.048+j*.014,.019,0],[.006,.006,.087]);
      // The Eagle bundles run behind the panel outboard of the
      // fuel and hydraulics stack, never across the glass faces.
      for(let k=0;k<4;k++){
        const x=side*(.437+.009*k);
        line(root,k%2?p.cable:p.black,[[x,-.327,-.728],[x,-.46,-.716],
          [x,-.573,-.658],[x,-.652,-.504]],.0047,7,4);
      }
    }
    // Folded coaming and the optical recorder hardware either side of the HUD.
    for(const side of signs){
      line(root,p.knob,[[0,-.154,-.654],[side*.13,-.155,-.648],[side*.258,-.184,-.649],
          [side*.355,-.234,-.647],[side*.423,-.304,-.617]],.0045,8,6);
      const mount=group(root,"coaming bracket",[side*.184,-.139,-.685]);
      box(mount,p.rubber,[0,-.012,0],[.077,.024,.093],.004);
      if(side<0){
        box(mount,p.black,[0,.012,-.004],[.066,.042,.06],.003).rotation.x=-.16;
        box(mount,p.knob,[0,.012,.027],[.058,.033,.004],.002).rotation.x=-.16;
        box(mount,p.black,[0,.011,.03],[.052,.027,.004],.002).rotation.x=-.16;
        rod(mount,p.steel,[-.029,-.004,.038],[.029,-.004,.038],.002);
      }else{
        moduleBox(mount,p,-.017,.012,.022,.045,.05,p.black);
        p.plate(mount,"SELECT",[-.017,.022,.023],.034,.009);
        p.plate(mount,"ASA",[-.017,.011,.024],.021,.009);
        box(mount,p.steel,[-.017,-.001,.024],[.018,.006,.003]);
      }
    }
    box(root,p.black,[0,-.15,-.604],[.108,.023,.047],.005);
    rod(root,p.steel,[0,-.147,-.586],[0,-.147,-.567],.009,.0085,12);
    line(root,p.cable,[[0,-.147,-.571],[-.006,-.151,-.56],[-.075,-.143,-.56],
       [-.117,-.14,-.575],[-.133,-.157,-.641]],.0034,8,5);
    return;
  }
  const frame=group(root,"windscreen bow");
  const r=p.mig?.398:.427,a=p.mig?.315:.279,z=p.mig?-.694:-.652;
  const path:V[]=[];
  for(let j=0;j<=54;++j){
    const t=-1.695+j/54*3.39;
    path.push([r*Math.sin(t),-.142+a*Math.cos(t),z+.11*(1-Math.cos(t))]);
  }
  if(p.chinese){
    const glass=new T.MeshStandardMaterial({color:"#94afbb",transparent:true,opacity:.057,
      roughness:.152,metalness:.338,depthWrite:false,side:T.DoubleSide});
    j7Glazing(root,{outer:p.shell,frame:p.steel,rubber:p.rubber,glass,steel:p.alloy},true);
  }else{
    line(frame,p.shell,path,.034,10,1);
    line(frame,p.rubber,path.map(([x,y,z])=>[x*.99,y-.009,z+.022]),.025,8,1);
    line(frame,p.black,path.map(([x,y,z])=>[x*.954,y-.021,z+.013]),.012,8,1);
    line(frame,p.steel,path.map(([x,y,z])=>[x*1.037,y+.009,z+.029]),.004,6,1);
    for (let i=1;i<path.length-1;i+=2){
      const [x,y,b]=path[i];
      screw(frame,p,x,y,b+.048,.0048);
    }
  }
  for(const s of signs) {
    if(!p.chinese){
      const j=s<0?0:path.length-1;
      const foot:V=[.428*s,-.407,-.42];
      rod(frame,p.shell,path[j],foot,.035,.057);
      const [x,y,k]=path[j];
      bulb(frame,p.shell,[x,y,k],[.036,.044,.036],12);
      rod(frame,p.rubber,[x,y,k+.025],[foot[0],foot[1],foot[2]+.033],.026);
      bulb(frame,p.rubber,[x,y,k+.024],[.026,.026,.027],12);
      for(let n=0;n<6;n++) {
        const u=.13+n*.146;
        screw(frame,p,x+(foot[0]-x)*u,y+(foot[1]-y)*u,k+(foot[2]-k)*u+.053,.004);
      }
    }
    const rail=group(root,"canopy rail");
    box(rail,p.shell,[s*.427,-.338,.015],[.085,.095,1.421],.018);
    rod(rail,p.black,[s*.394,-.293,-.579],[s*.394,-.286,.645],.014);
    box(rail,p.panel,[s*.427,-.385,-.018],[.06,.116,1.267],.01);
    rod(rail,p.steel,[s*.448,-.279,-.564],[s*.448,-.274,.696],.008);
    for (let j=0;j<13;++j){
      const q=-.478+j*.089;
      rod(rail,p.alloy,[.413*s,-.295,q],[.413*s,-.286,q],.006,.006,6);
    }
    // Locking lever, rotating joint and anti-slip ridges.
    rod(rail,p.steel,[s*.393,-.357,-.271],[s*.349,-.357,-.271],.021);
    rod(rail,p.red,[s*.336,-.356,-.282],[s*.338,-.327,-.154],.013,.018);
    for(let k=0;k<6;++k) ring(rail,p.rubber,[s*.338,-.338+.002*k,-.218+k*.009],.017,.0016,10);
    // The old yellow tab and inner rail ended on exactly the same
    // plane (.3845 m) on both seatsides. Keep the tab proud, behind
    // the canopy post, with a recessed mounting edge inside the rail.
    box(rail,p.yellow,[s*.381,-.35,-.349],[.011,.028,.061],.0024);
    for(const end of [-1,1])
      rod(rail,p.black,[s*.377,-.35,-.349+end*.023],[s*.3749,-.35,-.349+end*.023],.0021,.0021,8);
    // Flexible gasket along the forward lower edge of the windshield.
    line(frame,p.black,[[s*.44,-.306,-.46],[s*.377,-.26,-.664],[s*.299,-.226,-.93],
                        [s*.13,-.208,-1.259],[0,-.197,-1.379]],.017,7,5);
    line(frame,p.shell,[[s*.44,-.305,-.48],[s*.396,-.27,-.699],[s*.295,-.235,-.955],
                        [s*.13,-.219,-1.259],[0,-.207,-1.379]],.02,7,5);
    const brow:V[]=[[0,-.176,-.713],[s*.173,-.173,-.709],[s*.286,-.189,-.705],
                    [s*.364,-.24,-.68],[s*.41,-.321,-.626]];
    line(root,p.rubber,brow,.013,9,6);
    for(let k=0;k<brow.length-1;++k){
      const a=brow[k],b=brow[k+1];
      const deeper=(v:V):V=>[v[0]*.731,v[1]-.014,v[2]-.535];
      quad(root,p.panel,[a,b,deeper(b),deeper(a)]);
      quad(root,p.black,[a,b,[b[0],-.393,-.731],[a[0],-.393,-.731]]);
    }
    if(p.mig)wiring(root,p,s);
    const hood=group(root,"dash cover",[s*.231,-.186,-.788]);
    hood.rotation.z=-s*.17;
    box(hood,p.black,[0,0,0],[.207,.021,.215],.008);
    for(let j=0;j<9;++j)box(hood,p.panel,[j*.012-.048,.012,0],[.006,.007,.071]);
  }
  quad(root,p.panel,[[-.29,-.26,-1.027],[.29,-.26,-1.027],[.162,-.205,-1.351],[-.162,-.205,-1.351]]);
  for(const sign of signs) {
    quad(root,p.black,[[0,-.191,-1.328],[sign*.177,-.201,-1.204],
                        [sign*.314,-.204,-.69],[0,-.192,-.677]]);
  }
  if(p.chinese)return;
  // Thin windscreen tint and additive highlights confined to its edges.
  const glazing=new T.MeshStandardMaterial({color:"#809ead",transparent:true,opacity:.037,
    roughness:.163,metalness:.55,depthWrite:false,side:T.DoubleSide});
  for (let i=0;i<path.length-1;++i){
    const x=(v:V):V=>[v[0]*.28,-.203,-1.292+Math.abs(v[0])*.246];
    quad(frame,glazing,[path[i],path[i+1],x(path[i+1]),x(path[i])]);
  }
  slidingHood(root,frame,p,path,glazing);
}

// Paired hinge and captive lever. Store the switch key on the group
// label so render, replay and the fixed stand all use the same signal.
function consoleSwitch(g:T.Group,p:Trim,x:number,y:number,key:string,caption:string){
  const lamp=key==="backlight"||key==="navigationLights";
  const lever=group(g,"switch "+key,[x,y,.011]);
  rod(g,p.black,[x,y,.001],[x,y,.006],.011,.01,14);
  rod(g,p.alloy,[x,y,.005],[x,y,.011],.008,.0064,6);
  bulb(g,p.steel,[x,y,.012],[.0049,.0049,.0049],10);
  rod(lever,p.alloy,[0,0,.002],[0,0,.021],.0021,.0029,12);
  rod(lever,lamp?p.ink:p.steel,[0,0,.016],[0,0,.025],.0038,.0046,14);
  bulb(lever,lamp?p.ink:p.alloy,[0,0,.025],[.0046,.0046,.0032],10);
  p.plate(g,caption,[x,y-.033,.003],.042,.013);
  for(const side of signs)box(g,p.ink,[x,y+.018*side,.002],[.009,.001,.001]);
}

function trimScales(g:T.Group,p:Trim,y:number){
  const labels=p.mig?["ТАНГ","КРЕН","КУРС"]:p.chinese?["俯仰","横滚","方向"]:["PITCH","ROLL","YAW"];
  for(let i=0;i<3;i++){
    const x=(i-1)*.061;
    const indicator=group(g,["pitch trim","roll trim","yaw trim"][i],[x,y,.009]);
    p.plate(g,labels[i],[x,y-.059,.003],.052,.014);
    box(g,p.alloy,[x,y,.002],[.043,.091,.004],.002);
    box(g,p.black,[x,y,.004],[.04,.088,.003],.001);
    for(let k=-4;k<=4;k++){
      for(const side of signs)box(g,k?p.ink:p.yellow,[x+side*.013,y+k*.009,.006],
        [k%2?.006:.01,k===0?.002:.001,.001]);
    }
    box(indicator,p.ink,[0,0,0],[.017,.004,.003],.001);
    box(indicator,p.orange,[0,0,.002],[.008,.003,.002]);
  }
}

function leftConsole(parent:T.Group,p:Trim,side:number,updates:FrameUpdate[]) {
  const g=group(parent,side<0?"throttle console":"systems console",[side*.354,-.603,-.089]);
  g.rotation.x=-Math.PI/2+.174;
  g.rotation.y=-side*.196;
  box(g,p.shell,[0,0,-.054],[.229,.947,.1],.028);
  const labels=p.mig?
    (side<0?["КРЫЛО","ЗАПУСК","ДВИГАТЕЛЬ","СВЯЗЬ","ТРИММЕР"]:["СВЕТ","СЕТЬ","РАДИО","КАБИНА","НАВИГ"]):
    p.chinese?
    (side<0?["襟翼","发动机","油门","燃油","配平"]:["灯光","电源","电台","供氧","惯导"]):
    (side<0?["FLAPS","ENGINE","THROTTLE","FUEL","TRIM"]:["LIGHTS","POWER","RADIO","OXYGEN","INS"]);
  for(let n=0;n<5;n++) {
    const y=.347-n*.17;
    moduleBox(g,p,0,y,0,.206,.161,p.mig?(n===2?p.panel:p.shell):n%3===0?p.panel:p.black);
    p.plate(g,labels[n],[0,y+.058,.001],.087,.019);
    if(n===4 && side<0){
      trimScales(g,p,y);
    }else if(n===0 && side>0){
      const tags=p.mig?["БАНО","ФАРА","РУЛ","ПРИБ"]:p.chinese?["航行","着陆","滑行","仪表"]:["NAV","LAND","TAXI","PANEL"];
      ["navigationLights","landingLights","taxiLights","backlight"].forEach((key,i)=>{
        consoleSwitch(g,p,(i-1.5)*.046,y+.009,key,tags[i]);
      });
    }else if(n===0 && side<0){
      const tags=p.mig?["ЗАКР","ЩИТОК","ТОРМ"]:p.chinese?["襟翼","减速","驻车"]:["FLAP","SPD BRK","PARK"];
      consoleSwitch(g,p,.0,y+.009,"airbrake",tags[1]);
      consoleSwitch(g,p,.063,y+.009,"parking",tags[2]);
      box(g,p.rubber,[-.061,y,.003],[.019,.083,.006],.002);
      for(let j=-1;j<=1;j++)box(g,p.ink,[-.079,y+.031*j,.003],[.009,.002,.002]);
      const handle=group(g,"flap selector",[-.061,y,.004]);
      rod(handle,p.steel,[0,0,0],[0,0,.041],.004);
      box(handle,p.ink,[0,0,.046],[.034,.014,.014],.004);
      p.plate(g,tags[0],[-.061,y-.058,.003],.044,.014);
    }else if(n===1){
      if(side<0){
        const twin=p.eagle||p.mig;
        const tags=p.mig?["ЛЕВ","ПРАВ"]:p.chinese?["运转"]:twin?["L RUN","R RUN"]:["RUN"];
        for(let i=0;i<(twin?2:1);i++){
          const x=twin?-.035+i*.070:0;
          consoleSwitch(g,p,x,y+.009,"engine"+i,tags[i]);
          for(const s of signs){
            const a=x+s*.018;
            line(g,p.alloy,[[a,y-.016,.002],[a,y-.014,.025],[a,y+.032,.025],[a,y+.034,.002]],.002,8,4);
          }
        }
      }else{
        const tags=p.mig?["АКК","РЛС","ВЕНТ"]:p.chinese?["电瓶","雷达","通风"]:["BATT","RADAR","VENT"];
        ["battery","radar","vent"].forEach((key,i)=>consoleSwitch(g,p,(i-1)*.059,y+.009,key,tags[i]));
      }
    }else if(n===3 && side>0){
      // A parked hose terminates in a positive socket and a retaining
      // clip. Both stay aft of the powered controls and lamp switches.
      const socket:V=[.053,y,.002];
      rod(g,p.alloy,socket,[.053,y,.025],.031,.027,20);
      rod(g,p.black,[.053,y,.024],[.053,y,.041],.026,.022,20);
      ring(g,p.steel,[.053,y,.032],.024,.003,20);
      knob(g,p,-.054,y,.002,.017,true);
      p.plate(g,p.mig?"КИСЛ":p.chinese?"供氧":"OXY",[-.054,y-.038,.002],.046,.013);
      box(g,p.panel,[-.082,y-.073,.032],[.039,.046,.064],.006);
      rod(g,p.alloy,[-.082,y-.073,.057],[-.082,y-.073,.093],.022,.025,14);
      ring(g,p.black,[-.082,y-.073,.082],.024,.003,18);
    }else if (n===2 && side<0) {
      for (let i=0;i<(p.mig||p.eagle?2:1);++i){
        const x=p.mig||p.eagle?-.023+i*.046:0;
        box(g,p.rubber,[x,y-.01,.004],[.028,.124,.008],.004);
        const lever=group(g,"throttle lever",[x,y,-.018]);
        lever.userData.engine=i;
        rod(lever,p.black,[0,0,0],[0,0,.123],.012);
        rod(lever,p.alloy,[0,0,.052],[0,0,.118],.0065);
        for(let j=0;j<4;j++){
          box(lever,p.rubber,[0,-.021+j*.013,.174],[p.mig||p.eagle?.032:.086,.003,.003],.001);
        }
        box(lever,p.knob,[0,0,.14],[p.mig||p.eagle?.043:.103,.067,.068],.022);
        rod(lever,p.rubber,[-.016,0,.139],[.019,0,.139],.026);
        bulb(lever,p.red,[.023,-.015,.151],[.009,.011,.013]);
        updates.push(s=>{lever.rotation.x=.454-s.throttle*.93;});
      }
      for(let k=0;k<10;k++)box(g,p.ink,[-.06,y-.07+k*.012,.002],[k%3===0?.021:.012,.001,.001]);
    } else {
      for (let k=-2;k<=2;k++){
        const x=k*.0356;
        toggle(g,p,x,y+.015,.002,(n+k)%3===0,n===1 && k===-2);
        if(k%2)knob(g,p,x,y-.044,.002,.0111,n===2);
        else p.plate(g,(p.mig?["ВКЛ","ОТКЛ","РЕЗ"]:p.chinese?["通","断","备"]:["ON","OFF","AUX"])[1+k/2],
          [x,y-.038,.001],.032,.012);
      }
    }
  }
  if(side>0){
    const hose:V[]=[[.053,-.163,.039],[.051,-.165,.081],[.045,-.175,.114],[.024,-.201,.135],
                    [-.025,-.235,.144],[-.063,-.244,.132],[-.082,-.236,.097],[-.082,-.236,.081]];
    line(g,p.rubber,hose,.0187,14,7);
    const spline=new T.CatmullRomCurve3(hose.map(v=>new T.Vector3(...v)));
    for(let i=0;i<26;i++){
      const t=(i+.5)/26;
      const band=ring(g,p.cable,spline.getPointAt(t).toArray() as V,.0187,.0019,16);
      band.quaternion.setFromUnitVectors(new T.Vector3(0,0,1),spline.getTangentAt(t));
    }
  }
}

function controlStick(root:T.Group,p:Trim,updates:FrameUpdate[]) {
  const base=group(root,"flight stick pedestal",[0,-.79,-.273]);
  box(base,p.black,[0,-.129,0],[.251,.214,.253],.024);
  for(let j=0;j<6;++j)ring(base,p.rubber,[0,-.032+.011*j,0],.073-.0074*j,.009,20).rotation.x=Math.PI/2;
  const g=group(base,"stick pivot");
  rod(g,p.steel,[0,0,0],[0,.159,-.029],.024,.017,14);
  rod(g,p.panel,[0,.111,-.022],[0,.175,-.043],.025,.029);
  line(g,p.rubber,[[0,.152,-.029],[.008,.207,-.054],[.009,.25,-.063],[.003,.295,-.057]],.027,12,7);
  for(let i=0;i<8;i++){
    ring(g,p.knob,[.008,.202+i*.008,-.054-i*.001],.027,.002,12).rotation.x=1.4;
  }
  box(g,p.black,[0,.293,-.048],[.089,.068,.073],.022);
  box(g,p.panel,[0,.302,-.031],[.084,.061,.047],.019);
  // Trim hat with scalloped rim, boot, retaining collar and tactile mark.
  rod(g,p.rubber,[.016,.311,-.011],[.016,.311,.003],.013,.009,22);
  ring(g,p.steel,[.016,.311,.002],.0103,.0015,24);
  const hat=group(g,"trim hat",[.016,.311,.002]);
  rod(hat,p.steel,[0,0,0],[0,0,.009],.005,.006,16);
  rod(hat,p.mig?p.red:p.knob,[0,0,.007],[0,0,.016],.009,.0126,24);
  for(let j=0;j<12;j++){
    const x=Math.sin(j*Math.PI/6),y=Math.cos(j*Math.PI/6);
    rod(hat,p.mig?p.red:p.rubber,[x*.008,y*.008,.009],[x*.012,y*.012,.016],.0014,.0019,7);
  }
  for(const s of signs){
    box(hat,p.ink,[.0064*s,0,.0165],[.005,.0017,.001]);
    box(hat,p.ink,[0,.0064*s,.0165],[.0017,.005,.001]);
  }
  for (const side of signs){
    screw(g,p,side*.034,.293,-.003,.002);
    screw(g,p,side*.03,.324,-.003,.002);
  }
  rod(g,p.red,[-.021,.302,-.009],[-.021,.302,.003],.009);
  rod(g,p.black,[-.018,.321,-.026],[-.018,.341,-.021],.009);
  rod(g,p.ink,[-.018,.341,-.021],[-.018,.347,-.019],.01,.012);
  if(p.mig){
    const turquoise=color("#468890",.485,.192);
    for(const [x,y] of [[-.021,.302],[.015,.321],[-.019,.279]]){
      ring(g,p.steel,[x,y,-.002],.0099,.0018,18);
      if(y!==.302)rod(g,y>.31?turquoise:p.knob,[x,y,-.004],[x,y,.007],.007,.006,16);
    }
    rod(g,p.rubber,[.035,.292,-.039],[.049,.298,-.035],.014,.012,18);
    rod(g,turquoise,[.046,.297,-.035],[.051,.3,-.034],.008,.008,16);
  }
  box(g,p.red,[.013,.263,-.091],[.039,.036,.012],.004);
  line(g,p.steel,[[-.025,.165,-.033],[-.037,.174,-.017],[-.038,.246,-.012],[-.028,.279,-.036]],.005);
  updates.push(s=>{g.rotation.x=s.controls.pitch*.266;g.rotation.z=-s.controls.roll*.284;});
  for (const side of signs) {
    const lever=group(root,"rudder pedal",[side*.136,-.803,-.524]);
    box(lever,p.shell,[0,0,0],[.139,.169,.067],.018);
    for(let i=0;i<7;i++)box(lever,p.rubber,[0,-.057+i*.019,.036],[.116,.012,.007],.002);
    rod(lever,p.steel,[-.082,-.083,0],[.082,-.083,0],.015);
    updates.push(s=>{lever.position.z=-.524-.037*s.controls.yaw*side;lever.rotation.x=-.31*s.brake;});
  }
}

function alertStrip(g:T.Group,p:Trim,updates:FrameUpdate[],x:number,y:number,z:number,w:number) {
  const captions:[string,Indicator,string][]=[
    [p.mig?"ПОЖАР":p.chinese?"火警":"FIRE",s=>s.engines.some(e=>e.fire>.05),"#ff371d"],
    [p.mig?"ГИДР":p.chinese?"液压":"HYD",s=>Math.min(...s.pressure)<.37,"#ffac25"],
    [p.mig?"ГЕН":p.chinese?"发电":"GEN",s=>!s.generator,"#ffb83b"],
    [p.mig?"ТОПЛ":p.chinese?"油量":"FUEL",s=>s.lowFuel,"#f69a10"],
    [p.mig?"ШАССИ":p.chinese?"起落":"GEAR",s=>s.controls.gear>.98,"#78ed78"],
    [p.mig?"ЩИТОК":p.chinese?"襟翼":"FLAP",s=>s.controls.flap>.05,"#8bffac"],
    [p.mig?"ТОРМ":p.chinese?"刹车":"BRK",s=>s.parking||s.brake>.23,"#fc9c23"],
    [p.mig?"УГОЛ":p.chinese?"迎角":"AOA",s=>s.stalls||s.overload,"#ff4c16"],
  ];
  const c=canvas(512,118);
  const plate=texture(c);plate.generateMipmaps=false;plate.minFilter=T.LinearFilter;
  const mat=new T.MeshBasicMaterial({map:plate,toneMapped:false});
  mat.name="alerts";
  const h=w*118/512;
  box(g,p.black,[x,y,z],[w+.009,h+.01,.01],.004);
  rect(g,mat,[x,y,z+.0051],w,h);
  let last=-1;
  updates.push(s=>{
    const mask=captions.reduce((v,item,i)=>v|(s.powered&&item[1](s)?1<<i:0),0);
    if(mask===last)return;
    last=mask;
    c.fillStyle="#080907";c.fillRect(0,0,512,118);
    captions.forEach(([str,,ink],i)=>{
      const x=i%4*128, y=Math.floor(i/4)*59, on=mask&(1<<i);
      c.fillStyle=on?ink:"#282824"; c.fillRect(x+4,y+3,120,52);
      text(c,str,x+64,y+30,27,on?"#161809":"#584f41");
      c.fillStyle="#ffffff15";c.fillRect(x+4,y+3,120,20);
    });
    plate.needsUpdate=true;
  });
}

function readout(g:T.Group,p:Trim,updates:FrameUpdate[],x:number,y:number,z:number,mig:boolean,chinese=false) {
  const c=canvas(288,256),map=texture(c);
  map.generateMipmaps=false;map.minFilter=T.LinearFilter;
  const w=mig?.117:.101,h=w*.89;
  box(g,p.black,[x,y,z],[w+.011,h+.011,.02],.005);
  const digits=new T.MeshBasicMaterial({map,toneMapped:false});
  digits.name="powerplant";
  rect(g,digits,[x,y,z+.0104],w,h);
  let t=-1;
  updates.push(s=>{
    if (s.time>=t && s.time-t<.133 && s.time>0)return;
    t=s.time;
    c.fillStyle="#0c1011";c.fillRect(0,0,288,256);
    if(s.powered){
      const a=s.engines[0], b=s.engines[1];
      const values=mig?[
        ["ОБ",a.n2,b.n2],["Т °",a.egt,b.egt],["ГД",s.pressure[0]*210,s.pressure[1]*210],
        ["КГ",s.fuel,-1],["В",s.volts,-1]] as const : chinese?[
        ["转速",a.n2,-1],["排温",a.egt,-1],["耗油",a.flow,-1],["滑油",a.oil,-1],
        ["油量",s.fuel,-1]] as const : [
        ["RPM",a.n2,-1],["EGT",a.egt,-1],["FF",a.flow*2.205,-1],["OIL",a.oil,-1],
        ["FUEL",s.fuel*2.20462,-1]] as const;
      values.forEach(([label,n,n2],i)=>{
        const row=18+51*i;
        c.fillStyle="#131c1c";c.fillRect(1,row-15,286,36);
        text(c,label,8,row+2,22,"#d6dfd5","left");
        text(c,Math.round(n).toString(),n2<0?267:167,row+2,28,"#f68f44","right");
        if(n2>=0)text(c,Math.round(n2).toString(),275,row+2,28,"#f68f44","right");
        c.fillStyle="#96d783";c.fillRect(4,row+24,275*clamp(n/[100,900,mig?210:chinese?4500:8500,mig?3400:chinese?80:80,mig?28:chinese?2100:4530][i]),5);
      });
    }
    map.needsUpdate=true;
  });
}

// Locations are fitted to the compact 9.12 tub. The glareshield controller,
// insulated wiring, floor plates and the stepped lower panel surround the
// live instruments; no extra, fictitious needle or warning state is drawn.
function fulcrumTub(root:T.Group,p:Trim) {
  const tub=group(root,"Fulcrum lining");
  const lining=color("#87989b",.494,.146),chamfer=color("#687e80",.61,.206);
  const khaki=color("#868370",.853,.047),woven=color("#776456",.855,.024);
  const set=group(tub,"glare shield controller",[.221,-.088,-.734]);
  set.rotation.y=-.207;
  set.rotation.x=-.094;
  box(set,p.black,[0,0,-.052],[.129,.148,.129],.009);
  moduleBox(set,p,0,0,.017,.122,.136,p.panel);
  for(const sign of signs){
    const x=sign*.045;
    rod(set,p.knob,[x,-.061,-.009],[x,-.119,.013],.008,.011,12);
    rod(set,p.steel,[x,-.057,-.004],[x,-.057,.027],.0055);
    screw(set,p,x,-.057,.028);
    knob(set,p,sign*.027,-.023,.021,.012,sign<0);
    for(let j=-3;j<4;j++){
      const a=j*.61;
      box(set,p.ink,[sign*.027+.018*Math.sin(a),-.023+.018*Math.cos(a),.019],
        [.0014,.0036,.001]).rotation.z=-a;
    }
  }
  for(let i=-2;i<=2;i++){
    const x=i*.0191;
    box(set,p.black,[x,.036,.019],[.0155,.018,.005],.0016);
    box(set,p.knob,[x,.036,.024],[.011,.014,.006],.0015);
    p.plate(set,String(i+3),[x,.036,.0274],.008,.009);
  }
  p.plate(set,"ИНД   ФИЛЬТР",[0,.054,.019],.079,.009);
  p.plate(set,"ЯРК     КОНТР",[0,-.051,.019],.083,.01);
  // Conduit and pressure pads follow the corner, inside the forward bow.
  for(const side of signs){
    const x=side*.348;
    const wire=(offset:number):V[]=>[[x,-.198,-.669+offset],[side*.371,-.234,-.632+offset],
      [side*.395,-.34,-.529+offset],[side*.404,-.378,-.423+offset],
      [side*.409,-.388,-.106+offset],[side*.404,-.378,.058+offset]];
    line(tub,p.rubber,wire(0),.009,9,6);
    line(tub,khaki,wire(.014),.004,7,5);
    for(const z of [-.38,-.239,-.123]){
      box(tub,chamfer,[side*.41,-.387,z],[.028,.027,.015],.004);
      screw(tub,p,side*.405,-.377,z+.01,.002);
    }
    const gutter=group(tub,"pedal well",[side*.134,-.883,-.445]);
    gutter.rotation.x=-Math.PI*.5;
    box(gutter,lining,[0,0,0],[.207,.53,.018],.006);
    box(gutter,p.alloy,[0,-.006,.009],[.181,.495,.008],.004);
    for(let j=-1;j<=1;j++)box(gutter,p.knob,[j*.047,0,.014],[.022,.324,.006],.002);
    for(const a of signs){
      box(gutter,chamfer,[a*.095,0,.018],[.011,.52,.028],.003);
      for(let j=0;j<7;j++)screw(gutter,p,a*.086,-.224+.072*j,.014,.0031);
    }
    const cheek=group(tub,"outboard switches",[side*.362,-.607,-.454]);
    cheek.rotation.x=-.464;
    cheek.rotation.y=-side*.39;
    moduleBox(cheek,p,0,0,0,.128,.137,chamfer);
    if(side>0){
      for(const y of [.033,-.016]){
        box(cheek,p.black,[0,y,.002],[.107,.043,.006],.003);
        box(cheek,p.orange,[0,y,.009],[.096,.034,.009],.003);
        for(let j=-1;j<=1;j++)box(cheek,p.black,[j*.029,y,.013],[.017,.016,.006],.001);
      }
      p.plate(cheek,"ПРЕДОХР",[-.004,-.052,.005],.068,.011);
    }else{
      for(let j=0;j<3;j++)toggle(cheek,p,-.042+.04*j,.018,.011,j===1,j===2);
      knob(cheek,p,-.034,-.029,.005,.013);
      p.plate(cheek,"ШАССИ    ТОРМ",[0,.046,.004],.088,.012);
      p.plate(cheek,"АВАР",[.024,-.029,.004],.043,.014);
    }
    // K-36 family seat pan, stitched bolsters and two red grips.
    box(tub,p.rubber,[side*.205,-.739,.05],[.061,.156,.434],.018);
    box(tub,woven,[side*.136,-.716,.042],[.124,.082,.378],.029);
    for(let i=0;i<7;i++){
      const z=-.12+i*.046;
      rod(tub,khaki,[side*.179,-.68,z],[side*.179,-.68,z+.022],.0018,.0018,6);
    }
    const handle=group(tub,"seat pan grip",[side*.052,-.657,-.162]);
    line(handle,p.red,[[0,-.038,0],[side*.04,-.016,-.008],[side*.038,.037,-.008],
      [side*.015,.052,-.009],[-side*.023,.049,-.009],[-side*.036,.027,-.008],
      [-side*.029,-.021,-.005],[-side*.011,-.042,0]],.009,10,5);
    box(handle,p.steel,[0,-.044,0],[.066,.028,.03],.005);
  }
  box(tub,woven,[0,-.708,.042],[.323,.071,.385],.026);
  box(tub,p.knob,[0,-.698,-.166],[.091,.04,.041],.008);
  box(tub,p.orange,[0,-.69,-.144],[.044,.019,.003],.001);
}

function mainPanel(root:T.Group,p:Trim,updates:FrameUpdate[]) {
  const panel=group(root,"instrument cluster",[0,-.394,-.667]);
  panel.rotation.x=-.144;
  const d=new Instruments3D(panel,p.mig,p.chinese,p.eagle);
  const shape=new T.Shape();
  shape.moveTo(-.421,-.235);shape.lineTo(-.421,.041);
  shape.quadraticCurveTo(-.412,.123,-.345,.147);
  shape.quadraticCurveTo(-.23,.217,-.138,.204);
  shape.lineTo(.141,.204);
  shape.quadraticCurveTo(.284,.213,.352,.144);
  shape.quadraticCurveTo(.422,.122,.422,.036);
  shape.lineTo(.422,-.235);shape.lineTo(.239,-.235);
  shape.quadraticCurveTo(.215,-.11,.101,-.201);shape.lineTo(.086,-.32);
  shape.lineTo(-.086,-.32);shape.lineTo(-.101,-.201);shape.quadraticCurveTo(-.215,-.11,-.239,-.235);shape.closePath();
  const base=new T.ExtrudeGeometry(shape,{depth:.024,bevelEnabled:true,bevelSegments:2,bevelThickness:.003,
    bevelSize:.0035,curveSegments:12,steps:1});
  // A fitted paint and occlusion atlas. Project the same panel definition
  // used by the instruments so a moved bezel carries its own contact shadow.
  const coating=canvas(1536,1024);
  const sx=1536/.912, sy=1024/.61;
  const col=p.mig?"#748288":p.chinese?"#536d73":"#8e969b";
  coating.fillStyle=col;coating.fillRect(0,0,1536,1024);
  const random=randomSource(219);
  coating.save();
  coating.translate(768,404);coating.scale(sx,-sy);
  const recess=(x:number,y:number,w:number,h:number)=>{
    coating.save();
    coating.shadowColor="#02070bb8";coating.shadowBlur=19;coating.shadowOffsetY=11;
    coating.fillStyle="#222829";coating.beginPath();coating.roundRect(x-w/2,y-h/2,w,h,.006);coating.fill();
    coating.restore();
  };
  const seam=(x:number,y:number,z:number,t:number)=>{
    coating.lineWidth=.0015;coating.strokeStyle="#17222b92";
    coating.beginPath();coating.moveTo(x,y);coating.lineTo(z,t);coating.stroke();
    coating.lineWidth=.0008;coating.strokeStyle="#c7cecf99";
    coating.beginPath();coating.moveTo(x+.001,y-.001);coating.lineTo(z+.001,t-.001);coating.stroke();
  };
  for(const sign of signs) {
    seam(sign*.082,-.315,sign*.082,-.014);
    seam(sign*.303,-.15,sign*.303,.181);
    seam(sign*.407,-.149,sign*.094,-.149);
    seam(sign*.084,-.189,sign*.084,-.318);
    seam(sign*.409,-.1,sign*.334,-.1);
    if(!p.mig && !p.chinese)recess(sign*(p.eagle?.217:.184),p.eagle?.107:.085,.173,.172);
  }
  if(p.mig)recess(.216,.122,.153,.154);
  if(p.chinese)recess(.178,.090,.168,.168);
  const shadow=coating.createLinearGradient(0,.24,0,-.24);
  shadow.addColorStop(0,"#020511e0");shadow.addColorStop(.36,"#050d1c31");
  shadow.addColorStop(.62,"#050d1c06");shadow.addColorStop(1,"#02040e8e");
  coating.fillStyle=shadow;coating.fillRect(-.5,-.389,1,.714);
  const baseUV=base.attributes.uv;
  for(let i=0;i<baseUV.count;++i){
    baseUV.setXY(i,.5+base.attributes.position.getX(i)/.912,
      1-404/1024+base.attributes.position.getY(i)/.61);
  }
  const casing=new T.MeshStandardMaterial({map:texture(coating),roughness:.53,metalness:.28,
    bumpMap:p.shell.bumpMap,bumpScale:.001,side:T.DoubleSide});
  mesh(panel,base,casing,[0,0,-.032]);
  for(const side of signs) {
    for(let i=0;i<5;++i) screw(panel,p,side*.405,.047-.052*i,-.002,.004);
    const support=group(panel,"support rail",[side*.415,-.179,-.044]);
    box(support,p.shell,[0,0,0],[.027,.308,.067],.007);
    for(let k=0;k<8;++k) screw(support,p,0,k*.035-.12,.037,.005);
  }
  const dial=(name:string,x:number,y:number,r=.031,z=.005)=>{
    recess(x,y,r*2.29,r*2.29);
    d.dial(name,x,y,r,z);
  };
  if(p.eagle){
    // Early Eagle-style single-seat layout. The shared screen atlas supplies
    // the live flight data. Pairs on the right have separate engine bindings.
    const leftX=-.211,rightX=.218;
    d.scope(leftX,.107,.116,.007);
    d.scope(rightX,.107,.115,.005,true,true);
    ring(panel,p.rubber,[rightX,.107,.055],.059,.005,64);
    for(const x of [leftX,rightX]){
      for(let j=0;j<3;j++)
        knob(panel,p,x<0?-.285:x-.083,.079+j*.038,.037,.0075,false);
      p.plate(panel,x<0?"RADAR":"NAV",[x+.043,.034,.05],.045,.011);
    }
    // The radio and HUD controls sit BELOW the combiner pedestal. Keeping
    // the aft lip below its sight line also exposes the top row at eye level.
    const center=group(panel,"Eagle radio and illumination unit",[0,.114,.048]);
    center.rotation.x=-.098;
    box(center,p.black,[0,.006,-.022],[.223,.161,.063],.009);
    moduleBox(center,p,-.008,.048,.015,.195,.074,p.panel);
    moduleBox(center,p,-.008,-.025,.015,.195,.068,p.black);
    moduleBox(center,p,.099,.007,.013,.021,.133,p.panel);
    for(const side of signs){
      box(center,p.steel,[.105*side,.004,-.005],[.004,.137,.016],.001);
      screw(center,p,side*.095,.075,.018);
      screw(center,p,side*.095,-.052,.018);
    }
    const repeat=new T.MeshBasicMaterial({color:"#d5e1d0",toneMapped:false});
    repeat.name="eagle_repeat";
    box(center,p.rubber,[-.02,.057,.018],[.149,.033,.006],.003);
    rect(center,repeat,[-.02,.057,.0215],.142,.029);
    p.plate(center,"VOL",[.071,.068,.018],.021,.008);
    knob(center,p,.071,.047,.018,.0095);
    for(let j=0;j<4;j++){
      const x=-.079+j*.039;
      knob(center,p,x,.024,.017,.008);
      const h=group(center,"radio selector tab",[x,.024,.044]);
      h.rotation.z=.17*(j-2);
      box(h,p.shell,[0,-.003,0],[.008,.018,.005],.001);
      box(h,p.ink,[0,.004,.003],[.0014,.009,.001]);
      p.plate(center,["BRT","SYM","RTCL","CAM"][j],[x,-.003,.017],.03,.009);
      toggle(center,p,x,-.017,.018,j!==2);
      ring(center,p.alloy,[x,-.017,.023],.0076,.0009,16);
      if(j===1)toggle(center,p,x,-.045,.018,true);
      else {
        knob(center,p,x,-.045,.016,.010);
        for(let k=0;k<9;k++){
          const a=k*Math.PI/8;
          box(center,p.ink,[x+Math.cos(a)*.013,-.045+Math.sin(a)*.013,.017],
            [.002,.00095,.0007]).rotation.z=a;
        }
      }
    }
    p.plate(center,"HUD",[.066,-.005,.017],.038,.009);
    p.plate(center,"SET",[.066,-.019,.017],.032,.009);
    knob(center,p,.067,-.042,.018,.011);
    p.plate(center,"REC",[.099,.039,.015],.017,.008);
    for(const y of [.014,-.023])toggle(center,p,.099,y,.015,true);
    // The outboard fire handles are shrouded, the warning tablet is on the right.
    moduleBox(panel,p,-.349,.067,.011,.086,.077,p.black);
    for(const side of signs){
      const x=-.349+side*.02;
      ring(panel,p.steel,[x,.054,.018],.017,.0025,24);
      rod(panel,p.red,[x,.054,.014],[x,.054,.023],.014,.013,22);
      p.plate(panel,side<0?"L FIRE":"R FIRE",[x,.054,.024],.023,.01,"#f5c4a8","#7c251d");
    }
    box(panel,p.stripes,[-.349,.088,.019],[.035,.021,.003],.001);
    toggle(panel,p,-.349,.088,.021,true);
    for(const side of signs)for(const j of [-1,0,1]){
      const a=(j+1)*Math.PI/2+(side>0?0:Math.PI);
      if(j===1)continue;
      const x=rightX+.065*Math.cos(a),y=.107+.065*Math.sin(a);
      box(panel,p.knob,[x,y,.055],[.017,.012,.005],.002).rotation.z=a;
      box(panel,p.ink,[x,y,.058],[.004,.006,.001]).rotation.z=a;
    }
    // Centre attitude/heading stack and imperial standby dials.
    dial("adi",.001,-.015,.048);
    dial("hsi",.001,-.133,.047);
    dial("ias",-.146,-.013,.038);
    dial("aoa",-.14,-.098,.027);
    dial("g",-.14,-.168,.027);
    dial("alt",.139,-.011,.035);
    dial("vsi",.135,-.092,.027);
    dial("radalt",.129,-.159,.025);
    for(let i=0;i<2;i++){
      const x=.222+.069*i;
      dial("rpm"+i,x,.004,.025);
      dial("egt"+i,x,-.065,.025);
      dial("flow"+i,x,-.128,.023);
      dial("oil"+i,x,-.184,.018);
      dial("hyd"+i,.365,.017-.059*i,.019);
    }
    dial("fuel",.367,-.117,.028);
    dial("volts",.361,-.183,.018);
    dial("clock",-.034,-.245,.023);
    dial("mach",.032,-.245,.023);
    // Lower left stores display. The station masses and internal fuel
    // come from the same pose as the external model, including in replay.
    const m=group(panel,"stores and fuel monitor",[-.278,-.076,.013]);
    moduleBox(m,p,0,0,.012,.175,.185,p.black);
    box(m,p.rubber,[0,.003,.014],[.136,.14,.013],.009);
    const status=new T.MeshBasicMaterial({color:"#090f10",toneMapped:false});
    status.name="powerplant";
    rect(m,status,[0,.003,.021],.125,.128);
    for(const side of signs){
      for(let i=-2;i<=2;i++){
        for(const axis of [0,1]){
          const x=axis?i*.025:side*.076,y=axis?side*.078+.003:i*.024;
          box(m,p.knob,[x,y,.016],[.016,.016,.007],.002);
          box(m,i===0?p.ink:p.shell,[x,y,.021],[.012,.011,.005],.0015);
          if(axis&&side>0)p.plate(m,["L","LC","C","RC","R"][i+2],[x,y,.024],.011,.007,"#161913","#bbbdad");
        }
      }
    }
    toggle(m,p,.075,-.073,.018,true);
    moduleBox(panel,p,-.079,-.051,.014,.037,.159);
    for(const y of [.004,-.111]){
      box(panel,p.stripes,[-.079,y,.019],[.029,.03,.008],.003);
      if(y<0)toggle(panel,p,-.079,y,.024,true);
      else {
        rod(panel,p.yellow,[-.079,y,.022],[-.079,y,.04],.015,.017,20);
        ring(panel,p.black,[-.079,y,.041],.014,.0018,22);
        p.plate(panel,"JETT",[-.079,y,.042],.022,.01);
      }
    }
    p.plate(panel,"STEER",[-.079,-.038,.016],.031,.01);
    knob(panel,p,-.079,-.065,.017,.012);
    // Separate the warning strip, gauge bezels and hardware. Stencil
    // panels have a higher local contrast than their mounting panel.
    for(const side of signs)for(const x of [.06,.18,.33]){
      screw(panel,p,side*x,-.215,.004,.0032);
    }
    for(const y of [-.019,-.074,-.132]){
      box(panel,p.rubber,[.077,y,.007],[.026,.033,.026],.004);
      box(panel,p.panel,[.077,y,.022],[.019,.026,.009],.002);
    }
    for(const [i,t] of ["RPM","EGT","FUEL","OIL"].entries())
      p.plate(panel,t,[.257,.001-i*.063,.013],.022,.008);
    alertStrip(panel,p,updates,.35,.072,.012,.083);
  }else if(p.chinese) {
    // Authentic Chengdu J-7G cockpit: wide-angle central HUD UFC, single
    // prominent right KLJ-6E radar/tactical MFD, left/center metric round
    // standby flight instruments, WP-13F single-engine dials + digital readout,
    // RWR azimuth ring, and Chinese caution/warning matrix.
    display(panel,p,d,.178,.090,.132);
    // Anti-glare hood shrouding the right KLJ-6E MFD.
    for(const side of signs)box(panel,p.black,[.178+side*.080,.090,.056],[.006,.158,.052],.002);
    box(panel,p.black,[.178,.172,.056],[.166,.007,.052],.002);
    // Central Up-Front Controller (UFC) keypad & HUD mode block.
    moduleBox(panel,p,0,.145,.046,.168,.116,p.black);
    const ufcCols=["1","2","3","4","5","6","7","8","9","清","0","确"];
    for(let j=0;j<4;++j)for(let i=0;i<3;++i){
      const ux=-.048+i*.024, uy=.176-j*.021;
      box(panel,p.knob,[ux,uy,.052],[.019,.016,.010],.002);
      p.plate(panel,ufcCols[j*3+i],[ux,uy,.058],.014,.012);
    }
    for(let j=0;j<4;++j){
      const uy=.176-j*.021;
      box(panel,p.panel,[.042,uy,.050],[.062,.017,.010],.002);
      p.plate(panel,["导航","空空","格斗","返航"][j],[.042,uy,.056],.056,.013,"#a8f49d","#121a18");
    }
    knob(panel,p,-.052,.099,.048,.009,true);
    knob(panel,p,.052,.099,.048,.009);
    p.plate(panel,"平显亮度 • 模式",[0,.099,.051],.078,.012);
    // Left upper weapon/radar master control subpanel (PL-5E / PL-8 / 30mm).
    moduleBox(panel,p,-.246,.116,.014,.186,.092,p.panel);
    p.plate(panel,"武器主控 • 导弹 • 航炮",[-.246,.146,.018],.164,.014);
    for(let j=0;j<4;++j)toggle(panel,p,-.312+.038*j,.110,.019,j%2===0,j===0);
    knob(panel,p,-.180,.104,.019,.012,true);
    // Primary center flight stack (metric ADI + HSI).
    dial("adi",0,.008,.048);
    dial("hsi",0,-.110,.045);
    // Left metric round flight instrument matrix (km/h, m, m/s, Mach, AoA, G).
    dial("ias",-.126,.012,.038);
    dial("alt",-.226,.012,.038);
    dial("vsi",-.126,-.088,.035);
    dial("mach",-.226,-.088,.034);
    dial("aoa",-.318,.024,.032);
    dial("g",-.318,-.062,.028);
    dial("radalt",-.126,-.168,.027);
    // Right WP-13F single-engine cluster + digital fuel/oil + Chinese warnings + RWR.
    dial("rpm0",.120,-.046,.035);
    dial("egt0",.206,-.046,.035);
    dial("hyd0",.344,.044,.028);
    dial("volts",.344,.114,.022);
    readout(panel,p,updates,.224,-.132,.011,false,true);
    alertStrip(panel,p,updates,.338,-.060,.014,.114);
    // RWR (雷达告警) circular azimuth display on lower-right corner.
    moduleBox(panel,p,.344,-.146,.010,.082,.078,p.black);
    for(let j=0;j<12;++j){
      const a=2*Math.PI*j/12;
      box(panel,p.knob,[.344+Math.sin(a)*.028,-.146+Math.cos(a)*.026,.014],[.007,.004,.004]).rotation.z=-a;
    }
    p.plate(panel,"告警",[.344,-.146,.016],.036,.014,"#78ed78","#101815");
    // Emergency pull handle (left lower).
    box(panel,p.yellow,[-.240,-.148,.036],[.052,.042,.024],.005);
    p.plate(panel,"应急放轮",[-.240,-.148,.049],.046,.013,"#101415","#f2b323");
  } else if(!p.mig) {
    display(panel,p,d,-.184,.085,.128,true);
    display(panel,p,d,.184,.085,.128);
    keypad(panel,p,0,.143,.083);
    box(panel,p.black,[0,.141,.026],[.149,.148,.091],.011);
    dial("adi",0,.006,.046);
    dial("hsi",0,-.112,.044);
    dial("ias",-.224,-.059,.035);
    dial("alt",-.132,-.059,.034);
    dial("vsi",-.317,-.059,.031);
    dial("aoa",-.323,.036,.03);
    dial("g",-.304,.111,.019);
    dial("radalt",.131,-.056,.036);
    dial("hyd0",.353,-.043,.027);
    dial("volts",.344,.033,.022);
    dial("oil0",.334,.1,.02);
    readout(panel,p,updates,.243,-.077,.011,false,p.chinese);
    alertStrip(panel,p,updates,.344,-.136,.014,.104);
    for(const side of signs) {
      if(side>0) continue;
      box(panel,p.black,[side*.309,-.128,.007],[.058,.031,.014],.003);
      for(let i=0;i<3;++i)rod(panel,p.steel,[side*.309+(i-1)*.017,-.128,.014],
        [side*.309+(i-1)*.017,-.128,.018],.0054);
    }
    box(panel,p.yellow,[-.123,-.146,.04],[.048,.046,.025],.005);
    p.plate(panel,p.chinese?"拉出":"PULL",[-.123,-.146,.053],.04,.013,"#101415","#f2b323");
  } else {
    // Early 9.12 instrument scan. The upper right repeater and the
    // sight-control panel sit above the row of mechanical instruments.
    display(panel,p,d,.216,.122,.115);
    moduleBox(panel,p,0,.128,.042,.209,.106,p.knob);
    box(panel,p.black,[0,.179,.051],[.224,.018,.061],.005);
    for (const side of signs) {
      const xx=side*.069;
      knob(panel,p,xx,.12,.051,.017,true);
      ring(panel,p.black,[xx,.12,.054],.023,.002,28);
      for(let j=0;j<=6;j++){
        const theta=(j-3)*.665;
        box(panel,p.ink,[xx+.027*Math.sin(theta),.12+.027*Math.cos(theta),.054],[.0012,.004,.002]).rotation.z=-theta;
      }
      p.plate(panel,side<0?"ЯРКОСТЬ":"СЕТКА",[xx,.087,.055],.051,.011);
      toggle(panel,p,side*.019,.123,.053,side<0);
    }
    p.plate(panel,"ДЕНЬ   НОЧЬ",[0,.156,.054],.063,.013);
    const left=group(panel,"switch panel");
    moduleBox(left,p,-.282,.11,.014,.162,.09);
    p.plate(left,"ГЛАВН   ОРУЖ   СЕРИЯ",[-.282,.138,.018],.142,.013);
    for(let j=0;j<4;j++)toggle(left,p,-.337+.034*j,.105,.019,j%2===0,j===0);
    knob(left,p,-.225,.096,.019,.011);
    for(const sign of signs) {
      const narrow=.137*sign;
      box(panel,p.alloy,[narrow,.068,.012],[.012,.2,.012],.002);
      screw(panel,p,narrow,.057,.022,.004);
      screw(panel,p,narrow,.146,.022,.004);
    }
    // Extra dynamic faces use separate regions of the shared instrument
    // atlas. The clock, pressure and temperature needles remain 3D hands.
    const surface=(name:string,x:number,y:number,w:number,h:number,round=false)=>{
      const material=new T.MeshBasicMaterial({color:0xffffff});
      material.name=name;
      if(round){
        const r=w*.5;
        box(panel,p.black,[x,y,.007],[w+.019,w+.019,.02],.008);
        rod(panel,p.knob,[x,y,.013],[x,y,.028],r+.009,r+.005,40);
        ring(panel,p.black,[x,y,.029],r+.0025,.0023,36);
        disc(panel,material,[x,y,.0292],r,40);
        for(const side of signs)for(const edge of signs)screw(panel,p,x+side*r,y+edge*r,.021,.0029);
      }else{
        box(panel,p.black,[x,y,.012],[w+.011,h+.014,.029],.004);
        rect(panel,material,[x,y,.027],w,h);
      }
    };
    surface("alpha_g",-.157,.127,.071,.071,true);
    rod(panel,p.black,[-.154,.186,.008],[-.154,.186,.031],.013,.012,24);
    bulb(panel,p.red,[-.154,.186,.032],[.009,.009,.005],16);
    dial("ias",-.241,.005,.041);
    dial("alt",-.241,-.094,.038);
    dial("adi",-.121,.006,.050);
    dial("hsi",-.121,-.121,.048);
    dial("vsi",-.011,.009,.036);
    dial("radalt",.095,.004,.041);
    surface("rpm_pair",.196,.004,.076,.076,true);
    dial("clock",-.013,-.172,.027);
    dial("mach",-.013,-.085,.029);
    dial("egt0",.095,-.087,.033);
    dial("egt1",.18,-.087,.033);
    surface("tape",.275,-.043,.043,.155);
    surface("checks",.352,-.06,.076,.235);
    for(const sign of signs){
      dial("hyd"+(sign<0?0:1),.135+sign*.044,-.168,.029);
      p.plate(panel,sign<0?"ОСН":"БУСТ",[.135+sign*.044,-.209,.014],.046,.012);
    }
    moduleBox(panel,p,.267,-.175,.01,.078,.073,p.black);
    for(let j=0;j<12;j++){
      const a=2*Math.PI*j/12;
      const x=.267+Math.sin(a)*.027,y=-.175+Math.cos(a)*.025;
      box(panel,p.knob,[x,y,.014],[.007,.004,.004]).rotation.z=-a;
    }
    p.plate(panel,"СПО",[.267,-.173,.016],.035,.014);
    moduleBox(panel,p,-.317,-.051,.004,.044,.141,p.panel);
    for(let i=0;i<4;i++)toggle(panel,p,-.318,-.099+i*.032,.009,i%2===0);
    p.plate(panel,"ШАССИ",[-.373,.047,.019],.046,.013);
    // Short anti-glare curtains surround the repeater.
    for(const side of signs){
      box(panel,p.black,[.216+side*.068,.122,.07],[.005,.138,.058],.002);
      line(panel,p.rubber,[[.283*side,.169,.027],[.295*side,.151,.021],[.305*side,.112,.011]],.004,7,3);
    }
  }
  for(const side of signs){
    const x=side*.248;
    if((!p.mig || side<0) && !p.eagle){
      moduleBox(panel,p,x,p.mig?-.198:-.193,.012,p.mig?.179:.238,p.mig?.057:.073);
      p.plate(panel,p.mig?"УПРАВЛЕНИЕ":p.chinese?(side<0?"告警 • 复位":"显控面板"):side<0?"CAUTION   •   RESET":"DISPLAY   CONTROL",
              [x,-.169,.013],.126,.014);
      for(let j=-2;j<=2;j++){
        if(j===0)knob(panel,p,x,-.196,.016,.016,true);
        else toggle(panel,p,x+.041*j,-.191,.016,j<0,side<0&&j===-2);
      }
    }
    if(p.eagle)continue;
    const pos:V=[.382*side,p.mig?-.207:-.184,.026];
    knob(panel,p,...pos,.019);
  }
  // Gear handle and translucent three-light subpanel.
  const lever=group(panel,"undercarriage lever",[-.38,-.086,.024]);
  rod(lever,p.alloy,[0,0,0],[0,-.039,.072],.006,.008);
  rod(lever,p.rubber,[-.018,-.041,.078],[.018,-.041,.078],.019);
  rod(lever,p.ink,[-.015,-.041,.078],[.015,-.041,.078],.02);
  updates.push(s=>{lever.rotation.x=(s.controls.gear-1)*1.06;});
  const lights=unlit("#0c291a");
  lights.name="green lights";
  for(const [x,y] of [[0,.013],[.012,-.011],[-.012,-.011]]){
    const xx=(p.eagle?-.39:-.377)+x, yy=(p.eagle?.002:.015)+y;
    ring(panel,p.knob,[xx,yy,.022],.009,.002,16);
    disc(panel,lights,[xx,yy,.0223],.0078,18);
  }
  updates.push(s=>lights.color.set(!s.powered || s.controls.gear<.02?"#11201a":
    s.controls.gear>.985?"#32f371":"#fc751f"));
  if(!p.eagle)moduleBox(panel,p,0,-.222,.008,.125,.081,p.black);
  if(!p.eagle)for(const sign of signs){
    toggle(panel,p,sign*.036,-.233,.01,sign>0);
    p.plate(panel,p.mig?(sign<0?"ПИТ":"ОСВ"):p.chinese?(sign<0?"电源":"亮度"):(sign<0?"PWR":"BRT"),[sign*.036,-.204,.009],.041,.014);
  }
  if(!p.eagle)knob(panel,p,0,-.226,.012,.014);
  // Vertical rows of retaining screws and injector pin covers.
  for(const side of signs) for(let i=0;i<3;++i){
    screw(panel,p,side*.073,-.169-i*.054,.0001,.004);
    if(!p.mig)screw(panel,p,side*.326,-.132+i*.093,.002);
  }
  coating.restore();
  for(let i=0;i<1200;++i) {
    coating.fillStyle=random()>.5?"#c1c3bd55":"#00000044";
    coating.fillRect(random()*1536,random()*1024,.4+random()*1.9,.45+random()*.82);
  }
  casing.map!.needsUpdate=true;
  return d;
}

function seatBack(root:T.Group,p:Trim){
  // Terminate the rear deck inside the cockpit sill. The old full-width
  // slab extended through the lower corners of the new side glass.
  const deck=group(root,"rear shelf");
  const width=p.chinese?.602:p.mig?.726:.81;
  const length=p.chinese?.194:p.mig?.369:.522;
  const high=p.chinese?-.248:p.mig?-.173:-.241;
  box(deck,p.rubber,[0,high-.351,.46],[width,.697,.081],.012);
  box(deck,p.panel,[0,high-.031,.416+length*.5],[width,.059,length],.013);
  for(const s of signs){
    const x=s*(width*.5-.059);
    const conduit:V[]=[[x,high-.112,.389],[x,high-.009,.392],
      [x*.977,high+.023,.476],[x*.87,high+.023,.37+length]];
    line(deck,p.rubber,conduit,.012,9,4);
    for(const k of [.36,.62,.87]){
      const z=.42+k*length;
      box(deck,p.knob,[x*.92,high+.017,z],[.057,.031,.014],.004);
      rod(deck,p.steel,[x*.92,high+.033,z],[x*.92,high+.036,z],.006,.005,9);
    }
  }
  const base=group(root,"ejection seat",[0,p.mig?-.053:-.047,0]);
  const cloth=p.mig?p.leather:p.chinese?color("#40483a",.85,.036):p.rubber;
  box(base,p.black,[0,-.389,.257],[.49,.706,.147],.052).rotation.x=.159;
  box(base,cloth,[0,-.419,.165],[.431,.676,.092],.036).rotation.x=.159;
  box(base,p.rubber,[0,-.018,.293],[.388,.381,.202],.052);
  box(base,cloth,[0,.01,.192],[.361,.31,.087],.041);
  for(const s of signs){
    const rail:V=[s*.211,.109,.36];
    rod(base,p.steel,[s*.211,-.674,.248],rail,.018,.018,14);
    bulb(base,p.knob,rail,[.024,.021,.024],12);
    box(base,p.black,[s*.193,.026,.278],[.055,.186,.107],.017);
    for(const y of [-.04,.078]){
      rod(base,p.steel,[s*.219,y,.255],[s*.226,y,.255],.011,.009,10);
      box(base,p.black,[s*.227,y,.255],[.001,.012,.002]);
    }
    line(base,p.black,[[s*.138,.161,.177],[s*.169,.153,.174],[s*.177,.125,.174],
      [s*.177,-.121,.174],[s*.17,-.135,.174],[s*.14,-.144,.174]],.0026,6,5);
  }
}

export class Cockpit {
  readonly root=new T.Group();
  private readonly dials:Instruments3D;
  private readonly moves:FrameUpdate[]=[];
  private readonly trim:Trim;

  constructor(readonly id:PlayerId){
    const mig=id==="MiG-29A",chinese=id==="J-7G";
    const p=this.trim=new Trim(mig,chinese,id==="F-15C");
    const root=this.root;
    root.name=id+" / flight deck";
    windshield(root,p);
    if(mig)fulcrumTub(root,p);
    box(root,p.black,[0,-.679,-.757],[1.094,.694,.101]);
    box(root,p.rubber,[0,-.927,-.179],[1.076,.073,1.639]);
    if(!p.eagle)seatBack(root,p);
    for(const s of signs) {
      leftConsole(root,p,s,this.moves);
      box(root,p.panel,[s*.47,-.622,-.053],[.071,.595,1.19],.014);
      if(mig||p.eagle)continue;
      // Two independent rescue handle grips with physical metal fittings.
      const e=group(root,"seat release",[s*.233,-.714,-.141]);
      rod(e,p.stripes,[0,0,0],[0,.019,.109],.014);
      for(const z of [0,.12])box(e,p.red,[0,-.017,z],[.019,.104,.018],.007);
    }
    this.dials=mainPanel(root,p,this.moves);
    new Sight(root,id);
    controlStick(root,p,this.moves);
    batch(root);
    root.traverse(o=>{if(o instanceof T.Mesh){o.castShadow=false;o.receiveShadow=false;}});
  }

  update(s:Instruments,ambient=1){
    for (const fn of this.moves) fn(s);
    this.dials.update(s,Math.max(s.powered?.58:0,ambient));
    this.trim.words.color.setScalar(clamp(ambient+(s.powered?.13:0),.12,1.));
  }
}
