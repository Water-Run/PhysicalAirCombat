// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <cmath>
#include <algorithm>

namespace aircombat {
// Public descriptions identify the families. All dynamic coefficients
// below are simulation fits, not certified seat specifications.
EscapeFit fit_for(const Airframe& spec){
    // Early ballistic seat proxy. No sustained rocket or powered
    // righting, and the main bag needs relative airflow to extract.
    // These parameters describe a simulation class, not a certified fit.
    if(spec.id=="J-12")return {"早期弹道座椅 · 拟合",78.,87.,26.,13.6,0.,.66,40.,5.6,.18,.64,.84,1.35,.46,4600.,5400.,1,0.};
    // Cartridge-driven seat family. The mass and drag are simulator
    // proxies. A passive chute still needs flow across the pack.
    if(spec.id=="Lightning-F6")return {"Martin-Baker Mk.4BS · 拟合",87.,89.,28.,14.7,0.,.94,41.,5.5,0.,.64,1.5,1.5,.46,4600.,5400.,2,0.,.5};
    if(spec.id=="Su-15TM")return {"KS-4 · 拟合",89.,87.,31.,14.15,6.8,.91,41.,5.2,.242,3.31};
    if(spec.id=="MiG-29A")return {"K-36DM",106.,91.,34.,16.1,8.7,1.19,45.,5.9,.264,3.82,.39,.65,.15,4877.,5400.,2};
    if(spec.id=="F-15C")return {"ACES II",92.,89.,31.,15.2,7.9,1.03,43.,5.7,.235,3.64,.45,1.25,1.35,4572.,9900.,1};
    if(spec.id=="Mirage-2000-5")return {"Martin-Baker Mk10 · 拟合",87.,89.,28.,14.7,7.1,.94,41.,5.5,.23,3.15};
    if(spec.id=="F-CK-1A")return {"Martin-Baker Mk12 · 拟合",88.,88.,29.,14.8,7.3,.93,40.,5.4,.226,3.12,.416,.65,.18,5800.,6800.,1};
    // Both domestic profiles use a fitted zero-zero seat until an
    // independently supported sequencer fit is available. Position,
    // hood clearance, velocity and crew loads remain aircraft-specific.
    if(spec.id=="J-7G" || spec.id=="J-10A")return {"国产零零型 · 拟合",87.,88.,28.,14.9,7.4,.91,39.,5.2,.224,3.08,.41,.65,.18,5800.,6800.,1};
    if(spec.id=="F-20")return {"Stencel S-III-S · 参考",83.,89.,26.,14.4,6.4,.89,41.,5.6,.22,3.20,.38,.74,.28,6000.,6900.,1};
    return {"通用火箭座椅 · 拟合",87.,89.,28.,14.7,7.1,.94,41.,5.5,.23,3.15};
}
namespace {
// Local guide support is sampled around the modelled seat in body space.
// A radome loss, previous hours or the departing canopy's own mass must
// not silently lower the rocket's impulse or obstruct surviving rails.
bool guides_clear(const AircraftSlot& a,Vec seat,bool hood){
    const auto& nose=a.structure.part(Nose);
    const auto& grid=a.structure.volume(Nose);
    if(!nose.active || nose.detached)return false;
    const double half=std::clamp(nose.half.x*.32,.13,.23);
    const Vec axis=Vec{0.,.988,.153}.normalized();
    Vec last{};
    for(int j=0;j<3;++j){
        Vec point=seat+axis*(hood?.49:-.30+.31*j)+Vec{0.,0.,hood?-.22+.22*j:.18};
        const auto left=point-Vec{half,0.,0.},right=point+Vec{half,0.,0.};
        const auto l=a.structure.material_point(Nose,left);
        const auto r=a.structure.material_point(Nose,right);
        const double rem_l=1.-grid.strain[MaterialGrid::at(nose,left)];
        const double rem_r=1.-grid.strain[MaterialGrid::at(nose,right)];
        if(rem_l<=0. && rem_r<=0.)return false;
        // Model a two-sided runner and an allowed fraction of guide play.
        // Compare the relative displacements, cancelling rigid translation.
        if(!hood){
            const auto delta=(r+l)*.5-point;
            const auto warp=delta-last;
            if((r-l).x<half*1.74 || std::abs((r-l).z)>half*.24 ||
               (j>0 && (warp-axis*warp.dot(axis)).length()>half*.24))return false;
            last=delta;
        }
    }
    return true;
}
}

bool AircraftSlot::escape_ready() const {
    const auto& person=structure.pilot();
    if(escape.phase!=EscapePhase::seated || !escape.fitted || !escape_supported() ||
       person.incapacitated || person.dead)return false;
    // Loss of both supports under the seat leaves no rail to initiate
    // escape. A displaced but supported guide is checked dynamically.
    const auto& part=structure.part(Nose);
    const auto& grid=structure.volume(Nose);
    if(!grid.lost)return true;
    for(double dx:{-.17,.17})for(double dz:{-.09,.19}){
        const auto foot=spec.eye+Vec{dx,-.72,dz};
        if(grid.strain[MaterialGrid::at(part,foot)]<1.f)return true;
    }
    return false;
}

void World::trigger_escape(AircraftSlot& a,bool held){
    auto& e=a.escape;
    if(!a.escape_ready())return;
    if(tick==e.last_press && !held)return;
    if(tick-e.last_press>physics_hz)e.presses=0;
    e.last_press=tick;
    e.presses=held?3:e.presses+1;
    record("escape_handle",a,-1,Nose,e.presses);
    if(e.presses>=3){
        e.presses=0;
        e.phase=EscapePhase::handle;
        e.crew=a.structure.pilot();
    }
}

void World::advance_escape(AircraftSlot& a){
    auto& e=a.escape;
    if(e.phase==EscapePhase::seated){
        if(tick-e.last_press>physics_hz)e.presses=0;
        return;
    }
    const auto fit=fit_for(a.spec);
    const auto frame=a.frame();
    const Vec spot=a.spec.eye+Vec{0.,-.37,.045};
    const auto parent=Motion::flight(a.flight);
    auto at=[&](Vec point){return frame.world(point).added_to(a.geo());};
    auto environment=[&](const EscapeBody& b){
        auto wind=wind_at(mission,b.point,time());
        return Vec{a.initial.wind_east_mps+wind.east,wind.up,-a.initial.wind_north_mps-wind.north};
    };
    auto height=[&](Geo p){return ground.contains(p.lat,p.lon)?ground.surface(p.lat,p.lon):0.;};
    auto move=[&](EscapeBody& body,double mass,double area,Vec extra,double margin){
        if(body.resting)return 0.;
        const auto relative=body.velocity-environment(body);
        const double rho=1.225*std::exp(-std::max(0.,body.point.alt)/8850.);
        const double drag=.5*rho*area*relative.length()/mass;
        // Implicit quadratic drag cannot reverse a fast opening canopy.
        const Vec acceleration=extra-relative*(drag/(1.+drag*fixed_dt));
        body.velocity+=(acceleration-Vec{0.,gravity,0.})*fixed_dt;
        body.point=(body.velocity*fixed_dt).added_to(body.point);
        const double floor=height(body.point)+margin;
        if(body.point.alt<=floor){
            body.point.alt=floor;
            body.resting=true;
        }
        return acceleration.length()/gravity;
    };
    auto separate=[&](double mass,Vec where,Vec impulse,Vec half){
        if(parent.mass<=mass+.001)return false;
        if(!a.structure.release_equipment(Nose,mass))return false;
        if(a.alive()){
            a.dynamics.shed(mass,where,half);
            a.dynamics.impulse(where,-impulse*mass);
        }
        // Publish the same recoil immediately, including the velocity
        // shift from removing a mass away from the old centre of mass.
        auto body=parent;
        body.remove_mass(mass,where,half);
        body.apply(where,frame.world(-impulse*mass));
        body.write_mass(a.flight);
        a.flight.mass_kg=body.mass;
        return true;
    };
    if(e.hood_lost && !e.hood.resting)
        move(e.hood,fit.hood,.87+.45*std::sin(e.time*6.2),{},.21);
    if(e.separated && !e.seat.resting)move(e.seat,fit.chair,.77,{},.4);
    if(e.terminal())return;
    e.time+=fixed_dt;
    if(!e.launched && !a.escape_supported()){
        e.phase=EscapePhase::lost;
        record("crew_lost",a,-1,Nose);
        return;
    }
    if(e.phase==EscapePhase::handle){
        e.handle=saturate(e.handle+fixed_dt*12.);
        if(e.handle<1.)return;
        Vec impulse{0.,10.1,3.03};
        const Vec pivot=a.spec.eye+(a.model()=="H-6N"?Vec{0.,.42,.121}:
            a.model()=="B-52H"?Vec{0.,.51,.044}:Vec{0.,.142,.061});
        if(!guides_clear(a,spot,true) || !separate(fit.hood,pivot,impulse,{.397,.183,.942})){
            e.phase=EscapePhase::jammed;
            record("seat_failed",a,-1,Nose);
            return;
        }
        e.hood_lost=true;
        e.angles={a.flight.roll_deg,a.flight.pitch_deg,a.flight.heading_deg};
        e.hood.point=at(pivot);
        e.hood.velocity=parent.point_velocity(pivot)+frame.world(impulse);
        e.phase=EscapePhase::clearing;
        record("canopy_release",a,-1,Nose,fit.hood);
    }else if(e.phase==EscapePhase::clearing){
        const Vec gap=frame.body(Vec::between(at(spot),e.hood.point));
        if(gap.y<1.62 && std::abs(gap.z)<1.4 && std::abs(gap.x)<.89){
            if(e.hood.resting || e.time>1.){
                e.phase=EscapePhase::jammed;
                record("seat_failed",a,-1,Nose);
            }
            return;
        }
        const Vec impulse=Vec{0.,.988,.153}.normalized()*fit.rail_speed;
        if(!guides_clear(a,spot,false) || !separate(fit.chair+fit.pack,spot,impulse,{.26,.61,.254})){
            e.phase=EscapePhase::jammed;
            record("seat_failed",a,-1,Nose);return;
        }
        e.axis=e.initial_up=frame.world(impulse).normalized();
        e.right=frame.right;
        e.seat.point=at(spot);
        e.seat.velocity=parent.point_velocity(spot)+frame.world(impulse);
        e.person=e.seat;
        e.crew=a.structure.pilot();
        e.injury=e.crew.injury;
        e.launched=true;e.phase=EscapePhase::riding;e.burn=fit.sustain>0.?1.:0.;
        a.input={};a.task.autopilot=false;
        a.avionics.power_down();
        const Vec relative=e.seat.velocity-environment(e.seat);
        const double rho=1.225*std::exp(-std::max(0.,e.seat.point.alt)/8850.);
        e.stabilize=.5*rho*relative.squared()>fit.switch_pa || e.seat.point.alt>fit.barostat_m;
        record("eject",a,-1,Nose,fit.chair+fit.pack,Weapon::none,e.seat.point);
    }else if(e.launched){
        e.chair_time+=fixed_dt;
        const auto air=e.person.velocity-environment(e.person);
        const double speed=air.length();
        const double density=1.225*std::exp(-std::max(0.,e.person.point.alt)/8850.);
        const double q=.5*density*speed*speed;
        const double clearance=e.person.point.alt-height(e.person.point);
        if(!e.separated){
            // Stabilization is continuous, with less authority in thin air.
            const double alignment=saturate((.6+.009*speed)*density/1.225);
            Vec righting=Vec{0.,1.,0.}-e.axis*e.axis.y;
            if(e.axis.y<-.975)righting+=e.right*.18;
            e.axis=(e.axis+righting*(fixed_dt*alignment*fit.righting)).normalized();
            // Integrate the triangular thrust curve exactly, including
            // the fractional final interval at different physics rates.
            const double prior=e.burn;
            e.burn=fit.sustain>0.?saturate(1.-e.chair_time/fit.burn_time):0.;
            const double lift=fit.sustain*(prior*prior-e.burn*e.burn)/fixed_dt;
            e.stability=saturate(e.stability+fixed_dt*(1.71+speed*.006)*(.88+.12*e.axis.y));
            // Slow, low-level launches do not inherit the drag of an
            // inflated stabilizing chute. At speed the drag area grows
            // as the drogue fills. Pitch stabilization is independent.
            const bool timed=fit.timed_drogue_s>=0.;
            if(timed?e.chair_time>=fit.timed_drogue_s:(e.stabilize && e.chair_time>fit.burn_time*.68)){
                const auto fill=std::clamp(speed*density/1.225/28.,timed?0.:.5,4.2);
                e.drogue=saturate(e.drogue+fixed_dt*fill);
            }
            const double area=.486+fit.stabilizer*e.drogue*e.drogue;
            e.load=move(e.seat,fit.chair+fit.pack,area,e.axis*lift,.58);
            e.person=e.seat;
            const double delay=e.stabilize?fit.fast_release:fit.low_release;
            if(!e.seat.resting && e.stability>.73 && lift<=0. && e.chair_time>=delay &&
               q<fit.switch_pa && e.person.point.alt<fit.barostat_m){
                e.separated=true;
                e.release_time=e.chair_time;
                e.drogue=0.;
                e.person.velocity+=e.axis*1.4;
                e.seat.velocity-=e.axis*(1.4*fit.pack/fit.chair);
                e.phase=EscapePhase::opening;
                record("seat_release",a,-1,Nose,q,Weapon::none,e.person.point);
            }
        }else{
            // A passive chute needs a trailing flow. Rising straight up
            // pushes it back into the pack until the trajectory turns.
            const double into_pack=std::max(0.,air.dot(e.axis));
            const double trailing=fit.extraction_speed>0.?speed:
                std::sqrt(std::max(0.,air.squared()-into_pack*into_pack));
            e.line=std::min(fit.lines,e.line+fixed_dt*(fit.extraction_speed+trailing));
            if(e.line>=fit.lines){
                // Reefing and the finite line extension limit the area that
                // can bear load before the suspended mass slows down.
                const double limit=std::sqrt(8.2*fit.pack*gravity/std::max(1.,q*fit.canopy));
                const auto confined=e.chair_time<fit.reef_delay+(e.release_time-fit.low_release);
                const double fill=std::clamp((5.6+speed)*density/1.225,2.,38.);
                e.inflation=saturate(std::min({limit,confined?.30:1.,e.inflation+fixed_dt*fill/15.}));
                if(e.phase==EscapePhase::opening && e.inflation>=.96){
                    e.phase=EscapePhase::canopy;
                    record("parachute",a,-1,Nose,clearance,Weapon::none,e.person.point);
                }
            }
            const double area=.545+fit.canopy*e.inflation*e.inflation;
            e.load=move(e.person,fit.pack,area,{},.88);
            e.opening_load=std::max(e.opening_load,e.load);
        }
        e.peak=std::max(e.peak,e.load);
        e.crew.update(e.load);
        const double excess=std::max(0.,e.load-13.);
        e.injury+=fixed_dt*excess*excess*.014;
        e.crew.injury=std::max(e.crew.injury,saturate(e.injury));
        e.crew.exposure_step(0.,0.);
        if(e.person.resting){
            const auto v=e.person.velocity;
            e.touchdown=std::sqrt(v.y*v.y+.19*(v.x*v.x+v.z*v.z));
            e.wet=height(e.person.point)<=0.;
            const double impact=.5*fit.pack*e.touchdown*e.touchdown;
            const double absorption=fit.pack*gravity*(e.wet?7.4:5.2)*std::max(.0,1.-e.injury);
            // Recovery status and physical condition are separate. The
            // restraint model already has its own energy allowance.
            e.crew.trauma(impact/fit.pack);
            e.injury=e.crew.injury;
            const bool survived=!e.crew.dead && e.separated && impact<absorption;
            e.phase=survived?EscapePhase::landed:EscapePhase::lost;
            e.person.velocity={};
            record(survived?"crew_safe":"crew_lost",a,-1,Nose,e.touchdown,Weapon::none,e.person.point);
        }
    }
}
} // namespace aircombat
