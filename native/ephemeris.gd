# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Low-order apparent positions for the strait (UTC+08). Used for lighting,
## not navigation. Angles use east-positive longitude and south-positive Z.
const RAD:=PI/180.
const OFFSET:=8.*3600.

# The simulation keeps one civil clock, UTC+08, for light, tasks and replays.
# Pages show the wall clock of the airport. Japanese fields (ICAO RO) are the
# only ones on the chart in another zone.
static func zone_shift(field:Dictionary)->int:
    return 3600 if str(field.get("id","")).begins_with("RO") else 0

static func wall_seconds(hour:float,field:Dictionary)->int:
    return posmod(roundi(hour*3600.)+zone_shift(field),86400)

static func civil_hour(seconds:int,field:Dictionary)->float:
    return posmod(seconds-zone_shift(field),86400)/3600.

static func today()->int:
    return floori((Time.get_unix_time_from_system()+OFFSET)/86400.)

static func daylight_now(latitude:float,longitude:float,unix_seconds:float=-1.)->bool:
    # The ephemeris expects UTC+8 civil dates. The UI follows wall time
    # even when a sortie, replay or preview uses a different day and hour.
    var civil:float=(Time.get_unix_time_from_system() if unix_seconds<0. else unix_seconds)+OFFSET
    return solve(floori(civil/86400.),fposmod(civil,86400.)/3600.,latitude,longitude).sun.y>-.014

static func _horizontal(lon:float,lat:float,ob:float,theta:float,phi:float)->Vector3:
    var x:=cos(lon)*cos(lat)
    var e:=sin(lon)*cos(lat)
    var y:=e*cos(ob)-sin(lat)*sin(ob)
    var z:=e*sin(ob)+sin(lat)*cos(ob)
    var meridian:=x*cos(theta)+y*sin(theta)
    return Vector3(y*cos(theta)-x*sin(theta),meridian*cos(phi)+z*sin(phi),meridian*sin(phi)-z*cos(phi))

static func solve(date:int,hour:float,latitude:float,longitude:float)->Dictionary:
    # Days from J2000.0 at noon UT. Do not wrap hour on a midnight crossing.
    var t:=date-10957.5+(hour-8.)/24.
    var theta:=RAD*fposmod(280.46062+360.98564737*t+longitude,360.)
    var phi:=RAD*latitude
    var ob:=RAD*(23.43929-.000000356*t)
    var g:=RAD*fposmod(357.529+.98560028*t,360.)
    var solar_mean:=RAD*fposmod(280.459+.98564736*t,360.)
    var ecliptic:=solar_mean+RAD*(1.915*sin(g)+.020*sin(2.*g))
    var sun:=_horizontal(ecliptic,0.,ob,theta,phi).normalized()
    # Leading periodic terms in lunar longitude, latitude and radius.
    var mean:=RAD*fposmod(218.31646+13.17639648*t,360.)
    var anomaly:=RAD*fposmod(134.9634+13.06499295*t,360.)
    var node:=RAD*fposmod(93.2721+13.22935024*t,360.)
    var elong:=mean-solar_mean
    var l:=mean+RAD*(6.289*sin(anomaly)+1.274*sin(2.*elong-anomaly)+.658*sin(2.*elong)+
        .214*sin(2.*anomaly)-.186*sin(g)-.114*sin(2.*node)+.059*sin(2.*elong-2.*anomaly)+
        .057*sin(2.*elong-g-anomaly)+.053*sin(2.*elong+anomaly)+.046*sin(2.*elong-g)+
        .041*sin(anomaly-g)-.035*sin(elong)-.031*sin(anomaly+g)-.015*sin(2.*node-2.*elong))
    var b:=RAD*(5.128*sin(node)+.280*sin(anomaly+node)+.277*sin(anomaly-node)+.173*sin(2.*elong-node)+
        .055*sin(2.*elong-anomaly+node)+.046*sin(2.*elong-anomaly-node)+.033*sin(2.*elong+node)+
        .017*sin(2.*anomaly+node))
    var km:=385000.56-20905.*cos(anomaly)-3699.*cos(2.*elong-anomaly)-2956.*cos(2.*elong)-570.*cos(2.*anomaly)
    var geocentric:=_horizontal(l,b,ob,theta,phi).normalized()
    var topocentric:=geocentric*km-Vector3.UP*6371.
    var moon:=topocentric.normalized()
    var ecliptic_north:=_horizontal(0.,PI*.5,ob,theta,phi).normalized()
    var moon_north:=(ecliptic_north-moon*ecliptic_north.dot(moon))
    moon_north=moon_north.normalized() if moon_north.length_squared()>1.e-6 else Vector3.UP
    var fraction:=clampf(.5-.5*sun.dot(geocentric),0.,1.)
    var elevation:=maxf(0.,moon.y)
    var glow:=pow(fraction,2.46)*pow(elevation,.63)*pow(384400./km,2.)
    return {"sun":sun,"moon":moon,"moon_north":moon_north,"lit":fraction,"moon_radius":1737.4/topocentric.length(),"glow":glow}
