// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/structure.hpp>
#include <aircombat/terrain.hpp>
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
    // Share of the radiated energy in modes too close together to be heard
    // one by one, the band holding it and its mean decay rate.
    double diffuse{},low_hz{},high_hz{},diffuse_loss{};
};

// Fraction of critical damping. A sheet inside one bay has only the loss of
// its metal. Laps and rivet lines around further bays slip as they bend.
// Their share is a listening fit in the usual range of built-up skins.
inline double structural_damping(const SectionMaterial& mat,double damage,double area,double bay){
    const double joints=bay>0.?1.-std::min(1.,bay*bay/std::max(1.e-9,area)):0.;
    return .001+.014*mat.ductility+.031*damage+.0085*joints;
}

// Simply supported plate approximation on the two longest axes. Recover
// an equivalent shell gauge from installed mass, density and actual area.
// Frequencies are computed independently in both directions. In particular,
// changing the material at constant gauge need not change pitch very much.
inline PanelSound plate_modes(SectionMaterial mat,Vec half,Vec impact,double kg,
                              double opening,double plastic,const Medium& air,double liquid_kg=0.,
                              double bay=0.,double push_s=0.) {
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
    // The force lasts at least one crossing of the elastic wave.
    const double transit=std::max(push_s/std::numbers::pi,.5*a*std::sqrt(mat.density/mat.young));
    const double contact=std::max(gauge,std::sqrt(std::max(0.,opening)/pi));
    const auto phase=[&](Axis axis){
        return pi*(.5+std::clamp(axis.offset,-.5*axis.length,.5*axis.length)/(axis.length+2.*contact));
    };
    const double u=phase(axes[0]),v=phase(axes[1]);
    const double eta=structural_damping(mat,damage,a*b,bay);
    // What a mode of wavenumber k returns for full participation, with
    // internal losses and radiation into the surrounding medium.
    const auto answer=[&](double k2)->PanelMode{
        // A short wave entrains a shallower layer of liquid. Use a
        // finite-depth, pressure-release layer as a modal approximation,
        // with an oscillatory boundary-layer loss on the wet side.
        const double k=std::sqrt(k2);
        const double wet=wet_depth>0.?std::tanh(k*wet_depth):0.;
        const double inertia=stock+fuel_density_kg_m3*wet/k;
        const double omega=k2*bending*std::sqrt(stock/inertia);
        const double ratio=omega*omega/(air.c*air.c*k2);
        const double radiation=ratio/(1.+ratio);
        const double spread=1.+k2*contact*contact;
        const double bandwidth=1.+omega*omega*transit*transit;
        constexpr double viscosity=.0014; // fitted effective dynamic viscosity [Pa s]
        const double drag=wet*std::sqrt(.5*fuel_density_kg_m3*viscosity*omega);
        return {omega/(2.*pi),omega*eta+(air.impedance*radiation+drag)/(2.*inertia),
                radiation/(spread*spread*bandwidth*k)};
    };
    // Radiated energy, with its mean pitch, spread and loss.
    double total=0.,pitch=0.,width=0.,loss=0.;
    const auto count=[&](const PanelMode& mode,double energy){
        const double octave=std::log2(mode.hz);
        total+=energy;pitch+=energy*octave;width+=energy*octave*octave;loss+=energy*mode.loss_per_s;
    };
    // Every mode below the first one missing from the grid is counted by
    // itself. Above it the number of modes per k^2 of a sheet is ab/4pi.
    const double complete=pi*pi*std::min(169./(a*a)+1./(b*b),1./(a*a)+169./(b*b));
    constexpr double step=1.12;
    for(double k2=complete;;k2*=step){
        const auto mode=answer(k2*std::sqrt(step));
        if(mode.hz>11200.)break;
        if(mode.hz>=65.)count(mode,.25*mode.weight*a*b*k2*(step-1.)/(4.*pi));
    }
    std::array<double,12> shape{};
    for(int i=1;i<=12;++i)shape[i-1]=std::sin(u*i);
    for(int n=1;n<=12;++n){
        const double along=std::sin(v*n);
        for(int m=1;m<=12;++m){
            const double k2=pi*pi*(m*m/(a*a)+n*n/(b*b));
            if(k2>=complete)break;
            auto candidate=answer(k2);
            if(candidate.hz<65.)continue;
            if(candidate.hz>11200.)break;
            const double participation=shape[m-1]*along;
            const double score=candidate.weight*participation*participation;
            count(candidate,score);
            // Neighbours fall at random. A mode is heard alone if no other
            // lies within its half-power band.
            const double omega=2.*pi*candidate.hz;
            const double density=.5*shell_area*k2/omega;
            candidate.weight=score*std::exp(-density*candidate.loss_per_s/pi);
            if(candidate.weight<1.e-10 || candidate.weight<=result.modes.back().weight)continue;
            for(auto& mode:result.modes){
                if(mode.hz>0. && std::abs(mode.hz-candidate.hz)<std::max(mode.loss_per_s,candidate.loss_per_s)/pi){
                    if(candidate.weight>mode.weight)mode=candidate;
                    break;
                }
                if(mode.weight<candidate.weight)std::swap(mode,candidate);
            }
        }
    }
    if(!(total>0.)){result.modes={};return result;}
    // The remaining energy must not be handed to the few modes kept.
    double alone=0.;
    for(auto& m:result.modes){
        alone+=m.weight/total;
        if(m.weight>0.)m.weight=std::sqrt(m.weight/total);
    }
    result.diffuse=std::sqrt(std::max(0.,1.-alone));
    pitch/=total;
    const double octaves=std::clamp(std::sqrt(std::max(0.,width/total-pitch*pitch)),.25,2.);
    result.low_hz=std::max(65.,std::exp2(pitch-octaves));
    result.high_hz=std::min(11200.,std::exp2(pitch+octaves));
    result.diffuse_loss=loss/total;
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
    double tear_hz=0.; // upper edge of the tearing band, zero for a gas release
    double rise_s=0.; // a blast front has none, a contact force builds up
    // Panel modes too dense to separate, as one band with a common decay.
    double ring=0.,ring_s=0.,ring_low=0.,ring_high=0.;
    enum class Source { solid, gas, thunder, ground, latch };
    Source source=Source::solid;
    double texture=0.; // material folding rate [Hz], or channel arrival span [s]
    // Physically coupled acoustic texture parameters derived from the same state:
    double crack=0.;      // supersonic shock-front steepening or hard contact snap
    double sweep=1.;      // downward cavity-expansion / yielding frequency ratio (>=1)
    double cavity=0.;     // hollow built-up airframe/hull low-mid thump weight
    double cavity_hz=0.;  // hull/cavity center frequency [Hz]
    double yield_drop=0.; // plastic buckling stiffness-drop pitch glide [0..0.35]
    double spread=0.;     // stereo angular/grain decorrelation width [0..1]
    double rubble=0.;     // integrated discrete debris/gravel/shrapnel grain weight
    double rubble_s=0.;   // ballistic scatter decay timescale [s]
    double rubble_hz=0.;  // mean resonant frequency of scattered grains [Hz]
    double scatter=0.;    // high-SPL outdoor diffuse air/terrain reflection send [0..1]
    int latch_kind=0;     // 0=gear steel lock, 1=canopy rubber seal, 2=pylon hook
};
struct BreakResponse {
    BurstField field;
    double gain=0.,coherence=0.,loss=0.;
};

// Time for a folding wall to stop the piece. The mean crushing load of a
// thin-walled box, 13.06 Y t^(5/3) b^(1/3) (Wierzbicki and Abramowicz),
// carries the momentum. Gauge is the smeared installed mass, so frames and
// equipment count as wall. Ground compliance is not included.
inline double crush_seconds(const SectionMaterial& mat,Vec half,double kg,double liquid,double work){
    std::array<double,3> d{2.*half.x,2.*half.y,2.*half.z};
    std::sort(d.begin(),d.end());
    if(!(d[0]>0. && kg>0. && work>0. && mat.density>0. && mat.yield>0.))return 0.;
    const double skin=2.*(d[0]*d[1]+d[1]*d[2]+d[0]*d[2]);
    const double gauge=std::min(.5*d[0],kg/(skin*mat.density));
    const double load=13.06*mat.yield*std::pow(gauge,5./3.)*std::cbrt(d[1]);
    return std::sqrt(2.*work*(kg+std::max(0.,liquid)))/load;
}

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
    const double transit_s=1.65*span/acoustic+.00016;
    const double width=std::clamp(std::max(transit_s,crush_seconds(mat,half,kg,liquid,work)),.0002,.045);
    const double radius=std::sqrt(area/std::numbers::pi);
    const double band=std::clamp(air.c/(2.*std::numbers::pi*(.29+.4*radius))*
                                 std::sqrt(kg/mass),26.,171.);
    const double transit=span/air.c;
    // A heavy member keeps folding after the first force peak. A light,
    // stiff piece has little time to entrain its surroundings. Do not give
    // every impact a shared minimum resonator length or a fixed pop.
    const double weight=level_from_power(mass,350.)*level_from_power(area,2.);
    const double yielding=level_from_power(work,.1*kg*mat.specific_work());
    const double body=std::clamp(.014+2.1*transit+1.7*width+
        .0025*std::sqrt(mass)/(1.+speed*.17)+weight*(.042+.083*yielding),.014,.28);
    const double tail=std::clamp(body*(1.45+.82*weight)+.48*transit,.028,.65);
    // A torn-off flake's fracture work measures the cost of breaking
    // bonds, not a second collision at full closing speed. Its radiating
    // area and work recoverable as vibration are both limited.
    const double coupling=level_from_power(mass,15.)*level_from_power(area,.12);
    const double elastic=std::sqrt(mode.elastic_j/work);
    const double grain=level_from_power(speed,5.);
    const double level=level_from_power(work,4300.)*std::pow(work/62000.,.215);
    // Re-contact at a low normal velocity moves little air even when
    // a large mass keeps sliding. Its tangential work has a separate path.
    const double field=std::min(4.2,level*coupling)*(torn?elastic:.24+.76*level_from_power(speed*speed,75.));
    const double coherent=(1.-.88*damage)*std::min(1.,elastic/.18);
    // Rivets and skin tear where the metal at the contact yields. A piece
    // that only rests or rocks on its corner tears nothing.
    const double torn_share=std::max(plastic,yielding);
    // Air and loose ground are thrown out at the closing speed.
    const double thrown=level_from_power(speed*speed,60.);
    // Hard-contact crisp snap grows with closing speed and stiffness, while
    // deep hollow hulls (large d[0] and mass) develop a low-mid cavity collapse thump.
    // Flat sheets and thin wing panels carry far less sub-bass cavity boom than a deep fuselage barrel.
    const double stiffness=level_from_power(mat.young,24.e9);
    const double hull=level_from_power(mass,1500.)*level_from_power(d[0],.72);
    BurstField out{width,body,tail,band,(.31+.24*thrown)*std::sqrt(std::min(1.,.0022/width)),
                   (.23+.14*weight)*thrown,(.078+.46*torn_share)*grain*(1.-.38*hull),
                   (.046+.065*damage+.082*weight)*thrown,.36+.64*damage};
    const double gauge=std::min(.5*d[0],kg/(2.*mat.density*(d[0]*d[1]+d[0]*span+area)));
    // Characteristic fold spacing of a thin wall, fitted. Excite the
    // folds irregularly instead of imposing a second, periodic impact.
    out.texture=std::clamp(speed/(2.8*std::sqrt(d[1]*gauge)),12.,2100.);
    out.tear_hz=std::clamp(8.*band+2.2/width+.84*std::sqrt(acoustic/gauge)*torn_share,560.,11700.);
    out.rise_s=.19*width;
    out.crack=(.28+.62*thrown)*stiffness*(.35+.65*grain)*std::sqrt(std::min(1.,.0045/width))*(1.-.55*hull);
    out.cavity=.84*hull*(.42+.58*thrown);
    out.cavity_hz=std::clamp(air.c/(2.*std::numbers::pi*(.26+.55*std::cbrt(d[0]*d[1]*span))),36.,185.);
    out.sweep=1.+.45*yielding+.35*hull;
    // Subtle physical stiffness softening (2-4.5%): breaks sterile sine ring without pitch-bend boing.
    out.yield_drop=std::clamp(.015+.025*torn_share+.01*damage,0.,.048);
    out.spread=std::clamp(.08+.62*weight+.16*thrown,0.,.82);
    // Heavy high-energy impacts shatter frames, bulkheads and fasteners at scales matching body size.
    out.rubble=(.14+.42*torn_share)*level_from_power(work,25000.)*thrown*(1.-.45*hull);
    out.rubble_s=std::clamp(.028+.082*weight+.0012*speed,.028,.125);
    out.rubble_hz=std::clamp(1350./std::pow(std::max(.32,radius),.85)+220.*stiffness*(1.-.72*hull),220.,3800.);
    // Only massive structural impacts (>>150 kJ) excite a far-field outdoor canyon tail.
    const double big=work*work/(work*work+3.6e11);
    out.scatter=std::sqrt(big)*(.15+.85*weight);
    return {out,field,coherent,(1.+2.7*damage)/body};
}

// The ground under a heavy contact. The piece pushes a patch of its own size
// into the soil. The stiffness and density of that soil set how fast it gives
// and how much it moves. Loose soil and small pieces leave at a fifth of the closing
// speed and rain back for the time of that throw. The share of work, the fifth
// and the levels are listening fits, not soil data. Light contacts, below
// some hundred kilojoules, move no ground that could be heard.
struct GroundResponse {
    BurstField field;
    double gain=0.,rain=0.,rain_s=0.,rain_hz=0.;
};
inline GroundResponse ground_shock(const Medium& air,Vec half,double kg,double work,const Subsoil& soil={}){
    GroundResponse out;
    if(!(work>0. && kg>0. && air.c>0.))return out;
    std::array<double,3> d{2.*half.x,2.*half.y,2.*half.z};
    std::sort(d.begin(),d.end());
    if(!(d[0]>0.))return out;
    const double heavy=work*work/(work*work+1.44e12); // half at 1.2 MJ
    const double patch=std::sqrt(d[1]*d[2]/std::numbers::pi);
    const double speed=std::sqrt(2.*work/kg);
    const double fall=std::clamp(2.*.2*speed/gravity,.2,2.8);
    // The piece rests on an elastic half-space through its contact patch:
    // K = 4 G a / (1 - nu), and radiated waves damp it by
    // C = 3.4 a^2 sqrt(rho G) / (1 - nu) (Lysmer and Richart).
    constexpr double poisson=.33;
    const double stiff=4.*soil.stiffness_pa()*patch/(1.-poisson);
    const double drain=3.4*patch*patch*soil.density*soil.shear_mps/(1.-poisson);
    const double natural=std::sqrt(stiff/kg);
    // The patch pushes the air with its acceleration. That is level from the
    // natural frequency up to where the patch is as wide as the wave.
    const double corner=air.c/(2.*std::numbers::pi*(.55+patch));
    const double band=std::clamp(std::sqrt(corner*std::max(natural/(2.*std::numbers::pi),.3*corner)),18.,110.);
    // The wreck folds while the ground gives way. The longer of both sets
    // the length of the push.
    const double push=std::clamp(std::hypot(d[0]*.5/std::max(1.,speed),.5/natural),.006,.06);
    // A folding hull limits the force, so ground of low impedance moves more.
    const Subsoil firm;
    const double yielding=std::clamp(firm.density*firm.shear_mps/(soil.density*soil.shear_mps),.2,2.5);
    const double ring=std::clamp(2.*kg/drain,.0,.3);
    out.gain=1.45*yielding*std::sqrt(heavy)*std::min(2.4,std::pow(work/2.e6,.16));
    out.field={push,std::clamp(.15+ring+.024*std::cbrt(work/1.e5),.15,.65),
               std::clamp(.36+.34*fall*soil.loose,.36,1.25),band,.54,.92,.0,.22+.52*soil.loose};
    out.field.source=BurstField::Source::ground;
    out.field.rise_s=.17*push;
    // Seismic thump sweeps down as the soil patch yields; firm pavement has sharper surface crack.
    const double hardness=saturate(soil.shear_mps/firm.shear_mps);
    out.field.crack=(.08+.22*hardness)*level_from_power(speed*speed,220.);
    out.field.sweep=1.65+.45*hardness;
    out.field.cavity=.68;
    out.field.cavity_hz=std::clamp(band*1.08,24.,76.);
    out.field.spread=std::clamp(.32+.38*level_from_power(patch,2.2),.25,.78);
    // Lifted soil falls back. Its level follows the impact speed and how
    // much of the surface is loose, not how far the ground gives way.
    out.rain=.5*soil.loose*out.gain/yielding*level_from_power(speed*speed,900.);
    out.rain_s=.55*fall;
    // Wet clods land duller than dry crumbs.
    out.rain_hz=std::clamp(7.*corner*std::min(1.,soil.shear_mps/firm.shear_mps),110.,420.);
    // Integrate ballistic gravel/clod grains directly into the ground voice (soil band).
    out.field.rubble=(.18+.68*soil.loose)*level_from_power(speed*speed,480.)/std::max(.5,yielding);
    out.field.rubble_s=std::clamp(out.rain_s,0.22,1.45);
    out.field.rubble_hz=std::clamp(out.rain_hz*(.85+.42*hardness),105.,390.);
    out.field.scatter=std::clamp(.32+.45*std::sqrt(heavy),0.,.82);
    return out;
}

// The expansion time is tied to the volume released against ambient
// pressure. A slower turbulent wake follows the radiating front. These
// are effective timescales, not a prediction of real blast overpressure.
inline BurstField expansion(const Medium& air,double joules){
    const double w=pulse_seconds(air,joules);
    if(!(w>0.))return {};
    const double radius=w*air.c;
    const double turnover=std::sqrt(radius/gravity);
    const double band=std::clamp(1./(2.*std::numbers::pi*w),24.,124.);
    // The gas rolls over much more slowly than its leading edge.
    // Shift the turbulent continuation towards the low band as the
    // expansion volume increases. Keep one pressure onset per release.
    const double roll=level_from_power(radius,2.8);
    BurstField out{w,std::clamp(9.*w+.21*turnover,.05,.7),
              std::clamp(16.*w+.81*turnover,.16,2.65),band,1.02,1.15+.42*roll,
              .32*(1.-.40*roll),.72+.42*roll};
    out.source=BurstField::Source::gas;
    // Supersonic steepened blast front + Sedov-Taylor downward cavity sweep + wide fireball scatter.
    // Only multi-hundred-kJ+ blasts excite a long far-field atmospheric canyon scatter tail.
    const double scale=level_from_power(joules,400000.);
    out.crack=.82+.68*scale;
    out.sweep=2.6+.95*roll;
    out.cavity=.78+.38*roll;
    out.cavity_hz=std::clamp(band*.95,28.,86.);
    out.spread=std::clamp(.20+.65*roll,.18,.86);
    out.rubble=.12+.30*scale;
    out.rubble_s=std::clamp(.12+.42*turnover,.10,1.35);
    out.rubble_hz=std::clamp(1850.-720.*roll,720.,2400.);
    out.scatter=std::clamp(.92*scale*scale,0.,.92);
    return out;
}

// A finite length of hot channel illuminates the listener over a window
// of arrival times. Only a short, nearly equidistant length gives a sharp
// report. The path progressively removes that edge and broadens the roll.
inline BurstField thunder_field(double metres,double sweep,double focus){
    const double near=1./std::hypot(1.,metres/780.);
    const double spread=.021+.000045*metres;
    const double band=std::clamp(41.+72.*near,38.,115.);
    const double width=.0014+.004*(1.-near);
    const double body=std::clamp(.064+spread+.23*sweep,.08,.95);
    BurstField out{width,body,std::clamp(.38+1.8*body,.45,2.4),band,
        near*focus,.78+.34*focus,near*(.11+.42*focus),.68};
    out.source=BurstField::Source::thunder;
    out.texture=sweep;
    out.crack=near*near*(.38+.68*focus);
    out.sweep=1.6+.85*near;
    out.cavity=.48+.30*near;
    out.cavity_hz=std::clamp(band*.95,30.,88.);
    out.spread=std::clamp(.48+.36*(1.-near),.45,.86);
    out.rubble=near*(.28+.48*focus);
    out.rubble_s=std::clamp(.09+.28*sweep,.08,.55);
    out.rubble_hz=std::clamp(950.+2100.*near,700.,3400.);
    out.scatter=std::clamp(.46+.44*(1.-.3*near),0.,.9);
    return out;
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
