// SPDX-License-Identifier: GPL-3.0-or-later
// Independent visual components. Coordinates are local to the suspension
// datum, just like a fuselage, with the nose facing -Z. No flight parameters.
import * as T from "three";
import {prime,joint,hatch,painted} from "./finish";
import {dropTank,tankIds} from "./external_stores";
import {batch,box,bulb,canvas,color,group,loft,mesh,rod,type Station,type V} from "./geometry";

const body=color(0xdbddda,.46,.24),porcelain=color(0xe9e4d9,.34,.12);
const pewter=color(0x949a9d,.42,.69),steel=color(0x62696d,.37,.75);
const alloy=color(0xadb6b7,.43,.69),graphite=color(0x303638,.46,.54);
const black=color(0x15191d,.47,.25),red=color(0xa23527,.63),amber=color(0xd5a132,.7);
const sand=color(0x976130,.732),lens=color(0x253834,.19,.66);
const paint=color(0xb8c2c8,.5,.19),blue=color(0x386c98,.51,.26);
const ids=["","", "AIM-9L","AIM-9M","R-60M","R-73","AIM-7M","R-27R","UB","PRACTICE","AIM-9B","R-3S","PL-2","PL-5E","PL-8","R-27T",
  "AIM-120"];
ids[26]="PL-12";
ids[32]="HQ-9";ids[33]="PAC-2";ids[34]="48N6E";
ids[35]="MICA";
ids[36]="RED TOP";
ids[29]="TC-1";ids[30]="TC-2";ids[31]="AIM-9P4";
for(const id of tankIds){
  if(ids[id]!==undefined)throw Error("Duplicate store id "+id);
  ids[id]="EXT "+id;
}
for(let id=2;id<ids.length;id++)if(!ids[id])throw Error("Missing store id "+id);
export const storeCount=ids.length;

type XY=[number,number];

export function component(id:number) {
  if(tankIds.includes(id))return dropTank(id);
  const p=new T.Group();
  p.name=ids[id];
  const r=id===36?.109:id===35?.09:id>=32?[.235,.205,.25][id-32]:id===26?.096:id===30?.09:id===29||id===31?.064:[0,0,.064,.064,.06,.085,.101,.115,.154,.149,.064,.064,.065,.0635,.080,.115,.09][id];
  const radius=(z:number,w:number):Station=>[z,w,-w,w];
  const tube=(m:T.Material,a:number,b:number,w=r)=>rod(p,m,[0,0,a],[0,0,b],w,w,32);
  const shell=(m:T.Material,points:XY[])=>loft(p,m,points.map(a=>radius(...a)),40);
  function strip(z:number,width=.008,m=pewter,w=r){
    // A service band is an open sleeve. Two adjacent solid cylinders
    // otherwise put opposite, coincident end caps across the whole body.
    rod(p,m,[0,0,z],[0,0,z+width],w+.0009,w+.0009,32,true);
  }
  function seams(at:number[]) {
    for(const z of at){
      strip(z,.004,steel);
      strip(z+.004,.007,alloy);
      for(let i=0;i<10;i++){
        const a=i*Math.PI*.2;
        const X=Math.cos(a),Y=Math.sin(a);
        rod(p,graphite,[X*r,Y*r,z+.01],[X*(r+.0018),Y*(r+.0018),z+.01],.0025,.0025,5);
      }
    }
  }
  // A closed, double-bevelled plate with a tapered leading edge. All fins
  // share the shell's draw batches, including fillets and hinge covers.
  function cruciform(points:XY[],m:T.Material,clock=.25,t=.006) {
    const geometry=new T.BufferGeometry(),vertices:number[]=[];
    for(let i=0;i<4;i++) {
      const a=(clock+i*.5)*Math.PI,c=Math.cos(a),s=Math.sin(a);
      const point=([z,h]:XY,w:number):V=>[h*c-w*s,h*s+w*c,z];
      const center=points.reduce<XY>((q,v)=>[q[0]+v[0]/points.length,q[1]+v[1]/points.length],[0,0]);
      for(let k=0;k<points.length;k++) {
        const x=points[k],y=points[(k+1)%points.length];
        vertices.push(...point(x,0),...point(y,0),...point(center,t),
                      ...point(y,0),...point(x,0),...point(center,-t));
      }
    }
    geometry.setAttribute("position",new T.Float32BufferAttribute(vertices,3));
    geometry.computeVertexNormals();
    geometry.setAttribute("uv",new T.Float32BufferAttribute(new Float32Array(vertices.length*2/3),2));
    mesh(p,geometry,m);
  }
  function exhaust(z:number,w=r) {
    tube(steel,z-.049,z-.023,w+.001);
    tube(graphite,z-.023,z,w*.986);
    tube(black,z,z+.001,w*.76);
    tube(alloy,z+.001,z+.003,w*.61);
    tube(black,z+.003,z+.004,w*.57);
    for(let j=0;j<4;j++){
      const a=j*Math.PI*.5+Math.PI*.25;
      box(p,steel,[Math.cos(a)*w*.97,Math.sin(a)*w*.97,z-.044],[.022,.022,.079],.003).rotation.z=a;
    }
  }
  function spine(from:number,to:number,angle:number,size=.17){
    const q=box(p,alloy,[r*Math.cos(angle),r*Math.sin(angle),(from+to)*.5],[.009,r*size,to-from],.002);
    q.rotation.z=angle;
  }
  function window(z:number,w:number){
    // A separate bezel and a dark recessed lens keep a grazing highlight
    // on the glass rather than on the entire nose cap.
    const shield=new T.MeshStandardMaterial({color:"#2d4849",roughness:.128,metalness:.344,
      transparent:true,opacity:.62,depthWrite:false});
    bulb(p,shield,[0,0,z-.004],[w*1.013,w*1.013,w*.953],24);
    strip(z+.008,.004,graphite,w*1.034);
    const v=bulb(p,lens,[0,0,z],[w,w,w*.91],24);
    v.material=lens;
    strip(z-.009,.022,alloy,w);
  }
  function stencils(z:number,length:number){
    const c=canvas(1024,512);
    prime(c);
    c.fillStyle=id===2||id===3||id===6?"#b8c2c8":"#dbddda";
    c.fillRect(0,0,1024,512);
    for(const x of [18,212,747,981]){
      joint(c,x,0,0,512,false);
      c.fillStyle="#131e252a";c.fillRect(x,0,1.24,512);
    }
    for(let i=0;i<4;i++){
      const y=44+128*i;
      hatch(c,366,y,112,40);
      c.strokeStyle="#14233052";c.lineWidth=1.6;
      c.beginPath();c.roundRect(366,y,112,40,7);c.stroke();
      for(const u of [373,471])for(const v of [y+7,y+33]){
        c.fillStyle="#37444a9e";c.fillRect(u,v,3,3);
      }
    }
    for(const o of [121,377]){
      c.save();c.translate(512,o);
      // Loft UVs run nose to tail. The port side looks at increasing
      // longitudinal coordinates, the starboard side at decreasing ones.
      if(o>200)c.scale(-1,1);else c.scale(1,-1);
      c.fillStyle="#545956";c.font="bold 24px monospace";
      c.fillText(ids[id]+"   019  28",55,6);
      for(let i=0;i<4;i++)c.fillRect(56,14+i*5,96+((i*17)%41),2);
      c.fillStyle="#a1332a";c.beginPath();
      c.moveTo(-386,0);c.lineTo(-300,0);c.lineTo(-333,13);c.lineTo(-300,0);c.lineTo(-333,-13);
      c.lineWidth=4;c.strokeStyle="#a1332a";c.stroke();
      c.font="bold 20px monospace";c.fillText(id===5||id===7||id===15?"УЧЕБНАЯ":"INERT",-275,8);
      c.restore();
    }
    const material=painted(c,.503,.097);
    shell(material,[[z,r+.00075],[z+length,r+.00075]]);
  }
  if(id===36){
    // Inert display shape on XR728. Scale and colour are photographic
    // fits. Use the common training hanger, with no functional interior.
    shell(lens,[[-1.605,.002],[-1.593,.049],[-1.568,.083],[-1.535,.102],[-1.508,.106]]);
    shell(pewter,[[-1.508,.106],[-1.464,r],[-1.391,r]]);
    tube(body,-1.391,1.482);
    shell(pewter,[[1.482,r],[1.54,.102],[1.602,.095]]);
    tube(graphite,1.602,1.605,.095);
    stencils(-1.289,.537);
    strip(-1.367,.051,blue);
    strip(.973,.034,blue);
    seams([-1.436,-.71,-.274,.069,.973,1.412]);
    cruciform([[-.249,r-.003],[.261,.401],[.646,.401],[.738,r-.003]],body,.25,.014);
    cruciform([[1.109,r-.004],[1.326,.241],[1.507,.241],[1.581,r-.004]],alloy,.25,.009);
    for(const a of [0,Math.PI])spine(-.617,1.206,a,.12);
  }else if(id>=32&&id<=34){
    // Three non-functional silhouettes for the trial editor. These are
    // separate from aircraft fittings and carry no guidance internals.
    const i=id-32, aft=[3.30,2.65,3.70][i],finish=[sand,paint,alloy][i];
    const tip=-aft,join=tip+[1.27,1.03,1.52][i];
    shell(i===1?graphite:porcelain,[[tip,.003],[tip+.18,.052],[join-.41,r*.82],[join,r]]);
    tube(finish,join,aft-.05);
    strip(join,.035,steel);strip(join+.18,.061,blue);strip(aft-.93,.043,amber);
    seams([join+.105,-.44,.26,aft-1.12,aft-.121]);
    if(i===1)cruciform([[aft-1.01,r],[aft-.27,.64],[aft-.08,.64],[aft-.07,r]],paint,.25,.02);
    else if(i===0)cruciform([[aft-1.34,r],[aft-.48,.57],[aft-.14,.57],[aft-.061,r]],alloy,.25,.019);
    else cruciform([[aft-.84,r],[aft-.33,.54],[aft-.08,.51],[aft-.08,r]],steel,.25,.021);
    for(let k=0;k<2;k++)spine(join+.24,aft-1.13,Math.PI*k,.21);
    exhaust(aft);
  }else if(id===16||id===26||id===30||id===35){
    // Inert visual variants of the shared training exhibit.
    const long=id===26,end=long?1.815:1.755;
    const cap=id===30?graphite:id===35?pewter:long?body:porcelain,coat=long?body:id===30||id===35?porcelain:paint;
    shell(cap,[[-end,.002],[-end+.046,.017],[-end+.125,.038],[-end+.239,.062],
      [-end+.345,r*.892],[-end+.472,r*.983],[-end+.534,r]]);
    tube(coat,-end+.534,end-.048);
    strip(-end+.534,.012,alloy);
    strip(-end+.586,.037,blue);
    strip(.749,.035,blue);
    const h=long?.319:.282;
    if(id===35){
      // The gallery silhouette uses the common inert training envelope.
      // Narrow longitudinal strips visually distinguish this exhibit.
      cruciform([[-.69,r-.004],[-.432,r+.039],[.927,r+.038],[.975,r-.004]],alloy,.25,.008);
      strip(-.848,.042,blue);strip(.851,.055,blue);
    }else cruciform([[long?-.387:-.274,r-.003],[.079,h],[.25,h],[.348,r-.003]],coat,.25,.011);
    cruciform([[end-.684,r-.002],[end-.349,h*.945],[end-.106,h*.945],[end-.063,r-.002]],coat,.25,.01);
    cruciform([[end-.163,.124],[end-.166,h*.912],[end-.141,h*.912],[end-.141,.119]],steel,.25,.011);
    for(const side of [-1,1])spine(-.697,end-.525,side>0?0:Math.PI,.129);
    seams([-end+.62,-.78,-.407,.358,.937,end-.179]);
    stencils(-.758,.341);
    exhaust(end-.021);
  }else if(id===7||id===15){
    if(id===15){
      window(-1.698,.067);
      shell(graphite,[[-1.698,.066],[-1.644,.083],[-1.612,.09]]);
      shell(porcelain,[[-1.612,.09],[-1.52,.107],[-1.383,r]]);
    }else shell(porcelain,[[-2.025,.002],[-1.977,.018],[-1.825,.061],[-1.649,.101],[-1.536,.114],[-1.383,r]]);
    tube(body,-1.383,1.944);
    strip(-1.39,.021,pewter);
    strip(-1.368,.007,graphite);
    // Small nose strakes, the characteristic reverse-taper paddles and
    // long swept tail planes make three different planforms.
    cruciform([[-1.28,.112],[-1.102,.193],[-.838,.193],[-.704,.112]],body);
    cruciform([[-.43,.103],[-.611,.479],[-.306,.485],[-.279,.112]],steel,.25,.012);
    cruciform([[-.413,.105],[-.562,.453],[-.327,.454],[-.302,.108]],alloy,.25,.014);
    cruciform([[1.118,.112],[1.444,.382],[1.821,.382],[1.919,.114]],pewter,.25,.012);
    cruciform([[1.754,.128],[1.747,.367],[1.804,.367],[1.888,.126]],steel,.25,.013);
    for(let i=0;i<4;i++){
      const a=(.25+i*.5)*Math.PI;
      const x=Math.cos(a),y=Math.sin(a);
      rod(p,steel,[x*.115,y*.115,-.493],[x*.115,y*.115,-.211],.026,.023,10);
      rod(p,alloy,[x*.115,y*.115,1.25],[x*.115,y*.115,1.877],.015,.02,10);
    }
    seams([-1.053,-.638,-.473,-.243,.519,.72,1.179,1.863]);
    for(const a of [0,Math.PI])spine(-.994,-.527,a,.51);
    stencils(-.209,.698);exhaust(1.989);
  }else if(id===4||id===5){
    const archer=id===5,z=archer?-1.451:-1.043,tail=archer?1.445:1.047;
    const f=z+.059;
    window(f,r*.69);
    shell(pewter,[[f,r*.68],[f+.025,r*.82],[f+.088,r*.968],[f+.145,r]]);
    tube(body,f+.141,tail-.044);
    strip(f+.093,.019,steel,r*.98);
    if(archer){
      for(let j=0;j<4;j++){
        const a=j*Math.PI*.5;
        const x=Math.cos(a),y=Math.sin(a);
        rod(p,steel,[x*r,y*r,f+.188],[x*.136,y*.136,f+.188],.007,.004,8);
        rod(p,graphite,[x*.136,y*.136,f+.145],[x*.136,y*.136,f+.214],.003,.004,8);
      }
      cruciform([[-1.214,.083],[-1.158,.148],[-.981,.148],[-.995,.083]],body);
      cruciform([[-.953,.082],[-.80,.19],[-.784,.19],[-.708,.082]],body);
      cruciform([[.737,.082],[.920,.254],[1.302,.254],[1.326,.082]],body,.25,.009);
      cruciform([[1.218,.090],[1.207,.246],[1.222,.246],[1.233,.090]],pewter,.25,.01);
      for(const a of [0,Math.PI]){spine(-1.083,-.651,a,.17);spine(.466,1.23,a);}
      seams([-1.115,-.696,-.507,.291,.361,.61,1.324]);
      stencils(-.478,.735);
    }else{
      cruciform([[-.841,.058],[-.812,.11],[-.737,.11],[-.679,.058]],body);
      cruciform([[-.694,.055],[-.533,.156],[-.515,.156],[-.462,.055]],alloy);
      cruciform([[.414,.059],[.64,.193],[.956,.193],[.964,.059]],body);
      cruciform([[.819,.154],[.849,.20],[.96,.20],[.955,.143]],graphite);
      seams([-.822,-.448,.233,.834]);stencils(-.416,.57);
    }
    if(archer){
      // The exhibit, carrier and replay share this original exterior.
      // The dark recess, lip highlight and four silhouettes must remain
      // readable from both a parked rear view and the flight camera.
      const rim=group(p,"exit collar");
      const soot=color("#27252a",.74,.34);
      loft(rim,steel,[[tail-.063,r+.0006,-r-.0006,r+.0006],[tail-.031,r,-r,r],
        [tail-.006,r*.91,-r*.91,r*.91],[tail,r*.765,-r*.765,r*.765]],48);
      loft(rim,soot,[[tail,r*.765,-r*.765,r*.765],[tail-.01,r*.703,-r*.703,r*.703],
        [tail-.042,r*.57,-r*.57,r*.57]],48);
      tube(black,tail-.044,tail-.042,r*.571);
      strip(tail-.062,.005,alloy,r+.0005);
      for(let j=0;j<4;j++){
        const angle=j*Math.PI*.5,u=Math.cos(angle),v=Math.sin(angle);
        const housing=group(rim,"exit fairing",[u*r*.845,v*r*.845,tail-.011]);
        housing.rotation.z=angle;
        box(housing,pewter,[.005,0,-.015],[.019,.033,.049],.004);
        rod(housing,alloy,[0,-.018,0],[0,.018,0],.007,.007,16);
        for(const side of [-1,1])rod(housing,graphite,[0,side*.018,0],[0,side*.019,0],.004,.004,12);
        const vane=group(housing,"plume vane");
        box(vane,soot,[-.017,0,.009],[.038,.021,.006],.002);
      }
    }else exhaust(tail);
  }else if(id===13||id===14){
    // PL-5E (2.893 m x 0.127 m, span 0.617 m) and PL-8 (2.95 m x 0.160 m, span 0.805 m).
    const pl8=id===14;
    const fwd=pl8?-1.475:-1.446,aft=pl8?1.475:1.446;
    window(fwd+.045,r*.68);
    shell(graphite,[[fwd+.045,r*.68],[fwd+.09,r*.88],[fwd+.16,r],[fwd+.32,r]]);
    tube(porcelain,fwd+.32,aft-.05);
    strip(fwd+.35,.032,blue);strip(fwd+.98,.025,amber);strip(aft-.36,.028,red);
    if(pl8){
      // Python-3 / PL-8 double-cropped delta canards and wide swept aft fins.
      cruciform([[-1.18,.08],[-1.01,.127],[-.88,.20],[-.72,.20],[-.655,.08]],porcelain,.25,.006);
      cruciform([[.63,.08],[1.055,.40],[1.315,.40],[1.433,.346],[1.445,.08]],alloy,.25,.009);
      seams([-1.14,-.62,.02,.65,1.38]);
    }else{
      // PL-5E slim swept forward canards and rollerons at rear tailplane.
      cruciform([[-1.16,.063],[-1.032,.095],[-.949,.157],[-.842,.157],[-.78,.063]],porcelain,.25,.005);
      cruciform([[.76,.063],[1.08,.308],[1.39,.308],[1.41,.063]],alloy,.25,.007);
      cruciform([[1.297,.271],[1.324,.308],[1.396,.308],[1.398,.264]],pewter,.25,.009);
      seams([-1.12,-.76,-.18,.74,1.35]);
    }
    stencils(-.35,.68);
    exhaust(aft);
  }else if(id>=10&&id<=12){
    // Early exercise rounds. Display housings, bands and nonfunctional
    // tail rollers are drawn independently of the later double-delta fit.
    const finish=[porcelain,alloy,body][id-10];
    const trim=[amber,blue,red][id-10];
    const cap=[graphite,pewter,steel][id-10];
    const aft=[1.366,1.39,1.412][id-10];
    window(-1.374,.031);
    shell(cap,[[-1.376,.031],[-1.303,.046],[-1.216,.061],[-1.157,r],[-.94,r]]);
    tube(finish,-.94,aft-.042);
    strip(-1.171,.014,alloy);strip(-.929,.039,trim);
    strip(-.428,.013,trim);strip(.655,.024,trim);
    if(id!==10)strip(.734,.009,graphite);
    const edge=[.173,.179,.18][id-10];
    cruciform([[-1.131,.061],[-.915,edge],[-.886,edge],[-.842,.062]],finish);
    cruciform([[.672,.062],[1.015,.282],[aft-.049,.282],[aft-.014,.06]],finish,.25,.008);
    cruciform([[1.166,.237],[1.208,.287],[aft-.042,.285],[aft-.02,.202]],steel,.25,.009);
    for(let n=0;n<4;n++){
      const a=(.25+n*.5)*Math.PI,c=Math.cos(a),s=Math.sin(a);
      const z=aft-.09;
      rod(p,pewter,[.261*c-.012*s,.261*s+.012*c,z],[.261*c+.012*s,.261*s-.012*c,z],.036,.036,12);
    }
    seams([-1.192,-.968,-.755,-.417,.682,aft-.108]);
    spine(-.644,.957,-Math.PI*.5);
    stencils(-.267,.714);
    exhaust(aft);
  }else if(id===2||id===3||id===29||id===31){
    window(-1.388,.034);
    const trainer=id===29||id===31;
    const surface=trainer?porcelain:paint;
    shell(id===29?alloy:graphite,[[-1.385,.035],[-1.341,.049],[-1.287,r],[-.842,r]]);
    tube(surface,-.843,1.389);
    if(id===29)cruciform([[-1.192,.062],[-1.044,.173],[-.944,.173],[-.907,.062]],alloy);
    else if(id===31)cruciform([[-1.192,.062],[-1.003,.145],[-.925,.068]],steel);
    else cruciform([[-1.222,.061],[-1.067,.102],[-.994,.178],[-.951,.178],[-.894,.061]],steel);
    cruciform([[.762,.062],[1.062,.315],[1.367,.315],[1.385,.062]],surface,.25,.009);
    cruciform([[1.26,.249],[1.279,.319],[1.37,.319],[1.376,.225]],steel,.25,.01);
    for(let j=0;j<4;j++){
      const a=(.25+j*.5)*Math.PI;
      rod(p,alloy,[.29*Math.cos(a),.29*Math.sin(a),1.286],[.29*Math.cos(a),.29*Math.sin(a),1.376],.017,.014,9);
    }
    seams([-1.28,-.844,-.31,.491,.743,1.362]);
    strip(-.712,.047,id===3?amber:blue);strip(.044,.039,sand);
    spine(-.606,.985,-Math.PI*.49);
    stencils(.097,.376);exhaust(1.432);
  }else if(id===6){
    shell(porcelain,[[-1.838,.001],[-1.724,.04],[-1.564,.081],[-1.422,r],[-1.305,r]]);
    tube(paint,-1.305,1.785);
    cruciform([[-.598,.098],[-.208,.503],[.043,.503],[.155,.098]],paint,.25,.014);
    cruciform([[1.024,.098],[1.452,.406],[1.707,.406],[1.739,.098]],paint,.25,.012);
    strip(-1.095,.052,amber);strip(.568,.051,sand);
    seams([-1.302,-.707,-.483,.323,1.129,1.672]);
    spine(-.808,1.248,Math.PI*.5);stencils(-1.036,.302);exhaust(1.83);
  }else if(id===8){
    shell(alloy,[[-.989,.132],[-.809,r],[.741,r],[.921,.145]]);
    tube(graphite,-.988,.924,.132);
    for(const side of [-1,1])for(const scale of [0,.49,.81]){
      const count=scale===0?1:scale<.6?6:12;
      for(let j=0;j<count;j++){
        const a=j*Math.PI*2/count;
        const x=scale*r*Math.cos(a),y=scale*r*Math.sin(a),z=side===1?.926:-.99;
        rod(p,alloy,[x,y,z],[x,y,z+.008*side],.019,.019,10);
        rod(p,black,[x,y,z+.008*side],[x,y,z+.009*side],.016,.016,10);
      }
    }
    seams([-.79,-.522,.55,.716]);strip(.323,.024,red);
  }else{
    shell(blue,[[-1.002,.002],[-.967,.044],[-.88,.101],[-.732,r],[.304,r],[.789,.065],[1.053,.024]]);
    cruciform([[.231,.143],[.724,.257],[1.028,.257],[1.043,.024]],blue,.25,.012);
    strip(-.665,.057,porcelain);strip(.03,.023,porcelain);
    tube(steel,1.01,1.061,.031);
  }
  // The training stores use a common mechanical attachment datum.
  for(const z of [-.12,.119]){
    const pin=r*.188;
    box(p,pewter,[0,r-.002,z],[pin*1.86,.014,.068],.003);
    rod(p,graphite,[-pin,r+.009,z],[pin,r+.009,z],.0085,.0085,12);
    for(const side of [-1,1])rod(p,alloy,[side*pin,r+.009,z],[side*(pin+.003),r+.009,z],.006,.006,8);
  }
  batch(p);
  return p;
}
