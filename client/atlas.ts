// SPDX-License-Identifier: GPL-3.0-or-later
import sites from "../data/airfields.json";
import {clamp,deg,lerp,type V} from "./render/geometry";

export const airports=sites;
export const runwayName=(i:number)=>sites[i].id+" · "+sites[i].name+" "+sites[i].end;
export function metreScale(latitude:number) {
  const t=latitude*deg;
  const q=1.-.00669437999014*Math.sin(t)**2;
  const n=6378137*deg/Math.sqrt(q);
  return [n*Math.cos(t),n*(1.-.00669437999014)/q];
}
export function local(origin:V,point:V):V {
  const [east,north]=metreScale((origin[0]+point[0])*.5);
  return [(point[1]-origin[1])*east,point[2]-origin[2],(origin[0]-point[0])*north];
}
export function offset(origin:V,x:number,z:number):V {
  const [east,north]=metreScale(origin[0]);
  return [origin[0]-z/north,origin[1]+x/east,origin[2]];
}

export class Atlas {
  readonly available=new Set<string>();
  private classes?:Uint8Array;
  private header:DataView;
  private coarse:Int16Array;
  private pages=new Map<number,Int16Array>();
  static readonly resolution=900;
  static readonly cols=10;
  static readonly rows=8;
  static readonly preview=75;
  constructor(readonly bytes:Uint8Array) {
    this.header=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
    const h=this.header;
    if(h.getUint32(0)!==0x41434431 || h.getUint16(12,true)!==900 || h.getUint16(14,true)!==75 ||
       h.getUint32(336,true)!==bytes.length)throw Error("高程包完整性检查失败");
    this.coarse=new Int16Array(bytes.buffer,bytes.byteOffset+340,751*601);
  }
  static async open() {
    const response=await fetch("strait.acd");
    if(!response.ok)throw Error("无法读取海峡地景 "+response.status);
    const atlas=new Atlas(new Uint8Array(await response.arrayBuffer()));
    const list=await fetch("surface/index.json").then(x=>x.json()) as string[];
    for (const key of list) atlas.available.add(key);
    if(atlas.available.has("classes.bin")) {
      atlas.classes=new Uint8Array(await (await fetch("surface/classes.bin")).arrayBuffer());
    }
    return atlas;
  }
  density(lat:number,lon:number) {
    if(!this.classes)return .34;
    const i=Math.floor(lon),j=Math.floor(lat);
    if(lat<21||lat>=29||lon<115||lon>=125)return 0;
    const start=((j-21)*10+i-115)*90000;
    const value=this.classes[start+Math.floor((lat-j)*300)*300+Math.floor((lon-i)*300)];
    return (value&31)/25;
  }
  overview() {return this.coarse;}
  page(lon:number,lat:number) {
    const index=(lat-21)*10+lon-115;
    if(lat<21||lat>=29||lon<115||lon>=125)return null;
    const cached=this.pages.get(index);
    if (cached) {
      this.pages.delete(index);this.pages.set(index,cached);
      return cached;
    }
    const data=this.bytes;
    let pos=this.header.getUint32(16+4*index,true);
    const end=this.header.getUint32(20+4*index,true);
    let last=0,k=0;
    const tile=new Int16Array(901*901);
    while(pos<end && k<tile.length) {
      const code=data[pos++];
      if(code===128 || code===129){
        const n=data[pos++] | (data[pos++]<<8);
        if(code===128) {
          tile.fill(-6,k,k+n);k+=n;last=-6;continue;
        }
        last=(n<<16)>>16;
      }else last+=code>127?code-256:code;
      tile[k++]=last;
    }
    if(k!==tile.length || pos!==end)throw Error("错误的地景瓦片 "+index);
    if(this.pages.size>=6)this.pages.delete(this.pages.keys().next().value!);
    this.pages.set(index,tile);
    return tile;
  }
  elevation(lat:number,lon:number,far=false) {
    if(lat<21||lat>=29||lon<115||lon>=125)return -6;
    const i=Math.floor(lon),j=Math.floor(lat);
    const data=far?this.coarse:this.page(i,j)!;
    const w=far?751:901,u=far?(lon-115)*75:(lon-i)*900,v=far?(lat-21)*75:(lat-j)*900;
    const x=Math.trunc(u),y=Math.trunc(v),k=y*w+x;
    return lerp(lerp(data[k],data[k+1],u-x),lerp(data[k+w],data[k+w+1],u-x),v-y);
  }
  chart(target:HTMLCanvasElement,site:number,position?:V,waypoint?:V) {
    const c=target.getContext("2d")!;
    const width=target.width,height=target.height;
    const scale=Math.min(width/686,height/622),w=686*scale,h=622*scale;
    const left=(width-w)/2,top=(height-h)/2;
    const x=(lon:number)=>left+(lon-115)*w/10;
    const y=(lat:number)=>top+(29-lat)*h/8;
    c.fillStyle="#152839";c.fillRect(0,0,width,height);
    const pixels=c.createImageData(Math.round(w),Math.round(h));
    const data=pixels.data;
    for(let j=0;j<pixels.height;j++) for(let i=0;i<pixels.width;i++){
      const t=(1+~~((1-j/pixels.height)*598))*751+1+~~(i/pixels.width*748);
      const z=this.coarse[t];
      const lit=clamp((this.coarse[t+1]-this.coarse[t-1]+this.coarse[t-751]-this.coarse[t+751])*.002,-.56,.41);
      const v=(j*pixels.width+i)*4;
      const norm=clamp(z/2500.);
      if(z<=0){
        const shallow=clamp((z+6)*.166);
        data[v]=20+shallow*15;data[v+1]=57+shallow*67;data[v+2]=83+shallow*51;
      }else {
        data[v]=(67+norm*87)*(1+lit);
        data[v+1]=(107+norm*37)*(1+lit);
        data[v+2]=(97+norm*25)*(1+lit);
      }
      data[v+3]=255;
    }
    c.putImageData(pixels,left,top);
    c.lineWidth=1;c.strokeStyle="#e4eff713";
    for(let j=21;j<=29;++j) {c.beginPath();c.moveTo(left,y(j));c.lineTo(left+w,y(j));c.stroke();}
    for(let i=115;i<=125;++i){c.beginPath();c.moveTo(x(i),top);c.lineTo(x(i),top+h);c.stroke();}
    c.shadowColor="#031520";c.shadowBlur=4;
    c.font="600 "+Math.round(23*scale)+"px 'Segoe UI',sans-serif";
    c.textAlign="center";c.fillStyle="#ddf0e8b0";
    c.fillText("福  建",x(117.36),y(26.63));
    c.fillText("台  湾",x(121.25),y(23.67));
    c.font=Math.round(19*scale)+"px 'Segoe UI',sans-serif";
    c.fillStyle="#b5d7e3a8";
    c.fillText("台 湾 海 峡",x(119.92),y(24.49));
    c.fillText("澎湖",x(119.15),y(23.41));
    c.textAlign="left";
    for(const [i,r] of sites.entries()) {
      if(i!==site && sites.findIndex(s=>s.id===r.id)!==i)continue;
      const active=i===site;
      c.fillStyle=active?"#fff4af":"#bdedff";
      c.beginPath();c.arc(x(r.lon),y(r.lat),(active?7:3.4)*scale,0,Math.PI*2);c.fill();
      if(active) {
        c.strokeStyle="#fff4af";c.lineWidth=3;
        c.beginPath();c.arc(x(r.lon),y(r.lat),13*scale,0,Math.PI*2);c.stroke();
        c.font="bold "+Math.round(19*scale)+"px 'Segoe UI',sans-serif";
        c.fillText(r.id+" "+r.name,x(r.lon)+18*scale,y(r.lat)-14*scale);
      }
    }
    if(position){
      if(waypoint){
        c.strokeStyle="#9de9ff";c.lineWidth=2.5;
        c.setLineDash([6,4]);c.beginPath();c.moveTo(x(position[1]),y(position[0]));
        c.lineTo(x(waypoint[1]),y(waypoint[0]));c.stroke();c.setLineDash([]);
      }
      c.fillStyle="#5edefb";c.beginPath();c.arc(x(position[1]),y(position[0]),6*scale,0,Math.PI*2);c.fill();
    }
    c.shadowBlur=0;
  }
}
