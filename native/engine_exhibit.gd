# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://equipment_model.gd"
## Exhibit proportions, colour and spacing. Rows and vanes are representative,
## independent of the turbine map and the propulsion solver.
const FORMS:={
    "R13-300":[4.60,.4535,.874,.952,.773,7,"747d78",18],
    "NK12MA":[4.717,.6],
    "F404-GE-100":[4.00,.411,.94,.88,.77,5,"828d99",20],
    "F100-PW-220":[4.86,.512,.93,1.,.81,6,"829097",18],
    "RD-33":[4.23,.487,.81,.94,.74,5,"827d75",24],
    "WP13F":[4.55,.441,.73,.83,.71,4,"757c83",18],
    "J85-GE-13":[2.86,.234,.84,.93,.78,4,"797e89",16],
    "WP6B":[3.79,.369,.78,.86,.66,4,"8f8c80",16],
    "CFM56-7B26":[2.55,.807,1.,.55,.68,5,"555d67",0],
    # Additional visual fits. A fixed exhaust has no adjustable nozzle petals.
    "CFM56-5C4":[3.12,.919,1.,.53,.73,7,"565b67",0],
    "D30KP2":[5.448,.78,.933,.74,.74,7,"70777b",0],
    "M53P2":[5.01,.495,.955,.967,.79,7,"81878a",21],
    "Avon301R":[3.579,.393,.981,.928,.86,8,"777878",16],
    "TF33-P-3":[3.44,.665,.967,.72,.84,7,"666c71",0],
    "TFE1042-70":[3.39,.31,.928,.913,.77,5,"626b76",16],
    "AL31FN":[4.945,.565,.847,.947,.85,6,"75827c",16],
    "WP7B":[4.55,.449,.743,.891,.705,6,"7a7e82",18],
    "Spey511-5":[3.04,.55,.95,.749,.82,6,"85827a",0]
}
var length_m:=0.
var radius:=0.
var rear_hub:Node3D

func _propeller(row:int,drive:Node3D,profile:Dictionary)->void:
    var hand:=1. if row==0 else -1.
    var z:=-.274-(1-row)*float(profile.axial_gap_m)
    var span:=float(profile.diameter_m)*.5
    var count:=int(profile.row_blades)
    for k in count:
        var a:=TAU*k/count+PI*.25*row
        var axis:=_polar(1.,a,0.)
        var tangent:=Vector3(-sin(a),cos(a),0.)
        _rod(drive,LIGHT,_polar(.356,a,z),_polar(.531,a,z),.151,.113,24)
        _rod(drive,DARK,_polar(.521,a,z),_polar(.551,a,z),.115,.108,22)
        var rows:=[]
        for sec in profile.stations:
            var pitch:=hand*deg_to_rad(23.+float(sec[3]))
            var chord:=float(sec[1])
            var curve:=[]
            # The nose cap, both rows and the position of the yellow tips
            # follow the same radius fractions as the flight model.
            for m in 21:
                var u:=.5-.5*cos(TAU*m/20.)
                var t:=hand*((u-.5)*chord+float(sec[4]))
                var h:=chord*((.5 if m<10 else -.5)*float(sec[2])*sqrt(4.*u*(1.-u))-.073*u*(1.-u))
                curve.append(axis*(float(sec[0])*span)+tangent*(t*cos(pitch)-h*sin(pitch))+
                    Vector3.BACK*(z+t*sin(pitch)+h*cos(pitch)))
            rows.append(curve)
        _sheet(drive,"24272c",rows.slice(0,10))
        _sheet(drive,"f0ca35",rows.slice(9))

func _turboprop()->void:
    var chart:Dictionary=preload("res://performance.gd").maps.get("NK12MA",{})
    if not chart.has("rotor"):
        push_error("Missing AV-90 blade profile")
        return
    home=Vector2(-.931,.205)
    const MANUAL=preload("res://handbook.gd")
    labels=[MANUAL.words("双排对转桨与减速器","雙排對轉槳與減速器","Propellers and gearbox"),
        MANUAL.words("轴流压气机与燃烧室","軸流壓氣機與燃燒室","Compressor and combustor"),
        MANUAL.words("动力涡轮和排气段","動力渦輪和排氣段","Turbine and exhaust")]
    rear_hub=Node3D.new()
    rear_hub.name="Rear propeller"
    add_child(rear_hub)
    _propeller(0,moving,chart.rotor)
    _propeller(1,rear_hub,chart.rotor)
    _shell(moving,"e4e2d9",[[-2.044,.004],[-1.981,.181],[-1.843,.307],[-1.608,.412],
        [-1.382,.449],[-1.087,.474],[-.621,.444]])
    _shell(rear_hub,"dcded9",[[-.596,.445],[-.376,.498],[-.139,.519],[-.032,.511]])
    _rod(chassis,DARK,Vector3(0.,0.,-.836),Vector3(0.,0.,.282),.351,.385,40)
    for j in 3:
        var z:=j*.203
        var r:=.41+.035*j
        _case(z,z+.191,r,r+.029,"89969b")
        _ring(chassis,LIGHT,Vector3.BACK*z,r,.017)
        _rod(moving,STEEL,Vector3.BACK*(z+.019),Vector3.BACK*(z+.158),r*.867,-1.,28)
        for k in 27:
            var a:=TAU*k/27
            _box(moving,GOLD,_polar(r*.879,a,z+.083),Vector3(.035,.044,.111),Vector3(0.,0.,a))
    _case(.604,2.47,.6,.496,"798789")
    for j in 14:
        var z:=.68+j*.13
        var r:=.566-.008*j
        _stage(z,r*.424,r,24,.069,LIGHT,.87)
        _ring(chassis,STEEL,Vector3.BACK*(z+.039),r+.023,.011)
    _case(2.471,3.28,.497,.591,"5e5950")
    for k in 12:
        var a:=TAU*k/12
        var path:=[_polar(.364,a,2.484),_polar(.541,a,2.73),_polar(.565,a,3.03),_polar(.52,a,3.327)]
        _hose(chassis,COPPER,path,.019)
        _rod(chassis,"795d4c",_polar(.316,a,2.545),_polar(.35,a,3.193),.086,.098,17)
    _case(3.284,4.149,.592,.559,"776658")
    for j in 5:_stage(3.392+.154*j,.19,.541,23,.089,"ac8972",-.925)
    _case(4.15,length_m,.571,.483,"514b47")
    _rod(chassis,DARK,Vector3.BACK*4.114,Vector3.BACK*4.692,.196,.029,24)
    _rod(moving,STEEL,Vector3.BACK*.189,Vector3.BACK*4.307,.142,.135,24)
    for k in 7:
        var a:=1.88+k*.223
        _hose(cover,LIGHT,[_polar(.598,a,.972),_polar(.635,a,1.083),_polar(.643,a,2.381),
            _polar(.558,a,2.467),_polar(.594,a,3.397),_polar(.574,a,3.961)],.011)
    _seal()

func display_mode(which:int)->void:
    super.display_mode(which)
    if is_instance_valid(rear_hub):
        for piece in rear_hub.get_children():
            piece.material_override=_finish("dae2ec",false) if which==2 else null

func _stage(z:float,inner:float,outer:float,count:int,chord:float,tone:String,twist:float)->void:
    for j in count:
        var angle:=TAU*j/count
        var rows:=[]
        for n in 5:
            var u:=n*.25
            var points:=[]
            var pitch:=twist*(.42+.64*u)
            for i in 4:
                var v:=i/3.-.5
                var bend:=.16*(1.-4.*v*v)
                var r:=lerpf(inner,outer,u)
                var a:=angle+(v*sin(pitch)+bend)*chord/r+twist*.16*u*u
                points.append(_polar(r,a,z+(cos(pitch)*v-.12*u)*chord))
            rows.append(points)
        _sheet(moving,tone if j%3 else STEEL,rows)
    _rod(moving,DARK,Vector3(0,0,z-.42*chord),Vector3(0,0,z+.52*chord),inner*1.02,inner*1.04,40)

func _case(z:float,end:float,r:float,r2:float,tone:String)->void:
    # The two halves meet at the split flange. An open far casing remains
    # in section view so the rotor can be read in its real axial position.
    var wall:=[[z,r-.012*radius],[z,r],[end,r2],[end,r2-.012*radius]]
    _shell(cover,tone,wall,PI*.5,PI)
    _shell(chassis,tone,wall,-PI*.5,PI)
    for side in [-1,1]:
        var a:=PI*.5 if side>0 else -PI*.5
        _rod(chassis,STEEL,_polar(r,a,z),_polar(r2,a,end),radius*.022)
    for n in 18:
        var point:=_polar(r*1.022,TAU*n/18.,z)
        _rod(cover if point.x<0. else chassis,LIGHT,point,point+Vector3.BACK*.025*radius,radius*.018,-1.,6)

func _nozzle(start:float,r:float,petals:int,linkage:bool)->void:
    var reach:=length_m-start
    var rim:=r*(.783 if linkage else .866)
    _shell(chassis,BLACK,[[start,r*.94],[start+reach*.6,rim*.93],[length_m,rim*.935]])
    for i in petals:
        var a:=TAU*i/petals
        var rows:=[]
        for sec in [[start,r],[start+reach*.19,r*.97],[start+reach*.76,rim],[length_m,rim*1.01]]:
            var pts:=[]
            for j in 4:pts.append(_polar(sec[1],a+TAU*(j/3.-.5)*.975/petals,sec[0]))
            rows.append(pts)
        _sheet(chassis,["453e3e","5c514a","52473e","6b6057"][i%4],rows)
        var edge:=a-PI/petals
        _rod(chassis,BLACK,_polar(r*.975,edge,start+.19*reach),_polar(rim*1.016,edge,length_m),radius*.011)
        var from:=_polar(r*1.014,a,start)
        var to:=_polar(rim*1.046,a,start+reach*.68)
        if linkage:
            var foot:=_polar(r*1.118,a,start-.25*reach)
            var knee:=_polar(r*1.086,a,start+.29*reach)
            _rod(chassis,DARK,foot,knee,radius*.062)
            _rod(chassis,LIGHT,knee,to,radius*.026)
            _rod(chassis,STEEL,knee,_polar(rim*1.066,a+PI/petals,start+reach*.74),radius*.021)
            _rod(chassis,STEEL,knee,_polar(rim*1.066,a-PI/petals,start+reach*.74),radius*.021)
            _rod(chassis,STEEL,_polar(r*.96,a,start-.25*reach),foot,radius*.057)
        elif i%3==0:
            _rod(chassis,STEEL,from,from.lerp(to,.48),radius*.033)
            _rod(chassis,LIGHT,from.lerp(to,.46),to,radius*.018)
            _rod(chassis,DARK,to,_polar(rim*1.027,a+.12,to.z),radius*.026)
    _ring(chassis,DARK,Vector3.BACK*length_m,rim*.977,radius*.036)

func _mixer(z:float,outer:float)->void:
    # Fluted rim on the -5C exhibition model. Flow is not integrated here.
    var rows:=[]
    for j in 5:
        var u:=j*.25
        var points:=[]
        for k in 145:
            var angle:=TAU*k/144.
            var r:=outer*(.94-.12*u+.11*u*sin(12.*angle))
            points.append(_polar(r,angle,z+.27*u))
        rows.append(points)
    _sheet(chassis,"928474",rows)
    _ring(chassis,DARK,Vector3.BACK*z,outer*.957,.019)

func _accessory_case(centre:Vector3,width:float)->void:
    _box(cover,"606d74",centre,Vector3(width,.34*width,.57*width))
    _box(cover,DARK,centre+Vector3.DOWN*(width*.18),Vector3(.86*width,.059*width,.48*width))
    for j in 4:
        var p:=centre+Vector3((j-1.5)*width*.224,-width*.065,0.)
        _rod(cover,STEEL,p+Vector3.FORWARD*.45*width,p+Vector3.BACK*.409*width,width*.096)
        _rod(cover,LIGHT,p+Vector3.FORWARD*.53*width,p+Vector3.FORWARD*.448*width,width*.054)

func build(id:String)->void:
    var form:Array=FORMS[id]
    name=id
    length_m=form[0]
    radius=form[1]
    if id=="NK12MA":
        _turboprop()
        return
    var r:=radius
    var civil:=id.begins_with("CFM")
    var large_fan:=id=="CFM56-5C4"
    var spey:=id=="Spey511-5"
    var long_duct:=id in ["TF33-P-3","D30KP2"] or spey
    var tfe:=id=="TFE1042-70"
    var wp7:=id=="WP7B"
    var low_box:=id=="AL31FN"
    var r13:=id=="R13-300"
    var jet:=r13 or id=="Avon301R" or id.begins_with("WP") or id.begins_with("J85")
    var inlet:float=r*form[2]
    var stern:float=r*form[3]
    var hub:float=r*form[4]
    var eagle:=id.begins_with("F100")
    var russian:=id=="RD-33"
    var compact:=id.begins_with("J85") or tfe
    var shark:=id.begins_with("F404")
    var spool_start:float=length_m*(.32 if civil else .061 if compact else .13 if russian else .16 if eagle else .096)
    var core:float=r*(.43 if civil else .67 if long_duct else .70 if not jet else .84)
    var z1:=length_m*(.56 if civil else .43 if compact else .34 if russian else .39)
    var z2:=length_m*(.69 if civil else .505)
    var z3:=2.622 if large_fan else length_m*(.84 if civil else .75 if long_duct else .563 if compact else .70 if russian else .605)
    var z4:=length_m*(.865 if compact else .792 if eagle else .815 if shark else .841)
    home=Vector2(-.93 if civil else -1.135,.19)
    labels=["风扇与内外涵道" if civil else "进气端与压气机","燃烧室与涡轮","尾锥" if civil else "加力段与喷管"]
    if large_fan:labels=["风扇与外涵道","核心机","混合器与排气锥"]
    if long_duct:labels=["前风扇","内外涵道","固定排气段"]
    if spey:labels=["风扇","低压轴与高压轴","尾锥与排气段"]
    if low_box:labels=["进气端","下置附件机匣","加力段与可调喷管"]
    if wp7:labels=["轴流压气机","环管燃烧室","加力段"]
    if r13:labels=["低压三级与高压五级压气机","引气汇管与燃烧室","双轴涡轮及加力段"]
    _case(0.,spool_start,inlet,inlet*1.023,"9b906f" if russian else "858977" if compact else form[6])
    _ring(chassis,LIGHT,Vector3.ZERO,inlet,r*.028)
    _ring(chassis,DARK,Vector3.BACK*spool_start,inlet*1.025,.027*r)
    _stage(r*.214,inlet*.271,inlet*.971,24 if civil else 31,r*(.223 if civil else .155),LIGHT if not civil else DARK,.94)
    if compact or russian or wp7 or low_box or r13:
        var nose:=[[-.234*r,.0001],[-.22*r,.079*inlet],[-.18*r,.154*inlet],[-.1*r,.218*inlet],
            [.05*r,.277*inlet],[.21*r,.284*inlet]]
        if russian:
            for row in nose:row[0]+=.112*r
        _shell(moving,"43633b" if russian or low_box else "9c9e85",nose)
    else:
        var cone:=.45 if eagle else .19 if shark else .055
        _rod(moving,BLACK,Vector3(0,0,-r*cone),Vector3(0,0,.206*r),.019*r,.285*inlet,40)
        if eagle:
            _rod(moving,STEEL,Vector3(0,0,-.634*r),Vector3(0,0,-.448*r),.005*r,.024*r)
    _ring(moving,STEEL,Vector3.BACK*(.185*r),inlet*.269,r*.012)
    if civil:
        # Swept white spiral painted on the black spinner.
        var stripe:=[]
        for i in 30:
            var u:=i/29.
            stripe.append(_polar(inlet*(.047+.223*u),-u*TAU*1.17,r*(-.056+.239*u)))
        _hose(moving,"e0e2de",stripe,r*.012,false)
    else:
        var stators:=13 if compact else 18 if eagle else 8
        for j in stators:
            var a:=TAU*j/stators
            _sheet(chassis,LIGHT if compact else STEEL,[
                [_polar(inlet*.255,a-.028,.019*r),_polar(inlet*.264,a+.161,.124*r)],
                [_polar(inlet*.983,a-.04,.016*r),_polar(inlet*.998,a+.076,.122*r)]])
    var fan_back:=spool_start*1.17
    _case(spool_start,fan_back,inlet*1.023,inlet*.97,STEEL)
    for j in 12:
        var a:=TAU*j/12.
        _rod(chassis,DARK,_polar(core*.46,a,fan_back),_polar(inlet*.99,a+.06,spool_start),r*.037,r*.021)
    var steps:int=form[5]
    var end_r:=core*.82
    var stride:=(z1-fan_back)/steps
    _rod(chassis,STEEL,Vector3(0,0,.18*r),Vector3.BACK*z3,.23*core,.28*core,36)
    for j in steps:
        var z:=fan_back+j*stride
        var a:=lerpf(core,end_r,float(j)/steps)
        var b:=lerpf(core,end_r,float(j+1)/steps)
        _stage(z+stride*.52,a*.39,a*.964,25 if civil else 22,stride*.69,STEEL if j%2 else LIGHT,.78)
        _case(z,z+stride,a,b,form[6] if j%2==0 else STEEL)
        _ring(chassis,LIGHT,Vector3.BACK*z,a*1.02,r*.025)
    if not civil and not jet:
        _case(fan_back,z1,inlet*.97,r*.89,"656860" if shark else form[6])
    elif jet:
        _case(fan_back-.002,fan_back+.06*r,inlet*.971,core,STEEL)
        _case(z1-.112*r,z1,end_r,r,DARK)
    var outer:=core*1.124 if civil else r
    _case(z1,z2,outer,outer*.963,"45473e" if shark else "696055" if jet else "726c65")
    for j in 12:
        var a:=TAU*j/12.
        var hot:=_polar(core*.683,a,z1)
        var aft:=_polar(core*.713,a,z2)
        _rod(chassis,COPPER,hot,aft,core*.153,core*.17)
        _rod(chassis,GOLD,hot,hot.lerp(aft,.18),core*.177)
        _rod(chassis,STEEL,hot.lerp(aft,.91),aft,core*.188)
    _case(z2,z3,outer*.963,stern,"5d626a")
    if r13:
        var duct_station:=z1-.29*stride
        _ring(chassis,COPPER,Vector3.BACK*duct_station,end_r*1.12,r*.033)
        for side in [-1.,1.]:
            var tap:=Vector3(side*end_r*1.12,0.,duct_station)
            _hose(cover,LIGHT,[tap,tap+Vector3(side*.076,.03,-.036),
                tap+Vector3(side*.093,.061,-.171),tap+Vector3(side*.126,.09,-.432)],.017)
            _rod(cover,STEEL,tap,tap+Vector3.RIGHT*side*.034,.041,.031,16)
    var turbines:=2 if r13 else 3
    for i in turbines:
        var u:=(i+.5)/turbines
        _stage(lerpf(z2,z3,u),core*.372,lerpf(outer*.84,stern*.91,u),23,(z3-z2)*.22,GOLD if i==0 else STEEL,-.64)
    for sec in [[z1,outer],[z2,outer*.963],[z3,stern]]:
        _ring(chassis,LIGHT,Vector3.BACK*float(sec[0]),sec[1],r*.034)
    if large_fan:
        _mixer(z3-.012,stern)
        _rod(chassis,"615f5b",Vector3.BACK*z3,Vector3.BACK*length_m,stern*.52,.025,40)
        for i in 6:
            var angle:=i*TAU/6.
            _rod(chassis,DARK,_polar(inlet*.55,angle,fan_back),_polar(inlet*.98,angle,fan_back),.033)
        _accessory_case(Vector3(0.,-inlet*1.069,fan_back*.67),inlet*.68)
    elif long_duct:
        _case(z3,length_m,stern,stern*.846,"584f48")
        _ring(chassis,LIGHT,Vector3.BACK*length_m,stern*.851,r*.028)
        _rod(chassis,DARK,Vector3.BACK*z3,Vector3.BACK*(length_m*.952),stern*.56,.048,36)
        if spey:
            _accessory_case(Vector3(0.,-inlet*1.084,spool_start*1.25),inlet*.92)
            for j in 14:
                var a:=j*TAU/14.
                _box(cover if cos(a)<0. else chassis,"665f58",_polar(stern*.967,a,z3+.067),
                    Vector3(.048,.098,.122),Vector3(0.,0.,a))
        for j in 3:
            _ring(chassis,STEEL,Vector3.BACK*(z3+(length_m-z3)*.25*j),stern*(1.-.038*j),.013)
        for i in 8:
            var a:=i*TAU/8.
            _rod(chassis,DARK,_polar(inlet*.941,a,fan_back),_polar(r*.889,a,z1),.024)
    elif civil:
        _case(z3,length_m,stern,hub*.624,"6e6860")
        _rod(chassis,DARK,Vector3.BACK*z3,Vector3.BACK*(length_m*1.078),stern*.62,.028,40)
    else:
        _case(z3,z4,stern,stern*.986,"655f59")
        var bands:=2 if compact else 3 if shark else 5 if eagle else 7
        for i in bands:
            var u:=(i+.12)/bands
            var z:=lerpf(z3,z4,u)
            _ring(chassis,DARK if jet else STEEL,Vector3.BACK*z,stern*(1.-.014*u),.019*r)
        if eagle:
            for j in 24:
                for k in 4:
                    var a:=TAU*j/24.+k*.08
                    _rod(cover if cos(a)<0. else chassis,"ac9b80",_polar(stern*1.008,a,lerpf(z3,z4,k*.25)),
                        _polar(stern,a+.08,lerpf(z3,z4,(k+1)*.25)),r*.013)
        if compact:
            for z in [z4-r*.37,z4-.1*r]:
                _ring(chassis,"897657",Vector3.BACK*z,stern,.048*r)
        for k in 3:
            _ring(chassis,"9e7451",Vector3.BACK*(z3+.11*r),stern*(.32+.22*k),.024*r)
        for j in 7:
            var a:=TAU*j/7.
            _rod(chassis,DARK,_polar(0.,a,z3),_polar(stern,a,z3+.12*r),.019*r)
        _nozzle(z4,stern*.986,form[7],id.begins_with("F100"))
    # Distinct visible gearbox and accessory runs. Locations are visual
    # approximations based on bare engine exhibits, not plumbing diagrams.
    var belt:=core if civil or jet else inlet
    var angle_base:=1.54 if russian else 4.712 if low_box or large_fan else 3.09 if compact else 3.55 if eagle else 4.20 if shark else 3.84
    var gear_z:=lerpf(fan_back,z1,.42)
    if low_box:
        _accessory_case(Vector3(0.,-inlet*1.23,gear_z),inlet*1.15)
        for j in 6:
            _ring(chassis,STEEL,Vector3.BACK*(z3+(z4-z3)*(j+.5)/6.),stern,.014)
    if tfe:
        for j in 3:_ring(cover,DARK,Vector3.BACK*(spool_start+r*.043*j),inlet*1.025,r*.019)
        _accessory_case(Vector3(0.,-inlet*1.056,gear_z),r*.91)
    if wp7:
        for j in 6:
            var a:=TAU*j/6.
            _rod(cover if cos(a)<0. else chassis,STEEL,_polar(stern*1.04,a,z3),_polar(stern*1.026,a,z4),.009)
    var count:=7 if russian else 4 if shark else 5
    for j in count:
        var a:=angle_base+(j-(count-1)*.5)*.242
        var holder:=cover if cos(a)<0. else chassis
        var z:=gear_z+(.16*sin(j*4.1)-.05)*r
        var mount:=_polar(belt*1.026,a,z)
        var casing:="938258" if compact else "555d5c" if eagle else "8d9899" if russian else "686f73"
        var d:=.83 if j%3==0 else .467
        _box(holder,casing,mount,r*Vector3(.386,.313,d),Vector3(0,0,a))
        _box(holder,STEEL,_polar(belt*1.026+.163*r,a,z),r*Vector3(.101,.267,d*.93),Vector3(0,0,a))
        var boss:=_polar(belt*1.026+.243*r,a,z)
        _rod(holder,DARK,boss-Vector3.BACK*r*.206,boss+Vector3.BACK*r*.174,.136*r,.128*r,20)
        _rod(holder,LIGHT,boss-Vector3.BACK*r*.241,boss-Vector3.BACK*r*.16,.117*r,.145*r,20)
        _rod(holder,GOLD if compact else STEEL,boss+Vector3.BACK*r*.176,boss+Vector3.BACK*r*.44,.122*r,.076*r,16)
        _rod(holder,BLACK,mount,boss,.081*r)
        for s in [-1.,1.]:
            var start:=_polar(belt*1.026+r*.21,a+s*.096,z+s*r*.105)
            _rod(holder,DARK,start,start+_polar(.017*r,a,0),.029*r,-1.,6)
    var pipes:=16 if russian else 11 if compact else 10 if eagle else 7 if civil else 9
    for j in pipes:
        var u:=(j+.5)/pipes
        var a:=angle_base+(u-.5)*(2.62 if russian else 3.47)
        var skin:=cover if cos(a)<0. else chassis
        var step:=.326+.54*u
        var target:=lerpf(z1,z2,step)
        var off:=.032+.041*(j%3)
        var swing:=.21*sin(j*.51)
        var path:=[_polar(inlet*.989,a,spool_start),_polar(inlet*1.061,a,spool_start*.921),
            _polar(inlet*1.067,a,fan_back),_polar(belt*1.117,a+.049,fan_back+.11*r),
            _polar(belt*1.119,a+.054,gear_z-.52*r),_polar(belt*1.251,a+swing,gear_z-.316*r),
            _polar(belt*1.247,a+swing,gear_z+.289*r),_polar(belt*1.134,a+.063,gear_z+.594*r),
            _polar(outer*(1.+off),a+.072,z1-.128*r),_polar(outer*(1.+off),a+.142,z1+.104*r),
            _polar(outer*(1.+off),a+.146,target),_polar(outer*.955,a+.146,target+.089*r)]
        var pipe_color:String=[LIGHT,"9f835b",STEEL,LIGHT][j%4]
        _hose(skin,pipe_color,path,(.013+.006*(j%3))*r)
        for i in [1,3,6,9]:
            _rod(skin,DARK,path[i],path[i].lerp(path[i+1],.175),r*.034)
        for i in [4,7]:
            var pt:Vector3=path[i]
            var foot:=_polar(belt*.76,atan2(pt.y,pt.x),pt.z)
            _rod(skin,STEEL,pt,foot,r*.026)
            _rod(skin,"756953",pt,pt.lerp(foot,.16),r*.046,-1.,8)
    if russian or shark:
        for j in 8:
            var a:=1.77+j*.119
            var z:=lerpf(z2,z3,.19+j*.039)
            _hose(cover,LIGHT,[_polar(r*.967,a,z2),_polar(r*1.051,a,z2+.065*r),
                _polar(r*1.024,a,z),_polar(stern*1.133,a-.28,z+.16*r),
                _polar(stern*1.114,a-.28,z3-.052*r),_polar(stern*.992,a-.28,z3+.064*r)],r*.016)
    for j in 14:
        var a:=TAU*j/14.
        var side:=cover if cos(a)<0. else chassis
        var end:=_polar(outer*1.044,a,z1+.097*r)
        _rod(side,DARK,end,_polar(outer*.964,a,z1+.093*r),r*.049,-1.,8)
        _rod(side,LIGHT,end,_polar(outer*1.007,a+.21,z2-.079*r),r*.011)
    _seal()
