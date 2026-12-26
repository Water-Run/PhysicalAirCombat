// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
constexpr double rho=1024.;
struct Wetted {
    double volume=0.,wet=0.,area=0.,weight=0.,work=0.,head=0.;
    Vec impulse{},where{};
    int interval=-1,panel=-1;
};
bool motor(int id){return id==MotorL || id==MotorR || (id>=ExtraMotor && id<Pylon0);}
Vec mouth(const Airframe& spec,const Structure& hull,int i) {
    if(spec.id=="MiG-29A")return {i?.91:-.91,-.34,-3.4};
    if(spec.id=="F-5A")return {i?.69:-.69,-.067,-2.218};
    if(spec.id=="F-5E")return {i?.75:-.75,-.052,-2.73};
    if(spec.id=="F-20")return {i?.827:-.827,-.182,-2.35};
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
            const double slam=.5*rho*wetted*std::max(0.,entry)*std::max(0.,entry)*1.36;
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
            const double load=(thrust+drag).length()/std::max(1.e-8,wetted*h);
            const double yield=section_material(spec,id).yield;
            const double stress=saturate(load/(yield*.006*std::max(.1,piece.integrity())));
            const double transferred=work*stress*(.07+.77*stress);
            if(transferred>part.work){part.interval=cell.interval;part.panel=cell.panel;}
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
        const Vec at=p.where/p.weight;
        water.impact+=p.work;
        // Spread sustained displacement pressure over the section, keeping
        // the initial slam local. The rigid-body reaction was applied above.
        if(p.work>1.)absorb(id,at,p.impulse,p.work);
        const double broad=std::max(.21,std::sqrt(p.area)*.46);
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
        water.ingestion[i]=saturate(water.ingestion[i]+h*fraction*(.49+3.4*demand+.12*inflow));
        if(water.ingestion[i]>=1.)commands.run[i]=false;
    }
    const auto seat=body.basis.world(spec.eye).dot(up);
    water.underwater=level>seat?water.underwater+h:std::max(0.,water.underwater-h);
    if(water.fill[Keel]>.37 || water.fill[Nose]>.25 || water.underwater>.19)water.bus_wet=true;
}
} // namespace aircombat
