// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <string_view>

// Gas cycle of a jet engine: what one kilogram of core air yields in thrust
// and what fuel it takes. Airflow is not needed for either, so the thrust map
// and this cycle together give the fuel flow at any speed, height and power.
//
// One set of assumptions serves the whole fleet. Component efficiency rises
// with the year of the design. No engine has a coefficient of its own.
namespace aircombat::cycle {

inline constexpr double gas=287.05,fuel_heat=43.1e6*.985;
// Enthalpy and entropy of air with a specific heat of 950+0.19 T, J/(kg K).
inline constexpr double c0=950.,c1=.19;
inline double enthalpy(double t){return c0*t+.5*c1*t*t;}
inline double entropy(double t){return c0*std::log(t)+c1*t;}
inline double heated(double h){return (std::sqrt(c0*c0+2.*c1*std::max(1.,h))-c0)/c1;}
// Temperature after a pressure ratio, by polytropic steps of the same gas.
inline double squeezed(double t,double log_ratio,double efficiency=1.){
    const double target=entropy(t)+gas*log_ratio/efficiency;
    double out=t*std::exp(gas*log_ratio/efficiency/(c0+c1*t));
    for(int i=0;i<5;++i)out=std::max(30.,out-(entropy(out)-target)/(c0/out+c1));
    return out;
}
// Log of the pressure ratio that a temperature change is worth.
inline double pressed(double from,double to){return (entropy(to)-entropy(from))/gas;}

struct Plant {
    double pressure_ratio,turbine_k,bypass;
    int spools,year;
    bool augmented;
    double fan=1.; // fan pressure ratio, solved by match()
    double efficiency()const{return .86+.06*std::clamp((year-1950)/50.,0.,1.1);}
    double cooling()const{return .7*std::clamp((turbine_k-1250.)/2200.,0.,.25);}
    // An afterburner behind a fan burns in both streams, so they mix first.
    bool mixed()const{return bypass>0. && (augmented || bypass<=1.2);}
};

struct Point {
    double thrust=0.;   // N per kg/s of core air
    double fuel=0.;     // kg per kg of core air
    double jet_k=0.,jet_mps=0.,jet_log=0.; // stream that reaches an afterburner
    double core_log=0.,fan_log=0.; // total pressure over ambient, logs
    double core_mps=0.,fan_mps=0.;
    double consumption()const{return thrust>0.?fuel/thrust:0.;} // kg/(N s)
};

inline constexpr double still_k=288.15;
// Losses shared by all: inlet, combustor, afterburner duct, nozzle, shaft.
inline constexpr double inlet_loss=.015,burner_loss=.05,duct_loss=.06,mixing_loss=.02,nozzle=.98,shaft=.99;

// Turbine temperature that holds a core speed, as a share of the rating.
inline double holding(double n){return .5+.5*n*n*n;}
// Share of the design airflow at a corrected core speed. The turbine inlet
// vanes are choked, so the flow follows compressor delivery pressure over the
// root of the gas temperature. A high-pressure engine loses flow faster.
// lift is the temperature rise of the compressor over its inlet temperature.
inline double breathing(double lift,double n){
    n=std::clamp(n,0.,1.15);
    return std::pow((1.+lift*n*n)/(1.+lift),3.15)/std::sqrt(holding(n));
}

inline Point solve(const Plant& e,double mach,double air_k,double n=1.){
    Point out;
    const double speed=mach*std::sqrt(1.4*gas*air_k),eta=e.efficiency();
    const double face=heated(enthalpy(air_k)+.5*speed*speed);
    const double ram=pressed(air_k,face)+(mach>0.?std::log(1.-inlet_loss):0.);
    // Blade speed fixes the work. In cold air the control holds the corrected
    // speed, which lowers the shaft speed and the turbine temperature.
    const double cold=std::min(1.,face/still_k),square=n*n*cold;
    const double core_work=square*(enthalpy(squeezed(still_k,std::log(e.pressure_ratio),eta))-enthalpy(still_k));
    const double fan_work=e.bypass>0.?square*(enthalpy(squeezed(still_k,std::log(e.fan),eta))-enthalpy(still_k)):0.;
    const double delivery=heated(enthalpy(face)+core_work);
    const double gas_k=e.turbine_k*cold*holding(n);
    const double bled=e.cooling();
    out.fuel=std::max(0.,1.03*(enthalpy(gas_k)-enthalpy(delivery))/fuel_heat*(1.-bled));
    const double need=(core_work+e.bypass*fan_work)/shaft;
    const double hot=1.-bled+out.fuel,all=1.+out.fuel;
    // Half the work is taken before the cooling air has joined the stream.
    const double middle=enthalpy(gas_k)-.5*need/hot;
    if(middle<enthalpy(air_k))return out;
    const double middle_k=heated(middle);
    const double joined=heated((hot*middle+bled*enthalpy(delivery))/all);
    const double end=enthalpy(joined)-.5*need/all;
    if(end<enthalpy(air_k))return out;
    const double end_k=heated(end);
    out.core_log=ram+eta*pressed(face,delivery)+std::log(1.-burner_loss)
        +pressed(gas_k,middle_k)/eta+pressed(joined,end_k)/eta;
    const double fan_k=heated(enthalpy(face)+fan_work);
    out.fan_log=ram+eta*pressed(face,fan_k)+std::log(1.-mixing_loss);
    const auto stream=[&](double k,double log_ratio){
        return nozzle*std::sqrt(std::max(0.,2.*(enthalpy(k)-enthalpy(squeezed(k,-std::max(0.,log_ratio))))));
    };
    const double duct=std::log(1.-(e.augmented?duct_loss:e.mixed()?mixing_loss:0.));
    if(e.mixed()){
        const double total=all+e.bypass;
        const double blend=std::log((all*std::exp(out.core_log)+e.bypass*std::exp(out.fan_log))/total);
        out.jet_k=heated((all*end+e.bypass*enthalpy(fan_k))/total);
        out.jet_log=blend+duct;
        out.jet_mps=stream(out.jet_k,out.jet_log);
        out.thrust=total*out.jet_mps-(1.+e.bypass)*speed;
    }else{
        out.jet_k=end_k;
        out.jet_log=out.core_log+duct;
        out.jet_mps=stream(end_k,out.jet_log);
        out.fan_mps=e.bypass>0.?stream(fan_k,out.fan_log):0.;
        out.thrust=all*out.jet_mps+e.bypass*out.fan_mps-(1.+e.bypass)*speed;
    }
    out.core_mps=out.jet_mps;
    return out;
}

// A fan is matched to its core. Streams that mix must meet at one pressure.
// Separate streams give the most thrust near a velocity ratio of 0.8, and a
// transport engine is matched in cruise.
inline void match(Plant& e){
    if(e.bypass<=0.){e.fan=1.;return;}
    double low=1.02,high=std::min(6.,std::pow(e.pressure_ratio,.75));
    for(int i=0;i<40;++i){
        e.fan=.5*(low+high);
        const auto p=!e.mixed()?solve(e,.8,218.8):solve(e,0.,still_k);
        // A fan that takes more than the turbine can give leaves no jet.
        const bool strong=p.jet_k<=0. || (e.mixed()?p.fan_log>p.core_log:p.fan_mps>.8*p.core_mps);
        (strong?high:low)=e.fan;
    }
}

class Map {
public:
    static constexpr int machs=18,airs=6,powers=8;
    static constexpr double mach_step=.2,air_low=200.,air_step=25.,power_low=.58,power_step=.06;
    Map()=default;
    explicit Map(const Plant& plant):plant_(plant){
        const double lift=squeezed(still_k,std::log(plant.pressure_ratio),plant.efficiency())/still_k-1.;
        for(int m=0;m<machs;++m)for(int a=0;a<airs;++a){
            const auto full=solve(plant,m*mach_step,air_low+a*air_step);
            auto& cell=cells_[m][a];
            // Past the speed where the cycle still makes dry thrust the last
            // usable point stands in.
            if(full.thrust<=.1*still_thrust(plant) && m>0){cell=cells_[m-1][a];continue;}
            cell.burn=full.fuel/std::max(1.,full.thrust);
            cell.thrust=full.thrust;cell.fuel=full.fuel;cell.jet_k=full.jet_k;cell.jet_mps=full.jet_mps;cell.jet_log=full.jet_log;
            for(int k=0;k<powers;++k){
                const double n=power_low+k*power_step,flow=breathing(lift,n);
                const auto part=solve(plant,m*mach_step,air_low+a*air_step,n);
                cell.share[k]=flow*part.thrust/full.thrust;
                cell.part[k]=flow*part.fuel/full.fuel;
            }
        }
    }
    const Plant& plant()const{return plant_;}
    struct Dry { double burn,thrust,fuel,jet_k,jet_mps,jet_log,part; };
    // share: thrust now over full dry thrust in the same air.
    Dry dry(double mach,double air_k,double share)const{
        const double x=std::clamp(mach/mach_step,0.,machs-1.001),y=std::clamp((air_k-air_low)/air_step,0.,airs-1.001);
        const int m=int(x),a=int(y);
        Dry out{};
        for(int i=0;i<2;++i)for(int j=0;j<2;++j){
            const auto& c=cells_[m+i][a+j];
            const double w=(i?x-m:1.-x+m)*(j?y-a:1.-y+a);
            out.burn+=w*c.burn;out.thrust+=w*c.thrust;out.fuel+=w*c.fuel;
            out.jet_k+=w*c.jet_k;out.jet_mps+=w*c.jet_mps;out.jet_log+=w*c.jet_log;out.part+=w*part(c,share);
        }
        return out;
    }
private:
    struct Cell { double burn{},thrust{},fuel{},jet_k{},jet_mps{},jet_log{};std::array<double,powers> share{},part{}; };
    static double still_thrust(const Plant& e){return solve(e,0.,still_k).thrust;}
    static double part(const Cell& c,double share){
        if(share<=c.share[0])return c.part[0];
        for(int k=1;k<powers;++k)if(share<=c.share[k]){
            const double t=(share-c.share[k-1])/std::max(1.e-9,c.share[k]-c.share[k-1]);
            return std::lerp(c.part[k-1],c.part[k],t);
        }
        return c.part[powers-1]*share/std::max(1.e-9,c.share[powers-1]);
    }
    Plant plant_{};
    std::array<std::array<Cell,airs>,machs> cells_{};
};

// Fuel flow in kg/s. full is the dry thrust at full speed in this air, dry the
// part of it in use and total the thrust with the afterburner, newtons. The
// core burns more than it needs for that thrust while the shafts speed up.
inline double consumed(const Map& map,double mach,double air_k,double full,double dry,double total,double surplus=1.){
    if(full<=0.)return 0.;
    const auto at=map.dry(mach,air_k,dry/full);
    double flow=at.burn*full*at.part*surplus;
    if(total>dry*1.0001){
        // The extra thrust fixes the jet speed, that the jet temperature, and
        // that the heat added behind the turbine. Heating a stream at Mach
        // 0.25 costs pressure, about 88 % of the fuel burns, and 8 % of the
        // stream cools the liner and the nozzle without being heated.
        const auto& e=map.plant();
        const double core=full/at.thrust;           // kg/s
        const double own=e.mixed()?e.bypass:0.;
        const double stream=core*(1.+own+at.fuel);
        const double before=at.jet_mps;
        // No more fuel burns than the oxygen left behind the turbine allows.
        const double most=std::max(0.,core*(.068*(1.+own)-at.fuel));
        constexpr double liner=.08;
        double added=0.,hot=at.jet_k;
        for(int i=0;i<8;++i){
            const double mean=(stream*before+(total-dry))/(stream+added);
            const double after=(mean-liner*before)/(1.-liner);
            const double lost=std::max(.2,at.jet_log-.044*(hot/at.jet_k-1.));
            const double weaker=(1.-std::exp(-.25*std::max(.2,at.jet_log)))/(1.-std::exp(-.25*lost));
            hot=at.jet_k*after*after/(before*before)*weaker;
            added=std::min(most,(1.-liner)*stream*std::max(0.,1.06*(enthalpy(hot)-enthalpy(at.jet_k)))/(43.1e6*.88));
        }
        flow+=added;
    }
    return flow;
}

// Cycle of an engine in the fleet, built on first use.
const Map* map(std::string_view id);

} // namespace aircombat::cycle
