# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://equipment_model.gd"
## A fitted exterior and a second, uncovered view of the guide frame.
## Padding, fittings and colours are visual approximations.
const STYLE:={
    "Lightning-F6":["526045","404952",.218,.151,.432,.292],
    "Su-15TM":["666651","526467",.196,.159,.442,.274],
    "F-15C":["585f42","515b62",.188,.155,.421,.304],
    "MiG-29A":["343937","4d565a",.226,.126,.49,.351],
    "F-20":["67674b","424b53",.177,.203,.398,.245],
    "Mirage-2000-5":["505845","535d65",.218,.192,.446,.298],
    "F-CK-1A":["575740","484f56",.286,.186,.439,.288],
    "J-10A":["4d5946","4e5c67",.211,.189,.45,.315],
    "B-52H":["686947","686d6f",.237,.152,.47,.321],
    "H-6N":["535f56","657168",.229,.134,.46,.345],
    "J-12":["364c42","4d5d5b",.177,.159,.411,.265],
    "J-8I":["475949","5c6b70",.195,.163,.445,.278],
    "J-7G":["55654b","60736a",.202,.168,.438,.271]
}
func _pad(center:Vector3,dims:Vector3,tone:String,lean:float)->void:
    var rows:=[]
    var transform:=Basis(Vector3.RIGHT,lean)
    for sec in [[-.5,.76],[-.465,.93],[-.4,.99],[-.22,1.],[.2,1.],[.414,.98],[.473,.912],[.50,.77]]:
        var profile:=[]
        for k in 41:
            var a:=TAU*k/40.
            var point:=Vector3(signf(cos(a))*pow(absf(cos(a)),.37)*sec[1]*.5,sec[0],
                signf(sin(a))*pow(absf(sin(a)),.53)*sec[1]*.5)
            profile.append(center+transform*(dims*point))
        rows.append(profile)
    var cap:=[]
    for _i in 41:cap.append(center+transform*Vector3(0,-dims.y*.50,0))
    rows.push_front(cap)
    cap=[]
    for _i in 41:cap.append(center+transform*Vector3(0,dims.y*.50,0))
    rows.append(cap)
    _sheet(cover,tone,rows,false)
    for side in [-1.,1.]:
        var seam:=[]
        for j in 7:seam.append(center+transform*(dims*Vector3(.39*side,-.424+.14*j,-.449)))
        _hose(cover,BLACK,seam,.0023,false)

func _loop(center:Vector3,w:float,h:float,front:bool)->void:
    var last:=Vector3.ZERO
    for i in 33:
        var a:=TAU*i/32.
        var v:=center+Vector3(sin(a)*w,cos(a)*h,-cos(a)*.019)
        if i:_rod(chassis,(RED if front else YELLOW) if i%4<2 else BLACK,last,v,.009,.009,10,false)
        last=v

func build(code:String,fit:Dictionary)->void:
    var style:Array=STYLE[code]
    var fabric:String=style[0]
    var frame:String=style[1]
    var x:float=style[2]
    var slope:float=style[3]
    var width:float=style[4]
    var head:float=style[5]
    var russian:=code=="MiG-29A"
    var stencel:=code=="F-20"
    var aces:=code=="F-15C"
    name=code+" seat"
    labels=["头靠与伞包","约束带与椅盆","导轨与弹射筒" if float(fit.boost)==0. else "导轨与助推筒"]
    home=Vector2(-.72,.174)
    var rear:=.225+slope
    _box(chassis,frame,Vector3(0,.578,.224+.57*slope),Vector3(2.*x+.029,1.09,.057),Vector3(slope,0,0))
    _box(chassis,frame,Vector3(0,.095,-.027),Vector3(width+.042,.173,.52),Vector3(-.056,0,0))
    _box(chassis,BLACK,Vector3(0,.148,-.051),Vector3(width+.026,.067,.514))
    _pad(Vector3(0,.216,-.058),Vector3(width,.132,.497),fabric,-.041)
    _pad(Vector3(0,.592,.113+slope*.554),Vector3(width,.693,.147),fabric,slope)
    _pad(Vector3(0,.315,.024+slope*.254),Vector3(width*.717,.146,.12),fabric,.031)
    _box(chassis,frame,Vector3(0,1.07,rear-.076),Vector3(head+.037,.297,.215),Vector3(slope,0,0))
    _pad(Vector3(0,1.075,rear-.211),Vector3(head,.248,.138),"292f35" if russian else "383e41",slope)
    _pad(Vector3(0,1.218,rear-.031),Vector3(head*.981,.103,.203),fabric,slope)
    for k in 5:
        var y:=.26+k*.157
        _box(chassis,STEEL,Vector3(0,y,.276+y*slope),Vector3(x*1.86,.04,.035),Vector3(slope,0,0))
    for s in [-1.,1.]:
        var rail_x:float=s*x
        var z:float=.277
        _box(chassis,DARK,Vector3(rail_x,.574,z+.56*slope),Vector3(.041,1.192,.067),Vector3(slope,0,0))
        _rod(chassis,LIGHT,Vector3(rail_x,.005,z+.031),Vector3(rail_x,1.165,z+1.16*slope+.031),.013)
        for k in [0.,.32,.72,1.02]:
            _rod(chassis,STEEL,Vector3(rail_x,.04+k,z+.043+k*slope),Vector3(rail_x,.089+k,z+.043+(k+.05)*slope),.023)
        var a:=Vector3(s*.093,-.038,.197)
        var b:=Vector3(s*.093,.964,.216+slope)
        _rod(chassis,LIGHT,a,b,.043,.035,24)
        for k in 5:_rod(chassis,DARK,a.lerp(b,.2*k),a.lerp(b,.2*k+.032),.047)
        if float(fit.boost)>0.:
            _rod(chassis,BLACK,a,a+Vector3.DOWN*.063,.037,.055)
            _rod(chassis,STEEL,a+Vector3.DOWN*.061,a+Vector3.DOWN*.073,.055)
        _box(chassis,frame,Vector3(s*(width*.5+.024),.21,-.016),Vector3(.045,.192,.483),Vector3(-.145,0,0))
        _box(chassis,BLACK,Vector3(s*(width*.5+.024),.304,-.018),Vector3(.049,.024,.487),Vector3(-.145,0,0))
        for k in 5:
            var pt:=Vector3(s*(width*.5+.044),.213,-.196+k*.086)
            _rod(chassis,LIGHT,pt,pt+Vector3(s*.008,0,0),.01,-1.,8)
        _box(chassis,DARK,Vector3(rail_x,.623,.15+.64*slope),Vector3(.068,.809,.145),Vector3(slope,0,0))
        _rod(chassis,BLACK,Vector3(rail_x,.319,.1),Vector3(rail_x,.906,.18+slope),.033)
        var harness:=[Vector3(s*.069,.3,.02),Vector3(s*.124,.53,.025+.5*slope),
            Vector3(s*.134,.758,.016+.75*slope),Vector3(s*.124,.897,.054+.893*slope),Vector3(s*.11,.956,.17+.963*slope)]
        var rows:=[]
        for pt in harness:rows.append([pt+Vector3.LEFT*.035,pt+Vector3(0,0,-.006),pt+Vector3.RIGHT*.035])
        _sheet(cover,"969684" if aces else "787f6a",rows,false)
        for idx in [1,2]:
            _box(cover,LIGHT,harness[idx],Vector3(.079,.034,.024),Vector3(slope,0,0))
            _box(cover,DARK,harness[idx]+Vector3.FORWARD*.013,Vector3(.058,.013,.006),Vector3(slope,0,0))
        _hose(cover,"9a9274",[Vector3(s*.225,.24,-.17),Vector3(s*.16,.279,-.152),Vector3(s*.031,.304,-.079)],.022,false)
        _hose(chassis,BLACK,[Vector3(rail_x,.95,.274+slope),Vector3(s*(x+.056),.84,.227+slope),
            Vector3(s*(x+.068),.35,.241),Vector3(s*(x+.061),.16,.144),Vector3(s*(x+.061),.077,-.182)],.013,false)
        if int(fit.drogues)==2:
            _rod(chassis,STEEL,Vector3(s*.231,.739,.327),Vector3(s*.231,1.234,.334+slope*.67),.049,.051,24)
            _rod(chassis,DARK,Vector3(s*.231,1.196,.334+slope*.63),Vector3(s*.231,1.26,.334+slope*.67),.057)
            _pad(Vector3(s*.167,1.074,.128),Vector3(.113,.205,.22),BLACK,.17)
        elif aces:
            _rod(chassis,STEEL,Vector3(s*.151,1.051,rear),Vector3(s*.221,1.174,rear-.098),.013)
            _box(chassis,DARK,Vector3(s*.184,1.084,rear-.123),Vector3(.032,.196,.157),Vector3(slope,0.,s*.164))
        elif code=="J-10A":
            _box(chassis,DARK,Vector3(s*.174,1.072,rear-.137),Vector3(.036,.203,.209),Vector3(slope,0,0))
            _pad(Vector3(s*.137,1.081,rear-.207),Vector3(.055,.156,.081),fabric,slope)
        elif stencel:
            _loop(Vector3(.079*s,1.24,rear-.212),.061,.061,false)
        else:
            _box(chassis,frame,Vector3(s*.162,1.087,rear-.136),Vector3(.034,.225,.205),Vector3(slope,0,0))
        if not russian:
            _loop(Vector3(s*(width*.5+.017),.333,-.147),.032,.062,false)
        _box(chassis,RED,Vector3(s*(width*.5+.044),.258,-.216),Vector3(.043,.04,.062))
    _box(cover,STEEL,Vector3(0,.3,-.079),Vector3(.078,.047,.045))
    _rod(cover,DARK,Vector3(0,.3,-.095),Vector3(0,.30,-.119),.024)
    if not stencel:
        _loop(Vector3(0,.268,-.297),.067,.058,russian)
        _box(chassis,BLACK,Vector3(0,.186,-.286),Vector3(.135,.071,.039))
    if not russian:
        _rod(chassis,frame,Vector3(0,.876,.279+slope),Vector3(0,1.139,.279+slope),.074)
    _seal()
