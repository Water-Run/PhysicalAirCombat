// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat::audio {

// All quantities are simulator measurements or fits. Energy is sampled
// passively: neither the filter nor the listener alters the simulation.
struct Medium {
    double pressure_pa=101325.,temperature_k=288.15,humidity=.5,c=340.3;
    double density=1.225,impedance=416.87;

    static Medium local(double pa,double temperature_c,double rh,double speed_mps) {
        Medium air;
        air.pressure_pa=std::clamp(pa,0.,130000.);
        air.temperature_k=std::clamp(temperature_c+273.15,170.,350.);
        air.humidity=saturate(rh);
        air.c=std::clamp(speed_mps,240.,400.);
        const double t=air.temperature_k-273.15;
        const double vapour=std::min(air.pressure_pa,air.humidity*611.2*std::exp(17.67*t/(243.5+t)));
        air.density=((air.pressure_pa-vapour)/287.05+vapour/461.5)/air.temperature_k;
        air.impedance=air.density*air.c;
        return air;
    }
    // RMS pressure for the same radiated acoustic intensity scales with
    // sqrt(rho*c). The range-dependent high-frequency loss is a fitted
    // relaxation approximation, not a laboratory absorption standard.
    double radiation()const{return std::sqrt(std::max(0.,impedance)/416.87);}
    double cutoff(double metres)const{
        const double dry=1.+.86*std::pow(1.-humidity,2.);
        const double thin=101325./std::max(4500.,pressure_pa);
        return 18300./std::sqrt(1.+.0055*std::max(0.,metres)*dry*thin);
    }
};

struct InletField {
    double relative_mach=0.,pass_hz=0.,blade=0.,shock=0.;
};

// The relative tip sees both shaft rotation and axial flow. The shallow
// actuator-disc model bounds intake acceleration; it is not a duct CFD
// solution. Supersonic leading edges can develop a nonuniform shock train
// whose period is a complete revolution rather than one blade passage.
inline InletField inlet_field(const JetRotor& fan,const Medium& air,double n1,
                              double tas,double thrust,double aft,bool inside){
    if(fan.blades<=0 || n1<=0. || air.density<=0.)return {};
    constexpr auto pi=std::numbers::pi;
    const double area=.25*pi*fan.fan_m*fan.fan_m;
    const double drive=.8*std::max(0.,thrust)/(air.density*area);
    const double axial=std::min(.52*air.c,.5*(tas+std::sqrt(tas*tas+2.*drive)));
    const double hz=n1*fan.low_hz;
    const double tip=pi*fan.fan_m*hz;
    const double mach=std::hypot(tip,axial)/air.c;
    const double inlet=saturate((.24-aft)/1.24);
    const double cone=inlet*inlet*(3.-2.*inlet);
    const double loading=saturate(tip/air.c);
    const double growth=saturate((mach-1.)/.17);
    const double pulse=growth*growth*(3.-2.*growth);
    const double front=(.065+.935*cone)*(inside?.43:1.);
    return {mach,hz*fan.blades,loading*(.22+.72*front),1.88*front*pulse};
}

struct Resonance {
    double hz=0.,loss_per_s=0.,elastic_j=0.,friction_j=0.;
};

// Equivalent cantilever. The surviving extent, material and mass set a
// bending mode. A hollow section has a smaller effective radius of gyration
// than a solid block occupying the same bounds. Ductility and the yielded
// fraction set the loss factor. Absolute radiation efficiency is fitted.
inline Resonance bending_mode(SectionMaterial material,Vec half,double kg,
                              double work_j,double opened_m2=0.,double plastic=0.,double liquid_kg=0.) {
    if(!(kg>0. && work_j>0. && material.young>0. && material.density>0. && material.yield>0.))return {};
    std::array<double,3> axes{2.*half.x,2.*half.y,2.*half.z};
    std::sort(axes.begin(),axes.end());
    const auto [depth,width,length]=axes;
    if(!(depth>0. && width>0. && length>0.))return {};
    const double fill=std::clamp(kg/(material.density*depth*width*length),.0001,1.);
    const double damage=saturate(std::max(0.,opened_m2)/(length*width)+plastic);
    const double radius=depth*std::sqrt(fill/12.);
    const double c_solid=std::sqrt(material.young/material.density);
    const double base=(1.875104*1.875104)/(2.*std::numbers::pi)*c_solid*radius/(length*length);
    // Contents move with the low-order bending mode. Only metal is able
    // to store recoverable elastic work or set the effective gauge.
    const double loading=kg/(kg+std::max(0.,liquid_kg));
    const double hz=std::clamp(base*std::sqrt(std::max(.05,1.-damage)*loading),.25,5400.);
    const double limit=.5*material.yield*material.yield/material.young*kg/material.density;
    const double fraction=std::clamp(.5*material.yield/material.young/
        (.5*material.yield/material.young+material.ductility),.003,.35);
    const double elastic=std::min(limit,work_j*fraction)*(1.-.85*damage);
    const double zeta=std::clamp(.009+.31*material.ductility+.078*damage,.012,.24);
    return {hz,2.*std::numbers::pi*hz*zeta,elastic,std::max(0.,work_j-elastic)};
}

struct PanelMode {
    double hz{},loss_per_s{},weight{};
};
struct PanelSound {
    std::array<PanelMode,5> modes{};
    double gauge_m{};
};

// Simply supported plate approximation on the two longest axes. Recover
// an equivalent shell gauge from installed mass, density and actual area.
// Frequencies are computed independently in both directions. In particular,
// changing the material at constant gauge need not change pitch very much.
inline PanelSound plate_modes(SectionMaterial mat,Vec half,Vec impact,double kg,
                              double opening,double plastic,const Medium& air,double liquid_kg=0.) {
    PanelSound result;
    if(!(mat.young>0. && mat.density>0. && kg>0.))return result;
    struct Axis{double length,offset;};
    std::array<Axis,3> axes{{{2.*half.x,impact.x},{2.*half.y,impact.y},{2.*half.z,impact.z}}};
    if(axes[0].length<axes[1].length)std::swap(axes[0],axes[1]);
    if(axes[1].length<axes[2].length)std::swap(axes[1],axes[2]);
    if(axes[0].length<axes[1].length)std::swap(axes[0],axes[1]);
    const double a=axes[0].length,b=axes[1].length,h=axes[2].length;
    if(h<=0.)return result;
    const double shell_area=2.*(a*b+b*h+a*h);
    const double gauge=std::min(.5*h,kg/(shell_area*mat.density));
    result.gauge_m=gauge;
    const double stock=gauge*mat.density;
    const double wet_depth=std::max(0.,liquid_kg)/(fuel_density_kg_m3*shell_area);
    const double damage=saturate(plastic+std::max(0.,opening)/(a*b));
    constexpr double pi=std::numbers::pi,poisson=.31;
    const double bending=gauge*std::sqrt(mat.young*(1.-.84*damage)/(12.*mat.density*(1.-poisson*poisson)));
    const double transit=.5*a*std::sqrt(mat.density/mat.young);
    const double contact=std::max(gauge,std::sqrt(std::max(0.,opening)/pi));
    const auto phase=[&](Axis axis){
        return pi*(.5+std::clamp(axis.offset,-.5*axis.length,.5*axis.length)/(axis.length+2.*contact));
    };
    const double u=phase(axes[0]),v=phase(axes[1]);
    std::array<double,12> shape{};
    for(int i=1;i<=12;++i)shape[i-1]=std::sin(u*i);
    for(int n=1;n<=12;++n){
        const double along=std::sin(v*n);
        for(int m=1;m<=12;++m){
            const double k2=pi*pi*(m*m/(a*a)+n*n/(b*b));
            // A short wave entrains a shallower layer of liquid. Use a
            // finite-depth, pressure-release layer as a modal approximation,
            // with an oscillatory boundary-layer loss on the wet side.
            const double k=std::sqrt(k2);
            const double wet=wet_depth>0.?std::tanh(k*wet_depth):0.;
            const double inertia=stock+fuel_density_kg_m3*wet/k;
            const double omega=k2*bending*std::sqrt(stock/inertia);
            const double hz=omega/(2.*pi);
            if(hz<65.)continue;
            if(hz>11200.)break;
            const double participation=shape[m-1]*along;
            const double ratio=omega*omega/(air.c*air.c*k2);
            const double radiation=ratio/(1.+ratio);
            const double spread=1.+k2*contact*contact;
            const double bandwidth=1.+omega*omega*transit*transit;
            const double score=participation*participation*radiation/(spread*spread*bandwidth*std::sqrt(k2));
            if(score<1.e-10 || score<=result.modes.back().weight)continue;
            // Internal losses and radiation into the surrounding medium
            // damp each mode separately. Damaged edges shorten the ring.
            const double eta=.001+.014*mat.ductility+.031*damage;
            constexpr double viscosity=.0014; // fitted effective dynamic viscosity [Pa s]
            const double drag=wet*std::sqrt(.5*fuel_density_kg_m3*viscosity*omega);
            const double loss=omega*eta+(air.impedance*radiation+drag)/(2.*inertia);
            PanelMode candidate{hz,loss,score};
            for(auto& mode:result.modes){
                if(mode.hz>0. && std::abs(mode.hz-candidate.hz)<std::max(mode.loss_per_s,candidate.loss_per_s)/pi){
                    if(candidate.weight>mode.weight)mode=candidate;
                    break;
                }
                if(mode.weight<candidate.weight)std::swap(mode,candidate);
            }
        }
    }
    double total=0.;
    for(auto m:result.modes)total+=m.weight;
    for(auto& m:result.modes)if(m.weight>0.)m.weight=std::sqrt(m.weight/total);
    return result;
}

// Pressure pulse duration is an acoustic transit time through an equivalent
// expanding volume. Only use an actual energy release, never structural
// crushing work or the mere existence of liquid fuel.
inline double pulse_seconds(const Medium& air,double release_j) {
    if(!(release_j>0.) || !(air.pressure_pa>0.))return 0.;
    return std::clamp(std::cbrt(release_j/air.pressure_pa)/air.c,.001,.085);
}

inline double level_from_power(double value,double reference){
    return value>0.?std::sqrt(value/(value+reference)):0.;
}

// Passive radiation fit. The positive lobes, inertial response and
// turbulence are parts of one source, never extra mechanical work.
struct BurstField {
    double width=0.,body_s=0.,tail_s=0.,band_hz=0.;
    double front=0.,body=0.,edge=0.,tail=0.,tearing=0.;
};
struct BreakResponse {
    BurstField field;
    double gain=0.,coherence=0.,loss=0.;
};

// Finite sheet or beam striking another surface. The section's acoustic
// transit time broadens the leading edge. Larger spans and entrained mass
// lower the broad radiation band. Plastic deformation, free edges and
// dissipative work dephase the few coherent modes of an ideal plate.
inline BreakResponse crushing(SectionMaterial mat,Vec half,double kg,double liquid,
                              double work,double opening,double plastic,const Medium& air,
                              const Resonance& mode,bool torn){
    if(!(work>0. && kg>0. && mat.density>0. && mat.young>0. && mode.elastic_j+mode.friction_j>0.))return {};
    std::array<double,3> d{2.*half.x,2.*half.y,2.*half.z};
    std::sort(d.begin(),d.end());
    const double span=d[2],area=d[1]*span;
    if(!(d[0]>0. && area>0.))return {};
    const double mass=kg+std::max(0.,liquid);
    const double strain=level_from_power(work,kg*mat.specific_work());
    const double damage=saturate(strain+plastic+opening/area);
    const double speed=std::sqrt(2.*work/mass);
    const double acoustic=std::sqrt(mat.young/mat.density);
    const double width=std::clamp(1.65*span/acoustic+.00065,.00065,.018);
    const double radius=std::sqrt(area/std::numbers::pi);
    const double band=std::clamp(air.c/(2.*std::numbers::pi*(.29+.4*radius))*
                                 std::sqrt(kg/mass),26.,171.);
    const double transit=span/air.c;
    const double body=std::clamp(.023+1.6*transit+.003*std::sqrt(mass)/(1.+speed*.17),.028,.217);
    const double tail=std::clamp(body*1.72+.48*transit,.045,.39);
    // A torn-off flake's fracture work measures the cost of breaking
    // bonds, not a second collision at full closing speed. Its radiating
    // area and work recoverable as vibration are both limited.
    const double coupling=level_from_power(mass,15.)*level_from_power(area,.12);
    const double elastic=std::sqrt(mode.elastic_j/work);
    const double grain=level_from_power(speed,5.);
    const double level=level_from_power(work,4300.)*std::pow(work/62000.,.215);
    const double field=std::min(4.2,level*coupling)*(torn?elastic:1.);
    const double coherent=(1.-.88*damage)*std::min(1.,elastic/.18);
    return {{width,body,tail,band,.79,.258,.111+.129*grain,.062+.042*damage,.36+.64*damage},
            field,coherent,(1.+2.7*damage)/body};
}

// The expansion time is tied to the volume released against ambient
// pressure. A slower turbulent wake follows the radiating front. These
// are effective timescales, not a prediction of real blast overpressure.
inline BurstField expansion(const Medium& air,double joules){
    const double w=pulse_seconds(air,joules);
    if(!(w>0.))return {};
    const double radius=w*air.c;
    const double turnover=std::sqrt(radius/gravity);
    const double band=std::clamp(1./(2.*std::numbers::pi*w),29.,124.);
    return {w,std::clamp(7.8*w+.172*turnover,.05,.38),
              std::clamp(14.*w+.62*turnover,.16,1.1),band,1.09,.27,.164,.228};
}

// Characteristic fire diameter D* from NIST SP 1019 (plume length
// scale only). The acoustic turnover and entrainment are listening fits.
inline double fire_diameter(double heat_w,const Medium& air){
    if(!(heat_w>0.) || !(air.density>0.))return 0.;
    return std::pow(heat_w/(air.density*1005.*air.temperature_k*std::sqrt(gravity)),.4);
}

// The same simply supported plate used for impulsive ringing, evaluated
// on a square between supports. This is a local surface mode; do not
// substitute the overall airframe dimensions for missing panel data.
inline PanelMode sliding_panel(SectionMaterial mat,Planform::Support support,const Medium& air){
    const double w=support.width,t=support.gauge;
    if(!(w>0. && t>0. && mat.density>0. && mat.young>0.))return {};
    constexpr double pi=std::numbers::pi,poisson=.31;
    const double k2=2.*pi*pi/(w*w);
    const double omega=k2*t*std::sqrt(mat.young/(12.*mat.density*(1.-poisson*poisson)));
    const double hz=omega/(2.*pi);
    if(hz<42. || hz>9000.)return {};
    const double radiation=omega*omega/(omega*omega+air.c*air.c*k2);
    const double fixed=saturate(support.framed);
    const double eta=.004+.08*mat.ductility+.028*fixed;
    const double loss=omega*eta+air.impedance*radiation/(2.*t*mat.density);
    return {hz,loss,std::sqrt(1.-fixed)};
}

// Effective rubbing patch, not a measured runway finish. Sliding power
// divided by slip speed estimates tangential force. Use the floor solver's
// sliding Coulomb coefficient, with three times yield as a fitted contact
// pressure. A broader patch averages short wavelengths out of the excitation.
// The loss partition follows the same elastic/plastic strain ratio used by
// bending_mode. No acoustic power is fed back into the mechanical work.
struct Abrasion {
    double grain{},rumble{},rate{},cutoff{};
};

inline Abrasion abrasion(SectionMaterial material,double watts,double normal_w,
                         double speed,double mass) {
    if(!(watts>0. && speed>0. && mass>0. && material.density>0. &&
         material.young>0. && material.yield>0. && material.ductility>=0.))return {};
    const double drag=level_from_power(watts,mass*gravity*54.);
    const double rough=level_from_power(normal_w,mass*gravity*.68);
    const double drive=drag*level_from_power(speed*speed,870.);
    const double mu=speed*speed<.5?.638:.426;
    const double area=watts/(speed*mu*3.*material.yield);
    const double radius=std::sqrt(area/std::numbers::pi);
    const double elastic=saturate(.5*material.yield/material.young/material.work_strain());
    // The short-scale texture length and radiation efficiency are fits.
    // Drive a broad band, not a fixed-pitch oscillator or rolling-tyre clip.
    const double scale=std::hypot(radius,.0025);
    const double cutoff=speed/(2.*std::numbers::pi*scale);
    const double hard=level_from_power(elastic,.022);
    const double speed_ratio=std::sqrt((material.young/material.density)/(72.4e9/2780.));
    return {drive*(.19+.29*rough)*hard,drive*(.26+.29*rough)*std::sqrt(1.-.5*hard*hard),
            std::clamp((.072+speed/165.)*speed_ratio,.06,2.35),std::clamp(cutoff,110.,15700.)};
}

} // namespace aircombat::audio
