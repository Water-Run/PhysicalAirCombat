# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://equipment_model.gd"
## Visual arrangement only. No beam-forming or sensor simulation here.
const FINISHES:={"Su-15TM":"998865","Mirage-2000-5":"a88657","H-6N":"928574","F-15C":"b58751","F-20":"9c8667","J-7G":"929d71","MiG-29A":"758e86","J-10A":"9a8167","J-8I":"8a9476","F-CK-1A":"ae9368"}
var sweep:=0.
var frequency:=0.
var dish:=false

func aim(degrees:float)->void:
    moving.rotation.y=-deg_to_rad(clampf(degrees,-sweep,sweep))

func build(code:String,fit:Dictionary)->void:
    name=code+" scanner"
    home=Vector2(-.69,.18)
    sweep=fit.sweep
    frequency=fit.rate
    dish=code in ["MiG-29A","J-8I","Su-15TM"]
    var small:=code in ["J-7G","F-CK-1A"]
    var plating:String=FINISHES[code]
    labels=["反射面" if dish else "天线面","俯仰支承","方位转台"]
    # Scale the complete assembly to its fitted installation envelope.
    var box:=Vector3(fit.size[0],fit.size[1],fit.size[2])
    # A shallow installation (e.g. the foreplane fighter) cannot contain
    # both a full-width aperture and the same electronics depth. Reserve
    # room behind the swept array before sizing the display geometry.
    var r:=minf(minf(box.x,box.y)*.452,box.z/(2.23 if dish else 2.02))
    var depth:=box.z/r
    var tail:=depth-(.65 if dish else .39)
    var front:=1.03
    # Trunnions are aft of the aperture. Their axes terminate at the
    # yoke cheeks, leaving the front surface clear at every angle.
    if dish:
        _shell(moving,plating,[[-.17,.104],[-.181,.28],[-.218,.46],[-.292,.69],[-.395,.88],[-.448,.966]])
        _ring(moving,LIGHT,Vector3(0,0,-.446),.96,.026)
        _rod(moving,DARK,Vector3(0,0,-.17),Vector3(0,0,-.509),.112,.057)
        _rod(moving,GOLD,Vector3(0,0,-.51),Vector3(0,0,-.56),.106)
        for j in 4:
            var a:=TAU*j/4.+.78
            _rod(moving,STEEL,_polar(.936,a,-.439),_polar(.097,a,-.53),.011)
        for j in 13:
            var a:=TAU*j/13.
            _hose(moving,DARK,[_polar(.18,a,-.094),_polar(.7,a,-.19),_polar(.957,a,-.43)],.034)
    else:
        _rod(moving,DARK,Vector3(0,0,-.224),Vector3(0,0,-.15),.978,.953,64)
        _rod(moving,plating,Vector3(0,0,-.252),Vector3(0,0,-.225),.95,.966,64)
        _ring(moving,LIGHT,Vector3(0,0,-.233),.973,.026)
        var lines:=7 if small else 13 if code=="F-20" else 15 if code=="J-10A" else 17
        for j in range(-lines,lines+1):
            var h:=j*.906/lines
            var span:=sqrt(.876-h*h)
            _box(moving,"453d34",Vector3(0,h,-.254),Vector3(2.*span,.011,.005))
            _box(moving,"bda478",Vector3(0,h+.016,-.254),Vector3(2.*span,.007,.005))
        for i in 12:
            var a:=TAU*i/12.
            _rod(moving,LIGHT,_polar(.198,a,-.035),_polar(.893,a,-.143),.026,.018)
        for x in [-.64,-.43,-.21,.21,.43,.64]:
            _box(moving,DARK,Vector3(x,0,-.099),Vector3(.058,1.84*sqrt(1.-x*x),.097))
    _rod(moving,DARK,Vector3(0,0,-.154),Vector3(0,0,.175),.262,.212,36)
    for s in [-1,1]:
        _rod(moving,STEEL,Vector3(.18*s,0,0),Vector3(s*.71,0,0),.093,.087,24)
        _rod(moving,LIGHT,Vector3(.68*s,0,0),Vector3(s*.775,0,0),.139,.132,24)
        _rod(moving,GOLD,Vector3(.766*s,0,0),Vector3(s*.793,0,0),.096)
        _box(moving,"515e63",Vector3(s*.628,0,.237),Vector3(.119,.183,.52))
        _rod(moving,STEEL,Vector3(s*.628,0,.47),Vector3(0,0,.332),.092)
        _rod(chassis,DARK,Vector3(0,.74*s,0),Vector3(0,s*.944,0),.112)
        _rod(chassis,LIGHT,Vector3(0,.89*s,0),Vector3(0,s*.98,0),.152)
        _rod(moving,STEEL,Vector3(0,0,.332),Vector3(0,.77*s,0),.071)
        _box(chassis,"49555c",Vector3(0,s*.921,.62),Vector3(.22,.135,1.29))
        _rod(chassis,LIGHT,Vector3(0,s*.915,.667),Vector3(0,s*.657,front+.105),.06)
    var width:=1.12 if small else 1.34
    _box(chassis,DARK,Vector3(0,0,front+.047),Vector3(width+.061,1.34,.094))
    var n:=3 if small else 4 if code=="J-10A" else 5
    var w:=width/n
    for i in n:
        var x:=w*(i-(n-1)*.5)
        var length:=tail-front-.15
        _box(chassis,"2b343d",Vector3(x,0,front+.10+.5*length),Vector3(w*.952,1.18,length))
        for j in 5:
            _box(chassis,"556165",Vector3(x,.51-j*.226,tail-.045),Vector3(w*.82,.118,.038))
            if j%2==0:_rod(chassis,GOLD,Vector3(x,.51-j*.226,tail-.044),Vector3(x,.51-j*.226,tail+.019),.034)
        _rod(chassis,LIGHT,Vector3(x,-.31,tail+.04),Vector3(x,.31,tail+.04),.017)
        for s in [-1,1]:
            _rod(chassis,STEEL,Vector3(x,.31*s,tail),Vector3(x,.31*s,tail+.04),.019)
    for side in [-1,1]:
        _box(cover,"616e74",Vector3(.5*side*width,0,(tail+front)*.5),Vector3(.025,1.21,tail-front))
        _box(cover,"67777f",Vector3(0,side*.618,(tail+front)*.5),Vector3(width,.042,tail-front))
        for k in 7:
            _box(cover,DARK,Vector3(side*(width*.5+.014),.43-k*.053,(tail+front)*.5),Vector3(.008,.029,(tail-front)*.624))
        for h in [-.36,-.23,-.1]:
            _hose(chassis,BLACK,[Vector3(0,h,front),Vector3(.53*side,h,front-.074),
                Vector3(.71*side,h,front+.17),Vector3(.754*side,h,tail-.087),Vector3(.625*side,h,tail)],.031,false)
    # Keep the mount far enough behind the whole swept aperture.
    for group in [chassis,cover,moving]:group.scale=Vector3.ONE*r
    bounds=AABB(bounds.position*r,bounds.size*r)
    _seal()
