// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double rho=1024.;
// Preserve the pressure footprint along the length and across the
// width of each carrier. Each sample contributes to exactly one patch.
struct WaterPatch {
    Vec impulse{},where{};
    double weight=0.,area=0.,work=0.,dominant=0.;
    int interval=-1,panel=-1;
};
struct Wetted {
    double volume=0.,wet=0.,head=0.;
    std::array<WaterPatch,6> patches{};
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
}
Vec inlet_mouth(const Airframe& spec,const Structure& hull,int i) {
    if(spec.id=="MiG-29A")return {i?.91:-.91,-.34,-3.4};
    if(spec.id=="F-5A")return {i?.69:-.69,-.067,-2.218};
    if(spec.id=="F-5E")return {i?.75:-.75,-.052,-2.73};
    if(spec.id=="F-20")return {i?.827:-.827,-.182,-2.35};
    if(spec.id=="J-7G")return {0.,.015,-6.65};
    if(spec.id=="J-12")return {0.,.02,-5.679};
    // The centre engine breathes through the dorsal S-duct. The two
    // side nacelles can be immersed while that lip remains dry.
    if(spec.id=="Trident-1E")return i==2?Vec{0.,2.0575,5.352}:spec.units[i].point+Vec{0.,0.,-2.236};
    if(spec.id=="B737-800")return spec.units[i].point+Vec{0,0,-1.886};
    const auto& section=hull.part(engine_part(i));
    return section.center-Vec{0.,0.,section.half.z};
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
    const Vec initial_cabin=body.point_velocity(spec.eye);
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
        const bool gear=gear_part_id(id);
        const bool fin=id==FinL||id==FinR;
        const bool panel=id>=RootL&&id<=WingR;
        const bool engine=motor(id);
        const bool solid=gear || pylon(id) || engine;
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
            part.wet+=displaced;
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
            // Fluid entering across the leading section presents a
            // larger stagnation area in steep entry than in a skim.
            const double incidence=saturate(entering/std::max(.01,speed));
            const double normal_share=incidence*incidence;
            const double axial=gear?.61:engine?.104:panel?.035:.053;
            const double factor=std::lerp(axial,.82,normal_share)*frontal*nose+
                                 .198*lateral+.0067;
            const double resistance=.5*rho*wetted*factor*speed*speed*std::sqrt(fraction);
            const Vec drag=-dir*std::min(resistance*h,.43*speed/body.inverse_mass(arm,dir));
            // Bound the *combined* impulse by the effective mass at this
            // lever arm. Independent normal and drag caps can otherwise
            // reverse the same velocity twice and create kinetic energy.
            Vec reaction=thrust+drag;
            const double magnitude=reaction.length();
            const Vec direction=reaction.normalized();
            if(magnitude>1.e-9){
                const double limit=std::max(0.,-initial_v.dot(direction))/body.inverse_mass(arm,direction);
                reaction*=std::min(1.,limit/magnitude);
            }
            const Vec impulse=reaction+lift;
            body.apply(arm,impulse);
            const auto local=body.basis.body(impulse);
            if(live)dynamics.impulse(arm,local);
            const int support=id>=RootL && id<=WingR?id:piece.parent;
            if(support>=RootL && support<=WingR)structure.water_impulse((support-RootL)%2,arm,local);
            const double work=std::max(0.,-.5*reaction.dot(initial_v+body.point_velocity(arm)));
            // Friction heats water. Only the normal impact and the
            // intercepted frontal flow are available to deform the shell.
            const double pressure=thrust.length()/std::max(1.e-8,wetted*h);
            const double ram=.5*rho*speed*speed*std::sqrt(fraction);
            const double exposure=std::clamp((factor-.0067)/factor,0.,1.);
            const double rake=std::max(incidence,saturate(dynamic/std::max(.01,speed)));
            const double head=ram*exposure*std::lerp(solid?.58:panel?.104:.206,.93,rake);
            const double load=pressure+head;
            water.peak_pa=std::max(water.peak_pa,load);
            const double plastic=saturate(1.-capacity/std::max(load,1.));
            const double normal_work=std::max(0.,-.5*thrust.dot(initial_v+body.point_velocity(arm)));
            // The wetted face that carries stagnation pressure is also
            // loaded in a shallow entry. Through-flow over the elastic
            // face transfers very little work until the skin folds.
            const double folded=saturate(1.-3.8*capacity/std::max(load,1.));
            // Once panel supports yield, newly exposed frames intercept
            // the stream too. Bound the extra work by the face's own
            // drag work, including shallow entry of a banked wing.
            const double edge_load=saturate(std::abs(facing.dot(dir))*plastic+lateral);
            const double intercepted=std::lerp(std::min(work,normal_work),work,
                                                exposure*std::lerp(std::max(rake,edge_load),1.,folded));
            // Longitudinal flow primarily leaves as spray and wake.
            // Broadside impact couples a much larger share to the shell.
            const double transferred=intercepted*plastic*plastic*std::lerp(solid?.23:.36,.71,rake);
            const auto d=arm-piece.center;
            const double along=(panel?std::abs(arm.x)-std::abs(piece.center.x):d.z)/
                std::max(.01,panel?piece.half.x:piece.half.z);
            const int bin=std::clamp(int(1.5*(along+1.)),0,2)*2+int((panel?d.z:d.x)>0.);
            auto& patch=part.patches[bin];
            if(transferred>patch.dominant){
                patch.interval=cell.interval;patch.panel=cell.panel;patch.dominant=transferred;
            }
            patch.work+=transferred;
            patch.impulse+=local;
            const auto weight=impulse.length();
            patch.where+=arm*weight;patch.weight+=weight;
            patch.area+=wetted;
        }
    }
    if(!water.contact)return;
    water.wet_time+=h;
    const Vec change=body.point_velocity(spec.eye)-initial_cabin;
    const double nz=change.dot(body.basis.up)/(gravity*h);
    for(int i=0;i<crew_count;++i){
        if(!i && escape.launched)continue;
        auto& crew=i?additional_crew[i-1]:structure.pilot();
        crew.peak_positive=std::max(crew.peak_positive,nz);
        crew.peak_negative=std::min(crew.peak_negative,nz);
        // Harness-relative velocity relaxes as the occupant catches up.
        // Only the increase of relative kinetic energy loads the restraint.
        const double before=crew.slip.squared();
        crew.slip+=change;
        crew.trauma(.5*std::max(0.,crew.slip.squared()-before));
    }
    for(int id=0;id<part_count;++id){
        const auto& p=sum[id];
        if(p.volume<1.e-7)continue;
        const auto& section=structure.part(id);
        if(p.wet>0.){
            structure.wet_section(id,p.wet/p.volume,h);
            const double damage=1.-section.integrity();
            const double gaps=(motor(id)?.092:id==Nose?.00045+canopy*.09:.00026)+.106*damage*damage;
            // Integrate the submerged part of each aperture. A hole in
            // the upper surface cannot take in water through the keel.
            // As the compartment fills, its internal head opposes inflow.
            const double span=std::max(.01,p.head*p.volume/p.wet);
            const double inside=water.fill[id]*std::min(span,2.*section.half.length());
            const double net=std::max(0.,p.head-inside);
            double flux=gaps*std::sqrt(net)*saturate(p.wet/p.volume*3.);
            if(id<Pylon0)for(const auto& cut:structure.openings(id)){
                if(cut.radius<1.e-6)continue;
                const auto opening=structure.material_point(id,cut.center);
                const double head=level-body.basis.world(opening).dot(up);
                const double wet=saturate(.5+.5*head/cut.radius);
                const double pressure=std::min(net,std::max(0.,head+.5*cut.radius*(1.-wet)));
                flux+=std::numbers::pi*cut.radius*cut.radius*wet*std::sqrt(pressure);
            }
            water.fill[id]=saturate(water.fill[id]+.62*std::sqrt(2.*gravity)*flux*h/p.volume);
        }
        water.flooded+=p.volume*water.fill[id];
        for(const auto& patch:p.patches){
            if(patch.weight<.001)continue;
            const Vec at=patch.where/patch.weight;
            water.crush_work+=patch.work;
            water.impact+=patch.work;
            if(patch.work>1.)absorb(id,at,patch.impulse,patch.work);
            const double radius=std::clamp(std::sqrt(patch.area/std::numbers::pi),.06,.74);
            structure.crush(id,at,patch.impulse,radius,patch.work,patch.interval,patch.panel);
        }
    }
    const bool single=spec.id=="F-20";
    for(int k=0;k<(single?2:spec.engine_count);++k){
        const int i=single?0:k;
        if(structure.part(engine_part(i)).detached || water.ingestion[i]>=1.)continue;
        const auto intake=inlet_mouth(spec,structure,k);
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
