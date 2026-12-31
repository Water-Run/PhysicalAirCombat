// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/bench.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
constexpr double gas=287.05,gamma=1.4,sea_pa=101325.,sea_k=288.15;
constexpr double tropopause_m=11000.,lapse=.0065,cold_k=216.65;
const double exponent=gravity/(gas*lapse);
const double tropopause_pa=sea_pa*std::pow(cold_k/sea_k,exponent);

double standard_k(double metres){return metres<tropopause_m?sea_k-lapse*metres:cold_k;}
double standard_pa(double metres){
    if(metres<tropopause_m)return sea_pa*std::pow(standard_k(metres)/sea_k,exponent);
    return tropopause_pa*std::exp(-gravity*(metres-tropopause_m)/(gas*cold_k));
}
double pressure_altitude(double pa){
    if(pa>tropopause_pa)return (sea_k-sea_k*std::pow(pa/sea_pa,1./exponent))/lapse;
    return tropopause_m+gas*cold_k/gravity*std::log(tropopause_pa/pa);
}
} // namespace

EngineBench::EngineBench(const std::string& model_root,std::string_view aircraft):spec_(airframe(aircraft)){
    Start start;
    start.aircraft=std::string(aircraft);
    start.starting_power=spec_.shafts()?.3:0.;
    start.tas_mps=std::min(170.,spec_.reference_speed);
    rig_=std::make_unique<Dynamics>(model_root,start);
    state_=rig_->state();
    casing_=2.*Structure(spec_).part(engine_part(0)).half.x;
    // Read the governed range off the engine itself. The dial then shows
    // speeds this type can hold, not a percentage of a guessed maximum.
    settle(1.);
    limit_=engine().n2;
    settle(0.);
    idle_=engine().n2;
    ticks_=0;
}

void EngineBench::settle(double speed){
    BenchSetting setting;
    setting.speed=speed;
    const int window=std::max(1,int(1./fixed_dt));
    for(int second=0;second<150;++second){
        const auto before=engine();
        for(int i=0;i<window;++i)step(setting);
        if(std::abs(engine().n2-before.n2)+std::abs(engine().n1-before.n1)<1.e-4)break;
    }
}

void EngineBench::step(const BenchSetting& setting){
    const double altitude=std::clamp(setting.altitude_m,0.,ceiling_m());
    const double pa=standard_pa(altitude);
    const double kelvin=std::max(180.,standard_k(altitude)+std::clamp(setting.warm_c,-40.,40.));
    const double sound=std::sqrt(gamma*gas*kelvin);
    const double mach=std::clamp(setting.mach,least_mach(),most_mach());
    const double speed=mach*sound;
    cell_.altitude_m=altitude;
    cell_.static_air_c=kelvin-273.15;
    cell_.static_pressure_pa=pa;
    cell_.sound_mps=sound;
    cell_.tas_mps=speed;
    cell_.mach=mach;
    // A loss of total pressure ahead of the compressor puts its face at the
    // higher pressure altitude, at an unchanged Mach number and temperature.
    // Thrust and fuel flow then follow the same maps as in flight.
    // A propeller shares that air with its core, so it has no such dial.
    const double face=pa*(spec_.shafts()?1.:std::clamp(setting.recovery,.6,1.));
    state_.altitude_m=pressure_altitude(face);
    state_.static_pressure_pa=face;
    state_.static_air_c=cell_.static_air_c;
    state_.sound_mps=sound;
    state_.agl_m=1000.;
    state_.p_rad_s=state_.q_rad_s=state_.r_rad_s=0.;
    const auto approach=[](double value,double goal,double rate){
        return value+std::clamp(goal-value,-rate*fixed_dt,rate*fixed_dt);
    };
    // Same light-up interlock and nozzle schedule as the throttle quadrant.
    const double dry=std::clamp(setting.speed,0.,1.);
    const bool ready=spec_.units[0].augmented && dry>=.999 && engine().n2>96.;
    const double wet=ready?std::clamp(setting.reheat,0.,1.):0.;
    reheat_=approach(reheat_,wet,wet>0.?1.25:5.);
    auto& command=controls_.engines[0];
    command.cutoff=false;
    command.starter=false;
    command.power=dry+(ready?reheat_:0.);
    // The cell feeds the engine from its own supply.
    state_.tanks_kg.fill(1000.);
    rig_->residual_engine(0,state_,controls_,{0.,0.,-speed},face/(gas*kelvin));
    ++ticks_;
}

void EngineBench::run(const BenchSetting& setting,double seconds){
    pending_+=std::clamp(seconds,0.,1.);
    while(pending_>=fixed_dt){
        step(setting);
        pending_-=fixed_dt;
    }
}

} // namespace aircombat
