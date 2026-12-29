// SPDX-License-Identifier: GPL-3.0-or-later
// Independent 2000-5EI flight deck. Metres from the design eye, right / up /
// aft. The elevated head-level display and the three lower screens are
// distinct apertures. Register legends and other fitted furniture separately
// from live input, pressure, turbine, collimator and instrument channels.
import * as T from "three";
import {batch,box,bulb,canvas,color,disc,group,lerp,line,loft,mesh,quad,rect,ring,rod,surface,
  tau,texture,type V,type Station} from "./geometry";

import {mirageGlass,mirageSill} from "./mirage_glass";
import {MirageFinish,bodyUV} from "./mirage_finish";
import shell from "../../data/shells/Mirage-2000-5.json";

const named=(material:T.MeshStandardMaterial,label:string)=>{
  material.name=label;
  material.userData.dynamic=true;
  return material;
};
const material=(tone:string,rough=.613,metal=.152)=>color(tone,rough,metal);
const charcoal=material("#181d22"),face=material("#2e3539"),lampOff=material("#22272a",.335,.331);
const rubber=material("#101418",.876,.06),grey=material("#59676f"),alloy=material("#737e82",.408,.672);
const white=material("#d7d6c9",.516,.291),pale=material("#b2b8b3"),maroon=material("#8b3328");
const amber=material("#b38238",.394,.163),sand=material("#c2af74"),safety=material("#e5c64e");
const shade=material("#15191e",.916,.023);
const masterWarn=named(material("#4a2722",.621),"master warning");
const masterCaut=named(material("#504023",.621),"master caution");
const green=named(material("#224834",.522,.139),"green lights");

class LegendSheet{
  readonly c=canvas(2048,4096);
  readonly material=named(new T.MeshStandardMaterial({map:texture(this.c,8),
    roughness:.759,metalness:.061,side:T.DoubleSide}),"legend");
  readonly ids=new Map<string,number>();
  print(owner:T.Group,label:string,where:V,width:number,height:number,fill="#d9ddcf",base="#242a2e"){
    const key=label+"|"+fill+"|"+base;
    let n=this.ids.get(key);
    if(n===undefined){
      n=this.ids.size;
      if(n>=256)throw Error("Mirage engraving sheet full");
      this.ids.set(key,n);
      const c=this.c,x=(n%4)*512,y=Math.floor(n/4)*64;
      c.fillStyle=base;c.fillRect(x,y,512,64);
      c.fillStyle=fill;c.textAlign="center";c.textBaseline="middle";
      c.font="bold 47px Arial, sans-serif";
      const f=Math.min(.904*512/c.measureText(label).width,8.74*height/width);
      c.save();c.translate(x+256,y+34);c.scale(f,1);
      c.fillText(label,0,0);c.restore();
    }
    const glyph=rect(owner,this.material,where,width,height);
    const uv=glyph.geometry.attributes.uv;
    for(let j=0;j<uv.count;j++)uv.setXY(j,((n%4)+.007+.986*uv.getX(j))/4,
      1.-(Math.floor(n/4)+.037+.926*(1.-uv.getY(j)))/64);
    return glyph;
  }
}

function fastener(owner:T.Group,q:V,r=.0035,bright=false){
  const [x,y,z]=q;
  rod(owner,bright?alloy:charcoal,[x,y,z-.0012],[x,y,z+.0012],r,r*.871,10);
  box(owner,rubber,[x,y,z+.00127],[r*1.318,.00065,.00031]).rotation.z=(x+y)*26.;
}
function knob(owner:T.Group,at:V,r:number,depth=.017,red=false){
  const [x,y,z]=at;
  rod(owner,alloy,at,[x,y,z+.003],r*1.13,r*1.093,16);
  rod(owner,red?maroon:charcoal,[x,y,z+.003],[x,y,z+depth],r,r*.964,24);
  for(let k=0;k<11;k++){
    const a=tau*k/11,b=x+Math.cos(a)*r,d=y+Math.sin(a)*r;
    rod(owner,red?maroon:face,[b,d,z+.003],[b,d,z+depth-.002],r*.103,r*.101,5);
  }
  const angle=x*6.1+y*3.7;
  const atMark:V=[x+.486*r*Math.sin(angle),y+.486*r*Math.cos(angle),z+depth+.0005];
  box(owner,white,atMark,[r*.121,r*.716,.0008]).rotation.z=-angle;
}
function toggle(owner:T.Group,at:V,key="",red=false){
  const [x,y,z]=at;
  rod(owner,alloy,[x,y,z-.001],[x,y,z+.003],.0068,.0056,8);
  rod(owner,rubber,[x,y,z+.0029],[x,y,z+.0051],.0043,.004,9);
  const stem=key?group(owner,"switch "+key,[x,y,z+.004]):owner;
  const a:V=key?[0,0,0]:[x,y,z+.004];
  const b:V=key?[0,0,.016]:[x,y+.007,z+.019];
  rod(stem,alloy,a,b,.0025,.0019,8);
  rod(stem,red?maroon:white,b,[b[0],b[1],b[2]+.007],.0036,.0036,10);
  if(key)stem.rotation.x=.487;
}
function faceplate(owner:T.Group,c:LegendSheet,x:number,y:number,z:number,w:number,h:number,title:string){
  box(owner,face,[x,y,z-.006],[w,h,.011],.003);
  for(const s of [-1,1])for(const j of [-1,1])fastener(owner,[x+s*(w*.5-.005),y+j*(h*.5-.005),z],.0029,true);
  if(title)c.print(owner,title,[x,y+h*.5-.008,z+.0004],Math.min(w-.02,.0067*title.length),.01);
}

// The visual hierarchy is read from the published -5 frontal photograph.
// Dimensions are fitted in metres; the panel is not a reskinned earlier -C.
type DisplayId="primary"|"alpha_g"|"powerplant"|"rpm_pair";
const apertures:Record<DisplayId,{at:V,w:number,h:number,side:number}>={
  primary:{at:[0,-.225,-.536],w:.154,h:.131,side:0},
  alpha_g:{at:[-.195,-.345,-.536],w:.138,h:.112,side:-1},
  powerplant:{at:[.195,-.345,-.536],w:.138,h:.112,side:1},
  rpm_pair:{at:[0,-.45,-.502],w:.141,h:.146,side:0}
};

function wrap(w:number,h:number,r:number,z:number):V[]{
  const path:V[]=[];
  for(let quadrant=0;quadrant<4;quadrant++){
    const cx=(quadrant===0||quadrant===3)?w/2-r:r-w/2;
    const cy=quadrant<2?h/2-r:r-h/2;
    for(let j=0;j<=6;j++){
      const a=tau*(quadrant+j/6.)*.25;
      path.push([cx+r*Math.cos(a),cy+r*Math.sin(a),z]);
    }
  }
  return path;
}

// A soft rubber flare surrounds the high optical head. Its stepped opening
// follows the same lens outline in both models; there is no dark front slab.
function rimLoft(g:T.Group,m:T.Material,rings:V[][]){
  const vertices:number[]=[],uv:number[]=[],indices:number[]=[];
  const n=rings[0].length;
  for(let i=0;i<rings.length;i++)for(let j=0;j<n;j++){
    vertices.push(...rings[i][j]);uv.push(j/n,i/(rings.length-1));
    const a=i*n+j,b=i*n+(j+1)%n;
    if(i>0)indices.push(a-n,b-n,b,a-n,b,a);
  }
  mesh(g,surface(vertices,uv,indices),m);
}

function display(deck:T.Group,p:MirageFinish,id:DisplayId,c?:LegendSheet){
  const {at,w,h,side}=apertures[id];
  const g=group(deck,"display "+id,at);
  const head=id==="primary";
  g.rotation.set(head?-.233:side?-.168:-.19,-side*.149,0,"YXZ");
  const x=w*.5,y=h*.5;
  const casing=head?material("#474b48",.688,.22):p.canopy;
  const hw=head?.046:side?.051:.046,hh=head?.045:side?.049:.047;
  box(g,casing,[0,0,-.023],[w+hw,h+hh,.059],head?.014:.006);
  box(g,head?grey:face,[0,0,.004],[w+hw-.008,h+hh-.006,.008],.005);
  if(head){
    rimLoft(g,rubber,[
      wrap(w+.031,h+.032,.026,.007),wrap(w+.03,h+.03,.024,.023),
      wrap(w+.025,h+.025,.026,.028),wrap(w+.011,h+.011,.026,.028),
      wrap(w+.005,h+.005,.023,.026),wrap(w+.001,h+.001,.019,.014),
    ]);
    rimLoft(g,material("#706f63",.62,.392),[
      wrap(w+.048,h+.044,.017,.006),wrap(w+.042,h+.04,.02,.018),
      wrap(w+.032,h+.031,.025,.019),wrap(w+.031,h+.031,.026,.012),
    ]);
    for(const sign of [-1,1]){
      const a=sign*(x+.0195);
      for(const index of [-1,1])fastener(g,[a,index*(y-.009),.019],.00355,true);
      rod(g,grey,[a,-y+.002,.02],[a,-y+.041,.02],.0033,.0034,10);
      for(const iy of [-1,1])box(g,charcoal,[a,-y+.021+iy*.009,.023],[.007,.008,.005],.001);
    }
    if(c){
      c.print(g,"V T M",[0,-y-.016,.02],.035,.0085,"#e1dfcc","#535449");
      for(const sign of [-1,1])c.print(g,sign<0?"BRT":"CTR",[sign*.061,-y-.016,.02],.02,.0077,
        "#e7e5d8","#535449");
    }
  }else{
    box(g,rubber,[0,0,.0084],[w+.008,h+.008,.008],.003);
    for(const sign of [-1,1]){
      for(const j of [-1,1])fastener(g,[sign*(x+.016),j*(y+.015),.009],.0032,true);
      box(g,p.rim,[sign*(x+.002),0,.013],[.002,h+.003,.002]);
      box(g,p.rim,[0,sign*(y+.002),.013],[w+.002,.002,.002]);
      for(let j=-2;j<=2;j++){
        const sx=.173*w*j,sy=.178*h*j,ax=sign*(x+.014),ay=sign*(y+.013);
        if(c){
          // A raised surround, pale key stripe and round lateral pushbuttons.
          rod(g,rubber,[ax,sy,.009],[ax,sy,.014],.0076,.00725,12);
          rod(g,alloy,[ax,sy,.014],[ax,sy,.016],.00621,.00621,12);
          rod(g,charcoal,[ax,sy,.016],[ax,sy,.018],.0049,.00519,12);
          box(g,rubber,[sx,ay,.012],[.019,.014,.007],.0019);
          box(g,sign<0?pale:grey,[sx,ay,.016],[.016,.012,.003],.001);
          box(g,sign<0?charcoal:white,[sx,ay,.01762],[sign<0?.005:.0014,sign<0?.001:.005,.0005]);
        }else{
          box(g,sign<0?pale:grey,[sx,ay,.012],[.015,.011,.01],.001);
          rod(g,grey,[ax,sy,.009],[ax,sy,.015],.0065,.006,9);
        }
      }
    }
  }
  // The optical field is sampled by one material per actual aperture.
  // Far-view aircraft have no emissive duplicate or additional viewport.
  const material_=c?named(material("#081211",.308,.133),id):p.visor;
  rect(g,material_,[0,0,.0129],w,h);
  return g;
}

function dial(owner:T.Group,at:V,key:string,legend:string,r:number,lo:number,hi:number,divisions:number,mechanical=false){
  const g=group(owner,"standby "+key,at);
  rod(g,charcoal,[0,0,-.011],[0,0,.006],r*1.17,r*1.149,42);
  ring(g,alloy,[0,0,.006],r*1.086,.00153,42);
  ring(g,rubber,[0,0,.007],r*1.022,.00169,42);
  const face=canvas(256,256);
  face.fillStyle="#16191a";face.fillRect(0,0,256,256);face.translate(128,128);
  face.fillStyle="#e5e4cf";face.textAlign="center";face.textBaseline="middle";face.font="bold 18px Arial";
  const sweep=276;
  for(let j=0;j<=divisions*5;j++){
    const angle=(j/(divisions*5)-.5)*sweep*Math.PI/180;
    face.save();face.rotate(angle);face.fillStyle=j>divisions*5-3?"#cf674d":"#e5e5db";
    face.fillRect(-1.6,-124,j%5?2.3:3.5,j%5?9:18);
    face.restore();
    if(j%5===0){
      const val=lerp(lo,hi,j/(divisions*5));
      face.fillText(String(Math.round(val)),Math.sin(angle)*92,-Math.cos(angle)*92,45);
    }
  }
  face.fillStyle="#b8c4bf";face.fillText(legend,0,49,106);
  const m=named(new T.MeshStandardMaterial({map:texture(face),roughness:.56,metalness:.117}),"engraving");
  disc(g,m,[0,0,.0078],r,40);
  const glass=new T.MeshStandardMaterial({color:"#96bcc9",transparent:true,opacity:.073,
    metalness:.21,roughness:.116,depthWrite:false,side:T.DoubleSide});
  disc(g,glass,[0,0,.014],r,35);
  g.userData.pointers=[{key,x:0,y:0,z:.0099,r,lo,hi,mech:mechanical,cyclic:false,sweep,dual:false}];
  rod(g,alloy,[0,0,.011],[0,0,.013],r*.077,r*.069,14);
}

// The brow section is in eye metres. Its sloping cheeks end against
// the pressure shell. The forward skin rolls into the windscreen footing
// instead of leaving a flat, exposed bulkhead in the exterior model.
const shoulder:V[]=[
  [0,-.149,-.553],[.066,-.150,-.553],[.103,-.151,-.552],
  [.123,-.153,-.551],[.139,-.159,-.548],[.162,-.171,-.543],
  [.193,-.188,-.537],[.225,-.204,-.531],[.258,-.219,-.524],
  [.281,-.233,-.518],[.306,-.251,-.511],[.326,-.271,-.505],
  [.333,-.288,-.503],[.334,-.307,-.503],[.331,-.342,-.509],
  [.322,-.379,-.522],[.311,-.407,-.536],
];
const brow:V[]=[...shoulder.slice(1).reverse().map(([x,y,z])=>[-x,y,z] as V),...shoulder];
function browPoint(q:V,u:number):V{
  const [x,y,z]=q;
  const s=Math.abs(x)/.334;
  const t=u*u*(3.-2.*u);
  const leading=lerp(-.996,-.857,s*s);
  // The hood is domed in both directions. At the forward edge it
  // turns down behind the sill so a grazing forward view sees no slot.
  const nose=-.462-.078*s*s;
  return [x*(1.-.253*u-.218*t), lerp(y,nose,t*.73+.27*u)-.013*u*(1-u),
    lerp(z,leading,u)-.024*s*u*(1-u)];
}

function visor(root:T.Group,p:MirageFinish,inside:boolean){
  // The angular scale and axis are independent of the physical cutout.
  // Preserve them when rounding the combiner and changing its support.
  const frame=group(root,"collimator");
  const w=.254,h=.205,z=-.546,center=-.021,angle=-.186;
  const outline=[[-.867,-1],[.867,-1],[1.,.688],[.998,.799],[.948,.872],[.758,1],
    [-.758,1],[-.948,.872],[-.998,.799],[-1.,.688]];
  const vertices:number[]=[],uv:number[]=[],triangles:number[]=[];
  for(const [i,[a,b]]of outline.entries()){
    vertices.push(a*w*.5,b*h*.5,0);uv.push(a*.5+.5,b*.5+.5);
    if(i>1)triangles.push(0,i-1,i);
  }
  const lens=p.glass.clone();
  lens.name=inside?"combiner":"collimator glass";
  lens.color.set("#437a77");
  lens.opacity=inside?.151:.285;
  lens.depthWrite=false;
  lens.side=T.DoubleSide;
  const pane=mesh(frame,surface(vertices,uv,triangles),lens,[0,center,z]);
  pane.rotation.x=angle;
  pane.name="collimating combiner";
  if(inside)pane.userData.optics=[.221,.221*.75,-.032,.108,.073];
  const edge=new T.MeshBasicMaterial({color:"#a4af9e",transparent:true,opacity:.42,depthWrite:false});
  const point=(a:number,b:number):V=>[a*w*.5,center+b*h*.5*Math.cos(angle),z+b*h*.5*Math.sin(angle)];
  for(let k=0;k<outline.length;k++){
    const [a,b]=outline[k],[x,y]=outline[(k+1)%outline.length];
    rod(frame,edge,point(a,b),point(x,y),.00142,.00159,7);
  }
  // Slim warm-alloy cheeks with a clamp on each side of the pane.
  // The arms, hinge and casing are common to exterior and pilot view.
  const brace=material("#716c59",.512,.353);
  const collar=material("#474940",.535,.416);
  for(const sign of [-1,1]){
    const a:V=[sign*.113,-.136,-.532];
    const b:V=[sign*.131,.047,-.56];
    const upper:V=[sign*.131,.058,-.56];
    const root:V=[sign*.115,-.159,-.654];
    const mid:V=[sign*.126,-.021,-.555];
    rod(frame,brace,a,b,.0127,.0065,8);
    rod(frame,p.canopy,[sign*.119,-.130,-.524],[sign*.128,.038,-.553],.0035,.0016,7);
    rod(frame,collar,b,upper,.0087,.0082,10);
    rod(frame,collar,root,mid,.014,.006,8);
    rod(frame,alloy,[sign*.116,-.025,-.552],[sign*.137,-.025,-.552],.0072,.0069,14);
    box(frame,brace,[sign*.11,-.136,-.582],[.029,.036,.129],.005);
    box(frame,collar,[sign*.110,-.154,-.597],[.035,.024,.148],.005);
    for(const side of [-1,1]){
      rod(frame,collar,[sign*.129,.035+side*.011,-.569],[sign*.129,.035+side*.011,-.55],.0063,.0061,12);
      fastener(frame,[sign*.129,.035+side*.011,-.549],.0034,true);
    }
  }
  // Recessed lens, outer retaining ring and heat shield.
  box(frame,collar,[0,-.155,-.625],[.219,.031,.178],.009);
  box(frame,rubber,[0,-.138,-.625],[.194,.009,.155],.004);
  ring(frame,alloy,[0,-.133,-.625],.066,.0038,42).rotation.x=Math.PI/2;
  const objective=material("#344e4e",.118,.449);
  bulb(frame,objective,[0,-.134,-.625],[.063,.008,.063],24);
  for(const sign of [-1,1]){
    for(const f of [.037,.082,.136])rod(frame,alloy,[sign*.084,-.134,-.702+f],[sign*.084,-.13,-.702+f],.0032,.0031,8);
  }
}

// A pressed inner sill under the fixed windscreen. The two models share
// the actual rail rather than an approximation from the old hood drawing.
// In the centre, the seat of the glare shield turns down just under the
// brow. The cheeks continue to the canopy rail and the pedal bulkhead.
function pressureShelf(deck:T.Group,p:MirageFinish,leading:V[]){
  const points:number[]=[],uv:number[]=[],tri:number[]=[];
  const nx=38,nz=27;
  const at=(t:number,z:number):V=>{
    const [w,y]=mirageSill(z);
    const camber=.034+.028*Math.exp(-Math.pow((z+4.913)/.224,2));
    return [t*(w-.003),y-.012+camber*(1-t*t)-shell.eye[1],z-shell.eye[2]];
  };
  for(let i=0;i<=nz;i++)for(let j=0;j<=nx;j++){
    const t=2*j/nx-1;
    // The centre returns behind the knee instruments while the outer
    // corners alone continue aft along the foot of the bow.
    const z=lerp(-5.342,-4.673+.234*t**6,i/nz),a=i*(nx+1)+j,b=a-(nx+1);
    points.push(...at(t,z));uv.push(j/nx,i/nz);
    if(i&&j)tri.push(b-1,a-1,a,b-1,a,b);
  }
  const tray=mesh(deck,surface(points,uv,tri),material("#353a3b",.854,.109));
  tray.name="pressure shelf";
  const hem=(v:V):V=>{
    const z=shell.eye[2]+v[2]-.112;
    const t=v[0]*1.08/(mirageSill(z)[0]-.003);
    const [x,y,d]=at(t,z);
    return [x,y-.004,d];
  };
  for(let i=1;i<leading.length;i++){
    const a=leading[i-1],b=leading[i];
    quad(deck,face,[a,b,hem(b),hem(a)]);
  }
  for(const s of [-1,1]){
    // Narrow demister slot on each side of the curved centre section.
    const lip=(t:number,z:number):V=>{
      const [x,y,d]=at(t*s,z);
      return [x,y+.002,d];
    };
    line(deck,p.canopy,Array.from({length:10},(_,j)=>lip(.769,-5.191+j*.032)),.0066,8,2);
    line(deck,rubber,Array.from({length:10},(_,j)=>lip(.767,-5.177+j*.028)),.0032,8,1);
    for(let i=0;i<15;i++){
      const inner=(t:number)=>browPoint([s*.311,-.407,-.536],t);
      const a=inner(i/15),b=inner((i+1)/15);
      const sill=(pt:V)=>at(s*.917,pt[2]+shell.eye[2]);
      const outside=(pt:V):V=>[pt[0],-.679,pt[2]];
      const c=sill(b),d=sill(a);
      quad(deck,shade,[a,b,c,d]);
      quad(deck,p.canopy,[d,c,outside(c),outside(d)]);
    }
    const back=group(deck,"side mounting web",[s*.346,-.446,-.521]);
    back.rotation.set(-.111,-s*.398,0,"YXZ");
    box(back,charcoal,[0,0,-.043],[.118,.232,.116],.014);
    box(back,face,[s*.031,.005,.014],[.033,.164,.012],.006);
    for(let j=-2;j<=2;j++)fastener(back,[s*.031,.031*j,.021],.003,true);
  }
}

export function mirageCowl(parent:T.Group,p:MirageFinish,inside:boolean){
  // Exterior parent is the forward body in aircraft coordinates.
  // Interior parent is already at the design eye.
  const deck=group(parent,"Mirage instrument coaming",inside?[0,0,0]:shell.eye as V);
  const steps=inside?16:12;
  const points:number[]=[],uv:number[]=[],faces:number[]=[];
  for(let i=0;i<brow.length;i++){
    for(let j=0;j<=steps;j++){
      const a=i*(steps+1)+j;
      const q=browPoint(brow[i],j/steps);
      points.push(...q);
      uv.push(i/(brow.length-1),j/steps);
      if(i&&j){
        const c=a-steps-1;
        faces.push(c-1,a,c,c-1,a-1,a);
      }
    }
  }
  const skin=material("#3b4041",.881,.042);
  const shield=mesh(deck,surface(points,uv,faces),skin);
  shield.name="formed anti-glare shell";
  const arc=(u:number)=>brow.map(q=>browPoint(q,u));
  line(deck,material("#4b4e4c",.738),arc(.004),.0094,10,2);
  line(deck,rubber,arc(.022),.004,8,1);
  // Leg pocket bulkhead, rib returns and cable runs. Each panel face
  // remains behind its gauge, never in front of the visible apertures.
  const leading=arc(1.);
  pressureShelf(deck,p,leading);
  for(let i=1;i<brow.length;i++){
    const lower=(q:V):V=>[q[0]*.966,-.6,-.644+.062*Math.abs(q[0])/.334];
    quad(deck,face,[lower(brow[i-1]),lower(brow[i]),brow[i],brow[i-1]]);
    quad(deck,charcoal,[leading[i-1],leading[i],lower(brow[i]),lower(brow[i-1])]);
  }
  for(const s of [-1,1]){
    for(let i=0;i<steps;i++){
      const u=browPoint([s*.311,-.407,-.536],i/steps);
      const v=browPoint([s*.311,-.407,-.536],(i+1)/steps);
      const hem=(q:V):V=>[q[0],-.609,q[2]];
      quad(deck,shade,[u,v,hem(v),hem(u)]);
    }
    // The demister nozzles sit flush with the inclined sides of the hood.
    for(let k=0;k<5;k++){
      const x=.164+.018*k;
      const section:V=[s*x,-.171-.51*(x-.163),-.542+.204*(x-.163)];
      const slot=(u:number):V=>{
        const [a,b,c]=browPoint(section,u);
        return [a+s*.001,b+.002,c];
      };
      const run=[slot(.185),slot(.256),slot(.317),slot(.388),slot(.445)];
      line(deck,material("#212729",.88),run,.0045,6,1);
    }
    line(deck,charcoal,[.04,.12,.21,.32,.43,.54,.7,.84,.97].map(u=>browPoint([s*.139,-.159,-.548],u)),.0036,7,1);
    for(let k=0;k<4;k++){
      const [x,y,z]=browPoint([s*.306,-.251,-.511],.072+k*.18);
      fastener(deck,[x,y,z+.001],.0036,true);
    }
  }
  visor(deck,p,inside);
  if(!inside){
    for(const key of Object.keys(apertures) as DisplayId[])display(deck,p,key);
  }
  return deck;
}

function glareshield(root:T.Group,p:MirageFinish,c:LegendSheet){
  const deck=mirageCowl(root,p,true);
  for(const key of Object.keys(apertures) as DisplayId[])display(deck,p,key,c);

  // Gently stepped stack. The two controls on each side of the head sit
  // on the sloped shoulder rather than occluding the side screens.
  for(const side of [-1,1]){
    const wing=group(deck,"annunciator hood",[side*.174,-.231,-.528]);
    wing.rotation.set(-.172,-side*.147,0,"YXZ");
    box(wing,p.canopy,[0,-.004,-.014],[.115,.056,.047],.006);
    const signal=side<0?masterWarn:masterCaut;
    box(wing,rubber,[-side*.021,.001,.008],[.044,.032,.011],.003);
    box(wing,signal,[-side*.021,.001,.014],[.039,.025,.003],.002);
    c.print(wing,side<0?"WARN":"CAUT",[-side*.021,.001,.01565],.033,.0108,
      "#f2e3cb",side<0?"#48251e":"#4f4225");
    for(let i=0;i<3;i++)for(let j=0;j<2;j++){
      const x=side*(.013+.015*i),y=.006-.013*j-.0068*i;
      box(wing,rubber,[x,y,.012],[.013,.009,.009],.0018);
      box(wing,j?lampOff:grey,[x,y,.016],[.009,.005,.003],.0007);
    }
    for(const sign of [-1,1])fastener(wing,[sign*.052,-.022,.01],.0026,true);
  }
  const upper=group(deck,"central display selectors",[0,-.327,-.522]);
  upper.rotation.x=-.157;
  box(upper,face,[0,0,-.018],[.19,.064,.046],.006);
  for(const [k,text] of ["TST","NAV","INS","RDR","SYS","COM","CHK"].entries()){
    const x=(k-3)*.0247;
    box(upper,rubber,[x,.004,.006],[.0224,.023,.008],.002);
    box(upper,k===0?maroon:charcoal,[x,.004,.010],[.02,.018,.005],.0011);
    c.print(upper,text,[x,.004,.0126],.017,.008,"#dedfd2",k===0?"#7f2c22":"#1f292b");
    box(upper,k===0?amber:alloy,[x,-.015,.007],[.009,.002,.004]);
  }
  for(const s of [-1,1])fastener(upper,[s*.089,-.024,.005],.0032,true);

  for(const side of [-1,1]){
    // The lower cluster and knee recess are continuous with the main
    // bulkhead. Dials are scaled in the units actually supplied by Panel.
    const row=group(deck,"analogue strip",[side*.197,-.497,-.48]);
    row.rotation.set(-.272,-side*.149,0,"YXZ");
    box(row,p.canopy,[0,.007,-.026],[.184,.078,.062],.009);
    box(row,face,[0,.003,.006],[.181,.063,.008],.005);
    for(const j of [-1,1])fastener(row,[.085*j,-.021,.011],.003,true);
    if(side<0){
      dial(row,[-.057,0,.01],"ias","KT ×100",.022,0,8,8,true);
      dial(row,[0,0,.01],"alt","FT ×100",.022,0,600,6,true);
      dial(row,[.057,0,.01],"vsi","FT/M ×1K",.021,-6,6,6);
    }else{
      dial(row,[-.057,0,.01],"rpm0","N2 %",.021,0,120,6);
      dial(row,[0,0,.01],"egt0","°C ×100",.021,0,12,6);
      dial(row,[.057,0,.01],"fuel","LB ×100",.022,0,80,8);
    }
    const strip=group(deck,"instrument return",[side*.321,-.365,-.478]);
    strip.rotation.set(-.09,-side*.407,0,"YXZ");
    box(strip,p.canopy,[0,0,-.037],[.074,.172,.086],.009);
    box(strip,face,[0,0,.006],[.069,.151,.008],.005);
    for(const x of [-.027,.027])for(const y of [-.069,.069])fastener(strip,[x,y,.01],.0026,true);
    if(side<0){
      c.print(strip,"GEAR",[0,.063,.0102],.033,.009);
      for(const [x,y] of [[0,.048],[-.012,.034],[.012,.034]]){
        disc(strip,rubber,[x,y,.011],.007,15);
        disc(strip,green,[x,y,.0121],.005,15);
      }
      box(strip,rubber,[0,-.023,.012],[.015,.07,.009],.004);
      for(const s of [-1,1])box(strip,pale,[s*.013,-.022,.013],[.001,.062,.002]);
      const selector=group(strip,"undercarriage lever",[0,-.048,.017]);
      rod(selector,alloy,[0,0,0],[0,0,.048],.0061,.0043,12);
      rod(selector,p.cream,[-.015,0,.048],[.015,0,.048],.014,.014,22);
      for(const x of [-.01,0,.01])ring(selector,charcoal,[x,0,.048],.014,.001,16).rotation.y=Math.PI/2;
      c.print(strip,"DOWN",[0,-.066,.0104],.031,.008);
    }else{
      for(const [k,text]of ["PSI","V DC","×100"].entries()){
        const y=.052-.049*k;
        dial(strip,[0,y,.01],["oil0","volts","hyd0"][k],text,.016,0,[120,36,36][k],6);
        c.print(strip,["OIL","BUS","HYD"][k],[0,y-.023,.0114],.021,.007);
      }
    }
    const lower=group(deck,"lower instrument wing",[side*.198,-.443,-.511]);
    lower.rotation.set(-.217,-side*.16,0,"YXZ");
    box(lower,p.canopy,[0,0,-.024],[.18,.06,.058],.004);
    if(side<0){
      // Translucent blue navigation keyboard under the port display.
      for(let j=0;j<3;j++)for(let k=0;k<6;k++){
        const key=["1","2","3","N","INS","POS","4","5","6","E","CLR","ENT","7","8","9","0","S","W"][j*6+k];
        const x=(k-2.5)*.026,y=.016-j*.016;
        box(lower,rubber,[x,y,.007],[.024,.0148,.006],.0014);
        box(lower,material("#46627b",.511),[x,y,.011],[.021,.011,.004],.0008);
        c.print(lower,key,[x,y,.0132],key.length>1?.017:.01,.008,"#c5dfeb","#4a667b");
      }
    }else{
      for(const [k,title] of ["ENG","HYD","FUEL","LIM","TEST"].entries()){
        const x=(k-2)*.032;
        box(lower,rubber,[x,.002,.006],[.026,.036,.008],.002);
        c.print(lower,title,[x,.011,.0103],.024,.009);
        if(k<2)toggle(lower,[x,-.008,.011]);
        else knob(lower,[x,-.008,.011],.0081,.013,k===4);
      }
    }
    // Kicking panels and curved leg well edges. Behind the pedals there
    // is a closed, matte surface, also visible with the stick deflected.
    const pad=group(root,"kneepad",[side*.17,-.644,-.563]);
    pad.rotation.x=-.12;
    box(pad,charcoal,[0,0,-.034],[.131,.228,.083],.023);
    box(pad,shade,[0,.002,.008],[.119,.21,.029],.029);
    for(const j of [-1,1])fastener(pad,[j*.039,.084,.023],.0032,true);
    line(pad,p.rim,[[-.058,-.091,.012],[-.054,-.101,.012],[0,-.105,.012],[.054,-.101,.012],[.058,-.091,.012]],.002,6,3);
  }
  const digits=group(root,"secondary navigation set",[0,-.651,-.516]);
  digits.rotation.x=-.237;
  faceplate(digits,c,0,0,0,.177,.149,"NAVIGATION");
  for(let row=0;row<3;row++)for(let col=0;col<4;col++){
    const text=["LOC","ILS","TAC","NAV","XFR","TEST","ALT","HDG","COM","PWR","BRT","DIM"][row*4+col];
    const x=(col-1.5)*.037,y=.036-.027*row;
    box(digits,rubber,[x,y,.006],[.032,.022,.014],.003);
    c.print(digits,text,[x,y,.0135],.024,.011);
  }
  for(const s of [-1,1])knob(digits,[s*.052,-.049,.001],.013,.023);
}

function switches(parent:T.Group,c:LegendSheet,s:number){
  const bank=group(parent,"side console",[s*.34,-.486,.038]);
  bank.rotation.x=-Math.PI/2;
  const layout=s<0?[
    ["POWER",["BAT","GEN","ENG"],["battery","generator","engine0"]],
    ["FUEL",["L","CTR","R"],[]],["TRIM",["RUD","AIL","ELV"],[]],
    ["HYD",["A","EMER","B"],[]],["LIGHTS",["NAV","TAXI","LDG"],["navigationLights","taxiLights","landingLights"]],
    ["PANEL",["FLOOD","INST","TEST"],["","backlight","lampTest"]]
  ] as const:[
    ["COM 1",["VOL","SQL","OFF"],[]],["COM 2",["AUX","VOL","GUARD"],[]],
    ["AIR",["SUP","CAB","TEMP"],[]],["OXY",["MASK","TEST","FLOW"],[]],
    ["NAV",["INS","ATT","HDG"],[]],["SENSORS",["RDR","ALT","TEST"],["radar"]]
  ] as const;
  box(bank,face,[0,0,-.051],[.188,.835,.097],.012);
  box(bank,charcoal,[s*.082,0,.004],[.021,.819,.025],.009);
  // The inclined lamp pack takes the first 92 mm of the right pedestal.
  // All six right-hand switch modules finish behind its heel.
  const pitch=s<0?.134:.118;
  for(const [i,[title,labels,keys]]of layout.entries()){
    const y=(s<0?.336:.248)-pitch*i;
    faceplate(bank,c,0,y,.005,.144,pitch-.003,title);
    if(title==="COM 1"||title==="COM 2"){
      // Only the mechanical bezels are represented here. Leave the
      // frequency window unlit without an installed radio channel.
      box(bank,rubber,[0,y+.018,.009],[.118,.032,.012],.003);
      box(bank,lampOff,[0,y+.018,.015],[.106,.021,.005],.002);
      for(let k=0;k<3;k++){
        const x=(k-1)*.041;
        c.print(bank,labels[k],[x,y-.007,.0058],.03,.007);
        if(k===2)toggle(bank,[x,y-.027,.008]);
        else knob(bank,[x,y-.027,.008],k===0?.014:.01,.021);
      }
      continue;
    }
    for(const [j,label]of labels.entries()){
      const x=(j-1)*.043;
      if(title==="TRIM"){
        c.print(bank,label,[x,y+.039,.006],.024,.009);
        box(bank,rubber,[x,y-.011,.008],[.024,.081,.005],.002);
        for(let g=-4;g<=4;g++){
          const d=g===0?.022:.006;
          box(bank,white,[x+.011-d*.5,y-.011+g*.009,.011],[d,.00084,.001]);
        }
        const mark=group(bank,["yaw trim","roll trim","pitch trim"][j],[x,y-.011,.013]);
        box(mark,white,[0,0,0],[.019,.004,.002],.0007);
        box(mark,pale,[-.01,0,.001],[.004,.009,.002],.0007);
        continue;
      }
      c.print(bank,label,[x,y+.028,.0058],Math.min(.041,.006*label.length),.01);
      const key=(keys as readonly string[])[j]??"";
      if(key||(i+j)%3!==0)toggle(bank,[x,y+.003,.008],key,label==="EMER");
      else knob(bank,[x,y+.003,.009],.012,.015,j===2);
      for(const q of [-1,1])fastener(bank,[x+.015*q,y-.043,.006],.0023);
      box(bank,shade,[x,y-.032,.008],[.033,.013,.006],.001);
      box(bank,(j+i)%5===2?amber:lampOff,[x,y-.032,.012],[.026,.01,.003],.001);
    }
  }
  if(s<0){
    const quadrant=group(parent,"throttle quadrant",[-.232,-.55,.013]);
    box(quadrant,grey,[0,0,0],[.078,.136,.501],.017);
    for(const sign of [-1,1])box(quadrant,charcoal,[sign*.028,.069,-.01],[.011,.018,.338],.004);
    for(let j=0;j<=17;j++)box(quadrant,white,[-.03,.079,.13-j*.016],[j%4?.006:.013,.002,.001]);
    const lever=group(quadrant,"throttle lever");
    lever.userData.engine=0;
    rod(lever,alloy,[0,.016,0],[0,.152,0],.013,.014,14);
    box(lever,maroon,[0,.161,0],[.125,.034,.068],.012);
    for(let j=-4;j<=4;j++)rod(lever,maroon,[-.056,.177,j*.006],[.056,.177,j*.006],.0019,.0019,7);
    rod(lever,face,[.058,.159,0],[.066,.159,0],.027,.023,16);
    rod(lever,safety,[.064,.158,.006],[.074,.158,.006],.009,.008,10);
    box(lever,rubber,[-.048,.17,-.037],[.026,.023,.018],.006);
    // No conventional flap selector on the delta. The simulator already
    // supplies the travel of the speed brake, independently from elevons.
    box(quadrant,face,[.002,.067,-.19],[.052,.006,.109],.003);
    box(quadrant,rubber,[.002,.071,-.187],[.012,.004,.068],.002);
    const brake=group(quadrant,"speed brake lever",[.002,.048,-.199]);
    rod(brake,alloy,[0,0,0],[0,.067,0],.0041,.0041,10);
    box(brake,grey,[0,.067,0],[.047,.014,.024],.004);
    for(let j=-2;j<=2;j++)box(brake,pale,[.008*j,.074,0],[.003,.001,.017],.0004);
  }else{
    const mount=group(parent,"right return",[.38,-.392,-.412]);
    box(mount,face,[0,-.041,0],[.086,.124,.065],.009);
    for(const side of [-1,1]){
      const x=.031*side;
      line(mount,grey,[[x,-.059,.027],[x,-.006,.028],[x,.026,-.003],[x,.046,-.034]],.0052,8,2);
      fastener(mount,[x,-.013,.034],.0035,true);
    }
    const console=group(parent,"annunciator bank",[.345,-.438,-.334]);
    console.rotation.set(-.79,-.06,0);
    box(console,charcoal,[0,0,-.035],[.137,.111,.058],.006);
    faceplate(console,c,0,0,0,.139,.119,"CAUTIONS");
    for(let j=0;j<4;j++)for(let k=0;k<4;k++){
      const x=(j-1.5)*.028,y=.025-k*.019;
      box(console,charcoal,[x,y,.004],[.027,.018,.009],.002);
      box(console,lampOff,[x,y,.01],[.023,.014,.004],.001);
      const tag=[["OIL","FUEL","FEED","STAL"],["BUS","ELEC","GEN","BATT"],["GYRO","HYD","AIR","GEAR"],["OVER","FIRE","FAN","BRK"]][k][j];
      const lamp=c.print(console,tag,[x,y,.0124],.019,.007,"#ac946c","#201d1b");
      lamp.material=named(c.material.clone(),"delta annunciator "+tag);
    }
    const pressure=group(parent,"standby pressure",[.381,-.328,-.401]);
    pressure.rotation.set(-.529,-.602,0);
    box(pressure,charcoal,[0,0,-.025],[.092,.095,.049],.013);
    for(const i of [-1,1])for(const j of [-1,1])fastener(pressure,[i*.0365,j*.038,.001],.003,true);
    rod(pressure,alloy,[0,0,-.007],[0,0,.005],.041,.039,24);
    dial(pressure,[0,0,.004],"mach","M ×10",.032,0,25,5,true);
  }
}

function inceptor(owner:T.Group){
  const stick=group(owner,"stick pivot",[.003,-.843,-.283]);
  box(stick,charcoal,[0,.011,0],[.103,.065,.155],.018);
  rod(stick,rubber,[0,.032,0],[0,.112,0],.06,.037,19);
  for(let i=0;i<6;i++)ring(stick,charcoal,[0,.047+i*.011,0],.058-i*.003,.004,22).rotation.x=Math.PI/2;
  rod(stick,face,[0,.105,0],[0,.266,.016],.021,.021,18);
  for(const k of [.232,.25,.267])ring(stick,alloy,[0,k,.016],.023,.003,18).rotation.x=Math.PI/2;
  const grip=group(stick,"handgrip",[0,.263,.017]);
  line(grip,charcoal,[[0,0,0],[-.009,.046,0],[-.011,.089,.001],[-.008,.143,-.014]],.028,15,5);
  for(let k=0;k<4;k++)bulb(grip,rubber,[-.009,.038+.018*k,-.018],[.028,.013,.016],13);
  box(grip,charcoal,[0,.15,-.021],[.096,.062,.073],.016);
  bulb(grip,face,[.001,.136,-.012],[.051,.029,.035],18);
  for(const j of [-1,1])fastener(grip,[j*.036,.167,.017],.0025,true);
  rod(grip,maroon,[-.046,.128,-.055],[-.046,.081,-.042],.01,.008,14);
  const hat=group(grip,"trim hat",[.022,.163,.021]);
  rod(hat,rubber,[0,0,0],[0,0,.019],.019,.017,18);
  for(let j=0;j<10;j++){
    const a=tau*j/10;
    box(hat,face,[.014*Math.cos(a),.014*Math.sin(a),.017],[.004,.004,.009],.001);
  }
  for(const [x,y,r,tone] of [[-.031,.165,.013,maroon],[-.009,.131,.009,pale],[.045,.126,.006,amber]] as const)
    rod(grip,tone,[x,y,.014],[x,y,.028],r,r*.95,14);
  for(const s of [-1,1]){
    const pedal=group(owner,"rudder pedal",[s*.151,-.769,-.789]);
    rod(pedal,alloy,[0,-.11,-.081],[0,0,0],.019,.014,12);
    box(pedal,rubber,[0,0,.005],[.111,.119,.021],.008);
    for(let k=-3;k<=3;k++)box(pedal,grey,[0,.014*k,.018],[.092,.003,.008],.001);
    for(const j of [-1,1])box(pedal,alloy,[j*.056,.014,.018],[.012,.084,.045],.003);
  }
}

function tub(root:T.Group,p:MirageFinish,c:LegendSheet){
  box(root,rubber,[0,-.986,-.169],[.914,.063,1.667],.031);
  // The deck replaces the external forward shell in pilot view. Keep a
  // sealed footwell behind the three pressure instruments on each side.
  box(root,p.cockpit,[0,-.672,-.899],[.906,.68,.059],.019);
  box(root,p.rubberBlack,[0,-.541,-.632],[.749,.147,.084],.011);
  for(let j=0;j<7;j++)box(root,p.trim,[(j-3)*.114,-.789,-.847],[.014,.349,.023],.003);
  for(const s of [-1,1]){
    box(root,face,[s*.439,-.701,-.17],[.046,.547,1.493],.01);
    box(root,shade,[s*.426,-.516,-.364],[.041,.09,.249],.009);
    const hem=(z:number):V=>{
      const [x,y]=mirageSill(z);
      return [s*(x-.008),y-shell.eye[1]-.017,z-shell.eye[2]];
    };
    const lower=(v:V):V=>[s*.415,-.68,v[2]];
    for(let j=0;j<13;j++){
      const a=hem(-4.49+.093*j),b=hem(-4.49+.093*(j+1));
      quad(root,shade,[a,b,lower(b),lower(a)]);
    }
    // The rail and its seal are part of mirageGlass. Only the inner
    // retaining bolts and wall liner belong to the tub.
    for(let n=0;n<10;n++){
      const z=-4.4+n*.109;
      const [x,y]=mirageSill(z);
      const stud:V=[s*(x-.009),y-shell.eye[1]-.016,z-shell.eye[2]];
      rod(root,alloy,stud,[stud[0]-s*.005,stud[1],stud[2]],.0042,.004,10);
    }
    const section=group(root,"sill rail",[s*.418,-.484,-.027]);
    box(section,alloy,[0,.016,-.003],[.027,.043,.974],.005);
    for(let n=0;n<6;n++){
      const z=-.407+.149*n;
      box(section,p.rubberBlack,[-s*.012,.032,z],[.015,.009,.093],.003);
      box(section,p.cockpit,[-s*.012,.036,z],[.011,.005,.06],.001);
    }
    for(let i=0;i<7;i++){
      const j=.029+i*.014;
      line(root,i===2?p.brass:rubber,[[s*(.341+j*.6),-.699,-.72],[s*(.348+j*.6),-.811,-.638],
        [s*(.345+j*.61),-.889,-.223],[s*(.317+j*.58),-.893,.27]],.006,6,3);
    }
    for(const point of [-.553,-.41,-.255,-.065,.086,.281]){
      const flange=group(root,"sill clip",[s*.418,-.446,point]);
      box(flange,p.wall,[0,0,0],[.027,.044,.034],.004);
      fastener(flange,[.008*s,.009,.018]);
    }
    switches(root,c,s);
  }
  const seat=group(root,"ejection seat");
  box(seat,p.trim,[0,-.797,-.037],[.472,.115,.516],.031);
  box(seat,p.leather,[0,-.707,-.098],[.427,.1,.423],.047);
  box(seat,p.seatPad,[0,-.345,.226],[.433,.661,.094],.034).rotation.x=.224;
  box(seat,p.leather,[0,.016,.249],[.283,.193,.134],.038);
  for(const s of [-1,1]){
    box(seat,p.trim,[s*.145,.002,.249],[.025,.173,.123],.011);
    box(seat,p.seatPad,[s*.071,.014,.183],[.103,.136,.022],.009);
    line(seat,sand,[[s*.126,-.077,.17],[s*.142,-.037,.191],[s*.142,.065,.201],[s*.118,.102,.235]],.008,9,2);
    for(const y of [-.047,.001,.055])rod(seat,alloy,[s*.152,y,.231],[s*.162,y,.231],.006,.005,12);
  }
  for(const s of [-1,1]){
    rod(seat,alloy,[s*.19,-.718,.118],[s*.154,.063,.34],.021,.018,15);
    box(seat,rubber,[s*.217,-.526,.039],[.031,.055,.329],.01);
    rod(seat,face,[s*.13,-.681,-.239],[s*.034,-.638,-.231],.008,.008,9);
    line(seat,sand,[[s*.131,-.791,.176],[s*.154,-.518,.093],[s*.109,-.314,.122],
      [s*.088,-.077,.189]],.023,9,4);
    rod(seat,amber,[s*.182,-.709,-.243],[s*.182,-.646,-.119],.008,.008,9);
  }
  const loop=Array.from({length:29},(_,k)=>[.065*Math.sin(tau*k/28),-.61+.032*Math.cos(tau*k/28),-.231] as V);
  line(seat,safety,loop,.009,11,1);
  for(let j=0;j<28;j+=2)rod(seat,rubber,loop[j],loop[j+1],.0094,.0094,10);
  const rear=group(root,"aft shelf",[0,-.379,.469]);
  box(rear,face,[0,0,0],[.701,.203,.282],.021);
  for(const s of [-1,1]){
    box(rear,p.wall,[s*.175,.14,.01],[.219,.116,.196],.011);
    for(let j=0;j<6;j++)box(rear,rubber,[s*(.112+.022*j),.199,.004],[.014,.007,.133]);
  }
}

export class MirageCockpit{
  readonly root=new T.Group();
  constructor(){
    this.root.name="Mirage-2000-5.pit";
    const p=new MirageFinish(),c=new LegendSheet();
    mirageGlass(this.root,p,true);
    const nose=group(this.root,"visible radome",[0,-shell.eye[1],-shell.eye[2]]);
    loft(nose,p.body,(shell.barrel as Station[]).filter(q=>q[0]<=-5.193),56,undefined,undefined,bodyUV);
    tub(this.root,p,c);
    glareshield(this.root,p,c);
    inceptor(this.root);
    batch(this.root);
  }
}
