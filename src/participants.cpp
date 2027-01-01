// SPDX-License-Identifier: GPL-3.0-or-later
#include "participants.hpp"
#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace aircombat {
void Participant::configure(Mission& m)const{
    m.aircraft=aircraft;
    m.loadout=loadout;
    m.fuel=fuel;
    m.fit=fit;
    m.center_tank=center_tank;
    m.wing_tanks=wing_tanks;
    m.gun_belts=gun_belts;
    m.external_fuel=external_fuel;
}

void Mission::validate_participants(){
    if(participants.empty())return;
    const bool formation=scenario==Scenario::formation;
    const bool exercise=scenario==Scenario::bvr || scenario==Scenario::formation_bvr || scenario==Scenario::acm;
    if(players!=1 || test.kind!=TestConditions::Kind::off || (!formation && !air_encounter(scenario)) ||
       (airborne && !airborne->location && !formation && scenario!=Scenario::duel))
        throw std::invalid_argument("Custom participants require a local air mission");
    if(participants.size()<2 || participants.size()>8 || participants.front().team!=0)
        throw std::invalid_argument("Expected 2 to 8 participants with a team 0 lead");
    bool opponent_present=false;
    for(size_t i=0;i<participants.size();++i){
        const auto& plan=participants[i];
        const auto& spec=airframe(plan.aircraft);
        if(plan.team<0 || plan.team>1 || (formation && plan.team!=0))
            throw std::invalid_argument("Invalid participant team");
        if(plan.control!=Control::computer && (i || plan.control!=Control::pilot || !spec.player))
            throw std::invalid_argument("Only a flyable first participant can be the local pilot");
        if(exercise && (spec.role==Role::liner || spec.role==Role::transport))
            throw std::invalid_argument("Air exercise excludes airliners and transports");
        const auto inside=[](std::optional<double> x,double a,double b){return !x || (*x>=a && *x<=b);};
        if(plan.loadout<0 || plan.loadout>3 || !inside(plan.fuel,0.,1.) || !inside(plan.external_fuel,0.,1.) ||
           !inside(plan.speed_mps,105.,405.) || !inside(plan.right_m,-12500.,12500.) ||
           !inside(plan.trail_m,-12500.,12500.) || !inside(plan.up_m,-3000.,3000.))
            throw std::invalid_argument("Invalid participant start or load");
        if(plan.fit)for(int k=0;k<max_stations;++k){
            const auto store=(*plan.fit)[k];
            if(store!=Weapon::none && (k>=spec.station_count() || !Avionics::accepts(spec,k,store)))
                throw std::invalid_argument("Incompatible participant station");
        }
        if(plan.center_tank!=Weapon::none && !Avionics::accepts(spec,spec.center_index(),plan.center_tank))
            throw std::invalid_argument("Incompatible participant centre tank");
        for(int k=0;k<2;++k)if(plan.wing_tanks[k]!=Weapon::none &&
            (spec.center_index()==spec.station_count() || !Avionics::accepts(spec,spec.station_count()+k,plan.wing_tanks[k])))
            throw std::invalid_argument("Incompatible participant wing tank");
        opponent_present|=plan.team==1;
    }
    if(!formation && !opponent_present)throw std::invalid_argument("An air encounter requires two teams");
    // The first member supplies compatibility fields for departure and
    // instrument callers. No global equipment propagates to another slot.
    participants.front().configure(*this);
}

std::vector<ParticipantStart> participant_starts(const Mission& m,const Departure& first,
                                                 Terrain& ground,Scenery& scene){
    const auto& start=m.airborne;
    const auto gap=start?start->separation:
        m.scenario==Scenario::duel?(m.original_duel?5025.:5750.):
        m.scenario==Scenario::acm?1725.:m.scenario==Scenario::intercept?22500.:32000.;
    const auto lateral=start?start->lateral:145.;
    const auto trail=start?start->trail:154.;
    const auto step=start?start->step:9.;
    std::array<int,2> leaders{-1,-1},counts{};
    std::vector<ParticipantStart> result;
    result.reserve(m.participants.size());
    for(const auto& p:m.participants){
        const int team=p.team;
        const int n=counts[team]++;
        const int leader=leaders[team];
        const auto heading=wrap_deg(first.heading+180.*team);
        const auto& model=airframe(p.aircraft);
        const double cruise=start?std::min(start->speed,model.reference_speed*1.48):
            std::min(team?175.:170.,model.reference_speed*1.058);
        const double speed=p.speed_mps.value_or(cruise);
        Geo anchor=first.point;
        if(leader>=0)anchor=result[leader].point;
        else{
            leaders[team]=int(result.size());
            if(team){
                const Frame forward(first.heading,0.,0.);
                anchor=forward.world({start?start->offset:475.,170.,-gap}).added_to(result.front().point);
            }
        }
        const int row=(n+1)/2;
        const int side=n%2?1:-1;
        const Vec station{p.right_m.value_or(row*side*lateral),p.up_m.value_or(row*side*step),
                          p.trail_m.value_or(row*trail)};
        const auto point=Frame(heading,0.,0.).world(station).added_to(anchor);
        if(!ground.contains(point.lat,point.lon))
            throw std::invalid_argument("Participant outside map at slot "+std::to_string(result.size()));
        Mission route=m;
        p.configure(route);
        auto& path=route.airborne.emplace();
        path.location=point;path.heading=heading;path.height=point.alt;
        path.speed=speed;path.sea_level=true;path.fixed_altitude=true;
        if(!departure(route,ground,&scene).allowed())
            throw std::invalid_argument("Insufficient participant clearance at slot "+std::to_string(result.size()));
        result.push_back({point,heading,speed,leader,station});
    }
    return result;
}

std::vector<ParticipantStart> mapped_starts(const Mission& mission,const Departure& first,
                                            Terrain& ground,Scenery& scene){
    if(!mission.airborne || !mission.airborne->location)return {};
    if(!mission.participants.empty())return participant_starts(mission,first,ground,scene);
    const auto mode=mission.scenario;
    if(mode!=Scenario::formation && !air_encounter(mode))return {};
    // Keep the original preset's member order and right/up/aft geometry.
    // Use a temporary position list only. The original mission still owns
    // each slot's equipment, control, callsign and behaviour.
    auto layout=mission;
    auto append=[&](const std::string& model,int team,double right,double up,double trail){
        auto& p=layout.participants.emplace_back();
        p.aircraft=model;p.team=team;
        p.right_m=right;p.up_m=up;p.trail_m=trail;
    };
    append(mission.aircraft,0,0.,0.,0.);
    if(mode==Scenario::formation || paired_encounter(mode))
        append(mission.wingman,0,147.,8.,150.);
    if(mode==Scenario::formation)append(mission.opponent,0,-163.,2.,190.);
    if(air_encounter(mode)){
        append(mission.opponent,1,0.,0.,0.);
        if(paired_encounter(mode)){
            const bool pair=mode==Scenario::formation_bvr;
            const auto& other=mission.opposing_wingman.empty()?mission.wingman:mission.opposing_wingman;
            // This member's axes point along the second leader's course.
            append(other,1,mission.airborne->offset-(pair?328.:-545.),pair?8.:-100.,pair?150.:300.);
        }
    }
    return participant_starts(layout,first,ground,scene);
}

void check_spawn_clearance(const std::vector<std::unique_ptr<AircraftSlot>>& slots){
    // Reject only actual overlaps. The bounding sphere is a cheap
    // rejection test, never the contact surface for close formations.
    std::vector<std::vector<SkinCell>> skins(slots.size());
    auto skin=[&](size_t i)->const std::vector<SkinCell>&{
        const auto& a=*slots[i];
        if(skins[i].empty())skins[i]=collision_skin(a.structure,a.flight,a.systems.state().controls.gear);
        return skins[i];
    };
    for(size_t i=0;i<slots.size();++i)for(size_t j=0;j<i;++j){
        const auto& a=*slots[i];const auto& b=*slots[j];
        const double bound=std::hypot(a.spec.span_m,a.spec.length_m)+std::hypot(b.spec.span_m,b.spec.length_m);
        if(Vec::between(a.geo(),b.geo()).squared()>bound*bound)continue;
        const auto own=Motion::flight(a.flight),other=Motion::flight(b.flight);
        for(const auto& x:skin(i))for(const auto& y:skin(j)){
            const auto hit=intersect(own,x,other,y,0.);
            if(hit && hit->depth>1.e-6)
                throw std::invalid_argument("Initial overlap at slots "+std::to_string(j)+" and "+std::to_string(i));
        }
    }
}

namespace {
const char* solid_name(int part){
    switch(SolidKind(part)){
    case SolidKind::deck:case SolidKind::pier:case SolidKind::rail:return "bridge";
    case SolidKind::hangar:return "hangar";
    case SolidKind::light:return "light mast";
    case SolidKind::tower:return "tower";
    case SolidKind::sign:return "sign";
    case SolidKind::track:case SolidKind::rail_pier:case SolidKind::rail_post:case SolidKind::platform:return "railway";
    default:return "building";
    }
}
// Hulls from Scenery::nearby are upright and relative to the queried point.
void reject_overlap(const Motion& body,const std::vector<SkinCell>& cells,const std::vector<SkinCell>& solids,
                    const std::string& who){
    const Motion fixed{body.pos,Frame(0.,0.,0.),{},{},{1.e30,1.e30,1.e30},1.e30};
    for(const auto& x:cells)for(const auto& y:solids){
        const auto hit=intersect(body,x,fixed,y,0.);
        if(hit && hit->depth>1.e-6)
            throw std::invalid_argument("Trial overlap of "+who+" with "+solid_name(y.bounds.part));
    }
}
}

void check_trial_clearance(const std::vector<std::unique_ptr<AircraftSlot>>& slots,Scenery& scene){
    std::vector<SkinCell> solids;
    for(size_t i=0;i<slots.size();++i){
        const auto& a=*slots[i];
        scene.nearby(a.geo(),std::hypot(a.spec.span_m,a.spec.length_m)*.751+.57,solids);
        if(solids.empty())continue;
        reject_overlap(Motion::flight(a.flight),collision_skin(a.structure,a.flight,a.systems.state().controls.gear),
                       solids,"aircraft "+std::to_string(i));
    }
}

void check_trial_bodies(const Mission& m,Geo lead,double heading,Scenery& scene){
    if(m.test.kind<TestConditions::Kind::cannon)return;
    const auto path=m.test.path(airframe(m.aircraft));
    const Frame course(heading,0.,0.);
    // The body flies nose first along its path relative to the aircraft.
    const Vec ahead=course.world(path.velocity).normalized();
    const Vec level=std::abs(ahead.y)>.99?Vec{1.,0.,0.}:Vec{0.,1.,0.};
    const Vec right=ahead.cross(level).normalized(),up=right.cross(ahead);
    auto half=Avionics::envelope(path.model);
    half={std::max(half.x,.01),std::max(half.y,.01),std::max(half.z,.01)};
    SkinCell cell;
    for(int bit=0;bit<8;++bit)
        cell.point[bit]=right*((bit&1)?half.x:-half.x)+up*((bit&2)?half.y:-half.y)+ahead*(((bit&4)?-half.z:half.z)-Avionics::axial_offset(path.model));
    cell.fit(0);
    std::vector<SkinCell> solids;
    for(const auto& shift:m.test.pattern()){
        const auto start=course.world(path.start+shift).added_to(lead);
        scene.nearby(start,half.length()+1.,solids);
        if(!solids.empty())
            reject_overlap({start,Frame(0.,0.,0.),{},{},{1.,1.,1.},1.},{cell},solids,"test body");
    }
}
} // namespace aircombat
