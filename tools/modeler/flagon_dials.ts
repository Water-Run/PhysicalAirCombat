// SPDX-License-Identifier: GPL-3.0-or-later
// The same panel stations feed the external furniture and the cockpit.
// x and y are relative to the pilot's eye in metres, not image pixels.
export interface Dial {
  key:string; x:number; y:number; radius:number; lo:number; hi:number;
  label:string; units:string; sectors:number; sweep:number;
  dual:boolean; mechanical:boolean; cycles:boolean;
}
export const consoleZ=-.703;
// Shared between the exterior instrument coaming and the live
// annunciators. The upper right edge clears the sliding arch.
export const cautions={x:.298,y:-.236,width:.107,tile:.046,
  at:(j:number):[number,number]=>[j%2?.025:-.025,.082-(j>>1)*.0181]};
function meter(key:string,x:number,y:number,radius:number,lo:number,hi:number,
               label:string,units:string,sectors:number,dual=false,mechanical=false,cycles=false):Dial{
  return {key,x,y,radius,lo,hi,label,units,sectors,sweep:cycles?360:274,dual,mechanical,cycles};
}
export const gauges=[
  meter("ias",-.192,-.267,.038,0,16,"СКОРОСТЬ","×100 км/ч",8,false,true),
  meter("alt",-.192,-.365,.038,0,10,"ВЫСОТА","100 м · 1 км",10,true,true,true),
  meter("mach",-.192,-.464,.037,0,25,"ЧИСЛО М","×0,1",5,false,true),
  meter("vsi",.012,-.269,.0365,-12,12,"ВАРИОМЕТР","×10 м/с",8,false,true),
  meter("aoa",.012,-.366,.035,-10,30,"АТАКА","град",8),
  meter("fuel",.012,-.464,.037,0,60,"ТОПЛИВО","×100 кг",6),
  meter("rpm0",.105,-.268,.0385,0,110,"ЛЕВЫЙ","ОБОРОТЫ %",11,true),
  meter("rpm1",.201,-.268,.0385,0,110,"ПРАВЫЙ","ОБОРОТЫ %",11,true),
  meter("hyd0",.105,-.366,.036,0,250,"ГИДРО I","кгс/см²",5),
  meter("hyd1",.201,-.366,.036,0,250,"ГИДРО II","кгс/см²",5),
  meter("egtPair",.104,-.464,.038,0,12,"2ТВГ-4","×100 °C",6,true),
  meter("oil0",.294,-.362,.026,0,10,"МАСЛО Л","кгс/см²",5),
  meter("oil1",.363,-.362,.026,0,10,"МАСЛО П","кгс/см²",5),
  meter("volts",.291,-.464,.032,0,36,"СЕТЬ","В",6),
  meter("cabinAlt",.368,-.464,.027,0,15,"КАБИНА","км",5,false,true),
  meter("g",.192,-.159,.0305,-4,10,"ПЕРЕГР.","g",7,false,true),
  meter("clock",-.064,-.554,.033,0,12,"АЧС-1","Ч  МИН",12,true,true,true),
  meter("flaps",.194,-.465,.033,0,50,"ЗАКРЫЛКИ","град",5,true),
  meter("radalt",-.295,-.455,.03,0,12,"РАДИО","×100 м",6)
];
export const gyros=[
  {key:"rpm_pair",x:-.089,y:-.271,r:.047},
  {key:"powerplant",x:-.089,y:-.392,r:.045}
];
export const tube={x:.065,y:-.132,r:.068};
