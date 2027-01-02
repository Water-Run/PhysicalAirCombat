// SPDX-License-Identifier: GPL-3.0-or-later
// Thickness of a fuselage shell from the loads it is certified for. The skin
// follows cabin pressure and shear, the stringers follow bending. Checked in
// tests/hull_sizing.cpp against eight transports with published gauges and
// weights (NASA TM-110392, tables 4 and 8).
#include <aircombat/hull.hpp>
#include <aircombat/structure.hpp>
#include <aircombat/flex.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi;
// Hoop stress at the cabin relief pressure. Geometric mean of the eight
// published skins; they scatter by 18% about it.
constexpr double hoop_stress=109.e6;
constexpr double thinnest=.0008;          // handling gauge, fitted
constexpr double least_stringer=.3;       // stringer metal over skin metal, fitted
double perimeter(double a,double b){
    const double h=(a-b)*(a-b)/std::max(1.e-9,(a+b)*(a+b));
    return pi*(a+b)*(1.+3.*h/(10.+std::sqrt(4.-3.*h)));
}
}

Vec hull_fibre(const HullShell::Cut& c,int i){
    const double angle=2.*pi*(i+.5)/hull_fibres;
    return {c.half*std::sin(angle),c.depth*std::cos(angle),0.};
}

namespace {
// Outer fibre stress of a thin tube whose skin buckles between stringers on
// the pressed side. The neutral axis is found with the metal that is left.
struct Bent {double capacity=0.,axis=0.;};
Bent bend(const HullShell::Cut& c,double pitch,const SectionMaterial& metal,const HullMetal& left,Vec pull,double axial){
    const double piece=perimeter(c.half,c.depth)/hull_fibres;
    const double buckled=metal.effective_width({c.skin,pitch,0.});
    Bent result;
    for(int pass=0;pass<12;++pass){
        double metal_area=0.,first=0.,second=0.,low=1.e9,high=-1.e9;
        for(int i=0;i<hull_fibres;++i){
            const double y=hull_fibre(c,i).dot(pull); // tension positive
            const double local=left.share[i]*piece*
                (y<result.axis?(c.skin*buckled+c.stringer)*left.press[i]:c.skin+c.stringer);
            metal_area+=local;first+=local*y;second+=local*y*y;
            if(local>0.){low=std::min(low,y);high=std::max(high,y);}
        }
        if(metal_area<=0.)return {};
        const double centre=first/metal_area,inertia=second-metal_area*centre*centre;
        const double tension=axial/metal_area;
        const double stretch=std::max(0.,rupture_ratio*metal.yield-tension)*inertia/std::max(1.e-6,high-centre);
        const double press=(metal.yield+tension)*inertia/std::max(1.e-6,centre-low);
        result.capacity=std::min(stretch,press);
        if(std::abs(centre-result.axis)<1.e-5)break;
        result.axis=centre;
    }
    return result;
}
}

HullBending hull_bending(const HullShell::Cut& c,double pitch,const SectionMaterial& metal,
                         const HullMetal& left,double axial){
    HullBending result;
    const double piece=perimeter(c.half,c.depth)/hull_fibres;
    for(double share:left.share)result.area+=share*piece*(c.skin+c.stringer);
    if(result.area<=0.)return result;
    result.sag=bend(c,pitch,metal,left,{0.,-1.,0.},axial).capacity;
    result.hog=bend(c,pitch,metal,left,{0.,1.,0.},axial).capacity;
    result.side=bend(c,pitch,metal,left,{1.,0.,0.},axial).capacity;
    return result;
}
double hull_axis(const HullShell::Cut& c,double pitch,const SectionMaterial& metal,const HullMetal& left,Vec pull){
    return bend(c,pitch,metal,left,pull,0.).axis;
}

// Stringers stand about 0.22 m apart on transports and closer on slender
// hulls. Fitted.
double rivet_pitch(double radius){return .22*std::sqrt(std::min(1.,radius/1.9));}

HullShell size_hull(const HullDesign& d,const std::array<SectionMaterial,3>& metals){
    constexpr int bays=HullDesign::bays,cuts=HullShell::cuts;
    constexpr double ultimate=1.5;
    constexpr double forebody=.1; // of the lift on the body ahead of the wing, fitted
    struct Force {double z,n;};
    struct Case {std::array<double,cuts> shear{},moment{};};
    // One state of payload and fuel.
    struct Loading {std::array<double,bays> kg{};double hung=0.,at=0.,mass=0.,centre=0.,inertia=0.;};
    std::array<double,bays> middle{};
    double wide=0.;
    for(int i=0;i<bays;++i){middle[i]=.5*(d.edge[i]+d.edge[i+1]);wide=std::max(wide,.5*(d.half[i]+d.depth[i]));}
    const auto load=[&](double payload,double fuel){
        Loading l;
        l.hung=d.wing_kg+fuel*d.wing_fuel_kg;
        l.at=l.hung>0.?(d.wing_kg*d.wing_z+fuel*d.wing_fuel_kg*d.wing_fuel_z)/l.hung:.5*(d.front+d.rear);
        l.mass=l.hung;l.centre=l.hung*l.at;
        for(int i=0;i<bays;++i){
            l.kg[i]=d.kg[i]+payload*d.load_kg[i]+fuel*d.fuel_kg[i];
            l.mass+=l.kg[i];l.centre+=l.kg[i]*middle[i];
        }
        l.centre/=l.mass;
        l.inertia=l.hung*(l.at-l.centre)*(l.at-l.centre);
        for(int i=0;i<bays;++i)l.inertia+=l.kg[i]*(middle[i]-l.centre)*(middle[i]-l.centre);
        return l;
    };
    double payload=0.,tanks=d.wing_fuel_kg,bare=d.wing_kg;
    for(int i=0;i<bays;++i){payload+=d.load_kg[i];tanks+=d.fuel_kg[i];bare+=d.kg[i];}
    // Any mass between these is certified: bare with little or full fuel, the
    // payload alone and the payload with what the takeoff mass leaves for fuel.
    const double rest=tanks>0.?std::clamp((d.takeoff_kg-bare-payload)/tanks,0.,1.):0.;
    std::array<Loading,4> loadings{load(0.,.05),load(0.,1.),load(1.,0.),load(1.,rest)};
    // Free body: the forces accelerate the mass, the cuts carry the rest.
    // Moments are positive when the belly is stretched. The wing box hands
    // its lift to two frames. Behind a swept box the lift acts aft of the rear
    // frame, which then pulls up harder than the whole lift while the front
    // frame is pulled down.
    const auto solve=[&](const Loading& l,std::initializer_list<Force> forces,double lift,double lift_z){
        double push=lift,torque=lift*(lift_z-l.centre);
        for(const auto& f:forces){push+=f.n;torque+=f.n*(f.z-l.centre);}
        const double up=push/l.mass,turn=torque/l.inertia;
        const double weight=l.hung*(up+turn*(l.at-l.centre));
        const double aft=(lift*(lift_z-d.front)-weight*(l.at-d.front))/(d.rear-d.front);
        const double fore=lift-weight-aft;
        Case result;
        for(int c=0;c<cuts;++c){
            const double z=d.edge[c+1];
            double shear=0.,moment=0.;
            const auto add=[&](double at,double n){if(at<z){shear+=n;moment+=n*(z-at);}};
            for(int i=0;i<=c;++i)add(middle[i],-l.kg[i]*(up+turn*(middle[i]-l.centre)));
            for(const auto& f:forces)add(f.z,f.n);
            add(d.front,fore);add(d.rear,aft);
            result.shear[c]=shear;result.moment[c]=moment;
        }
        return result;
    };
    HullShell shell;
    std::array<double,cuts> shear{},twist{},sideways{};
    const auto envelope=[&](const Case& load,double factor){
        for(int c=0;c<cuts;++c){
            auto& cut=shell.cut[c];
            cut.need_sag=std::max(cut.need_sag,factor*load.moment[c]);
            cut.need_hog=std::max(cut.need_hog,-factor*load.moment[c]);
            shear[c]=std::max(shear[c],std::abs(factor*load.shear[c]));
        }
    };
    // 14 CFR 25.331(c): pitching accelerations of the checked manoeuvre, by
    // load factor and equivalent airspeed in knots.
    const double knots=d.speed_mps/.514444;
    for(const auto& l:loadings)for(double n:{d.limit_g,-.4*d.limit_g}){
        const double size=std::abs(n),pitch=(n>0.?39.:26.)*size*std::max(0.,size-1.5)/knots;
        for(double sign:{-1.,0.,1.})for(double share:{-1.,0.,1.})for(double body:{0.,forebody}){
            // Nose-up acceleration needs a download on the tail. In the steady
            // part the lift stands where it balances the other surfaces.
            const double tail=.5*-sign*pitch*l.inertia/std::max(1.,d.tail-l.centre);
            const double trim=.5*share*d.trim_share*n*gravity*l.mass,nose=body*n*gravity*l.mass;
            const double lift=n*gravity*l.mass-2.*(tail+trim)-nose;
            const double at=l.centre-(2.*trim*(d.trim-l.centre)+nose*(d.fore-l.centre))/lift;
            envelope(solve(l,{{d.tail-d.tail_base,tail},{d.tail+d.tail_base,tail},{d.fore,nose},
                              {d.trim-d.trim_base,trim},{d.trim+d.trim_base,trim}},lift,at),ultimate);
        }
    }
    // 25.331(c)(1) and 25.423: the elevator thrown to its stop at the
    // manoeuvring speed, before the aircraft has answered.
    if(d.elevator_n>0.)for(const auto& l:loadings)for(double sign:{-1.,1.}){
        const double tail=.5*sign*d.elevator_n;
        envelope(solve(l,{{d.tail-d.tail_base,tail},{d.tail+d.tail_base,tail}},gravity*l.mass,l.centre),ultimate);
    }
    // 25.473 lands at 10 ft/s, 25.723(b) must absorb 12 ft/s without failure,
    // 25.479 on the main legs alone and on all of them, while the wheels spin
    // up and while the legs spring back. Friction need not exceed 0.8. The
    // drag at the ground turns into a pair of forces on the frames of the leg.
    for(const auto& l:loadings)for(const auto [sink,factor]:{std::pair{3.048,ultimate},std::pair{3.658,1.}}){
        const double mass=std::min(l.mass,d.landing_kg),legs=mass*sink*sink/(2.*.8*d.stroke);
        for(double share:{0.,d.nose_share,d.braked_share}){
            const double main=(1.-share)*legs,wing=d.wing_gear?main:0.,lift=gravity*mass+wing;
            const double fore=d.wing_gear?d.front:d.gear-.5*d.gear_base,aft=d.wing_gear?d.rear:d.gear+.5*d.gear_base;
            for(double drag:{-.8,0.,.8}){
                if(share==d.braked_share && drag<=0.)continue; // the brakes only pull aft
                const double pair=drag*main*d.drop/(aft-fore),front=drag*share*legs*d.drop/d.nose_base;
                envelope(solve(l,{{d.gear,main-wing},{d.nose,share*legs},{fore,-pair},{aft,pair},
                                  {d.nose-.5*d.nose_base,-front},{d.nose+.5*d.nose_base,front}},lift,
                               (gravity*mass*l.centre+wing*d.gear)/lift),factor);
            }
        }
    }
    // Front and rear spar of the fin. Nothing aft of a spar feels its load.
    const std::array<Force,2> spar{{{d.fin-d.fin_base,.5*d.fin_force_n},{d.fin+d.fin_base,.5*d.fin_force_n}}};
    const auto yaw=solve(loadings[3],{spar[0],spar[1]},0.,loadings[3].centre);
    for(int c=0;c<cuts;++c){
        // The wing holds the hull against yaw. Ahead of it little is left.
        sideways[c]=ultimate*std::abs(yaw.moment[c]);
        shear[c]=std::max(shear[c],ultimate*std::abs(yaw.shear[c]));
        for(const auto& s:spar)if(d.edge[c+1]>d.front && d.edge[c+1]<s.z)twist[c]+=ultimate*s.n*d.fin_arm;
    }
    // One side of the tail or of a foreplane against the other, at the two
    // spars. The wings hold the hull against it.
    for(int c=0;c<cuts;++c){
        const double z=d.edge[c+1];
        double turn=0.;
        for(double at:{d.trim-d.trim_base,d.trim+d.trim_base})
            if((z>d.front && z<at) || (z<d.rear && z>at))turn+=.5*d.tail_twist_nm;
        twist[c]=std::max(twist[c],ultimate*turn);
    }
    // 25.485 lands with drift on half the vertical load, with 0.8 of it to one
    // side under one leg and 0.6 under the other. 25.495 turns on the ground at
    // half a g. Tyres push at the ground, so legs on the body twist it against
    // the wings, which hold most of the inertia in roll.
    for(const auto& l:loadings)for(const bool turning:{false,true}){
        const double mass=turning?l.mass:std::min(l.mass,d.landing_kg);
        const double side=turning?.5*gravity*mass:.35*mass*3.048*3.048/(2.*.8*d.stroke);
        const double main=(1.-d.nose_share)*side,wing=d.wing_gear?main:0.,nose=d.nose_share*side;
        const auto drift=solve(l,{{d.gear,main-wing},{d.nose,nose}},wing,d.gear);
        for(int c=0;c<cuts;++c){
            const double z=d.edge[c+1];
            sideways[c]=std::max(sideways[c],ultimate*std::abs(drift.moment[c]));
            shear[c]=std::max(shear[c],ultimate*std::abs(drift.shear[c]));
            double turn=0.;
            for(const auto& leg:{Force{d.gear,main-wing},Force{d.nose,nose}})
                if((z>d.front && z<leg.z) || (z<d.rear && z>leg.z))turn+=leg.n*d.drop;
            twist[c]=std::max(twist[c],ultimate*turn);
        }
    }
    shell.pitch=rivet_pitch(wide);
    const HullMetal whole;
    double skins=0.,stringers=0.,surface=0.;
    for(int c=0;c<cuts;++c){
        auto& cut=shell.cut[c];
        const auto& metal=metals[3*(c+1)/bays>2?2:3*c/bays];
        cut.station=d.edge[c+1];
        cut.half=.5*(d.half[c]+d.half[c+1]);cut.depth=.5*(d.depth[c]+d.depth[c+1]);
        const double round=.5*(cut.half+cut.depth),enclosed=pi*cut.half*cut.depth;
        const double cabin=ultimate*d.pressure_pa*enclosed;
        // Diagonal tension webs work at about 60% of the shear yield.
        const double flow=shear[c]/(pi*cut.depth)+twist[c]/(2.*enclosed);
        const double web=.6*metal.yield/std::sqrt(3.);
        cut.skin=std::max({thinnest,d.pressure_pa*round/hoop_stress,flow/web});
        const auto enough=[&](double stringer){
            cut.stringer=stringer;
            const auto dry=hull_bending(cut,shell.pitch,metal,whole);
            const auto cabin_on=d.pressure_pa>0.?hull_bending(cut,shell.pitch,metal,whole,cabin):dry;
            cut.area=dry.area;
            cut.sag=dry.sag;cut.hog=dry.hog;cut.side=dry.side;
            return std::min(dry.sag,cabin_on.sag)>=cut.need_sag && std::min(dry.hog,cabin_on.hog)>=cut.need_hog &&
                   dry.side>=sideways[c];
        };
        double low=least_stringer*cut.skin,high=low;
        if(!enough(low)){
            while(high<.06 && !enough(high))high*=1.5;
            for(int k=0;k<24;++k){const double mid=.5*(low+high);if(enough(mid))high=mid;else low=mid;}
        }
        enough(high);
        cut.shear=web*pi*cut.depth*cut.skin;
        cut.torque=2.*web*enclosed*cut.skin;
        const double span=.5*(d.edge[c+2]-d.edge[c]),around=perimeter(cut.half,cut.depth);
        shell.kg+=metal.density*cut.area*span;
        skins+=cut.skin*around*span;stringers+=cut.stringer*around*span;surface+=around*span;
    }
    shell.panel={(skins+stringers)/surface,shell.pitch,stringers/(skins+stringers)};
    return shell;
}

WingCover size_wing(std::span<const Rib> ribs,double limit_moment,double pitch,const SectionMaterial& metal){
    constexpr int steps=48;
    // Cover gauge and stringer share are fitted. The covers work at 56 ksi
    // ultimate, the wing stress of table 8, 0.84 of the yield used here.
    constexpr double ultimate=1.5,thin=.0010,framed=.4,working=.84;
    const double root=ribs.front().span,tip=ribs.back().span,length=tip-root;
    // Along a swept box the arm is longer and the box narrower.
    const double sweep=((ribs.back().leading+.25*ribs.back().chord())-(ribs.front().leading+.25*ribs.front().chord()))/length;
    const double oblique=1.+sweep*sweep;
    // Outboard moment of an elliptic lift distribution over the exposed
    // span, as a share of the one at the root.
    std::array<double,steps+1> moment{};
    double shear=0.;
    for(int i=steps-1;i>=0;--i){
        const double y=(i+.5)/steps;
        const double lift=std::sqrt(1.-y*y);
        moment[i]=moment[i+1]+(shear+.5*lift)/steps;
        shear+=lift;
    }
    WingCover cover;
    double area=0.,volume=0.;
    std::size_t k=0;
    for(int i=0;i<steps;++i){
        const double at=root+length*(i+.5)/steps;
        while(k+2<ribs.size() && ribs[k+1].span<at)++k;
        const auto& a=ribs[k];const auto& b=ribs[k+1];
        const double t=std::clamp((at-a.span)/std::max(1.e-9,b.span-a.span),0.,1.);
        const double chord=std::lerp(a.chord(),b.chord(),t),depth=std::lerp(a.depth,b.depth,t);
        // Front and rear spars at 15 and 65% chord, covers 0.8 of the full
        // depth apart on average.
        const double box=.5*chord,arm=.8*depth;
        const double pull=ultimate*limit_moment*.5*(moment[i]+moment[i+1])/moment[0]*oblique/(arm*box);
        const double sheet=std::max(thin,pull/(working*metal.yield));
        if(!i)cover.root=sheet;
        area+=box*length/steps;volume+=sheet*box*length/steps;
    }
    cover.kg=2.*metal.density*volume;
    cover.panel={volume/area,pitch,framed};
    return cover;
}
double outboard_moment(double u){
    u=std::clamp(u,0.,1.);
    const double s=std::sqrt(1.-u*u);
    return s*s*s-1.5*u*(std::acos(u)-u*s);
}
WingCover size_wing(const Airframe& spec){
    return size_wing({spec.plan.ribs.data(),std::size_t(spec.plan.count)},ElasticAirframe::design_moment(spec),
                     rivet_pitch(spec.body_radius()),section_material(spec,RootL));
}

} // namespace aircombat
