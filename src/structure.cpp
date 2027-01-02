// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <aircombat/hull.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
#include <aircombat/bearing.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr bool wing(int part){return part>=RootL && part<=WingR;}
constexpr bool gear(int part){return gear_part_id(part);}

int principal(Vec h) {
    return h.x>h.y && h.x>h.z ? 0 : h.y>h.z ? 1 : 2;
}

int corner(int axis,int end,int u,int v) {
    return (end<<axis) | (u<<((axis+1)%3)) | (v<<((axis+2)%3));
}
Vec box_offset(Vec h,int axis,double t,int u,int v) {
    std::array<double,3> a{};
    a[axis]=t;
    a[(axis+1)%3]=u ? 1 : -1;
    a[(axis+2)%3]=v ? 1 : -1;
    return {h.x*a[0],h.y*a[1],h.z*a[2]};
}
} // namespace

SectionMaterial section_material(const Airframe& a,int id){
    // Representative alloys, not manufacturer certified material cards.
    // Toughness of wide cracked sheet: 63 ksi sqrt(in) measured for 7075-T6,
    // 142 on average for 2024-T3, table 7.4.2 of the USAF Handbook for Damage
    // Tolerant Design. Titanium, steel and laminate are typical values, unverified.
    if(engine(id))return {8130.,194.e9,765.e6,.128};
    if(gear(id)||pylon(id))return {7830.,205.e9,883.e6,.112};
    if(a.id=="SR-71A" || (a.id=="F-15C" && id==Keel))return {4440.,114.e9,815.e6,.103,115.e6};
    if(a.id=="MiG-25PD" || a.id=="MiG-31B")return {7870.,198.e9,548.e6,.129,150.e6};
    if(a.id=="J-10A" || a.id=="F-117A") {
        if(wing(id) || id==FinL || id==FinR)return {1630.,89.e9,572.e6,.029,45.e6};
    }
    if(wing(id))return {2810.,71.7e9,459.e6,.093,69.e6};
    return {2780.,72.4e9,325.e6,.109,156.e6};
}

double Structure::compressive_fraction(int id) const {
    if(wing(id))return section_material(spec_,id).effective_width(spec_.plan.wing_support);
    if(id==Keel || id==Nose || id==Tail)
        return section_material(spec_,id).effective_width(spec_.plan.hull_support);
    return 1.;
}

double Structure::residual_work(int id)const{
    const auto& member=parts_.at(id);
    if(!member.active || member.detached)return 0.;
    const auto material=section_material(spec_,id);
    // Only a subset of the installed mass carries longitudinal crush.
    // Slender panels buckle before their entire gauge length yields.
    const Vec h=member.half;
    const double stock=std::min({h.x,h.y,h.z})/std::max({h.x,h.y,h.z});
    const double fraction=wing(id)?.161:engine(id)?.153:gear(id)?.214:id==Nose?.29:.352;
    const double section=fraction*(.71+.82*std::sqrt(stock))*
                         std::sqrt(std::clamp(spec_.limit_g/9.,.274,1.25));
    const double chemical=std::max(.092,1.-.831*member.fire);
    return material.specific_work()*member.mass*section*chemical*compressive_fraction(id)*
           member.mount*std::pow(saturate(1.-member.fatigue),1.43);
}

Compaction Structure::compaction(int id)const{
    const auto& part=parts_[id];
    // Plastic work per volume of the installed structure. Use initial
    // volume density for each surviving cell. Area loss is already in
    // the contact geometry. Air, fuel and removable stores supply no stock.
    const auto h=part.half;
    const double volume=8.*h.x*h.y*h.z;
    const auto m=section_material(spec_,id);
    const double fraction=std::clamp(baseline_mass_[id]/(m.density*volume),0.,1.);
    const double thermal=1.-.78*part.fire;
    const double retained=std::max(.12,1.-part.fatigue);
    // At full local compaction the contact can carry at most the
    // softened solid's yield pressure. The stroke is an equivalent
    // work strain for a coarse cell, not a measured folding curve.
    return {m.yield*fraction*thermal*retained*compressive_fraction(id),
            m.yield*thermal*retained,m.work_strain()};
}

double Structure::collapse_work()const{
    // Integrate the surviving cabin/keel frame and neighbouring bulkheads.
    // A lost wing or a destroyed nose is not a terminal condition by itself.
    return residual_work(Keel)+residual_work(Nose)+residual_work(Tail)+
           .39*(residual_work(RootL)+residual_work(RootR));
}

double PartState::distance(Vec point) const {
    const Vec p=point-center;
    return Vec{std::max(0.,std::abs(p.x)-half.x),std::max(0.,std::abs(p.y)-half.y),
               std::max(0.,std::abs(p.z)-half.z)}.length();
}

double Physiology::authority()const{
    if(dead || incapacitated)return 0.;
    const double strain=tolerance<=0.?0.:saturate(1.-reserve+std::max(redout,blackout)*.4);
    return saturate((1.-.84*injury)*(1.-.59*hypoxia)*(1.-.44*strain));
}

int Physiology::condition()const{
    if(dead)return 3;
    if(incapacitated)return 2;
    return injury>.008 || hypoxia>.08 || (tolerance>0. && (reserve<.89 || blackout>.1 || redout>.1))?1:0;
}

void Physiology::jolt(Vec change,double nz){
    peak_positive=std::max(peak_positive,nz);
    peak_negative=std::min(peak_negative,nz);
    // Harness-relative velocity relaxes as the occupant catches up.
    // Only the increase of relative kinetic energy loads the restraint.
    const double before=slip.squared();
    slip+=change;
    trauma(.5*std::max(0.,slip.squared()-before));
}
void Physiology::trauma(double work_per_kg){
    // Lumped restraint energy in the game. Spread a pulse over a
    // short compliance time so subdivision cannot bypass the restraint.
    if(dead || !(work_per_kg>0.))return;
    const double prior=shock;
    shock+=work_per_kg;
    if(!vulnerable)return;
    injury=saturate(injury+(std::max(0.,shock-39.)-std::max(0.,prior-39.))/370.);
    dead=injury>=1.;
    incapacitated|=dead || injury>=.72;
}

void Physiology::wound(double joules){
    // Loose material stops in the body, a restraint has no part in it. The
    // scale is a fit for the game, not medical data. It adds up linearly, so
    // that one piece and its fragments do the same harm.
    if(dead || !vulnerable || !(joules>0.))return;
    injury=saturate(injury+joules/1900.);
    dead=injury>=1.;
    incapacitated|=dead || injury>=.72;
}

void Physiology::exposure_step(double obstruction,double heat){
    if(dead)return;
    shock*=std::exp(-fixed_dt/.079);
    slip*=std::exp(-fixed_dt/.046);
    if(!vulnerable)obstruction=heat=0.;
    injury=saturate(injury+fixed_dt*saturate(heat)*.078);
    hypoxia=saturate(hypoxia+fixed_dt*(saturate(obstruction)/32.-(1.-saturate(obstruction))*.16));
    dead=injury>=1. || hypoxia>=1.;
    if(dead || injury>=.72 || hypoxia>=.68)incapacitated=true;
    else if(hypoxia<.28 && reserve>.32 && blackout<.71)incapacitated=false;
}

void Physiology::update(double nz) {
    peak_positive=std::max(peak_positive,nz);
    peak_negative=std::min(peak_negative,nz);
    current=nz;
    if(dead){incapacitated=true;return;}
    if(tolerance<=0.){
        redout=blackout=exposure=0.;reserve=1.;
        incapacitated=injury>=.72 || hypoxia>=.68 || (incapacitated && hypoxia>=.28);
        return;
    }
    nz=1.+(nz-1.)/tolerance;
    if(nz>4.3 || nz< -1.35)exposure+=fixed_dt;
    // A game model of accumulated exposure. Blackout develops more slowly
    // than grey-out and vision recovers progressively after unloading.
    const double high=std::max(0.,nz-4.3);
    const double low=std::max(0.,-nz-1.35);
    reserve=saturate(reserve+fixed_dt*(high+low<.3 ? .155 : -.0175*high*high-.093*low));
    const double dark=saturate((1.-reserve)*1.18+high*.057-.19);
    const double red=saturate(low*.21+(low>0 ? .24*(1.-reserve) : 0.));
    blackout+=fixed_dt*(dark-blackout)*(dark>blackout?2.7:1.42);
    redout+=fixed_dt*(red-redout)*(red>redout?3.2:1.6);
    if(reserve<.012 && blackout>.88)incapacitated=true;
    if(reserve>.32 && blackout<.71 && injury<.72 && hypoxia<.28)incapacitated=false;
}

EngineBox engine_box(const Airframe& a,int i){
    const auto& fit=a.units[i];
    const double x=std::abs(fit.point.x),h=a.box_height_m;
    const bool pod=a.wing_pod(i),buried=!pod && fit.type==PropulsionType::jet;
    if(!pod && fit.casing[2]>0.){
        const auto [front,rear,r]=fit.casing;
        return {{fit.point.x,fit.point.y,.5*(front+rear)},{r,r,.5*(rear-front)},buried};
    }
    // The reference station is the exhaust/propeller for a buried unit
    // and the nacelle station for a pod. Preserve all lateral offsets.
    const double radius=fit.type!=PropulsionType::jet?fit.diameter*.144:
        pod?std::clamp(h*(a.role==Role::liner?.315:.209),.343,x*.25+.25):
        std::clamp(h*(a.engine_count==1?.269:.218),.31,1.114);
    const double depth=pod?radius*2.09:std::min(a.length_m*.139,std::max(1.06,radius*4.578));
    const bool pusher=fit.type==PropulsionType::piston;
    const double center=fit.point.z+(pod?(pusher?-depth:fit.diameter>0.?depth:0.):-depth);
    return {{fit.point.x,fit.point.y,center},{radius,radius,depth},buried};
}

Structure::Structure(const Airframe& a):spec_(a),devices_(a),spoilers_(a),ailerons_(a),tail_trim_(tail_trim(a)) {
    ligament_.fill(1.);
    for(auto& paths:continuity_)paths.fill(1.);
    nodes_.reserve(part_count*cell_nodes);
    links_.reserve(part_count*112);
    const double l=a.length_m, b=a.span_m*.5;
    const bool mig=a.id=="MiG-29A";
    // Tail surfaces keep their share of the body, on its own extent.
    const auto aft_body=ShellProfile::round_body(a,Tail);
    const double head=ShellProfile::round_body(a,Nose).front().station,body_length=aft_body.back().station-head;
    const auto along=[&](double share){return head+(share+.587)/.963*body_length;};
    const auto reach=[&](double share){return share/.963*body_length;};
    // The boxes of the airframe still scale with one height per type and not
    // with its outline. The legs reach down to their own full extension.
    const double h=a.box_height_m,drop=a.gear_height_m;
    const double cy=mig?.718:0;
    const auto* nose_leg=gear_leg(a.id,0);
    const bool detailed=nose_leg && nose_leg->support.active();
    const bool rear_trijet=a.role==Role::liner && a.engine_count==3 &&
        a.units[0].point.z>.17*l && a.units[1].point.z>.17*l && a.units[2].point.z>.17*l;
    const bool separate_gear=rear_trijet || a.plan.wheel_fairing(a.main_y_m);
    module(Keel,-1, {0,cy*.55,-l*.047},{b*.162,h*.291,l*.218});
    module(Nose,Keel,{0,cy,-l*.427},{b*.115,h*.223,l*.16});
    module(Tail,Keel,{0,-cy*.23,l*.248},{b*.141,h*.202,l*.128});
    // The high stabilizer is bolted to the fin. Its parent has to exist
    // before the material ties for either horizontal panel are created.
    if(rear_trijet)
        module(FinL,Tail,{0.,h*.732,l*.31},{.19,h*.523,l*.07});
    for(int i=0;i<2;++i){
        const int d=i?1:-1;
        const auto& plan=a.plan;
        for(int outer=0;outer<2;++outer){
            const int first=outer?plan.division:0,last=outer?plan.count-1:plan.division;
            const double inner=plan.ribs[first].span,tip=plan.ribs[last].span;
            double lo=1.e9,hi=-1.e9,le=1.e9,te=-1.e9;
            for(int k=first;k<=last;++k){
                const auto& r=plan.ribs[k];
                lo=std::min(lo,r.height-.5*r.depth);hi=std::max(hi,r.height+.5*r.depth);
                le=std::min(le,r.leading);te=std::max(te,r.trailing);
            }
            module((outer?WingL:RootL)+i,outer?RootL+i:Keel,
                   {d*(inner+tip)*.5,(lo+hi)*.5,(le+te)*.5},
                   {(tip-inner)*.5,(hi-lo)*.5,(te-le)*.5});
        }
        const double size=std::clamp(b/4.5,.84,7.);
        if(const auto box=tail_box(a,i))
            module(StabL+i,a.canard?Keel:rear_trijet?FinL:Tail,box->center,box->half);
        if(!rear_trijet && (a.twin_fin || i==0))
            module(FinL+i,a.tailplane_fins?StabL+i:Tail,{a.twin_fin?d*(mig?1.745:b*.301):0.,h*.732,along(.261)},
                   {.108*size,h*.523,reach(.07)});
        if(!detailed){
            // The legacy single reaction does not imply a centreline
            // mounting. Resolve the actual trunnion against the wing
            // plan. A retracted wheel can lie inside the fuselage while
            // its only load path is through the departing wing.
            int carrier=separate_gear?RootL+i:Keel;
            if(const auto* leg=gear_leg(a.id,i+1)){
                const double x=std::abs(leg->pivot.x);
                if(x>parts_[Keel].half.x && x>=plan.ribs[0].span && x<=plan.ribs[plan.count-1].span){
                    const auto rib=plan.at(x);
                    if(leg->pivot.z>=rib.leading && leg->pivot.z<=rib.trailing)
                        carrier=(x>plan.ribs[plan.division].span?WingL:RootL)+i;
                }
            }
            module(GearL+i,carrier,{d*a.main_y_m,-drop*.65,a.main_x_m},{.152,drop*.341,.265});
        }
    }
    if(detailed){
        for(int i=0;i<a.leg_count;++i){
            const auto* link=gear_leg(a.id,i);
            if(!link || !link->support.active())throw std::invalid_argument("Missing gear support");
            const auto& leg=*link;
            int parent=Keel;
            if(leg.support.mount==GearMount::nose)parent=Nose;
            if(leg.support.mount==GearMount::tail)parent=Tail;
            if(leg.support.mount==GearMount::wingL || leg.support.mount==GearMount::wingR){
                const bool outer=std::abs(leg.pivot.x)>a.plan.ribs[a.plan.division].span;
                parent=(outer?WingL:RootL)+int(leg.support.mount==GearMount::wingR);
            }
            const double width=.5*leg.width+std::abs(tyre_offset(leg,0));
            const double length=(leg.axles-1)*leg.axle_spacing;
            const Vec low{std::min(leg.pivot.x,leg.axle.x-width),leg.axle.y-leg.radius,
                          std::min(leg.pivot.z,leg.axle.z-leg.radius)};
            const Vec high{std::max(leg.pivot.x,leg.axle.x+width),std::max(leg.pivot.y,leg.axle.y+leg.radius),
                           std::max(leg.pivot.z,leg.axle.z+length+leg.radius)};
            module(gear_part(i),parent,(low+high)*.5,(high-low)*.5);
        }
    }else{
        const double offset=nose_leg?nose_leg->axle.x:0.;
        // The legacy keel truss is a shared reaction frame. The
        // nose station is additionally required in the release pass.
        // The short Freedom Fighter bay is wholly on the removable
        // forward barrel; the legacy central reaction ends aft of it.
        module(NoseGear,separate_gear || a.id=="F-5A"?Nose:Keel,{offset,-drop*.52,a.nose_x_m},{.125,drop*.469,.22});
    }
    for (int i=0;i<a.engine_count;++i) {
        const auto& fit=a.units[i];
        const auto box=engine_box(a,i);
        const double x=std::abs(fit.point.x);
        const bool pod=a.wing_pod(i);
        // The F-20 rear nozzle is attached to the aft engine cradle.
        // If this station is torn away the nozzle cannot hang off the nose.
        // The short aft cases on these airframes are supported by the
        // tail barrel. Long intake modules still extend into the keel.
        const bool aft_case=a.id=="F-20" || a.id=="J-8I";
        const int support=rear_trijet?Tail:pod?(x>a.plan.ribs[a.plan.division].span?WingL:RootL)+(fit.point.x>0.):
            (aft_case?Tail:Keel);
        module(engine_part(i),support,box.center,box.half,!pod && fit.casing[2]>0.?fit.core.dry_kg:0.);
        parts_[engine_part(i)].internal_engine=box.buried;
    }
    double allocated=0;
    for(int i=1;i<part_count;++i)if(parts_[i].active)allocated+=parts_[i].mass;
    auto& keel=parts_[Keel];
    keel.mass=std::max(.19*a.dry_mass,a.dry_mass-allocated);
    for(int i=0;i<cell_nodes;++i) {
        auto& n=nodes_[i];
        n.mass=keel.mass/cell_nodes;
        if(n.inv_mass!=0)n.inv_mass=1./n.mass;
    }
    for(int i=0;i<part_count;++i)baseline_mass_[i]=parts_[i].mass;
    lay_out_hull();
    limit_surfaces();
    const auto metal=[&](int id){return section_material(spec_,id);};
    form_=std::make_shared<const HullDesign>(hull_design());
    shell_=std::make_shared<const HullShell>(size_hull(*form_,{metal(Nose),metal(Keel),metal(Tail)}));
    for(int i=0;i<hull_cuts;++i){
        const auto& cut=shell_->cut[i];
        left_[i]={{cut.sag,cut.hog,cut.side,cut.area},{1.,1.,1.},{}};
    }
    stock_hull();
    size_joints();
    outfit();
}

double Structure::section_health(int id) const{
    const auto& p=parts_.at(id);
    return terminal_ || p.detached ? 0.:p.integrity()*std::max(0.,1.-missing(id)-p.plastic_loss);
}

double Structure::surface_share(int id) const{
    return saturate(section_health(id)/(sound_*sound_));
}

double Structure::lattice_motion()const{
    double joules=0.;
    for(const auto& n:nodes_)if(n.inv_mass && n.connected && !parts_[n.part].detached)
        joules+=.5*n.mass*n.velocity.squared();
    return joules;
}

double Structure::plastic_work(int id)const{
    double joules=0.;
    for(const auto& c:links_)if(c.part==id)joules+=c.plastic*c.gauge*c.strength;
    return joules;
}

double Structure::integrity()const{
    if(terminal_)return 0.;
    double installed=0.,retained=0.;
    for(int i=0;i<part_count;++i){
        const double weight=baseline_mass_[i];
        installed+=weight;
        retained+=weight*section_health(i);
    }
    return installed>0.?saturate(retained/installed):0.;
}

double Structure::detached_mass()const{
    double mass=0.;
    for(int i=0;i<part_count;++i)if(parts_[i].detached)mass+=parts_[i].mass;
    return mass;
}

void Structure::age(double condition,double consumed,unsigned seed){
    if(condition>=1. && consumed<=0.)return;
    // Initial defects affect the installed cross-section. Prior service
    // accumulates load cycles on joints, not a scripted time-to-break.
    const double usage=std::max(0.,consumed);
    // Prior hours represent an inspected airframe with a finite residual
    // strength margin. The clock does not impose impact strain, holes or
    // disconnected nodes. Only loads in flight accumulate fracture damage.
    const double exposure=-std::expm1(-usage*usage*.61);
    sound_=std::sqrt(std::clamp(condition,.01,1.));
    for(auto& link:links_){
        seed=1664525u*seed+1013904223u;
        const double scatter=.74+.52*(double(seed>>8)/16777216.);
        const double cycles=exposure*(link.joint?.48:.32);
        const double strength_left=std::clamp(condition,.01,1.);
        link.fatigue=std::min(.993,1.-std::sqrt(strength_left));
        link.strength*=std::sqrt(strength_left)*(1.-cycles*scatter);
    }
    awake_s_=std::max(awake_s_,.035);
    recover_shape();
    refresh();
}

bool Structure::release_equipment(int id,double kg){
    const auto& carrier=parts_.at(id);
    if(!carrier.active||carrier.detached||kg<=0.||carrier.mass<kg+1.)return false;
    remass(id,carrier.mass-kg);
    baseline_mass_[id]=std::max(1.,baseline_mass_[id]-kg);
    return true;
}

void Structure::retire(){
    terminal_=true;
    for(auto& link:links_)fracture(link);
    for(auto& item:parts_)if(item.active){
        item.detached=true;item.mass=0;item.payload=0;item.mount=0.;
        item.applied_load={};item.load_factor=item.stress=item.tie_stress=item.fire=0.;
    }
    for(auto& wing:lifting_){
        // A later replay seek may first encounter a detached object
        // after the parent retired. Preserve the last material map.
        wing.area_loss.fill(1.);
        wing.fraction=wing.control=0.;
    }
    debris_.clear();skin_loss_.clear();
    pilot_.dead=pilot_.incapacitated=true;
    refresh();
}

void Structure::remass(int id,double kg){
    auto& part=parts_[id];
    part.mass=kg;
    for(int i=0;i<cell_nodes;++i){
        auto& n=nodes_[begin_[id]+i];
        n.mass=kg/cell_nodes;
        if(n.inv_mass>0.)n.inv_mass=1./std::max(1.e-6,n.mass);
    }
}

Vec Structure::station_point(int index)const{
    const auto datum=spec_.stations.at(index);
    if(spec_.body_station(index))return datum;
    return datum+lifting_[index%2].offset(spec_.plan,datum);
}

double Structure::rack_setback(int index)const{
    // A round slung ahead of the wing is still held by the fittings of its
    // pylon. Their centre is taken at a quarter of the chord.
    if(spec_.body_station(index))return 0.;
    const auto datum=spec_.stations.at(index);
    const auto rib=spec_.plan.at(std::abs(datum.x));
    return datum.z<rib.leading?rib.leading+.25*rib.chord()-datum.z:0.;
}

double Structure::station_strength(int index) const {
    // Same fitted limits for flight, runway and wreck contacts. Installed
    // mass changes the demand, never the strength of the support.
    const auto& station=parts_.at(Pylon0+index);
    if(station.lug_area_m2>0.)return section_material(spec_,Pylon0+index).yield*station.lug_area_m2;
    return (index<2?272.:124.)*1.5*gravity*spec_.limit_g;
}

double Structure::bearing_capacity(int index)const{
    const auto& p=parts_[Pylon0+index];
    return station_strength(index)*p.integrity()*(1.-.78*p.fire);
}

// Share of one more force that still fits within the capacity of a support,
// together with what it carries already. arm turns a moment into a force.
namespace {
double fitting(const Structure::Bearing& carried,Vec demand,Vec moment,double arm,double capacity){
    const auto equivalent=[&](double scale){
        return (carried.force+demand*scale).length()+(carried.moment+moment*scale).length()/arm;
    };
    if(equivalent(1.)<=capacity)return 1.;
    double high=1.,low=0.;
    for(int n=0;n<24;++n){
        const double mid=.5*(low+high);
        if(equivalent(mid)>capacity)high=mid;else low=mid;
    }
    return low;
}
}

double Structure::contact_limit(int id,Vec point,Vec demand,Bearing& carried,double inverse,double h,bool settled){
    auto& p=parts_.at(id);
    if(!pylon(id) || !p.active || p.detached)return 0.;
    const auto i=id-Pylon0;
    auto anchor=spec_.stations[i];
    const auto rib=spec_.plan.at(std::abs(anchor.x));
    anchor.y=p.lug_area_m2>0.?p.center.y+p.half.y:rib.point(i%2,.5,-1.).y;
    anchor+=station_point(i)-spec_.stations[i];
    const auto moment=(point-anchor).cross(demand);
    constexpr double arm=.864;
    const double capacity=bearing_capacity(i);
    const double ratio=((carried.force+demand).length()+(carried.moment+moment).length()/arm)/std::max(.01,capacity);
    // Only the reaction up to ultimate bearing load can pass through the
    // joint. All contact vertices share this one capacity.
    const double scale=fitting(carried,demand,moment,arm,capacity);
    carried.force+=demand*scale;
    carried.moment+=moment*scale;
    p.load_factor=std::max(p.load_factor,ratio);
    p.applied_load=carried.force;
    if(scale<1.){
        // The aircraft keeps the speed that this reaction could not stop,
        // and the lugs stretch by it. The corners of one rack move together.
        const double slip=(1.-scale)*demand.length()*h*inverse;
        const double more=std::max(0.,slip-carried.slip);
        rack_open_[i]+=settled?.5*more*more/std::max(1.e-9,inverse*capacity):more*h;
        carried.slip=std::max(carried.slip,slip);
        if(capacity<=0. || rack_open_[i]>=section_material(spec_,id).ductility*2.*p.half.y)part_ways(id);
    }
    return scale;
}

// The ties of a mount share its load unevenly. Their strengths do not add
// up: the whole holds the design load it was sized for.
double Structure::mount_strength(int id)const{
    const auto& p=parts_.at(id);
    return mount_hold_[id]*std::max(.05,p.mount*(1.-.79*p.fire));
}

// What gives way is the metal between the carrier and the case. A ring around
// the case and the struts which brace it span about its diameter, a fit. A pod
// on the wing hangs from the box between the spars, one on the tail from the
// skin beside it. The ties of the lattice only join its nodes.
double Structure::mount_length(int id)const{
    const auto& p=parts_.at(id);
    const double ring=2.*p.half.y;
    if(p.internal_engine || p.parent<0)return ring;
    if(p.parent>=RootL && p.parent<=WingR){
        const auto& plan=spec_.plan;
        const int side=(p.parent-RootL)%2;
        const auto rib=plan.at(std::abs(p.center.x));
        const Vec front=rib.point(side,.15),rear=rib.point(side,plan.hinge);
        const double t=saturate((p.center-front).dot(rear-front)/std::max(1.e-9,(rear-front).squared()));
        return std::max(ring,(p.center-front-(rear-front)*t).length());
    }
    const auto& carrier=parts_[p.parent];
    const auto d=p.center-carrier.center;
    return std::max(ring,p.half.y+std::hypot(std::max(0.,std::abs(d.x)-carrier.half.x),
                                             std::max(0.,std::abs(d.y)-carrier.half.y)));
}

void Structure::part_ways(int id){
    for(auto& c:links_)if(c.part==id && c.joint)fracture(c);
    connectivity();
}

// The ground acts on the engine, and the engine on the aircraft through its
// mounts. They yield at what they can bear, and the case then moves against
// the aircraft with the force left over and its own mass. A case that has
// come off inside the hull lies against the frames around it.
double Structure::mount_limit(int id,Vec point,Vec demand,Bearing& carried,double closing,double h){
    auto& p=parts_.at(id);
    if(!engine(id) || !p.active || p.detached)return 0.;
    double capacity=mount_strength(id);
    Vec anchor{};
    int count=0;
    for(const auto& c:links_)if(c.part==id && c.joint && !c.broken){
        anchor+=(nodes_[c.a].base+nodes_[c.b].base)*.5;++count;
    }
    if(count)anchor=anchor/count;
    else if(!p.contained)return 0.;
    else{
        const int hull=p.center.z<parts_[Tail].center.z-parts_[Tail].half.z?Keel:Tail;
        anchor=p.center;
        capacity=compaction(hull,p.center,{0.,1.,0.}).plateau_pa*4.*p.half.x*p.half.z;
    }
    const auto moment=(point-anchor).cross(demand);
    const double scale=fitting(carried,demand,moment,p.half.z,capacity);
    carried.force+=demand*scale;
    carried.moment+=moment*scale;
    if(count){
        auto& slide=mount_slide_[id];
        if(carried.slip==0.)carried.start=slide.rate;
        const auto speed=[&]{return std::clamp(carried.start+(carried.slip-capacity)*h/p.mass,0.,closing);};
        const double before=carried.slip==0.?0.:speed();
        carried.slip+=demand.length();
        slide.rate=speed();
        slide.open+=demand.normalized()*((slide.rate-before)*h);
        if(slide.open.length()>=section_material(spec_,id).ductility*mount_length(id))part_ways(id);
    }
    return scale;
}

void Structure::station(int index,double kg,Vec envelope,double drag_m2,double tank_seat,double center_z){
    if(index<0||index>=max_stations||!std::isfinite(kg)||kg<0.||kg>3000.)
        throw std::invalid_argument("Invalid hardpoint load");
    const auto id=Pylon0+index;
    auto& p=parts_[id];
    if(p.detached)return;
    if(!p.active){
        if(kg<=0.)return;
        for(int leg=AuxGear0;leg<part_count;++leg)
            if(parts_[leg].active && material_row(id)==material_row(leg))
                throw std::invalid_argument("Hardpoint overlaps an auxiliary landing gear field");
        const bool tip=(index==2 || index==3) && (spec_.id=="F-20" || spec_.id=="F-5A" || spec_.id=="F-5E");
        const bool cradle=tank_seat>0.;
        const double hardware=cradle?18.+56.*envelope.x:tip?13.7:index<2?32.8:21.6;
        const double height=cradle?.5*(tank_seat+envelope.y):tip?0.:.157;
        const Vec position=spec_.stations[index]+Vec{tip?(index%2?-.086:.086):0.,height,.011};
        // A wet carrier has its own pair of fitted steel fittings. Section
        // and bearing strength stay fixed when the tank is drained or shed.
        if(cradle)p.lug_area_m2=.00041*envelope.x;
        const int base=std::abs(position.x)<spec_.plan.ribs[spec_.plan.division].span?RootL:WingL;
        const int support=spec_.body_station(index)?Keel:base+(index%2);
        module(id,support,position,{tip?.083:.072,cradle?std::max(.025,height-envelope.y):tip?.055:.167,.79});
        // The station frame is part of empty equipped mass. Its store is
        // an additional JSBSim point mass, never counted in the dry tensor.
        remass(Keel,parts_[Keel].mass-hardware);
        remass(id,hardware);
        // The dry reference used for the damage gauge must undergo the
        // same transfer. Lost rails count, a released payload does not.
        baseline_mass_[Keel]-=hardware;
        baseline_mass_[id]=hardware;
    }
    if(kg<=0.){p.payload_half={};p.payload_drag_m2=0.;p.payload_center_z=0.;}
    else if(envelope.squared()>0.){p.payload_half=envelope;p.payload_drag_m2=drag_m2;p.payload_center_z=center_z;}
    if(kg!=p.payload){
        const double hardware=p.mass-p.payload;
        p.payload=kg;
        remass(id,hardware+kg);
    }
}

void Structure::module(int id,int parent,Vec center,Vec half,double installed_kg) {
    if(!wing(id)){
        const auto profile=ShellProfile::lookup(spec_,id);
        if(profile)profile.bounds(center,half);
    }
    begin_[id]=static_cast<int>(nodes_.size());
    PartState& state=parts_[id];
    state.active=true; state.center=center; state.half=half; state.parent=parent;
    // The material mesh is lumped into frames with actual mass in kg.
    const double fraction=id==Keel?.38:id==Nose?.075:id==Tail?.049:
        (id==RootL||id==RootR)?.053:wing(id)?.023:gear(id)?(id==NoseGear?.011:.018):
        engine(id)?spec_.engine_mass()/spec_.dry_mass:(id==FinL||id==FinR)?.013:.014;
    const auto* leg=gear(id)?gear_leg(spec_.id,gear_index(id)):nullptr;
    const bool detailed=leg && leg->support.active();
    // A weighed installation displaces the same mass from the keel.
    // Use it before building the nodes and calibrating joint stiffness.
    state.mass=installed_kg>0.?installed_kg:spec_.dry_mass*(detailed?leg->support.mass_share:fraction);
    const int axis=wing(id)?0:principal(half);
    for(int ring=0;ring<rings;++ring){
        for(int n=0;n<4;++n) {
            Vec p=center+box_offset(half,axis,2.*ring/(rings-1.)-1.,n&1,n&2);
            if(wing(id)){
                const double x=std::abs(center.x)+half.x*(2.*ring/(rings-1.)-1.);
                const auto section=spec_.plan.at(x);
                p=section.point(center.x>0.,n&2 ? 1.:0.,n&1 ? 1.:-1.);
            }
            const double mass=state.mass/cell_nodes;
            const double inverse=id==Keel && (ring==rings/2-1 || ring==rings/2) ? 0. : 1./mass;
            const int index=static_cast<int>(nodes_.size());
            nodes_.push_back({p,p,p,{},{},id,mass,inverse});
            for(int k=0;k<n;++k)join(index,index-n+k,id,false);
            if(ring) for(int k=0;k<4;++k)join(index,index-n-4+k,id,false);
            if(ring>1){
                // Longitudinal longerons and alternating diagonal tension
                // members transfer shear beyond a single frame interval.
                join(index,begin_[id]+n,id,false);
                join(index,begin_[id]+(n^3),id,false);
                join(index,index-n-8+(n^1),id,false);
                join(index,index-n-8+(n^2),id,false);
            }
        }
    }
    solid_elements(id);
    const unsigned last=static_cast<unsigned>(links_.size());
    ranges_.push_back({ranges_.empty()?0u:ranges_.back().end,last,last,id});
    if(parent<0)return;
    // At each inboard attachment, connect three non-collinear neighbours.
    // Their independent plastic elongation permits twisting before release.
    std::array<std::pair<double,int>,cell_nodes> candidates{};
    const Vec seat{0.,0.,pylon(id)?rack_setback(id-Pylon0):0.};
    for(int k=0;k<cell_nodes;++k){
        const int index=begin_[id]+k;
        const Vec attachment=leg && (detailed || wing(parent))?leg->pivot:parts_[parent].center;
        candidates[k]={(nodes_[index].base+seat-attachment).squared(),index};
    }
    std::sort(candidates.begin(),candidates.end());
    for(int k=0;k<5;++k){
        const int node=candidates[k].second;
        std::array<std::pair<double,int>,cell_nodes> near{};
        for(int j=0;j<cell_nodes;++j) {
            const int other=begin_[parent]+j;
            near[j]={(nodes_[node].base+seat-nodes_[other].base).squared(),other};
        }
        std::sort(near.begin(),near.end());
        // Mix a local skin tie with two spanwise separated anchors. A row
        // of parallel links alone leaves a free rotation about the seam.
        for(int j:{0,4,10,16})join(node,near[j].second,id,true);
    }
    ranges_.back().end=static_cast<unsigned>(links_.size());
}
void Structure::join(int a,int b,int part,bool joint) {
    const double len=(nodes_[a].base-nodes_[b].base).length();
    if(len<.0001)return;
    const double material=pylon(part)?(part<Pylon2?.176:.091):wing(part)?1.24:gear(part)?.842:engine(part)?1.7:2.32;
    // Section area follows design gross load. A square-root scale made
    // transport spars collapse at steady cruise as the catalogue grew.
    const double design=spec_.dry_mass+.75*spec_.fuel_capacity_kg;
    const double size=std::clamp(design/7490.,.49,72.);
    const double limit=std::clamp(spec_.limit_g/9.,.38,1.22);
    const auto alloy=section_material(spec_,part);
    const double gauge=(engine(part)||gear(part)||pylon(part))?.378:.994;
    const double stiffness=4.2e7*size*material*(joint?1.086:1.)*gauge*(alloy.young/72.e9);
    const double compliance=std::max(.22,len)/stiffness;
    // Slight deterministic variation models differing tie angles and section areas.
    const double strength=material*size*48300.*(pylon(part)?6.95:wing(part)?1.43*limit:gear(part)?1.:.94)*(.84+.023*((a*7+b*11)%15))*(joint?.66:1.);
    const double reference=engine(part)?765.e6:gear(part)||pylon(part)?883.e6:wing(part)?459.e6:325.e6;
    links_.push_back({a,b,part,len,len,compliance,strength*std::sqrt(alloy.yield/reference),0,0,0,joint,false});
    auto& c=links_.back();
    c.tangent=(nodes_[a].base-nodes_[b].base)/len;
    c.gauge=std::min(len,rivet_pitch(spec_.body_radius()));
    c.ductility=alloy.ductility;
    // Web shear and bending stiffness in addition to the axial flange.
    c.transverse=c.compliance*(joint?15.:22.);
    if(joint)++joints_[part];
}
void Structure::fracture(Link& bond) {
    if(bond.broken)return;
    // Keep this last set of load paths until the connectivity pass
    // transfers their recoverable strain energy to the separation.
    bond.releasing=bond.joint;
    bond.broken=true;
    bond.accumulated=0.;
    topology_dirty_=true;
}

void Structure::connectivity() {
    if(!topology_dirty_)return;
    topology_dirty_=false;
    std::vector<unsigned char> reached(nodes_.size());
    for(std::size_t i=0;i<nodes_.size();++i){
        const auto& n=nodes_[i];
        reached[i]=n.inv_mass==0. && volumes_[n.part].strain[MaterialGrid::at(parts_[n.part],n.base)]<1.f;
    }
    bool changed=true;
    while(changed){
        changed=false;
        for(const auto& c:links_){
            if(c.broken || reached[c.a]==reached[c.b])continue;
            // Support travels from the carrier to its attachment. A
            // surviving wheel or engine bracket is not a substitute spar
            // between two disconnected parts of the parent structure.
            if(c.joint && !reached[c.b])continue;
            reached[c.a]=reached[c.b]=true;
            changed=true;
        }
    }
    for(std::size_t i=0;i<nodes_.size();++i){
        auto& n=nodes_[i];
        n.connected=reached[i]!=0;
    }
    // Only the actual graph can release a carrier. A severed branch does
    // not imply that every bearing on a neighbouring carrier has failed.
    std::array<bool,part_count> releasing{};
    for(int id=1;id<part_count;++id){
        if(!parts_[id].active || parts_[id].detached)continue;
        const auto first=reached.begin()+begin_[id];
        releasing[id]=std::none_of(first,first+cell_nodes,[](auto v){return v!=0;});
    }
    if(parts_[NoseGear].parent==Keel && (parts_[Nose].detached || releasing[Nose])){
        const auto* leg=gear_leg(spec_.id,0);
        const auto at=leg?leg->pivot:parts_[NoseGear].center;
        const auto& nose=parts_[Nose];
        if(at.z<=nose.center.z+nose.half.z && !parts_[NoseGear].detached){
            for(auto& link:links_)if(link.part==NoseGear && link.joint)fracture(link);
            releasing[NoseGear]=true;
        }
    }
    // A T-tail's stabilizers have lower public IDs than their supporting
    // fin. Release the parent first so both children can retain their
    // undamaged ties by serial. Keep sibling event order deterministic.
    const auto release=[&](auto& visit,int id)->void{
        if(id<=Keel || !releasing[id])return;
        releasing[id]=false;
        visit(visit,parts_[id].parent);
        detach(id);
    };
    for(int id=1;id<part_count;++id)release(release,id);
    for(auto& c:links_)if(c.releasing){c.releasing=false;c.backing=-1;}
    for(auto& n:nodes_)if(!n.connected){n.velocity={};n.force={};}
}

void Structure::detach(int part) {
    PartState& section=parts_[part];
    if (!section.active || section.detached || part==Keel)return;
    if(section.internal_engine && section.mass>0. && !parts_[Tail].detached && !parts_[Keel].detached &&
       volumes_[Keel].lost<MaterialGrid::size){
        // A failed mount stops transmitting thrust, but the surrounding
        // fuselage still constrains the engine. Check for a passage at
        // the scale of the casing, not a puncture or a single failed lug.
        bool enclosed=false;
        for(int hull:{Keel,Tail}){
            const auto& shell=parts_[hull];
            if(!shell.active || shell.detached)continue;
            // Test the remaining case at each material station. A
            // complete ring in the *original* envelope cannot trap a
            // disconnected fragment after that part of the case is gone.
            const int stations=MaterialGrid::axis(section.half)==2?MaterialGrid::length:MaterialGrid::across;
            for(int station=0;station<stations && !enclosed;++station){
                const double z=((2.*station+1.)/stations-1.)*section.half.z;
                const auto at=section.center+Vec{0.,0.,z};
                if(std::abs(at.z-shell.center.z)>shell.half.z ||
                   std::abs(at.x-shell.center.x)>shell.half.x+section.half.x*.5)continue;
                unsigned mask=0;
                for(int i=0;i<8;++i){
                    const auto angle=i*std::numbers::pi/4.;
                    const auto q=at+Vec{section.half.x*std::cos(angle),section.half.y*std::sin(angle),0.};
                    if(volumes_[part].strain[MaterialGrid::at(section,q)]>=1.f ||
                       shell.distance(q)>1.e-6 ||
                       volumes_[hull].strain[MaterialGrid::at(shell,q)]>=1.f)continue;
                    bool open=false;
                    for(const auto& cut:openings_[hull])if((q-cut.center).length()<cut.radius){open=true;break;}
                    if(!open)mask|=1u<<i;
                }
                // No open half of this cross section for the case to exit.
                if(mask){
                    enclosed=true;
                    const unsigned wrap=mask|(mask<<8);
                    for(int j=0;j<8;++j)if(((wrap>>j)&15u)==0)enclosed=false;
                }
            }
        }
        if(enclosed){
            section.contained=true;
            section.mount=0.;
            return;
        }
    }
    section.contained=false;
    section.detached=true;
    section.mount=0;
    const double denom=std::max(.001,section.mass);
    Vec center,velocity,spin;
    for(int i=0;i<cell_nodes;++i) {
        const auto& n=nodes_[begin_[part]+i];
        velocity+=n.velocity*n.mass;
        center+=n.pos*n.mass;
    }
    velocity=velocity/denom;
    center=center/denom;
    Vec j{};
    for(int i=0;i<cell_nodes;++i){
        const auto& n=nodes_[begin_[part]+i];
        const auto r=n.pos-center;
        spin+=r.cross(n.velocity-velocity)*n.mass;
        j+=Vec{r.y*r.y+r.z*r.z,r.x*r.x+r.z*r.z,r.x*r.x+r.y*r.y}*n.mass;
    }
    spin={spin.x/std::max(.01,j.x),spin.y/std::max(.01,j.y),spin.z/std::max(.01,j.z)};
    // Estimate the joint's lowest mode just before release. Project
    // the axial and transverse stiffnesses into the local load direction.
    const auto dir=section.applied_load.normalized();
    double stiffness=0.,limit=0.;
    for(const auto& c:links_)if(c.part==part && c.joint && (!c.broken || c.releasing)){
        // Use the same softened compliance and strength as the constraint
        // solver. Post-failure integrity is zero, even on a loaded joint.
        const double cos=std::clamp(dir.dot(c.tangent),-1.,1.);
        stiffness+=(cos*cos/c.compliance+(1.-cos*cos)/c.transverse)/c.softening();
        limit+=c.capacity(section.fire);
    }
    const double parent_mass=parts_[section.parent].mass;
    const double reduced=section.mass*parent_mass/std::max(.001,section.mass+parent_mass);
    const auto pulse=JointPulse::measure(stiffness,reduced,std::min(limit,section.applied_load.length()),
                                      .025+.055*section.fatigue+.095*section.fire);
    debris_.push_back({part,center,velocity,spin,section.mass,pulse});
    // The detached body's own force integration supersedes these cached
    // reactions. Retain the measured impulse above, not a second load.
    section.applied_load=section.air_force=section.air_moment={};
    section.reference_area=0.;
    if(wing(part)){
        auto& w=lifting_[(part-RootL)%2];
        const int first=part<WingL?0:section_count/2;
        for(int k=first;k<first+section_count/2;++k){
            auto& strip=w.strip[k];
            w.normal-=strip.normal;w.drag-=strip.drag;w.moment-=strip.moment;
            strip.normal=strip.drag=strip.moment=strip.fraction=0.;
        }
    }
    // An orphaned assembly differs from a failed bearing. A stabilizer
    // whose tail detached can still be bolted to that tail. Preserve the
    // original ties, never the ones broken by an impact or an empty cell.
    auto& out=debris_.back();
    // A child can follow a piece of its parent even when the rest
    // stays on the aircraft. The debris solver accepts one carrier.
    // In a tie across two islands retain the stronger surviving group.
    std::vector<std::pair<int,double>> supports;
    double best=0.;
    for(const auto& link:links_){
        if(link.part!=part || !link.joint)continue;
        if(link.backing<0 && (link.broken || !parts_[section.parent].detached))continue;
        const int island=link.backing<0?-1:skin_loss_[link.backing].island;
        auto it=std::find_if(supports.begin(),supports.end(),
            [&](const auto& group){return group.first==island;});
        if(it==supports.end()){
            supports.emplace_back(island,0.);
            it=supports.end()-1;
        }
        it->second+=link.capacity(section.fire);
        if(it->second>best){best=it->second;out.island=island;}
    }
    if(supports.empty())return;
    const auto material=section_material(spec_,part);
    for(const auto& link:links_){
        if(link.part!=part || !link.joint)continue;
        if(link.backing<0){
            if(link.broken || out.island>=0)continue;
        }else if(skin_loss_[link.backing].island!=out.island)continue;
        const auto point=nodes_[link.a].base;
        auto it=std::find_if(out.retained.begin(),out.retained.end(),[&](const Fastener& f){
            return (f.anchor-point).squared()<1.e-10;
        });
        if(it==out.retained.end()){
            out.retained.push_back({point});
            it=out.retained.end()-1;
            if(link.backing>=0)it->tile=skin_loss_[link.backing].tile;
        }
        const double k=1./(link.softening()*link.compliance);
        const double stroke=material.ductility*link.gauge;
        it->stroke=(it->stroke*it->stiffness+k*stroke)/(it->stiffness+k);
        it->stiffness+=k;
        it->limit+=link.capacity(section.fire);
    }
    if(!out.retained.empty())out.release={};
}

void Structure::strike(int part,Vec point,Vec impulse,double radius) {
    if(part<0 || part>=part_count || !point.finite() || !impulse.finite() ||
       !std::isfinite(radius) || radius<=0.)throw std::invalid_argument("Invalid impact");
    if (!parts_[part].active || parts_[part].detached)return;
    damage_equipment(part,point,radius,.5*impulse.squared()/std::max(1.,parts_[part].mass));
    transmit(part,point,impulse,radius);
}

void Structure::transmit(int part,Vec point,Vec impulse,double radius,double budget) {
    if(!parts_[part].active || parts_[part].detached)return;
    std::array<double,cell_nodes> weights{};
    double sum=0.;
    for(int i=0;i<cell_nodes;++i){
        const auto& n=nodes_[begin_[part]+i];
        if(n.inv_mass==0 || !n.connected)continue;
        const double t=1.+(n.pos-point).squared()/(radius*radius);
        sum+=weights[i]=1./(t*t);
    }
    if(sum==0.)return;
    if(budget>=0.){
        // The rigid impulse has already been applied. Bound *differential*
        // motion using the actual masses in the contact stencil, not the
        // mass of the entire plane. Solve dK = b t + a t^2 <= budget.
        double a=0.,b=0.;
        for(int i=0;i<cell_nodes;++i){
            const auto& n=nodes_[begin_[part]+i];
            const auto j=impulse*(weights[i]/sum);
            a+=.5*j.squared()*n.inv_mass;
            b+=j.dot(n.velocity);
        }
        if(a>1.e-12 && a+b>budget)
            impulse*=saturate((std::sqrt(b*b+4.*a*budget)-b)/(2.*a));
    }
    for(int i=0;i<cell_nodes;++i) {
        auto& n=nodes_[begin_[part]+i];
        n.velocity+=impulse*(n.inv_mass*weights[i]/sum);
    }
    awake_s_=std::max(awake_s_,.70);
}

void Structure::hit(int part,Impact impact) {
    if(part<0 || part>=part_count || !impact.point.finite() || !impact.direction.finite() ||
       !std::isfinite(impact.severity)) throw std::invalid_argument("Invalid structural impulse");
    auto& p=parts_[part];
    if(!p.active || p.detached || impact.severity<=0)return;
    // Normalized exercise impulses map to momentum. Separation is determined
    // by actual surviving load paths in the truss, never by the input value.
    const double intensity=std::clamp(impact.severity,0.,2.);
    const double speed=32.*intensity*intensity;
    const auto direction=impact.direction.normalized();
    // Work and impulse come from the same incoming velocity. A sharply
    // localized contact breaks the skin as well as exciting the truss.
    const double work=.5*p.mass*speed*speed;
    const double span=std::min({p.half.x,p.half.y,p.half.z});
    const auto d=impact.point-p.center;
    const Vec position=p.center+Vec{std::clamp(d.x,-p.half.x,p.half.x),
                                    std::clamp(d.y,-p.half.y,p.half.y),
                                    std::clamp(d.z,-p.half.z,p.half.z)};
    const auto near=(position-impact.point).length();
    if(impact.footprint>0.){
        transmit(part,position,direction*(speed*p.mass),impact.footprint,work);
    }else if(work>p.mass*370. && near<std::max(.52,span)){
        const double radius=std::clamp(.19+.27*span,.16,.58);
        crush(part,position,direction*(speed*p.mass),radius,work);
    }else strike(part,impact.point,direction*(speed*p.mass),std::max(.35,p.half.length()*.635));
    if(impact.fire){
        p.fire=std::max(p.fire,saturate(intensity*.88));
        // A requested fault supplies a hot source. It does not create fuel.
        p.heat=std::max(p.heat,saturate(.68+intensity*.3));
    }
}

int Structure::closest(Vec point) const {
    int result=Keel;
    double min=1.e20;
    for (int j=0;j<part_count;++j) {
        const auto& p=parts_[j];
        if(!p.active || p.detached || gear(j))continue;
        const double distance=p.distance(point)+.022*(p.center-point).length();
        if(distance<min){result=j; min=distance;}
    }
    return result;
}

void Structure::breach_fuel(int part,Vec point,double mist,double heat,bool keep_site) {
    if(part<0 || part>=part_count)return;
    auto& p=parts_[part];
    if(!p.active || p.detached)return;
    p.mist_kg+=std::max(0.,mist);
    p.mist=saturate(p.mist_kg);
    p.heat=std::max(p.heat,saturate(heat));
    if(!keep_site || !p.breached){
        p.breached=true;
        p.breach=point;
    }
}

void Structure::nearby(Vec point,double severity) {
    // Effects are evaluated on the game's coarse visible cells. The central
    // fuselage blocks exposure of the far side. No full-aircraft HP pool.
    for(int i=0;i<part_count;++i) {
        auto& p=parts_[i];
        if(!p.active || p.detached || gear(i))continue;
        const Vec offset=p.center-point;
        const double extent=std::max(1.,spec_.span_m*.266);
        const double proximity=saturate(1.-p.distance(point)/extent);
        if(proximity<=0)continue;
        double exposure=1.;
        if(i!=Keel) for(int k=1;k<8;++k) {
            if(parts_[Keel].distance(point+offset*(k/8.))==0){exposure=.245;break;}
        }
        const double amount=severity*proximity*proximity*exposure;
        if(amount>.025)hit(i,{point,offset,amount,engine(i)&&amount>.42});
    }
}
void Structure::distribute_air(const FlightState& f,const ElasticState& flex,const AirLoads* flow){
    const double alpha=f.alpha_deg*radians,beta=f.beta_deg*radians;
    const Vec air=Vec{std::sin(beta),-std::sin(alpha)*std::cos(beta),-std::cos(alpha)*std::cos(beta)}*f.tas_mps;
    const Vec rate{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    for(int id=0;id<part_count;++id){
        auto& p=parts_[id];
        p.air_force=p.air_moment=p.incident={};
        p.reference_area=p.bending_ratio=0.;
        if(!p.active || p.detached)continue;
        p.incident=air+rate.cross(p.center-f.mass_center)-wind_gradient_.at(p.center-f.mass_center);
        p.reference_area=4.*p.half.z*((id==FinL||id==FinR)?p.half.y:p.half.x)*(1.-missing(id));
        if(flow){p.air_force=flow->force[id];p.air_moment=flow->moment[id];}
        else if(aero_sampled_)p.air_force.y=gust_normal_[id];
    }
    if(flow)return;
    for(int side=0;side<2;++side){
        const auto& wing=lifting_[side];
        auto& fin=parts_[FinL+side];
        if(fin.active && !fin.detached){
            const auto v=fin.incident;
            const double local=std::atan2(v.x,std::max(1.,std::hypot(v.y,v.z)));
            const double pressure=f.qbar_pa*v.squared()/std::max(1.,f.tas_mps*f.tas_mps);
            const double cy=.201*std::tanh((.62*local+.147*wing.rudder.angle/.417)/.201);
            fin.air_force.x=-pressure*spec_.area_m2*cy*(1.-missing(FinL+side))/(spec_.twin_fin?2.:1.);
        }
        if(!aero_sampled_)continue;
        double alive=0.;
        for(const auto& strip:wing.strip)alive+=strip.fraction*strip.area;
        if(alive<1.e-7)continue;
        for(int i=0;i<section_count;++i){
            const auto& strip=wing.strip[i];
            auto& panel=parts_[(i<rings-1?RootL:WingL)+side];
            if(panel.detached)continue;
            const auto share=strip.area*strip.fraction/alive;
            const Vec force{0.,strip.normal+(flex.wing[side].air_normal_n-wing.normal)*share,strip.drag};
            panel.air_force+=force;
            panel.air_moment+=(strip.point-panel.center).cross(force);
        }
    }
    if(!aero_sampled_)return;
    // Reconcile with the applied whole-body wrench, in right/up/aft
    // axes. The rigid-body solution already includes fin and wing terms.
    // Only its residual goes to the fuselage and horizontal stabilizers.
    // Resolve the cavity drag already charged to the rigid body on
    // the actual damaged part. Subtract it from the residual only once.
    for(int id=0;id<Pylon0;++id)if(!wing(id) && !parts_[id].detached){
        auto& part=parts_[id];
        for(const auto& cut:openings_[id]){
            if(volumes_[id].strain[MaterialGrid::at(part,cut.center)]>=1.f)continue;
            const auto force=-part.incident.normalized()*(.26*std::numbers::pi*cut.radius*cut.radius*f.qbar_pa);
            part.air_force+=force;
            part.air_moment+=(cut.center-part.center).cross(force);
        }
    }
    Vec residual=f.aero_force;
    residual.y=f.aero_normal_n;
    Vec moment{f.aero_pitch_nm,-f.aero_yaw_nm,-f.aero_roll_nm};
    for(const auto& p:parts_){
        residual-=p.air_force;
        moment-=(p.center-f.mass_center).cross(p.air_force)+p.air_moment;
    }
    Vec centroid{};
    double area=0.;
    for(int id:{Keel,Nose,Tail,StabL,StabR}){
        const auto& p=parts_[id];
        area+=p.reference_area;centroid+=p.center*p.reference_area;
    }
    if(area<1.e-7)return;
    centroid=centroid/area;
    moment-=(centroid-f.mass_center).cross(residual);
    double lever=0.;
    for(int id:{Keel,Nose,Tail,StabL,StabR}){
        const auto& p=parts_[id];
        lever+=p.reference_area*(p.center.z-centroid.z)*(p.center.z-centroid.z);
    }
    Vec unbalanced=moment;
    for(int id:{Keel,Nose,Tail,StabL,StabR}){
        auto& p=parts_[id];
        if(p.reference_area<=0.)continue;
        const Vec arm=p.center-centroid;
        const Vec couple=Vec{moment.y,-moment.x,0.}*(arm.z*p.reference_area/std::max(.001,lever));
        p.air_force+=residual*(p.reference_area/area)+couple;
        unbalanced-=arm.cross(couple);
    }
    parts_[Keel].air_moment+=unbalanced;
}

void Structure::water_impulse(int id,Vec point,Vec local){
    if(id==Nose || id==Keel || id==Tail)return;
    if(!wing(id)){water_[id].force+=local;water_[id].moment+=point.cross(local);return;}
    const int side=(id-RootL)%2;
    const auto& root=spec_.plan.ribs[0];
    const auto seat=root.point(side,.383);
    // Save angular impulse only. The hydrodynamic solver already applied
    // the net force to the body and debited local crushing work.
    water_moment_[side]+=(point-seat).cross(local);
}

void Structure::load(const FlightState& f,const ElasticState& flex,const AirLoads* flow) {
    distribute_air(f,flex,flow);
    std::array<Vec,part_count> loads{};
    const double g=std::clamp(f.nz,-40.,58.)*gravity;
    const Vec omega{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    const auto rotating=[&](Vec arm){
        arm-=f.mass_center;
        return f.angular_accel.cross(arm)+omega.cross(omega.cross(arm));
    };
    const double stress_decay=std::exp(-fixed_dt*7.425);
    for(auto& n:nodes_)n.utilisation*=stress_decay;
    for(int i=0;i<part_count;++i) {
        auto& part=parts_[i];
        part.stress*=stress_decay;
        part.tie_stress*=stress_decay;
        if(!part.active || part.detached)continue;
        const double accel=f.wow ? 0. : g;
        loads[i]={0,-part.mass*accel,0};
        // An attachment sees the local specific acceleration in all three
        // axes. The calibrated normal limits represent different positive
        // and negative load paths. Wing spar loads are resolved below.
        const Vec local=rotating(part.center)+Vec{f.acceleration.x,accel,f.acceleration.z};
        const double limit=gravity*spec_.limit_g;
        const double transverse=std::hypot(local.x,local.z);
        const double demand=std::hypot(local.y/(local.y>=0.?limit:.44*limit),transverse/limit);
        part.load_factor=demand;
        // Inertia and thrust already load the engine's individual ties.
        // A CG load factor cannot tell which bearing, if any, yielded.
        // The resolved tie cycle and plastic work below account for this
        // load once, including angular acceleration about the current CG.
        fatigue_load_[i]=0.;
    }
    for(int i=0;i<2;++i) {
        const double normal=flex.wing[i].load_n;
        // Modal wing reactions already have store and structural inertia
        // subtracted. Applying the inertial relief twice distorts root strain.
        loads[RootL+i].y=normal*.59;
        loads[WingL+i].y=normal*.41;
        // The section modulus belongs to the airframe. Using the *current*
        // fuel/store mass here silently strengthened the structure at high
        // takeoff mass. Estimate the cap area from the reference design load.
        const double denominator=std::max(1.,ElasticAirframe::design_moment(spec_));
        auto water=water_moment_[i]/fixed_dt;
        water_moment_[i]={};
        for(int id=MotorL;id<Pylon0;++id)if(engine(id) && water_[id].force.squared()>0. && (parts_[id].parent==RootL+i || parts_[id].parent==WingL+i)){
            const auto& pod=water_[id];
            const Vec seat=spec_.plan.ribs[0].point(i,.383);
            water+=(pod.moment-seat.cross(pod.force))*std::min(1./fixed_dt,mount_hold_[id]/pod.force.length());
        }
        const double bending=flex.wing[i].root_moment_nm+(i?water.z:-water.z);
        // Reverse bending puts the lower skin into compression. Use the
        // same negative design envelope as the attachment load check.
        // The reduced buckling allowable is a fit, not a count of rolls.
        // Gear and water impulses have their own support reactions. A
        // sagging wing during a positive touchdown is not a negative
        // aerodynamic manoeuvre. Apply the asymmetry only to reversed
        // aerodynamic bending, leaving structural dead load unchanged.
        const double reverse=spec_.limit_g<=2.5?1./spec_.limit_g:.44;
        const double normal_air=flex.wing[i].air_normal_n;
        const double reversed=normal_air<0.?saturate(-normal_air*.212*spec_.span_m/
            std::max(1.,-bending)):0.;
        cover_hold_[i]=bending<0.?1.-(1.-reverse)*reversed:1.;
        const double allowable=denominator*cover_hold_[i];
        bending_load_[i]=bending/allowable;
        const auto mat=section_material(spec_,RootL+i);
        torsional_shear_[i]=(flex.wing[i].torsion_nm+water.x)/box_torsion_[i]*mat.yield/std::numbers::sqrt3;
        const double overMoment=std::max(0.,std::abs(bending_load_[i])-1.);
        // Bending work is charged to the spar cap below. Do not charge
        // the same section another interval of fuselage nz fatigue.
        fatigue_load_[WingL+i]=overMoment*.27;
        fatigue_load_[RootL+i]=0.;
        if(!aero_sampled_ && !flow)loads[StabL+i].y+=f.aero_pitch_nm/(.85*spec_.length_m);
    }
    for(int i=0;i<max_stations;++i){
        auto& store=parts_[Pylon0+i];
        if(!store.active || store.detached)continue;
        const auto arm=station_point(i);
        Vec acceleration=f.acceleration;
        acceleration.y=g;
        acceleration+=rotating(arm);
        // The mounted mass loads its two lugs in the rotating frame. The
        // force in the slipstream is resolved about the actual span station.
        const double q=std::clamp(f.qbar_pa,0.,220000.);
        const double drag_area=.0037+(store.payload_drag_m2<0.?spec_.area_m2*.000009*store.payload:store.payload_drag_m2);
        const Vec air{q*drag_area*std::sin(f.beta_deg*radians)*2.6,
                      q*drag_area*std::sin(f.alpha_deg*radians)*1.68,q*drag_area};
        const Vec reaction=air-acceleration*store.mass;
        store.applied_load=reaction;
        loads[Pylon0+i]=reaction;
        // The modal solution already subtracts store inertia, whereas the
        // truss now contains the actual store. Return that term exactly once.
        if(!spec_.body_station(i)){
            loads[RootL+i%2].y+=.59*store.payload*g;
            loads[WingL+i%2].y+=.41*store.payload*g;
        }
        // The same remaining lugs carry steady inertia and contact.
        // Keep the rated capacity separate for undamaged comparisons.
        const double remaining=std::max(.01,bearing_capacity(i));
        const Vec eccentric=spec_.stations[i]-store.center;
        const double moment=eccentric.cross(reaction).length();
        const double demand=reaction.length()+moment/.864;
        store.load_factor=demand/remaining;
        // The background overload curve is calibrated against the
        // installed proof load. The constraint solver already loads
        // the surviving ties and reduces each fatigued tie's strength.
        // Feeding that reduction into its own fatigue input a second
        // time creates a runaway loss of stiffness in the last cycle.
        const double proof=station_strength(i);
        fatigue_load_[Pylon0+i]=std::max(0.,demand/proof-1.)*1.49;
    }
    for(int i=0;i<spec_.engine_count;++i){
        loads[engine_part(i)].z=-f.engines[i].thrust_n;
    }
    for(int i=0;i<spec_.leg_count;++i){
        const auto& wheel=f.wheels[i];
        auto& load=loads[gear_part(i)];
        if(!wheel.count){load.y=wheel.load_n;continue;}
        load={};
        for(int k=0;k<wheel.count;++k)load+=wheel.tyres[k].force;
    }
    // Signed lateral aerodynamic reaction at each fin. Flow seen at the
    // tail includes rotational velocity; reversing the rudder while still
    // yawing can add to existing sideslip. Feed actual hinge deflection.
    for(int i=0;i<(spec_.twin_fin?2:1);++i){
        auto& fin=parts_[FinL+i];
        if(fin.detached)continue;
        const double force=fin.air_force.x;
        loads[FinL+i]+=fin.air_force;
        const double lever=std::max(.1,fin.half.y);
        const Vec inertia=(rotating(fin.center)+Vec{f.acceleration.x,g,f.acceleration.z})*fin.mass;
        const double twist=flow?flow->moment[FinL+i].z:0.;
        const double bending=std::abs((force-inertia.x)*lever-twist);
        const double design=surface_limit_[FinL+i]*lever;
        fin.bending_ratio=bending/std::max(1.,design*std::max(.05,fin.mount*(1.-.79*fin.fire)));
        const double excess=std::max(0.,fin.bending_ratio-1.);
        fatigue_load_[FinL+i]=std::max(fatigue_load_[FinL+i],excess);
    }
    if(aero_sampled_ && !flow){
        for(int id:{Keel,Nose,Tail,StabL,StabR})loads[id]+=parts_[id].air_force;
        for(int i=0;i<spec_.engine_count;++i)loads[engine_part(i)]+=parts_[engine_part(i)].air_force;
        for(int i=0;i<spec_.leg_count;++i)loads[gear_part(i)]+=parts_[gear_part(i)].air_force;
    }
    if(flow){
        // After loss of flight control use the same distributed pressures
        // that accelerated the free body. There is no intact-wing solution.
        for(int id=0;id<part_count;++id){
            if(!parts_[id].active || parts_[id].detached)continue;
            loads[id]=flow->force[id]-Vec{0.,g,0.}*parts_[id].mass;
            if(pylon(id))loads[id]-=(rotating(parts_[id].center)+Vec{f.acceleration.x,0.,f.acceleration.z})*parts_[id].mass;
        }
        for(int i=0;i<spec_.engine_count;++i)loads[engine_part(i)].z-=flow->thrust_n[i];
    }
    for(int id=0;id<part_count;++id)if(!parts_[id].detached)parts_[id].applied_load=loads[id];
    for(auto& n:nodes_) {
        if(!n.connected){n.force={};continue;}
        n.force=loads[n.part]/cell_nodes;
        if(pylon(n.part)){
            const auto& station=parts_[n.part];
            const double local=(n.base.y-station.center.y)/station.half.y;
            n.force*=1.-.81*local;
        }
        if(gear(n.part)) {
            const auto& part=parts_[n.part];
            n.force*=std::clamp(1.-(n.base.y-part.center.y)/part.half.y,0.,2.);
        }
    }
    // The tyre reactions already accelerated the JSBSim rigid body.
    // Carry their resultant and off-axis moment into each surviving
    // lower bearing without applying another impulse to that body.
    if(!flow)for(int i=0;i<spec_.leg_count;++i){
        const auto& wheel=f.wheels[i];
        const int id=gear_part(i);
        if(!wheel.count || parts_[id].detached)continue;
        auto* first=&nodes_[begin_[id]];
        BearingCouple seat;
        int count=0;
        const auto loaded=[&](const Node& n){return n.connected && n.base.y<=parts_[id].center.y;};
        for(int j=0;j<cell_nodes;++j)if(loaded(first[j])){seat.anchor(first[j].base);++count;}
        if(!count)continue;
        Vec torque{};
        for(int k=0;k<wheel.count;++k){
            const auto& patch=wheel.tyres[k];
            torque+=(patch.point-seat.center()).cross(patch.force);
        }
        seat.resolve(torque);
        for(int j=0;j<cell_nodes;++j)
            first[j].force=loaded(first[j])?loads[id]/count+seat.reaction(first[j].base):Vec{};
    }
    for(int id=0;id<part_count;++id){
        if(!parts_[id].active || parts_[id].detached)continue;
        const bool pressure=flow || id==Keel || (id<Pylon0 && !wing(id) && !openings_[id].empty());
        Vec moment=pressure?parts_[id].air_moment:Vec{};
        // The propeller model already signs torque by shaft direction.
        // A free body supplies the measured couple in its distributed
        // loads, so only read the engine directly in normal flight.
        if(!flow && engine(id) && spec_.shafts() && !parts_[id].contained){
            for(int i=0;i<spec_.engine_count;++i)if(id==engine_part(i) && f.engines[i].shaft_rpm>=1.)
                moment.z-=f.engines[i].torque_nm;
        }
        if(moment.squared()<1.e-9)continue;
        // Distribute the pressure couple as balanced forces on the frame
        // about the surviving node centroid. Principal-axis approximation.
        Vec centre{},inertia{};int count=0;
        auto* first=&nodes_[begin_[id]];
        for(int j=0;j<cell_nodes;++j)if(first[j].connected){centre+=first[j].base;++count;}
        if(count<2)continue;
        centre=centre/count;
        for(int j=0;j<cell_nodes;++j)if(first[j].connected){
            auto r=first[j].base-centre;
            inertia+=Vec{r.y*r.y+r.z*r.z,r.x*r.x+r.z*r.z,r.x*r.x+r.y*r.y};
        }
        if(pressure)moment+=(parts_[id].center-centre).cross(parts_[id].air_force);
        Vec couple{moment.x/std::max(.001,inertia.x),moment.y/std::max(.001,inertia.y),
                   moment.z/std::max(.001,inertia.z)};
        for(int j=0;j<cell_nodes;++j)if(first[j].connected)
            first[j].force+=couple.cross(first[j].base-centre);
    }
    if(aero_sampled_)for(int side=0;side<2;++side){
        const auto& wing= lifting_[side];
        const auto& mode=flex.wing[side];
        double hang=0.;
        for(int station=Pylon0+side;station<AuxGear0;station+=2)
            if(!parts_[station].detached && !spec_.body_station(station-Pylon0))hang+=parts_[station].payload*g;
        const double target=mode.load_n+hang;
        // Preserve total lift from the rigid-body solve and distribute its
        // pressure by local area, incidence and load path. This allows one
        // panel to unload or reverse while the net force remains positive.
        double span_weight=0.;
        for(auto& strip:wing.strip)span_weight+=strip.area*strip.fraction;
        if(span_weight<=1.e-7)continue;
        for(int panel=0;panel<2;++panel){
            const auto id=(panel?WingL:RootL)+side;
            if(parts_[id].detached)continue;
            for(int j=0;j<cell_nodes;++j)nodes_[begin_[id]+j].force={};
        }
        for(int k=0;k<section_count;++k){
            const auto& strip=wing.strip[k];
            const bool outer=k>=rings-1;
            const int id=(outer?WingL:RootL)+side;
            if(parts_[id].detached)continue;
            const int index=begin_[id]+(k%(rings-1))*4;
            const auto rib=spec_.plan.at(strip.span);
            const double share=strip.area*strip.fraction/span_weight;
            const double pressure=strip.normal+share*(target-wing.normal);
            // The two bearing rows transmit an equal and opposite force
            // couple. Servo motion and its reaction never add net lift.
            const double couple=((outer?0.:wing.flap.torque)+wing.aileron_torque[outer]-wing.panel_torque[outer]+wing.slat.torque*.5)/
                ((rings-1)*std::max(.1,rib.chord()));
            const double aft=.285+.137*(1.-strip.attached);
            for(int j=0;j<8;++j){
                auto& n=nodes_[index+j];
                n.force.y+=((j&2)?pressure*aft+couple:pressure*(1.-aft)-couple)*.25;
                n.force.z+=strip.drag*.125;
            }
        }
    }
    // Pressure redistribution above replaces nodal forces. Apply the
    // remaining inertial terms afterwards. Pylons already use the load at
    // the store CG. Normal translation is already in the modal reaction.
    // Do not feed these fictitious forces back into JSBSim.
    for(auto& n:nodes_){
        auto& cell=parts_[n.part];
        if(!n.connected || cell.detached || pylon(n.part))continue;
        const Vec acceleration=rotating(n.base)+Vec{f.acceleration.x,0.,f.acceleration.z};
        const Vec relief=acceleration*n.mass;
        n.force-=relief;
        cell.applied_load-=relief;
    }
    // The rigid body has already taken these impulses. The ties hold the
    // part against them, and the nodes carry force and moment as one frame.
    for(int id=0;id<part_count;++id){
        const auto push=water_[id];
        water_[id]={};
        if(push.force.squared()<=0. || !parts_[id].active || parts_[id].detached)continue;
        auto* first=&nodes_[begin_[id]];
        BearingCouple seat;
        int count=0;
        for(int j=0;j<cell_nodes;++j)if(first[j].connected){seat.anchor(first[j].base);++count;}
        if(count<2)continue;
        seat.resolve((push.moment-seat.center().cross(push.force))/fixed_dt);
        for(int j=0;j<cell_nodes;++j)if(first[j].connected)
            first[j].force+=push.force/(fixed_dt*count)+seat.reaction(first[j].base);
        awake_s_=std::max(awake_s_,.25);
    }
    for(int i=0;i<spec_.engine_count;++i){
        const auto& motor=parts_[engine_part(i)];
        if(!motor.active || motor.detached)continue;
        // Installation proof check. Use the applied bearing reaction rather
        // than charging every engine link for a fuselage manoeuvre. Axial
        // thrust is carried by thrust links that are resolved separately.
        const double proof=std::max(1.,motor.mass)*gravity*spec_.limit_g*1.24;
        const double vertical=motor.applied_load.y/(motor.applied_load.y>0.?.44:1.);
        const double radial=std::hypot(motor.applied_load.x,vertical);
        const double capacity=proof*std::max(.15,motor.mount*(1.-.79*motor.fire));
        // Impact impulses already act at their own locations through
        // crush() and the joint solve. A concentrated contact force is
        // not a sustained manoeuvre load. Bound that component by the
        // actual acceleration of the engine station in this time step.
        const double inertial=motor.mass*gravity*spec_.limit_g*motor.load_factor;
        fatigue_load_[engine_part(i)]=std::max(0.,std::min(radial,inertial)/capacity-1.);
    }
    // First what each torn section can hand on, then the hull that receives
    // it. The metal that gives way leaves last.
    const auto tears=load_damaged_sections();
    trace_hull(f,flow);
    for(int side=0;side<2;++side)
        if(lifting_[side].pierced && !parts_[RootL+side].detached)prune_span(side,true);
    connectivity();
    for(const auto& tear:tears){
        const auto& p=parts_[tear.part];
        const auto& grid=volumes_[tear.part];
        if(p.detached || p.mass<1.e-5 || grid.lost>=MaterialGrid::size)continue;
        const double kg=p.mass/(MaterialGrid::size-grid.lost);
        shed_solid(tear.part,{},0.,kg,kg*section_material(spec_,tear.part).specific_work()*compressive_fraction(tear.part),
                   tear.outward,tear.cut);
    }
    connectivity();
}

void Structure::project_tie(Link& c,double inv_h2,double h2){
    if(c.broken)return;
    auto& a=nodes_[c.a];auto& b=nodes_[c.b];
    if(!a.connected || !b.connected)return;
    const double w=a.inv_mass+b.inv_mass;
    if(w<=0.)return;
    const Vec d=a.pos-b.pos;
    const double length=d.length();
    if(length<1.e-9)return;
    const double softening=c.softening();
    const double alpha=c.compliance*inv_h2*softening;
    const double shear_alpha=c.transverse*inv_h2*softening;
    // The grouped projections prepare both reciprocals once per substep.
    const double give=1./(w+alpha),slide=1./(w+shear_alpha);
    double dl=((c.rest-c.lag)-length-alpha*c.accumulated)*give;
    const Vec relative=d-(c.set+c.drift);
    const Vec transverse=relative-c.tangent*c.tangent.dot(relative);
    Vec shear=-(transverse+c.shear*shear_alpha)*slide;
    c.bound(dl,shear,h2,parts_[c.part].fire);
    c.accumulated+=dl;
    c.shear+=shear;
    const Vec correction=d*(dl/length)+shear;
    a.pos+=correction*a.inv_mass;
    b.pos-=correction*b.inv_mass;
}

double Structure::solve(double elapsed,bool free_body,const FlightState& flight) {
    const bool awake=awake_s_>0.;
    // When centripetal acceleration on the envelope exceeds design
    // load, resolve the short transient on a common internal clock.
    const double radius=.5*std::max(spec_.span_m,spec_.length_m);
    const Vec omega{flight.q_rad_s,-flight.r_rad_s,-flight.p_rad_s};
    const bool rapid_rotation=omega.squared()*radius>spec_.limit_g*gravity;
    // Resolve a concentrated strut impulse before plastic slip destroys
    // its remaining ties. This changes the time resolution only, never
    // the load, the joint capacity or the energy available to the impact.
    // The interval is a property of the lattice. A 540 Hz flight clock
    // is no divisor of it: return the remainder with its impulse to the
    // next packet instead of fitting the interval to the clock.
    const bool strut=flight.strut_overload();
    const bool transient=rapid_rotation || strut;
    // With yield inside the solve, break loads at 2880 Hz agree with a
    // step a quarter as long to about 5%. At 1440 Hz they are 15% off,
    // which is enough only while every tie is clear of yielding. The
    // first packet of a rotation has no such evidence, and a strut can
    // reach its full load within one packet.
    const bool close=strut || !transient_ || demand_>.6;
    // An impact arrives as node velocity. A tie carries at most the speed
    // F/sqrt(k m) without yielding, and the metal then stops the material
    // within one or two milliseconds. Any longer substep loses the energy
    // in the time integration: at 480 Hz only a quarter of it did plastic
    // work. Resolve that interval, and not the vibration that follows.
    // The implicit step takes about (wh)^2/2 of the energy of a swing each
    // time. How short it must be follows from the ties that are struck, by
    // their compliance and the mass at both ends, weighted by the energy.
    double arrival=0.,brought=0.,pace=0.;
    if(awake)for(const auto& c:links_){
        if(c.broken || parts_[c.part].detached)continue;
        const auto& a=nodes_[c.a];const auto& b=nodes_[c.b];
        const double w=a.inv_mass+b.inv_mass;
        if(!a.connected || !b.connected || w<=0.)continue;
        const Vec closing=a.velocity-b.velocity;
        const double along=closing.dot(c.tangent);
        const double limit=c.capacity(parts_[c.part].fire);
        const double across=closing.squared()-along*along;
        const double asked=(along*along/c.compliance+1.4*across/c.transverse)/(w*limit*limit);
        arrival=std::max(arrival,asked);
        if(asked<=.36)continue;
        brought+=closing.squared()/w;
        pace+=along*along/c.compliance+across/c.transverse;
    }
    // After a blow the load still moves from tie to tie, and how it does that
    // decides what parts next. Ties under a high load are resolved until it
    // has come to rest. Rest under a load is no blow, however high the load.
    if(arrival>.36)level_s_=0.;
    const bool sharp=awake && (arrival>.36 || (demand_>.6 && level_s_<.05));
    const bool split=sharp || transient;
    // The compliance left by a few passes depends on the interval. One that
    // followed the flight clock, or the strength of a manoeuvre, gave a
    // different lattice at every rate and set a level flight swinging. Only a
    // blow changes it here. In quiet flight the tip of a loaded airliner is
    // 0.2% from that at 960 Hz.
    double struck=3840.;
    while(brought>0. && struck<30720. && struck*struck*brought<36.*pace)struck*=2.;
    const double rate=sharp?struck:transient?(close?2880.:1440.):awake?480.:240.;
    // Whole intervals only. The time of a flight step shorter than one waits
    // with its impulse, or the lattice would run ahead of the aircraft.
    const int substeps=int(elapsed*rate+1.e-6);
    if(!substeps){
        // Metal that is gone stops carrying at once, not at the next interval.
        connectivity();
        recover_shape();
        return elapsed;
    }
    transient_=transient;
    // Two passes in opposite order are the least that leave no directional
    // bias. More of them add less accuracy than shorter substeps do.
    const int iterations=sharp?2:awake?8:4;
    const double h=1./rate,inv_h2=1./(h*h);
    // Both projection paths derive the square from the same reciprocal, so
    // that a yielding tie rounds alike on every platform.
    const double h2=1./inv_h2;
    const double rest=elapsed-substeps*h,left=rest>1.e-9?rest:0.;
    const double damping=std::exp(-h*(awake?8.5:16.));
    if((awake || split) && interval_>1.5*h){
        // Start from the forces in balance, not from zero.
        const double per=1./(interval_*interval_);
        for(auto& c:links_){
            if(c.broken || parts_[c.part].detached)continue;
            const Vec d=nodes_[c.a].pos-nodes_[c.b].pos;
            const Vec relative=d-c.set;
            c.held+=c.accumulated*per;
            c.grip+=c.shear*per;
            c.lag=c.rest-d.length();
            c.drift=relative-c.tangent*c.tangent.dot(relative);
            c.accumulated=0.;c.shear={};
        }
        keep_volume(per);
        lag_=1.;
    }else if(interval_>0. && interval_!=h){
        // The multipliers are forces times the square of the interval.
        const double same=h*h/(interval_*interval_);
        for(auto& c:links_){c.accumulated*=same;c.shear*=same;}
    }
    const bool changed=std::abs(interval_*rate-1.)>1.e-6;
    interval_=h;
    // Slower than wing bending, or the release itself would shake it.
    const double fade=std::exp(-h/.3);
    demand_=0.;
    for(int sub=0;sub<substeps;++sub){
        if(lag_>0.){
            lag_*=fade;
            const double keep=lag_>.002?fade:0.;
            if(keep==0.)lag_=0.;
            for(auto& c:links_){
                c.held*=keep;c.grip*=keep;c.lag*=keep;c.drift*=keep;
                if(c.broken || parts_[c.part].detached || keep==0.)continue;
                auto& a=nodes_[c.a];auto& b=nodes_[c.b];
                const Vec d=a.pos-b.pos;
                const double length=d.length();
                if(!a.connected || !b.connected || length<1.e-9)continue;
                const Vec push=(d*(c.held/length)+c.grip)*h;
                a.velocity+=push*a.inv_mass;
                b.velocity-=push*b.inv_mass;
            }
            push_volume(keep,h);
        }
        for(auto& n:nodes_){
            if(!n.inv_mass || !n.connected || parts_[n.part].detached)continue;
            n.previous=n.pos;
            n.velocity+=n.force*(n.inv_mass*h);
            n.pos+=n.velocity*h;
        }
        for(auto& c:links_){
            c.carried=c.accumulated;c.slid=c.shear;
            c.accumulated=0;c.shear={};c.yielding=false;
            if(!free_body)c.seat={};
        }
        for(auto& solid:solids_)solid.lambda=0.;
        if(!project_batches(inv_h2,iterations,awake)){
            for(int pass=0;pass<iterations;++pass) {
                // Alternate order to avoid a permanent directional solver bias.
                const bool reverse=pass%2!=0;
                for(int index=0;index<int(links_.size());++index) {
                    auto& c=links_[reverse?int(links_.size())-index-1:index];
                    if(!parts_[c.part].detached)project_tie(c,inv_h2,h2);
                }
                if(pass+1==iterations || (awake && pass%3==1))volume_projection(inv_h2,pass+1==iterations);
            }
        }
        // The free body has individual patch loads in place of the
        // whole-aircraft moment closure. Recover the reaction at each
        // fuselage cut, including attached branches. Axial ties are
        // central. A transverse pair on an internal web forms a couple
        // that the reference axes cannot carry. XPBD multipliers are
        // still in kg m here. Convert to N only once, below.
        std::array<BearingCouple,2> seats{};
        if(free_body){
            std::array<Vec,part_count> couple{};
            std::array<Bearing,part_count> spin{};
            for(const auto& n:nodes_){
                if(!n.connected || n.part==Keel || parts_[n.part].detached)continue;
                const auto r=n.base-flight.mass_center;
                const auto force=omega.cross(omega.cross(r))*n.mass;
                spin[n.part].force+=force;
                spin[n.part].moment+=r.cross(force);
            }
            for(const auto& c:links_){
                if(c.broken || parts_[c.part].detached)continue;
                const auto& a=nodes_[c.a];
                const auto& b=nodes_[c.b];
                if(!a.connected || !b.connected)continue;
                if(b.part!=Keel)couple[b.part]+=(a.pos-b.pos).cross(c.shear+c.grip*h2);
                if(c.joint && (c.part==Nose || c.part==Tail))seats[c.part-Nose].anchor(a.base);
            }
            // Material groups are built parent first, unlike public
            // part numbers (the stabilizers on a T-tail precede the fin).
            // The reaction at the cut is external to the branch beyond it.
            for(size_t end=nodes_.size();end>cell_nodes;end-=cell_nodes){
                const int id=nodes_[end-1].part;
                const auto& part=parts_[id];
                if(part.detached || part.parent<=Keel)continue;
                couple[part.parent]+=couple[id];
                spin[part.parent].force+=spin[id].force;
                spin[part.parent].moment+=spin[id].moment;
            }
            // Restore only the part aligned with, and bounded by, the
            // instantaneous centripetal demand. Impact shear and angular
            // acceleration already enter the transient lattice response.
            for(int id:{Nose,Tail}){
                auto& seat=seats[id-Nose];
                const auto arm=seat.center()-flight.mass_center;
                const auto target=(spin[id].moment-arm.cross(spin[id].force))*(h*h);
                const auto direction=target.normalized();
                const double share=std::clamp(couple[id].dot(direction),0.,target.length());
                seat.resolve(direction*share);
            }
        }
        for(auto& c:links_) {
            if(c.broken || parts_[c.part].detached)continue;
            auto& cell=parts_[c.part];
            double axial=c.accumulated+c.held*h2;
            Vec transverse=c.shear+c.grip*h2;
            const double soft=c.softening();
            if(free_body && c.joint && (c.part==Nose || c.part==Tail)){
                if(!nodes_[c.a].connected || !nodes_[c.b].connected)continue;
                const auto reaction=seats[c.part-Nose].reaction(nodes_[c.a].base);
                c.seat=reaction*inv_h2;
                const auto normal=reaction.dot(c.tangent);
                axial+=normal;
                transverse+=reaction-c.tangent*normal;
            }
            const double force=std::sqrt(axial*axial+1.4*transverse.squared())*inv_h2;
            const double thermal=1.-.79*cell.fire;
            const double capacity=c.capacity(cell.fire);
            const double compression=axial>0?.81:1.;
            const double resolved=force/(capacity*compression);
            double level=resolved;
            demand_=std::max(demand_,resolved);
            const double scale=inv_h2/(capacity*compression);
            Link::Stress signed_load{-axial*scale,transverse*(std::sqrt(1.4)*scale)};
            if(c.joint && (c.part==RootL || c.part==RootR)){
                // The modal root moment is distributed over cap/skin ties.
                // Take the larger of resolved and modal stress: the two
                // estimates refer to the same load, never add both.
                const double moment=bending_load_[c.part-RootL];
                const auto mat=section_material(spec_,c.part);
                const auto pad=nodes_[c.a].base;
                const auto rib=spec_.plan.at(std::abs(pad.x));
                const double lever=std::clamp(std::abs(pad.y-rib.height)*2./std::max(.01,rib.depth),.5,1.);
                // A plastically stretched but unbroken tie still carries
                // force. Only lost or fatigued stock redistributes the load.
                const double support=std::max(.05,ligament_[c.part]*thermal*(1.-.68*cell.fatigue));
                // Size a reference section from working strain, then use
                // the material's yield strain and the remaining ligament.
                // The strain and post-yield tangent are simulator fits.
                const double yield_strain=mat.yield/mat.young;
                const double working_strain=std::min(.00475,.74*yield_strain);
                const double axial=moment*lever*working_strain*mat.young;
                const double shear=torsional_shear_[c.part-RootL];
                const double stress=std::sqrt(axial*axial+3.*shear*shear)/(support*mat.yield);
                cell.bending_ratio=std::max(cell.bending_ratio,stress);
                if(stress>level){
                    level=stress;
                    // Use the face of the loaded cap for cycle counting.
                    // The sign of a tiny constraint residual can alternate
                    // while the bending moment is strictly monotone.
                    const double direction=std::abs(axial)>=std::sqrt(3.)*std::abs(shear)?
                        -moment*(pad.y-rib.height):shear;
                    signed_load={std::copysign(level,direction),{}};
                }
                if(stress>1.){
                    // A held deflection has a finite permanent set. Only
                    // the excess over existing plastic strain does work.
                    // Bilinear stress-strain curve. Hardening from yield to
                    // terminal strain is estimated at 15% of yield stress.
                    const double target=mat.ductility*(stress-1.)/(rupture_ratio-1.);
                    const double transit=std::max(.14,spec_.span_m*.24)/std::sqrt(mat.young/mat.density);
                    const double increment=std::max(0.,target-c.cap_strain)*(-std::expm1(-h/transit));
                    c.cap_strain+=increment;
                    c.plastic+=increment;
                    cell.residual_strain=std::max(cell.residual_strain,c.plastic);
                    if(c.plastic>.001)cell.bent=true;
                    if(c.plastic>mat.ductility*(1.-.55*c.fatigue))fracture(c);
                }
            }
            // A tie stops at its yield load. The modal moment is a demand;
            // the caps hold no more than their hardened strength.
            cell.tie_stress=std::max(cell.tie_stress,resolved);
            cell.stress=std::max(cell.stress,std::min(level,rupture_ratio));
            for(int k:{c.a,c.b})nodes_[k].utilisation=std::max(nodes_[k].utilisation,level);
            count_cycle(c,signed_load);
            const double overload=engine(c.part) && (free_body || !c.joint)?0.:fatigue_load_[c.part];
            c.fatigue+=h*(overload*overload*(c.joint?1.57:.98)+cell.fire*.098);
            if(c.yielding){
                // The solve stopped at the yield load. What the tie moved
                // beyond the elastic part of that load is permanent. A few
                // passes leave a tie longer than its force accounts for, also
                // while it is elastic. What was left before this interval is
                // not flow, and metal flows only the way it is pushed.
                const double give=c.compliance*inv_h2*soft,slide=c.transverse*inv_h2*soft;
                struct Excess {double along;Vec across;};
                const auto excess=[&](Vec d,double force,Vec side)->Excess{
                    const Vec relative=d-(c.set+c.drift);
                    return {d.length()-c.rest+c.lag+force*give,relative-c.tangent*c.tangent.dot(relative)+side*slide};
                };
                const auto before=excess(nodes_[c.a].previous-nodes_[c.b].previous,c.carried,c.slid);
                const auto after=excess(nodes_[c.a].pos-nodes_[c.b].pos,c.accumulated,c.shear);
                const double change=std::clamp(after.along-before.along,-.29*c.nominal,.29*c.nominal);
                const Vec shift=after.across-before.across;
                if(axial*change+transverse.dot(shift)<0.){
                    c.set+=shift;
                    c.rest=std::clamp(c.rest+change,.37*c.nominal,1.61*c.nominal);
                    // Work of the yield load over this step, as strain at it.
                    c.plastic+=std::hypot(change*compression,shift.length()/std::sqrt(1.4))/c.gauge;
                }
                if(c.plastic>.001)cell.bent=true;
            }
            if(level>3.62 || c.fatigue>=1. ||
               c.plastic>c.ductility*thermal*(1.-.55*c.fatigue))fracture(c);
        }
        for(auto& n:nodes_) {
            if(n.inv_mass==0 || !n.connected || parts_[n.part].detached)continue;
            n.velocity=(n.pos-n.previous)*(damping/h);
            // Unconnected shards no longer supply a restoring force. Keep
            // these out of the section skin once they leave the cell.
            const Vec d=n.pos-n.base;
            const double bound=std::max(1.,parts_[n.part].half.length());
            if(d.squared()>bound*bound){n.pos=n.base+d.normalized()*bound;n.velocity={};}
        }
        connectivity();
    }
    awake_s_=std::max(0.,awake_s_-(elapsed-left));
    // The level itself depends a little on the interval. A yielding tie holds
    // the same load all along, and is not at rest.
    if(changed)level_=demand_;
    else if(demand_>.95 || std::abs(demand_-level_)>.05*level_){level_=demand_;level_s_=0.;}
    else level_s_+=elapsed-left;
    recover_shape();
    connectivity();
    return left;
}

bool Structure::exhausted()const{
    const auto& grid=volumes_[Keel];
    if(!grid.lost)return false;
    if(grid.lost==MaterialGrid::size || parts_[Keel].integrity()<=0.)return true;
    const auto sound=[&](int i,int j,int k){
        return i<MaterialGrid::length && j<MaterialGrid::across && k<MaterialGrid::across &&
               grid.strain[MaterialGrid::index(i,j,k)]<1.f;
    };
    for(int i=0;i<MaterialGrid::length;++i)for(int j=0;j<MaterialGrid::across;++j)for(int k=0;k<MaterialGrid::across;++k)
        if(sound(i,j,k) && (sound(i+1,j,k) || sound(i,j+1,k) || sound(i,j,k+1)))return false;
    return true;
}

void Structure::recover_shape() {
    std::array<double,part_count> damage{},mounted{},weight{},connected{};
    std::array<std::array<double,cell_nodes>,part_count> paths{},count{};
    for(const auto& c:links_){
        const double reduction=c.broken?1.:std::min(1.,c.fatigue+c.plastic/c.ductility);
        if(c.joint){
            mounted[c.part]+=1.-reduction;
            // A yielded cap still carries load. Yield and the 1.15 terminal
            // ratio are handbook engineering stresses on the original
            // section (NIST lists 552/476 MPa for 7075-T651), so thinning
            // under plastic strain is already inside that curve. Taking it
            // off the section again released wings at 1.42 times limit.
            if(!c.broken)connected[c.part]+=saturate(1.-c.fatigue);
        }
        // Ties that left with a torn-off piece say nothing about the metal
        // still in place. That piece is missing from the volume already.
        else if(nodes_[c.a].connected && nodes_[c.b].connected){damage[c.part]+=reduction;weight[c.part]+=1.;}
        {
            for(const auto index:{c.a,c.b}){
                if(nodes_[index].part!=c.part)continue;
                const int j=index-begin_[c.part];
                const double w=c.joint?2.:1.;
                count[c.part][j]+=w;
                paths[c.part][j]+=w*(1.-reduction);
            }
        }
    }
    for(int id=0;id<part_count;++id){
        auto& p=parts_[id];
        if(!p.active || p.detached)continue;
        if(joints_[id]){
            p.mount=p.contained?0.:mounted[id]/joints_[id];
            ligament_[id]=connected[id]/joints_[id];
        }
        if(weight[id])p.fatigue=damage[id]/weight[id];
        // The solver already resolved extension and transverse slip at
        // each tie. Shape recovery must never break additional links.
        for(int j=0;j<cell_nodes;++j)
            continuity_[id][j]=nodes_[begin_[id]+j].connected ? paths[id][j]/std::max(1.,count[id][j]) : 0.;
        const int axis=wing(id)?0:principal(p.half);
        for(int end=0;end<2;++end) for(int k=0;k<4;++k){
            const int first=begin_[id]+4*end*(rings-1)+k, stride=end?-4:4;
            const auto& n=nodes_[first];const auto& m=nodes_[first+stride];
            const Vec dn=n.connected?(n.pos-n.base):Vec{};
            const Vec dm=m.connected?(m.pos-m.base):Vec{};
            const double wn=n.connected?.81:0.,wm=m.connected?.19:0.;
            const auto delta=(wn+wm>0.)?(dn*wn+dm*wm)/(wn+wm):Vec{};
            const int positive=wing(id)&&p.center.x<0.?1-end:end;
            p.delta[corner(axis,positive,k&1,k>>1)]=delta;
        }
    }
}

Vec Structure::material_point(int id,Vec point)const{
    const auto& p=parts_.at(id);
    if(!p.active || p.detached)return point;
    if(wing(id))return point+lifting_[(id-RootL)%2].offset(spec_.plan,point);
    const auto d=point-p.center;
    const double q[3]={saturate(.5+.5*d.x/p.half.x),saturate(.5+.5*d.y/p.half.y),
                       saturate(.5+.5*d.z/p.half.z)};
    const auto axis=principal(p.half);
    const double section=q[axis]*(rings-1);
    const int i=std::min(rings-2,int(section));
    const double u=q[(axis+1)%3],v=q[(axis+2)%3];
    Vec delta;
    double wsum=0.;
    for(int j=0;j<8;++j){
        const auto& n=nodes_[begin_[id]+4*i+j];
        if(!n.connected)continue;
        const double a=(j&1)?u:1.-u,b=(j&2)?v:1.-v,c=(j&4)?section-i:1.-(section-i);
        const double w=a*b*c;
        delta+=(n.pos-n.base)*w;
        wsum+=w;
    }
    return wsum>1.e-6 ? point+delta/wsum : point;
}

void Structure::field(float* buffer,const FlightState& f)const{
    // 64 x 64 RGBA float field per aircraft. One texture is enough for all
    // mesh instances; the renderer does not own any deformation state.
    std::fill_n(buffer,surface_width*surface_height*4,0.f);
    auto set=[&](int x,int y,Vec v,double value){
        auto* p=buffer+(y*surface_width+x)*4;
        p[0]=float(v.x);p[1]=float(v.y);p[2]=float(v.z);p[3]=float(value);
    };
    for(int id=0;id<part_count;++id){
        const auto& p=parts_[id];
        if(!p.active)continue;
        const int row=material_row(id);
        static_assert(material_row(part_count-1)<surface_height);
        set(0,row,p.center,principal(p.half));
        set(1,row,p.half,p.integrity());
        double heat=p.fire;
        if(engine(id))for(int i=0;i<spec_.engine_count;++i)
            if(id==engine_part(i))heat=std::max(heat,saturate((f.engines[i].egt_c-15.)/830.));
        set(2,row,{std::max(p.stress,p.bending_ratio),p.fatigue,missing(id)},heat);
        // A torn sheet can expose metal without charring its paint.
        // Separate material-space fire exposure from structural fatigue.
        if(p.exhaust.char_m2>p.scorch_m2)set(id,60,p.exhaust.center,p.exhaust.char_m2);
        else if(p.scorch_m2>0.)set(id,60,p.breached?p.breach:p.center,p.scorch_m2);
        // Columns after the ten paired wing strips hold the local heat
        // source and reading. Retain the historical 64-square tape format.
        static_assert(part_count+2*section_count<=surface_width);
        Vec source=p.breached?p.breach:p.center;
        double rim=p.heat;
        if(p.exhaust.stored_j>0.){
            const double level=saturate(p.exhaust.rise(section_material(spec_,id).density)/740.);
            if(level>rim){source=p.exhaust.center;rim=level;}
        }
        if(id<Pylon0)for(const auto& cut:openings_[id])if(cut.rim_heat>rim){source=cut.center;rim=cut.rim_heat;}
        set(2*section_count+id,34,source,std::max(rim,heat));
        set(2*section_count+id,35,p.breached?p.breach:p.center,1.);
        // Unused columns in the strip rows carry local flow and pressure.
        // Keep recording dimensions unchanged and leave old tapes readable.
        static_assert(part_count+section_count<=surface_width);
        set(section_count+id,32,p.air_force,p.reference_area);
        set(section_count+id,33,p.incident,p.bending_ratio);
        // Wing fields occupy columns 0..49 of rows 36..59. Record
        // surface openings alongside them, including in replay snapshots.
        static_assert(36+Pylon0<=60 && span_cells+openings_per_part<=surface_width);
        if(id<Pylon0){
            set(27,row,{},double(openings_[id].size()));
            int column=span_cells;
            for(const auto& cut:openings_[id])set(column++,36+id,cut.center,cut.radius);
        }
        const auto& grid=volumes_[id];
        // Four transverse samples packed in four nibbles of an exactly
        // representable float. Leaves the existing 64x64 stream unchanged.
        if(grid.changed)for(int slice=0;slice<12;++slice){
            auto dest=buffer+4*(row*surface_width+52+slice);
            for(int b=0;b<4;++b){
                unsigned bits=0;
                for(int c=0;c<4;++c){
                    const auto f=grid.strain[MaterialGrid::index(slice,b,c)];
                    const unsigned damage=f>=1.f?15u:static_cast<unsigned>(14.*f);
                    bits|=damage<<(4*c);
                }
                dest[b]=static_cast<float>(bits);
            }
        }
        for(int j=0;j<cell_nodes;++j){
            const auto& n=nodes_[begin_[id]+j];
            const bool visible=n.connected || p.detached;
            set(3+j,row,visible?(n.pos-n.base):Vec{},n.connected?n.utilisation:0.);
            set(28+j,row,visible?n.pos:n.base,visible?continuity_[id][j]:0.);
        }
    }
    for(int side=0;side<2;++side){
        const auto& wing=lifting_[side];
        for(int i=0;i<section_count;++i){
            const auto& strip=wing.strip[i];
            set(i,32+side,{strip.normal/std::max(.001,strip.area),strip.drag/std::max(.001,strip.area),
                strip.incidence},strip.attached);
            set(i,34+side,strip.point,strip.fraction);
            set(i+section_count,34+side,strip.airflow,strip.area);
        }
        if(!wing.pierced)continue;
        for(int i=0;i<span_cells;++i)
            for(int j=0;j<depth_cells;++j)set(i,36+side*depth_cells+j,{},wing.damage[i*depth_cells+j]);
    }
}

int Structure::leak_carrier(int tank,Vec exit_point) const {
    if(tank==2){
        const int root=RootL+(exit_point.x>0.);
        const bool wing=std::ranges::any_of(fuel_tanks(spec_).bays(),[](const FuelBay& b){return b.tank==2;}) &&
            std::abs(exit_point.x)>=spec_.plan.ribs[0].span && !parts_[root].detached;
        return wing?root:Keel;
    }
    const bool outer=std::abs(exit_point.x)>=spec_.plan.ribs[spec_.plan.division].span;
    return outer&&!parts_[WingL+tank].detached?WingL+tank:RootL+tank;
}

void Structure::feed_fire(const FlightState& f,const SystemsState& sys){
    // Fluid trapped between the main manifold and each engine remains on
    // the aircraft side when a coupling breaks. A stopped pump removes
    // pressure, not fuel already in the pipe. Empty or cold lines cannot
    // sustain a flame. The coefficients below are simulation estimates.
    const double air=f.static_pressure_pa>0.?std::clamp(f.static_pressure_pa/101325.,.03,1.12):
        std::exp(-std::max(0.,f.altitude_m)/8500.);
    const double sweep=std::min(3.,std::max(f.tas_mps,std::hypot(f.north_mps,f.east_mps))*.006);
    // Wet-wall loss has already been debited this step. Spray appears
    // only at a wetted aperture, and ignition still needs local heat.
    const double density=101325.*air/(287.05*std::clamp(273.15+f.static_air_c,155.,360.));
    const double speed=std::max(f.tas_mps,std::sqrt(2.*std::max(0.,f.qbar_pa)/density));
    for(auto& part:parts_){
        part.runoff_kg=0.;
        part.vent_area=0.;
        part.expelled_kg=0.;
    }
    // Heat in a torn lip is local and transient. The effective cooling
    // length grows with aperture size. Several cold punctures do not
    // combine into a single hot spot at the tank centroid.
    for(auto& cuts:openings_)for(auto& cut:cuts)if(cut.rim_heat>0.){
        cut.rim_heat*=std::exp(-fixed_dt*(1.1+.009*speed/std::max(.12,cut.radius)));
        if(cut.rim_heat<.001)cut.rim_heat=0.;
    }
    double supplied=0.,demanded=0.;
    for(int i=0;i<3;++i){
        const auto& tank=sys.tanks[i];
        supplied+=std::max(0.,sys.controls.leak_kg_s[i]-tank.outflow_kg_s);
        if(tank.outflow_kg_s>0.){
            const int id=leak_carrier(i,tank.exit_point);
            auto& p=parts_[id];
            const double mass=tank.outflow_kg_s*fixed_dt;
            // Some of the liquid forms a sheet rather than a mist. This
            // fitted partition responds to the local pressure and jet speed.
            const double discharge=tank.outflow_kg_s/(790.*std::max(1.e-6,tank.vent_m2));
            const double entrained=-std::expm1(-(.042+.014*discharge+.000019*density*speed*speed));
            const double spray=mass*entrained;
            p.runoff_kg+=mass-spray;
            p.vent_area+=tank.vent_m2;
            const Vec outlet=material_point(id,tank.exit_point);
            const Vec drift=-p.incident.normalized();
            double exposure=0.;
            for(const auto& cut:openings_[id])if(cut.rim_heat>.0){
                const auto delta=material_point(id,cut.center)-outlet;
                const double downstream=std::max(0.,delta.dot(drift));
                const double radius=cut.radius+std::sqrt(tank.vent_m2/std::numbers::pi)+.11*downstream;
                const double gap=(delta-drift*downstream).length();
                const double cover=std::max(0.,gap-radius)/std::max(.05,radius);
                exposure=std::max(exposure,cut.rim_heat*std::exp(-cover*cover-.25*downstream));
            }
            breach_fuel(id,outlet,spray,exposure);
        }
    }
    for(const auto& branch:lines_)demanded+=branch.requested_kg_s;
    const double delivered=demanded>0.?std::min(1.,supplied/demanded):0.;
    double spill=0.;
    for(int i=0;i<spec_.engine_count;++i){
        const int id=engine_part(i);
        const auto& motor=parts_[id];
        auto& branch=lines_[i];
        const auto& drive=f.engines[i];
        // A worn engine is weaker, its fuel lines are as tight as new ones.
        const double wear=sound_*sound_;
        const double intact=std::min(motor.integrity(),parts_[Tail].integrity())/wear;
        // Follow the installed coupling. A wing pod may lie close to
        // the centreline, but its feed does not run through the tail.
        const bool aft_mount=motor.parent==Tail || motor.internal_engine;
        const double path=aft_mount?intact:motor.integrity()/wear;
        // A line crosses the casing before reaching the core. Large
        // perforations can open that route while its main mounts still
        // carry weight. Scale by the exposed side of this installation.
        const double casing=4.*std::max(.01,motor.half.z*std::max(motor.half.x,motor.half.y));
        const double uncovered=saturate(motor.opened_m2/casing);
        const double opening=std::max(saturate((.64-path)*2.05),uncovered*uncovered);
        const bool powered=drive.running && !sys.controls.engines[i].cutoff && f.fuel_kg>0.;
        const double feed=powered?std::max(.12,sys.feed[i]):0.;
        if(powered&&opening<.02)branch.charge=std::min(1.,branch.charge+fixed_dt*1.7);
        const double flow=std::min(f.fuel_kg/fixed_dt,opening*(.68*branch.charge+1.22*feed));
        branch.charge=std::max(0.,branch.charge-fixed_dt*flow*.32);
        spill+=flow;
        branch.temperature=std::max(branch.temperature*std::exp(-fixed_dt*(.026+.011*sweep)),
            saturate((drive.egt_c-94.)/480.));
        branch.inhibitor=std::max(0.,branch.inhibitor-fixed_dt*.22);
        int carrier=id;
        // The aircraft-side stub stays on its surviving support.
        while(carrier!=Keel && parts_[carrier].detached)carrier=parts_[carrier].parent;
        auto& bay=parts_[carrier];
        if(bay.detached)continue;
        const double arrived=branch.requested_kg_s*delivered;
        branch.requested_kg_s=flow;
        if(arrived>0.){
            bay.mist_kg+=fixed_dt*arrived;
            bay.mist=saturate(bay.mist_kg);
            bay.heat=std::max(bay.heat,branch.temperature);
            if(motor.detached){
                const Vec arm=motor.center-bay.center;
                bay.breach=material_point(carrier,bay.center+Vec{
                    std::clamp(arm.x,-bay.half.x,bay.half.x),
                    std::clamp(arm.y,-bay.half.y,bay.half.y),
                    std::clamp(arm.z,-bay.half.z,bay.half.z)});
                bay.breached=true;
            }
        }
        if(branch.inhibitor>0.){bay.fire=0.;bay.heat*=std::exp(-fixed_dt*4.);}
        // Advection toward a hot exposed powerplant. Evaluate distance to
        // the casing, not the distance to the centre of a named fuselage.
        if(!motor.detached && branch.inhibitor<=0. && branch.temperature>0.)
            for(int id:{Keel,RootL,RootR,WingL,WingR,Tail}){
                auto& wet=parts_[id];
                if(wet.detached || wet.mist<=0. || !wet.breached)continue;
                const auto ray=motor.center-wet.breach;
                const Vec downstream=-motor.incident.normalized();
                const auto pass=wet.breach+downstream*std::max(0.,ray.dot(downstream));
                const double distance=motor.distance(pass);
                const double plume=std::max(.03,motor.half.x*.33)+.08*ray.length();
                const double exposed=motor.internal_engine?1.-section_health(id):1.;
                const double contact=exposed*std::exp(-distance*distance/(plume*plume));
                const double heat=std::max(branch.temperature,motor.fire);
                if(heat>wet.heat)wet.heat=std::lerp(wet.heat,heat,-std::expm1(-fixed_dt*contact*14.));
            }
        if(powered&&motor.fire>0.){
            const double escaped=std::min(feed*1.36,1.1*motor.fire);
            branch.requested_kg_s+=escaped;
            spill+=escaped;
        }
    }
    if(f.fuel_kg>0.){
        double available=spill;
        for(int i:{2,0,1}){
            const double q=std::min(available,f.tanks_kg[i]/fixed_dt);
            effects_.leak_kg_s[i]+=q;
            available-=q;
        }
    }
    cool_exhaust(speed,density,fixed_dt);
    for(int id=0;id<part_count;++id){
        auto& p=parts_[id];
        if(!p.active || p.detached)continue;
        if(p.exhaust.stored_j>0.){
            const auto metal=section_material(spec_,id).density;
            // Only a wet opening in the footprint can take the heat.
            // Dry skin discolours without creating a leak or a flame.
            if(p.breached && p.mist_kg>0.){
                const double d2=(p.breach-p.exhaust.center).squared();
                const double overlap=std::exp(-std::numbers::pi*d2/std::max(.001,p.exhaust.area));
                p.heat=std::max(p.heat,overlap*saturate(p.exhaust.rise(metal)/740.));
            }
        }
        p.react(air,density,speed,p.opened_m2,p.reference_area);
    }
}

void FuelSpray::react(double air,double density,double speed,double opening,double surface){
    const double sweep=std::min(3.,speed*.006);
    expelled_kg=burn_kg_s=flash_kg=0.;
    const double cooling=1.7+2.5*sweep;
    const double hot=hot_products_kg;
    hot_products_kg*=std::exp(-fixed_dt*cooling);
    // Two-path optical fit. Half of the combustion energy is observed
    // promptly and half follows the existing hot-gas inventory. Use its
    // actual loss over this interval so changing dt cannot add energy.
    plume_w=.5*(hot-hot_products_kg)*jet_fuel_heat_j_kg/fixed_dt;
    // Less than a microjoule remains. Discard the round-off tail after
    // the rate calculation, so its last sample cannot relight the plume.
    if(hot_products_kg<1.e-14)hot_products_kg=0.;
    if(mist_kg<=0. && heat<=0. && fire<=0.)return;
    // One bounded budget, with competing washout and oxidation.
    // Heat is local, the airflow supplies oxygen but also disperses
    // the spray. Neither a dry contact nor a cold opening can ignite.
    const double ignition=saturate((heat-.30)*3.1);
    const double activated=std::max(ignition,saturate(5.*fire));
    const double oxygen=std::max(.0,air)*(.18+.82*saturate(sweep*2.1));
    const double reaction=activated*oxygen*(2.6+8.9*sweep);
    const double open=std::max(vent_area,opening);
    const double mixing=std::min(3.*std::max(.05,surface),.15+.64*std::sqrt(open)+.27*open);
    // A large rupture must not turn all incoming liquid into flame in
    // one step. Bound oxidation by incoming air, then advect the rest.
    const double airflow=density*mixing*(1.25+.46*speed);
    const double ceiling=std::max(0.,airflow/14.7);
    const double wash=.56+.046*speed/std::max(.65,std::sqrt(mixing));
    // Integrate the two withdrawals simultaneously. With a rich mixture
    // dm/dt=-wash*m-ceiling until m=ceiling/reaction. A leaner remainder
    // has competing first-order losses. Burning first used to give coarse
    // intervals an artificial advantage over dispersion.
    double rich_s=0.,initial=mist_kg;
    const double active=ceiling>0.?reaction:0.;
    if(active*initial>ceiling){
        const double threshold=ceiling/active;
        rich_s=std::min(fixed_dt,std::log1p(wash*(initial-threshold)/(wash*threshold+ceiling))/wash);
        initial=std::max(0.,initial+(initial+ceiling/wash)*std::expm1(-rich_s*wash));
    }
    const double lean_s=fixed_dt-rich_s;
    const double removal=active+wash;
    const double spent=initial*(-std::expm1(-removal*lean_s));
    const double oxidized=std::min(mist_kg,ceiling*rich_s+spent*(active/removal));
    const double vented=std::clamp(mist_kg-initial+spent-oxidized,0.,mist_kg-oxidized);
    mist_kg=std::max(0.,mist_kg-oxidized-vented);
    burned_kg+=oxidized;
    // Equivalent coat exposure. Approximate a 1% wall heat flux
    // and 0.39 MJ/m² to strip paint and char the exposed patch.
    scorch_m2+=oxidized*jet_fuel_heat_j_kg*(.01/390000.);
    vented_kg+=vented;
    expelled_kg=vented;
    burn_kg_s=oxidized/fixed_dt;
    // Convolve both release histories with the same cooling law. A parcel
    // created near the end of the step has had less time to cool.
    const auto integral=[](double rate,double seconds){
        return std::abs(rate)<1.e-10?seconds:-std::expm1(-rate*seconds)/rate;
    };
    const double retained=std::clamp(std::exp(-cooling*lean_s)*(
        ceiling*integral(cooling,rich_s)+active*initial*integral(removal-cooling,lean_s)),0.,oxidized);
    plume_w+=(oxidized-.5*retained)*jet_fuel_heat_j_kg/fixed_dt;
    hot_products_kg+=retained;
    mist=saturate(mist_kg);
    const double flame=-std::expm1(-burn_kg_s*2.94);
    const double rate=flame>fire?6.5:.89+.31*sweep;
    const double prior=fire;
    fire=std::lerp(fire,flame,-std::expm1(-rate*fixed_dt));
    // Only freshly ignited parcels may power a pressure pulse.
    // Residual hot gas still glows, but cannot pay for a second pulse.
    if(prior<.04){
        lightoff_kg=lightoff_kg*std::exp(-wash*fixed_dt)+oxidized;
        if(fire>=.04){
            flash_kg=lightoff_kg;
            lightoff_kg=0.;
        }
    }
    heat=saturate(heat+fixed_dt*(fire*.81-heat*(.18+.09*sweep)));
    if(fire<.0001)fire=0.;
    if(mist_kg<1.e-11){vented_kg+=mist_kg;mist_kg=0.;mist=0.;}
}

FuelSpray FuelSpray::take(double fraction){
    const double share=saturate(fraction);
    FuelSpray child;
    auto split=[&](double& property){
        const double paid=property*share;
        property-=paid;
        return paid;
    };
    child.heat=heat;
    child.fire=fire;
    child.mist_kg=split(mist_kg);
    child.hot_products_kg=split(hot_products_kg);
    child.lightoff_kg=split(lightoff_kg);
    child.vent_area=split(vent_area);
    child.burn_kg_s=split(burn_kg_s);
    child.plume_w=split(plume_w);
    // Historical oxidation and the original light-off stay on the
    // source. Neither a partial nor a second split emits another pulse.
    child.mist=saturate(child.mist_kg);
    mist=saturate(mist_kg);
    if(share>=1.)fire=heat=0.;
    return child;
}

void Structure::update(const FlightState& f,const SystemsState& sys,const ElasticState& flex,const AirLoads* flow) {
    for(int i=0;i<2;++i)intake_[i]=sys.intake[i].ramp;
    speed_brake_=sys.controls.speed_brake;
    tail_displacement_m_=flex.tail_m;
    pilot_.update(f.nz);
    std::erase_if(strained_,[](const Strained& s){return !s.pressed;});
    for(auto& s:strained_)s.pressed=false;
    progress_crush();
    load(f,flex,flow);
    // The flight clock brings the loads, the lattice has an interval of its
    // own. It answers the mean load over the time since its last solution.
    pending_s_+=fixed_dt;
    for(auto& n:nodes_){
        n.accumulated_load+=n.force*fixed_dt;
        n.force=n.accumulated_load/pending_s_;
    }
    pending_s_=solve(pending_s_,flow!=nullptr,f);
    for(auto& n:nodes_)n.accumulated_load=n.force*pending_s_;
    age_equipment(f);
    refresh();
    feed_fire(f,sys);
}

void Structure::residual(const FlightState& f,const SystemsState& sys,const AirLoads& flow,
                         ElasticAirframe* modes){
    aero_sampled_=false;
    wind_gradient_=flow.gradient;
    // Cut the two root sections in the accelerated frame. During free
    // flight the pressure integral is known, so the intact-wing lift
    // split and nominal store arms are no longer appropriate. Each
    // attached descendant contributes once, including retained engines.
    ElasticState measured{};
    const Vec omega{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    // Contact impulses are already applied to the intersected cells.
    // Feeding the corresponding short ground shock back into the slow
    // aerodynamic mode would treat an impact as sustained wing pressure.
    const Vec accel=f.wow ? f.aero_force/std::max(1.,f.mass_kg):
        Vec{f.acceleration.x,std::clamp(f.nz,-40.,58.)*gravity,f.acceleration.z};
    const Vec angular=f.wow?Vec{}:f.angular_accel;
    for(int id=0;id<part_count;++id){
        const auto& member=parts_[id];
        if(!member.active || member.detached)continue;
        int root=id;
        while(root>Keel && root!=RootL && root!=RootR)root=parts_[root].parent;
        if(root!=RootL && root!=RootR)continue;
        const int side=root-RootL;
        const Vec anchor=spec_.plan.ribs[0].point(side,.4);
        auto& cut=measured.wing[side];
        Vec force=flow.force[id];
        if(engine(id))for(int i=0;i<spec_.engine_count;++i)
            if(id==engine_part(i))force.z-=flow.thrust_n[i];
        Vec moment=flow.moment[id]+(member.center-anchor).cross(force);
        if(wing(id))cut.air_normal_n+=force.y;
        for(int k=0;k<cell_nodes;++k){
            const auto& node=nodes_[begin_[id]+k];
            if(!node.connected)continue;
            const Vec r=node.base-f.mass_center;
            const Vec inertia=(accel+angular.cross(r)+omega.cross(omega.cross(r)))*node.mass;
            // These generalized coordinates describe transverse motion
            // of the reference plane. Chordwise and axial inertia already
            // enter the 3-D truss at the actual depth of each node.
            moment-=(node.base-anchor).cross(Vec{0.,inertia.y,0.});
            force-=inertia;
        }
        cut.load_n+=force.y;
        cut.root_moment_nm+=(side?moment.z:-moment.z);
        cut.torsion_nm+=moment.x;
    }
    auto controls=sys.controls;
    pod_loads(controls.aero);
    controls.aero.tail_normal_n={flow.force[StabL].y,flow.force[StabR].y};
    if(modes)modes->step(f,controls,wing_integrity(),&measured);
    const auto& response=modes?modes->state():measured;
    // distribute_air() uses the per-part flow. The cut moments are a
    // stress check on the same forces, never another external wrench.
    update(f,sys,response,&flow);
    // Free bodies already move each rail by the lattice displacement
    // in frame_rails(). Superimposing the intact-wing shape a second
    // time moves a contact point without a corresponding impulse.
    for(int side=0;side<2;++side)frame_rails(side,{},last_sweep_);
}

void Structure::refresh() {
    // Lines, seals, wiring and flow paths fail with harm done in flight.
    // Wear lowers the strength and by itself opens nothing.
    auto health=[this](int i) {return surface_share(i);};
    const auto wings=wing_integrity();
    const double tail=spec_.elevons()?.5*(wings[0]+wings[1]):
        health(Tail)*(.5*health(StabL)+.5*health(StabR));
    const double fin=parts_[FinR].active?.5*(fin_support(FinL)+fin_support(FinR)):fin_support(FinL);
    effects_={};
    auto& a=effects_.aero;
    a.lift=.231+.3845*(wings[0]+wings[1]);
    a.roll=.5*(health(WingL)+health(WingR));
    a.tail=tail;
    a.fin=fin;
    a.drag=.081*(2.-wings[0]-wings[1])+.097*(1.-health(Nose))+.036*(1.-tail);
    // Exposed cavities add form drag even when a rib is still intact.
    // Effective cavity coefficient is fitted. Wing pressure loss and its
    // corresponding drag are resolved by the spanwise solver.
    for(int id=0;id<Pylon0;++id)if(!wing(id) && !parts_[id].detached){
        for(const auto& cut:openings_[id]){
            if(volumes_[id].strain[MaterialGrid::at(parts_[id],cut.center)]>=1.f)continue;
            a.drag+=.26*std::numbers::pi*cut.radius*cut.radius/spec_.area_m2;
        }
    }
    a.roll_bias=.139*(wings[0]-wings[1]);
    a.yaw_bias=.022*(wings[0]-wings[1]);
    // The residual forebody pressure fit still applies while the nose
    // is connected. Horizontal-panel loss is resolved from its actual
    // area and moment arm by the sectional pass, not by this fit.
    a.pitch_bias=parts_[Nose].detached?0.:.012*(1.-health(Nose));
    for(int i=0;i<spec_.engine_count;++i) {
        // Fractional fatigue at the mounting bolts need not reduce engine
        // performance. Flow-path distortion begins after an elastic margin.
        effects_.engine_health[i]=saturate(1.-std::max(0.,1.-health(engine_part(i))-.003)/.997-.68*parts_[engine_part(i)].fire);
        if(spec_.units[i].paired){
            const auto rows=propeller_load(i);
            effects_.engine_health[i]*=.5*(rows[0]+rows[1]);
        }
    }
    for(int i=0;i<2;++i) {
        effects_.hydro_health[i]=saturate(1.33*health(RootL+i)-.33);
        effects_.leak_kg_s[i]=fuel_tanks(spec_).tank[i].share<=0.?0.:3.2*saturate((.812-health(RootL+i))*1.23);
    }
    effects_.leak_kg_s[2]=5.8*saturate(.79-health(Keel));
    effects_.bus_short=health(Keel)<.32 || health(Nose)<.11;
    for(int i=0;i<spec_.leg_count;++i)effects_.gear_fault|=health(gear_part(i))<.42;
    route_equipment();
    // Actual locks are at the affected bearings in Hinge::drive. Do not
    // introduce a second artificial stick offset on the undamaged side.
}

void Structure::wet_section(int id,double submerged,double h){
    auto& p=parts_.at(id);
    if(p.detached || submerged<=0.)return;
    p.immerse(submerged,h);
}

void FuelSpray::immerse(double submerged,double h){
    const double wash=std::exp(-h*34.*saturate(submerged));
    vented_kg+=mist_kg*(1.-wash);
    mist_kg*=wash;
    mist=saturate(mist_kg);
    hot_products_kg*=wash;
    lightoff_kg*=wash;
    expelled_kg=flash_kg=burn_kg_s=plume_w=0.;
    fire*=wash;
    heat*=std::sqrt(wash);
    if(fire<.001)fire=0.;
}

void Structure::suppress(int engine_id) {
    if(engine_id>=0 && engine_id<spec_.engine_count){
        lines_[engine_id].inhibitor=1.;
        auto& motor=parts_[engine_part(engine_id)];
        motor.vented_kg+=motor.mist_kg;
        motor.mist_kg=motor.hot_products_kg=motor.lightoff_kg=motor.flash_kg=motor.burn_kg_s=0.;
        motor.plume_w=0.;
        motor.fire=motor.mist=0.;
        motor.heat*=.2;
    }
}
unsigned Structure::broken_links() const {
    return static_cast<unsigned>(std::count_if(links_.begin(),links_.end(),[](const Link& l){return l.broken;}));
}
std::vector<Separation> Structure::take_detached() {
    std::vector<Separation> out;
    out.swap(debris_);
    return out;
}
bool Structure::lost() const {
    return section_health(Keel)<.102 || parts_[Tail].detached ||
           (parts_[RootL].detached && parts_[RootR].detached);
}
std::array<double,2> Structure::wing_integrity() const {
    return {section_health(RootL)*(.526+.474*section_health(WingL)),
            section_health(RootR)*(.526+.474*section_health(WingR))};
}
} // namespace aircombat
