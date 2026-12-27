// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
constexpr double rho=1024.;
struct Wetted {
    double volume=0.,wet=0.,area=0.,weight=0.,work=0.,head=0.;
    Vec impulse{},where{},contact{};
    double strongest=0.;
    int interval=-1,panel=-1;
};
// Representative skin gauge / unsupported bay width. A uniformly loaded
// simply supported strip first yields at p = 4/3 * sigma_y * (t/b)^2.
// Stiffeners and two-way action share the bending moment. These are
// effective section estimates, not aircraft-specific test data.
double panel_limit(const SectionMaterial& m,const PartState& piece,bool solid,bool wing){
    const double bay=std::clamp(std::min(piece.half.z*.28,piece.half.x*.44),.105,.31);
    const double gauge=solid?.0045:wing?.00165:.0021;
    const double slender=gauge/bay;
    const double reserve=std::max(.09,piece.integrity()*(1.-.62*piece.fire));
    return (4./3.)*m.yield*slender*slender*(solid?3.1:2.5)*reserve;
}
bool motor(int id){return id==MotorL || id==MotorR || (id>=ExtraMotor && id<Pylon0);}
Vec mouth(const Airframe& spec,const Structure& hull,int i) {
    if(spec.id=="MiG-29A")return {i?.91:-.91,-.34,-3.4};
    if(spec.id=="F-5A")return {i?.69:-.69,-.067,-2.218};
    if(spec.id=="F-5E")return {i?.75:-.75,-.052,-2.73};
    if(spec.id=="F-20")return {i?.827:-.827,-.182,-2.35};
    if(spec.id=="J-7G")return {0.,.015,-6.65};
    if(spec.id=="B737-800")return spec.units[i].point+Vec{0,0,-1.886};
    const auto& section=hull.part(engine_part(i));
    return section.center-Vec{0.,0.,section.half.z};
}
}
DamageEffects AircraftSlot::failures()const {
    auto condition=structure.effects();
    for(int i=0;i<spec.engine_count;++i)
        condition.engine_health[i]*=1.-water.ingestion[i]*water.ingestion[i];
    condition.bus_short|=water.bus_wet;
    for(int i=0;i<2;++i)
        condition.hydro_health[i]*=1.-saturate(water.fill[RootL+i]*.66+water.fill[Keel]*.46);
    return condition;
}

// Integration over the surviving, deformed surface. Lift on a moving
// inclined bottom is evaluated separately from displacement at rest. Only
// part of the work lost to spray and wake is transmitted to the truss.
// Wetting coefficients and sealed volume fractions are game estimates.
void AircraftSlot::interact_water(Motion& body,const Floor& floor,const std::vector<SkinCell>& cells,
                                  double h,bool live) {
    std::array<Wetted,part_count> sum{};
    water.contact=false;
    water.displaced=water.flooded=water.impact=0.;
    water.surface=floor.elevation;
    const auto up=floor.normal;
    const double level=floor.elevation-body.pos.alt;
    double first_depth=-1.;
    for(const auto& cell:cells){
        const int id=cell.bounds.part;
        const auto& piece=structure.part(id);
        if(!piece.active || piece.detached)continue;
        auto& part=sum[id];
        const bool gear=id>=NoseGear&&id<=GearR;
        const bool fin=id==FinL||id==FinR;
        const bool panel=id>=RootL&&id<=WingR;
        const bool engine=motor(id);
        const bool solid=gear || id>=Pylon0 || engine;
        const double capacity=panel_limit(section_material(spec,id),piece,solid,panel);
        // Four columns per cell, sampled about the midpoints of the faces.
        // Corner order is span, thickness, chord, shared with collision_skin.
        const auto& p=cell.point;
        const Vec width=((p[1]-p[0])+(p[5]-p[4]))*.5;
        const Vec chord=((p[4]-p[0])+(p[5]-p[1]))*.5;
        const Vec thickness=((p[2]-p[0])+(p[7]-p[5]))*.5;
        const double nominal=std::abs(width.cross(chord).dot(thickness));
        const double shape=gear?.42:fin?.57:panel?.58:engine?.69:.765;
        const double volume=nominal*shape;
        part.volume+=volume;
        const Vec axis=body.basis.body(up);
        const double projected=std::max(.006,std::abs(axis.dot(thickness))+
                         .41*(std::abs(axis.dot(width))+std::abs(axis.dot(chord))));
        const double bottom=level-body.basis.world(cell.bounds.center).dot(up);
        if(bottom+cell.bounds.half.length()+body.velocity.length()*h<0.)continue;
        const double area=.25*volume/projected;
        const double held=std::lerp(1.,solid?.41:.074,water.fill[id]);
        const Vec facing=body.basis.world(chord.cross(width).normalized());
        const Vec normal=facing.dot(up)>0.?facing:-facing;
        const Vec middle=cell.bounds.center;
        for(int k:{0,1,4,5}){
            const Vec arm=middle*.30+(p[k]+p[k+2])*.35;
            const Vec initial_v=body.point_velocity(arm);
            const double entry=-initial_v.dot(up);
            const double depth=level-body.basis.world(arm).dot(up)+.5*projected+.5*entry*h;
            if(depth<=0.)continue;
            water.contact=true;
            if(depth>first_depth){first_depth=depth;water.first=id;}
            const double fraction=saturate(depth/projected);
            const double displaced=.25*volume*fraction;
            const double wetted=area*std::sqrt(fraction);
            part.wet+=displaced;part.area+=wetted;
            part.head=std::max(part.head,depth);
            const double sealed=displaced*held;
            water.displaced+=sealed;
            const Vec lift=up*(rho*gravity*sealed*h);
            const double down=-initial_v.dot(normal);
            const double dynamic=std::max(0.,down);
            const double planing=.5*rho*wetted*dynamic*dynamic*(panel?1.5:1.09);
            // The advancing wet front entrains water. Its mass flux grows
            // with forward speed, while a receding surface cannot slam.
            const double entering=std::max(0.,entry);
            const double tangent=(initial_v+up*entry).length();
            const double edge=saturate(1.-fraction);
            const double added_rate=rho*wetted*edge*(.68*entering+.12*tangent);
            const double slam=added_rate*entering;
            const Vec thrust=normal*std::min(planing*h,dynamic*.72/body.inverse_mass(arm,normal))+
                up*std::min(slam*h,std::max(0.,entry)*.65/body.inverse_mass(arm,up));
            const double speed=initial_v.length();
            const Vec dir=initial_v.normalized();
            const double nose=std::abs(body.basis.back.dot(dir));
            const double lateral=std::abs(body.basis.right.dot(dir));
            const double frontal=std::min(1.,projected/std::max(.2,chord.length()));
            const double factor=(gear?.61:engine?.104:panel?.035:.053)*frontal*nose+
                                 .198*lateral+.0067;
            const double resistance=.5*rho*wetted*factor*speed*speed*std::sqrt(fraction);
            const Vec drag=-dir*std::min(resistance*h,.43*speed/body.inverse_mass(arm,dir));
            const Vec impulse=thrust+drag+lift;
            body.apply(arm,impulse);
            const auto local=body.basis.body(impulse);
            if(live)dynamics.impulse(arm,local);
            const double work=std::max(0.,-.5*(thrust+drag).dot(initial_v+body.point_velocity(arm)));
            // Friction heats water. Only the normal impact and the
            // intercepted frontal flow are available to deform the shell.
            const double pressure=thrust.length()/std::max(1.e-8,wetted*h);
            const double ram=.5*rho*speed*speed*std::sqrt(fraction);
            const double exposure=std::clamp((factor-.0067)/factor,0.,1.);
            const double head=ram*exposure*(solid?.83:panel?.104:.206);
            const double load=pressure+head;
            water.peak_pa=std::max(water.peak_pa,load);
            const double plastic=saturate(1.-capacity/std::max(load,1.));
            const double normal_work=std::max(0.,-.5*thrust.dot(initial_v+body.point_velocity(arm)));
            const double intercepted=std::lerp(std::min(work,normal_work),work,exposure);
            // The shell only absorbs part of the incident flow work. Water
            // entrainment, spray and separation retain the remainder.
            const double transferred=intercepted*plastic*plastic*(solid?.22:.32);
            if(transferred>part.strongest){
                part.interval=cell.interval;part.panel=cell.panel;
                part.strongest=transferred;part.contact=arm;
            }
            part.work+=transferred;
            part.impulse+=local;
            const auto weight=impulse.length();
            part.where+=arm*weight;part.weight+=weight;
        }
    }
    if(!water.contact)return;
    water.wet_time+=h;
    for(int id=0;id<part_count;++id){
        const auto& p=sum[id];
        if(p.volume<1.e-7)continue;
        const auto& section=structure.part(id);
        if(p.wet>0.){
            const double damage=1.-section.integrity();
            const double gaps=(motor(id)?.092:id==Nose?.00045+canopy*.09:.00026)+.106*damage*damage;
            const double ingress=.62*gaps*std::sqrt(2.*gravity*p.head)*saturate(p.wet/p.volume*3.);
            water.fill[id]=saturate(water.fill[id]+ingress*h/p.volume);
        }
        water.flooded+=p.volume*water.fill[id];
        if(p.weight<.001)continue;
        const Vec at=p.work>.01?p.contact:p.where/p.weight;
        water.crush_work+=p.work;
        water.impact+=p.work;
        // Spread sustained displacement pressure over the section, keeping
        // the initial slam local. The rigid-body reaction was applied above.
        if(p.work>1.)absorb(id,at,p.impulse,p.work);
        const double broad=std::clamp(std::sqrt(p.area)*.31,.16,.74);
        structure.crush(id,at,p.impulse,broad,p.work,p.interval,p.panel);
    }
    const bool single=spec.id=="F-20";
    for(int k=0;k<(single?2:spec.engine_count);++k){
        const int i=single?0:k;
        if(structure.part(engine_part(i)).detached || water.ingestion[i]>=1.)continue;
        const auto intake=mouth(spec,structure,k);
        const double lip=spec.id=="MiG-29A"?.385:std::clamp(structure.part(engine_part(i)).half.y*.67,.12,.84);
        const double depth=level-body.basis.world(intake).dot(up)+lip;
        const double fraction=saturate(depth/(2.*lip));
        if(fraction<=0.)continue;
        const double inflow=std::max(0.,-body.point_velocity(intake).dot(body.basis.back));
        const double demand=saturate(flight.engines[i].n2/100.);
        const double opening=spec.id=="MiG-29A"?1.-systems.state().intake[i].ramp:1.;
        water.ingestion[i]=saturate(water.ingestion[i]+h*fraction*opening*(.49+3.4*demand+.12*inflow));
        if(water.ingestion[i]>=1.)commands.run[i]=false;
    }
    const auto seat=body.basis.world(spec.eye).dot(up);
    water.underwater=level>seat?water.underwater+h:std::max(0.,water.underwater-h);
    if(water.fill[Keel]>.37 || water.fill[Nose]>.25 || water.underwater>.19)water.bus_wet=true;
}
} // namespace aircombat
