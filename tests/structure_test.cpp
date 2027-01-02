// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
#include <algorithm>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void test(bool yes,const char* msg) {
    if(!yes)throw std::runtime_error(msg);
}
FlightState cruise(){
    FlightState s;
    s.tas_mps=150;s.altitude_m=1200;s.mass_kg=7000;s.nz=1;s.fuel_kg=1200;
    return s;
}
double attached_mass(const Structure& s){
    double mass=0.;
    for(const auto& p:s.parts())if(p.active && !p.detached)mass+=p.mass;
    return mass;
}
double work(const Structure& s,int id){
    return s.part(id).mass*section_material(s.spec(),id).specific_work()*s.compressive_fraction(id);
}
void balance(Structure& s,double initial){
    double accounted=attached_mass(s);
    for(const auto& piece:s.take_skin())accounted+=piece.mass;
    for(const auto& piece:s.take_detached())accounted+=piece.mass;
    test(std::abs(initial-accounted)<1.e-6,"released stock counted twice or missing");
}

// Remove material at equal span and leave the same number of columns.
// The surviving chord can carry loads only through its own fittings.
void cut_rib(Structure& s,int id,const Rib& rib,int row,int start,int end,
             double radius,double fraction){
    const int side=(id-RootL)%2;
    const auto& sheet=s.wing_state(side);
    const double energy=fraction*s.part(id).mass*section_material(s.spec(),id).specific_work();
    for(int j=0;j<depth_cells;++j){
        if(j>=start && j<=end)continue;
        for(int i=0;i<44 && !sheet.hole(row,j);++i)
            s.crush(id,rib.point(side,(j+.5)/depth_cells),{},radius,energy,row/5);
    }
    for(int j=0;j<depth_cells;++j)
        test(sheet.hole(row,j)==(j<start || j>end),"incorrect transverse damage profile");
}

void lug_support(){
    const auto& a=airframe("F-15C");
    const auto& plan=a.plan;
    FlightState f;
    f.mass_kg=a.dry_mass+.75*a.fuel_capacity_kg;
    f.agl_m=f.altitude_m=2400.;
    for(int side:{0,1}){
        const int station=2+side,id=Pylon0+station;
        const auto x=std::abs(a.stations[station].x);
        const double lo=plan.ribs[0].span,hi=plan.ribs[plan.division].span;
        const int row=int((x-lo)/(hi-lo)*(span_cells/2));
        double reference=0.;
        // The pylon fittings cover chord cells 1 to 4. Keep all of them, one, none.
        for(int first:{1,4,5}){
            Structure s(a);
            s.station(station,84.);
            s.station(station^1,84.);
            const double mass=attached_mass(s);
            const auto& p=s.part(id);
            cut_rib(s,RootL+side,plan.at(x),row,first,first+3,.09,.00032);
            f.nz=0.;
            s.update(f,{},{});
            test(!s.part(RootL+side).detached && !s.part(WingL+side).detached &&
                 !s.part(Pylon0+(station^1)).detached,"local cut released unrelated fitting");
            test(p.detached==(first==5),"rack detached despite intact lugs or stayed without support");
            if(!p.detached){
                f.nz=1.;
                s.update(f,{},{});
                if(first==1){
                    test(p.mount>.99,"damage away from the bearing affected it");
                    reference=p.load_factor;
                }else{
                    test(p.mount>0. && p.mount<.5 && reference>0. &&
                         p.load_factor>2.*reference,"partial bearing did not take greater stress");
                }
                Structure::Bearing bearing;
                const Vec force{0.,.5*s.station_strength(station),0.};
                constexpr double h=1./720.,inverse=1./15000.;
                const double share=s.contact_limit(id,a.stations[station],force,bearing,inverse,h);
                // The lugs part once the aircraft has moved past their stretch.
                double speed=0.;
                for(int k=0;k<720 && share<1. && !p.detached;++k){
                    speed+=(1.-share)*force.y*h*inverse;
                    Structure::Bearing now;
                    s.contact_limit(id,a.stations[station],force+Vec{0.,speed/(h*inverse),0.},now,inverse,h);
                }
                test((first==1 && share==1. && !p.detached) ||
                     (first==4 && share>0. && share<1. && p.detached),
                     "reaction ignored the surviving lug area");
            }
            balance(s,mass);
        }
    }
}

void outboard_fittings(){
    for(const auto* name:{"F-15C","B737-800","J-7G"}){
        const auto& a=airframe(name);
        const auto& plan=a.plan;
        const double lo=plan.ribs[0].span,hi=plan.ribs[plan.division].span;
        const auto rib=plan.at(std::lerp(lo,hi,4.5/(span_cells/2)));
        const int target=a.id=="B737-800"?MotorL:a.id=="J-7G"?GearL:Pylon2;
        Structure s(a);
        if(target==Pylon2)s.station(2,84.);
        const double initial=attached_mass(s);
        const double outer_mass=s.part(WingL).mass;
        cut_rib(s,RootL,rib,4,0,-1,.09,.001);
        FlightState f;
        f.agl_m=f.altitude_m=2400.;
        f.mass_kg=a.dry_mass+.75*a.fuel_capacity_kg;f.nz=0.;
        s.update(f,{},{});
        auto sample=s;
        balance(sample,initial);
        const auto sheet=s.take_skin();
        const auto pieces=s.take_detached();
        double released=0.;
        for(const auto& cell:sheet)if(cell.part==WingL)released+=cell.mass;
        test(std::abs(released-outer_mass)<1.e-6 && s.part(WingL).mass<1.e-6,
             "wing box mass did not follow the detached material");
        for(int i=span_cells/2;i<span_cells;++i)
            test(s.wing_state(0).frame_lost[i] && !s.wing_state(1).frame_lost[i],
                 "frame followed the wrong wing");
        auto found=std::find_if(pieces.begin(),pieces.end(),
            [&](const auto& piece){return piece.part==target;});
        test(found!=pieces.end() && !found->retained.empty() && found->island>=0,
             "intact fitting failed as the inner span left");
        for(const auto& pad:found->retained){
            const auto seat=std::find_if(sheet.begin(),sheet.end(),
                [&](const auto& cell){return cell.island==found->island && cell.tile==pad.tile;});
            test(seat!=sheet.end() && seat->capacity>0. && seat->tile/depth_cells>4,
                 "retained bearing lacked its own surviving wing material");
        }
    }
}

void last_web(){
    const auto& a=airframe("B737-800");
    const auto& plan=a.plan;
    const double lo=plan.ribs[plan.division].span,hi=plan.ribs[plan.count-1].span;
    const auto rib=plan.at(std::lerp(lo,hi,7.5/(span_cells/2)));
    for(int side:{0,1})for(int web:{2,3,11}){
        const int id=WingL+side;
        Structure s(a);
        const double mass=attached_mass(s);
        cut_rib(s,id,rib,span_cells/2+7,web,web,.08,.001);
        const auto lost=[&](double load){
            Structure sample=s;
            FlightState f;
            f.agl_m=f.altitude_m=2000.;
            f.mass_kg=a.dry_mass+.75*a.fuel_capacity_kg;
            f.nz=load;f.acceleration.y=load*gravity;
            f.aero_normal_n=load*gravity*f.mass_kg;
            Structure::AirLoads flow;
            flow.force[id].y=f.aero_normal_n;
            // A quarter of a second, for the metal to stretch and part.
            bool gone=false;
            for(int step=0;step<30 && !gone;++step){
                sample.residual(f,{},flow);
                gone=sample.wing_state(side).hole(span_cells-1,3);
            }
            test(sample.wing_state(side).frame_lost[span_cells-1]==gone,
                 "missing tip retained frame stock or unloaded web lost its frame");
            test(!sample.part(RootL+side).detached && !sample.part(id).detached &&
                 !sample.wing_state(1-side).hole(span_cells-1,3),"rupture did not stay local");
            balance(sample,mass);
            return gone;
        };
        // Load in g on the outer panel that parts what is left of the station.
        // A movable edge has no bending path. A strip of cover has no web for
        // the shear. A spar holds until its own metal gives.
        test(lost(0.)==(web==11),"unloaded station parted or a movable edge held");
        if(web==11)continue;
        double low=1.e-4,high=3.;
        for(int k=0;k<16;++k){
            const double mid=std::sqrt(low*high);
            (lost(mid)?high:low)=mid;
        }
        std::cout<<"web "<<web<<" parts at "<<high<<" g\n";
        test(web==2?high<.05:high>.1 && high<1.,"surviving wing web ignored stock or applied load");
    }
}

// Feed the measured span loads back into the lattice. Keep incidence,
// ground clearance and the original cut fixed while varying pressure.
void wind(Structure& s,double q,double incidence=6.,int steps=2){
    FlightState f;
    f.agl_m=f.altitude_m=1200.;
    f.qbar_pa=q;
    // Denser air instead of more speed, as in a pressurised tunnel. The lift
    // coefficient would change on the way through the speed of sound.
    f.tas_mps=std::min(std::sqrt(2.*q),200.);
    f.alpha_deg=incidence;
    SystemsState systems;
    for(int step=0;step<steps;++step){
        ElasticState flex;
        Actuators actuators;
        s.aerodynamics(f,systems,flex,actuators,{},0.);
        f.aero_normal_n=f.aero_pitch_nm=f.aero_roll_nm=0.;
        for(int i:{0,1}){
            const auto& w=s.wing_state(i);
            auto& wing=flex.wing[i];
            wing.air_normal_n=wing.load_n=w.normal;
            // Lift alone. The wing's own weight relieves it below.
            wing.root_moment_nm=w.moment-s.spec().plan.ribs[0].span*w.normal;
            f.aero_normal_n+=w.normal;
            for(const auto& strip:w.strip){
                f.aero_pitch_nm-=strip.point.z*strip.normal;
                f.aero_roll_nm-=strip.point.x*strip.normal;
            }
        }
        f.aero_force.y=f.aero_normal_n;
        // As in flight at the mass that the wing is designed for. Its own
        // weight hangs at .172 of the span, see ElasticAirframe::solve().
        const auto& spec=s.spec();
        f.nz=f.aero_normal_n/((spec.dry_mass+.75*spec.fuel_capacity_kg)*gravity);
        for(auto& wing:flex.wing)wing.root_moment_nm-=.172*spec.span_m*.076*spec.dry_mass*gravity*f.nz;
        s.update(f,systems,flex);
    }
}

// Share of the metal left at the weakest station of a wing, skin as one
// layer and each of the two spars as three, as the sections are built.
double weakest(const Structure& s,int side){
    const auto& w=s.wing_state(side);
    double least=1.;
    for(int row=0;row<span_cells;++row){
        double left=0.,full=0.;
        for(int j=0;j<depth_cells;++j){
            const double u=(j+.5)/depth_cells;
            if(u<.115 || u>=s.spec().plan.hinge)continue;
            const double depth=std::sqrt(4.*u*(1.-u))*(1.-.47*u),stock=depth*depth*(j==3 || j==7?4.:1.);
            full+=stock;left+=stock*(1.-w.damage[row*depth_cells+j]);
        }
        least=std::min(least,left/full);
    }
    return least;
}

double residual_wing(const char* name,double radius,double incidence=6.){
    const auto& spec=airframe(name);
    const auto& plan=spec.plan;
    const auto rib=plan.at(std::lerp(plan.ribs[0].span,plan.ribs[plan.division].span,.71));
    Structure s(spec);
    const double initial=attached_mass(s);
    // Loads as shares of the lift that the wing is designed for. The lift of
    // the whole wing grows with the dynamic pressure at a fixed incidence.
    auto light=s;
    wind(light,100.,incidence);
    const double lift=std::abs(light.wing_state(0).normal)+std::abs(light.wing_state(1).normal);
    // Pushing over, the limit is 1 g for a transport and .44 of the pull for
    // the others, the same envelope as in Structure::load().
    const double envelope=incidence>0.?1.:spec.limit_g<=2.5?1./spec.limit_g:.44;
    const double limit=100.*envelope*spec.limit_g*(spec.dry_mass+.75*spec.fuel_capacity_kg)*gravity/lift;
    // Metal stretches before it parts, which takes a moment under load.
    constexpr int held=30;
    auto intact=s;
    wind(intact,limit,incidence,held);
    test(!intact.part(WingR).detached && !intact.part(RootR).detached,"intact wing broke at its limit load");
    s.crush(RootR,rib.point(1,.29),{},radius*rib.chord(),.25*work(s,RootR));
    auto gentle=s;
    wind(gentle,.1*limit,incidence,held);
    balance(gentle,initial);
    const double stock=weakest(s,1);
    if(stock<.1){
        // Both spars are gone, a strip of skin cannot hold even this.
        std::cout<<name<<" at "<<incidence<<" deg has "<<stock<<" of a section left\n";
        test(gentle.part(WingR).detached && !gentle.part(WingL).detached,"wing without spars held");
        return 0.;
    }
    test(!gentle.part(WingR).detached,"opening alone severed the spar");
    // Force on the right wing that breaks it. A torn wing lifts less at the
    // same pressure, so the lift is measured at a light load and scaled.
    const auto strength=[&](const Structure& wing){
        double low=.1,high=6.;
        auto light=wing;
        wind(light,low*limit,incidence);
        const auto& state=light.wing_state(1);
        const double lift=std::abs(state.normal)/low,bending=std::abs(state.moment-plan.ribs[0].span*state.normal)/low;
        for(int k=0;k<10;++k){
            const double mid=std::sqrt(low*high);
            auto trial=wing;
            wind(trial,mid*limit,incidence,held);
            (trial.part(WingR).detached || trial.part(RootR).detached?high:low)=mid;
        }
        return std::array{high,high*lift,high*bending};
    };
    const auto [sound,whole,root]=strength(intact);
    const auto [high,torn,borne]=strength(s);
    std::cout<<name<<" at "<<incidence<<" deg breaks at "<<sound<<" of its limit load, with "<<stock<<" of a section at "<<high<<", "<<torn/1.e3<<" of "<<whole/1.e3<<" kN, root "<<borne/root<<"\n";
    test(sound>1.5,"intact wing below its ultimate load");
    // Bending follows the metal that is left, shear stays with the webs.
    test(torn>.5*stock*whole && torn<whole,"damaged wing strength does not follow the metal that is left");
    wind(s,1.02*high*limit,incidence,held);
    // The torn wing lifts less, so the sound one may reach its own limit first.
    test(s.part(WingR).detached && !s.part(RootR).detached,"damaged section strength or load path");
    test(high>.98*sound || !s.part(WingL).detached,"damage on one side broke the other wing");
    test(!s.part(WingR).air_force.squared() && !s.part(WingR).applied_load.squared(),
         "detached wing still loaded");
    for(int i=section_count/2;i<section_count;++i)
        test(!s.wing_state(1).strip[i].normal,"released span still carrying lift");
    balance(s,initial);
    return torn;
}

void retained_case(){
    // Pull two engines with the same differential load after a local
    // crush. A surviving inner ring can retain the buried core. Empty
    // cells around an exposed case do not supply a circumferential tie.
    for(bool buried:{false,true}){
        Structure s(airframe(buried?"F-20":"F-15C"));
        const int id=buried?MotorL:MotorR;
        const auto& motor=s.part(id);
        const double initial=attached_mass(s);
        const double energy=motor.mass*section_material(s.spec(),id).specific_work();
        s.crush(id,motor.center+Vec{0.,0.,-.3*motor.half.z},{},.8,.23*energy);
        Structure::AirLoads flow{};
        flow.force[id]={0.,1.e6,0.};
        FlightState f;
        f.agl_m=f.altitude_m=1400.;
        f.nz=0.;
        // Apply the same 37.5 ms pulse as the original 18 steps at 480 Hz.
        for(int k=0;k*fixed_dt<18./480. && !motor.detached && !motor.contained;++k)s.update(f,{},{},&flow);
        test(s.volume(id).lost>0 && motor.mass>0. && motor.contained==buried && motor.detached!=buried,
             "engine containment ignored remaining case or surrounding shell");
        balance(s,initial);
    }
}
void wing_mounted_legs(){
    // A bending couple removes the whole panel at the attachment,
    // without first eroding any skin at the retracted wheel.
    for(const auto* name:{"J-7G","J-8I","MiG-29A"}){
        Structure s(airframe(name));
        const double initial=attached_mass(s);
        const bool outboard=s.spec().id!="MiG-29A";
        const double moment=1.95*ElasticAirframe::design_moment(s.spec());
        ElasticState flex;
        flex.wing[0].root_moment_nm=moment;
        const auto f=cruise();
        for(int k=0;k<24;++k)s.update(f,{},flex);
        test(s.part(RootL).detached && !s.part(RootR).detached && !s.part(GearR).detached,
             "one-sided overload reached the opposite support");
        test(s.part(GearL).detached==outboard,"gear support did not follow mounting station");
        flex.wing[0].root_moment_nm=0.;
        flex.wing[1].root_moment_nm=moment;
        for(int k=0;k<24;++k)s.update(f,{},flex);
        test(s.part(RootR).detached && s.part(GearR).detached==outboard &&
             !s.part(NoseGear).detached,"wheel hung from absent wing or lost an unrelated leg");
        balance(s,initial);
    }
}
void trunnion(){
    for(const auto* name:{"B737-800","A340-313","Trident-1E"}){
        const auto& spec=airframe(name);
        const auto* leg=gear_leg(name,2);
        test(leg,"missing main gear geometry");
        const auto rib=spec.plan.at(leg->pivot.x);
        for(bool seat:{false,true}){
            Structure s(spec);
            const double initial=attached_mass(s);
            const double chord=seat?(leg->pivot.z-rib.leading)/rib.chord():.15;
            s.crush(RootR,rib.point(1,chord),{},.085*rib.chord(),.075*work(s,RootR));
            FlightState f;
            f.nz=0.;
            s.update(f,{},{});
            test(s.part(GearR).detached==seat && !s.part(GearL).detached && !s.part(RootR).detached,
                 "stowed main gear did not follow damaged trunnion");
            balance(s,initial);
        }
    }
}
void rear_saddle(){
    const auto& spec=airframe("MiG-29A");
    for(double where:{-.47,.84}){
        Structure s(spec);
        const double initial=attached_mass(s);
        const auto& p=s.part(MotorR);
        const auto energy=p.mass*section_material(spec,MotorR).specific_work();
        s.crush(MotorR,p.center+Vec{0,0,where*p.half.z},{},.45,.146*energy);
        test(s.part(StabR).detached && s.part(FinR).detached==(where<0.)
             && s.part(GearR).detached==(where<0.),"saddle released unrelated or retained unsupported fittings");
        for(int id:{StabL,FinL,GearL})test(!s.part(id).detached,"saddle damaged opposite bearing");
        balance(s,initial);
    }
}

// A swept trailing edge can be isolated by a notch in the plate and
// another in its carrier. The nominal box still has a path through air.
// Compare mirrored fixtures, either contact order and a surviving web.
void tapered_plate(){
    const auto& spec=airframe("B-52H");
    for(int side:{0,1})for(bool carrier_first:{false,true})for(bool complete:{false,true}){
        Structure s(spec);
        const double initial=attached_mass(s);
        const int id=StabL+side,root=side?0:3,adjacent=side?1:2;
        const auto& grid=s.volume(id);
        auto open=[&](int member,int row,int b,int c){
            const auto& p=s.part(member);
            const auto& box=s.volume(member);
            const auto at=MaterialGrid::point(p,row+.5,b+.5,c+.5);
            const auto tile=MaterialGrid::index(row,b,c);
            const double pulse=.2*work(s,member)/(MaterialGrid::size-box.lost);
            for(int pass=0;pass<15 && box.strain[tile]<1.f;++pass)
                s.crush(member,at,{},.05,pulse);
            test(box.strain[tile]>=1.f,"incomplete local test opening");
        };
        const auto backing=[&]{open(Tail,10,side?2:1,3);};
        if(carrier_first)backing();
        for(int c:{1,2})open(id,10,root,c);
        open(id,11,adjacent,1);
        const int tile=MaterialGrid::index(11,root,1);
        test(grid.strain[tile]<1.f,"supported surface released before the second cut");
        if(complete)open(id,11,adjacent,2);
        if(!carrier_first){
            test(grid.strain[tile]<1.f,"intact root failed to support the rear edge");
            backing();
        }
        test(!s.part(id).detached && !s.part(Tail).detached && !s.volume(StabL+1-side).lost,
             "local plate release removed the carrier or opposite stabilizer");
        test((grid.strain[tile]>=1.f)==complete && (grid.strain[tile+1]>=1.f)==complete,
             "swept plate bridged the empty corner of the material box");
        double accounted=attached_mass(s),released=0.;
        int group=-1,tiles=0;
        for(const auto& loss:s.take_skin()){
            accounted+=loss.mass;
            if(loss.part!=id || loss.island<0)continue;
            if(group<0)group=loss.island;
            test(group==loss.island && (loss.tile==tile || loss.tile==tile+1),
                 "support loss moved the wrong material to a loose plate");
            ++tiles;released+=loss.mass;
        }
        for(const auto& piece:s.take_detached())accounted+=piece.mass;
        test(tiles==(complete?2:0) && std::abs(initial-accounted)<1.e-6 &&
             std::abs(released-tiles*s.part(id).mass/(MaterialGrid::size-grid.lost))<1.e-6,
             "plate island mass or count mismatch");
    }
}
// The hinge ends the box that carries fin bending. With the chord of the
// rudder counted in, a hole at a rudder station cost the fin nothing.
void rudder_cutout(){
    const auto& spec=airframe("F-20");
    const auto shell=ShellProfile::lookup(spec,FinL);
    test(shell.rudder.x>0. && shell.hinge(.5*(shell.rudder.y+shell.rudder.z))==shell.rudder.x &&
         shell.hinge(shell.rudder.z+.01)==1. && shell.hinge(shell.rudder.y-.01)==1. &&
         ShellProfile::lookup(spec,StabL).hinge(1.)==1.,"fixed chord ignores the hinge");
    double ratio[2]{};
    for(int pierced=0;pierced<2;++pierced){
        Structure s(spec);
        const auto& p=s.part(FinL);
        const Vec h=p.half;
        if(pierced){
            s.crush(FinL,p.center+Vec{-.8*h.x,-.3*h.y,0.},{},.3,.02*work(s,FinL));
            test(s.volume(FinL).lost>0 && !p.detached,"cut-out test must start with a pierced fin");
        }
        Structure::AirLoads flow{};
        FlightState f;
        f.nz=1.;f.agl_m=f.altitude_m=1300.;
        flow.force[FinL]={10000.*h.z*h.y,0.,0.};
        s.update(f,{},{},&flow);
        ratio[pierced]=s.part(FinL).bending_ratio;
    }
    std::cout<<"F-20 fin, demand over yield "<<ratio[0]<<" intact, "<<ratio[1]<<" pierced at the rudder\n";
    test(ratio[0]>0. && ratio[1]>1.05*ratio[0],"hole at a rudder station cost no strength");
}
// A fin that tears off hands its carrier no more than the load at which it
// tore. Only the stump below the tear still bears in full on the tail. A
// whole fin in turn hands on no more than its own mount holds.
void severed_load(){
    const auto& spec=airframe("F-20");
    const auto bear=[&](bool torn,double pressure,double& asked){
        Structure s(spec);
        const auto& p=s.part(FinL);const auto& t=s.part(Tail);
        const Vec h=p.half;
        if(torn)s.crush(FinL,p.center+Vec{-.8*h.x,-.3*h.y,0.},{},.3,.02*work(s,FinL));
        s.crush(Tail,t.center+Vec{.4*t.half.x,.62*t.half.y,-.25*t.half.z},{},.37,.043*work(s,Tail));
        const int before=s.volume(FinL).lost;
        test((before>0)==torn && s.volume(Tail).lost>0 && !p.detached,"the tail must start pierced");
        Structure::AirLoads flow{};
        FlightState f;
        f.nz=1.;f.agl_m=f.altitude_m=1300.;
        flow.force[FinL]={pressure*h.z*h.y,0.,0.};
        // A quarter of a second, for the metal to stretch and part.
        double borne=0.;
        for(int step=0;step<30 && s.volume(FinL).lost==before && !s.part(FinL).detached;++step){
            s.update(f,{},{},&flow);
            if(!step)asked=s.part(FinL).bending_ratio;
            test(s.part(FinL).stress<=rupture_ratio+1.e-9,"a torn fin reported more than it could carry");
            borne=std::max(borne,s.part(Tail).bending_ratio);
        }
        test((torn && asked>rupture_ratio)==(s.volume(FinL).lost>before) || s.part(FinL).detached,"the fin must tear under this load");
        return borne;
    };
    double whole=0.,pierced=0.,last=0.;
    for(double pressure:{1.e4,1.e5,8.e6}){
        const double full=bear(false,pressure,whole),torn=bear(true,pressure,pierced);
        std::cout<<"F-20 tail, demand over yield "<<full<<" under a whole fin at "<<whole<<", "<<torn<<" under one at "<<pierced<<'\n';
        if(pierced<rupture_ratio)test(std::abs(torn-full)<.05*full,"a sound section lost load on its way");
        else if(whole<rupture_ratio)test(torn<.9*full,"a torn fin loaded its carrier beyond its breaking load");
        else test(full<3.*last && torn<3.*last,"a mount handed on more than it holds");
        last=full;
    }
    test(pierced>10.,"no overload in the last case");
}
void residual_shell(const char* name,int id){
    const Structure sound(airframe(name));
    const double initial=attached_mass(sound);
    // The lightest blow that takes material out. How much that needs follows
    // from the gauge of the shell.
    const auto struck=[&](double share){
        Structure s=sound;
        const auto& p=s.part(id);
        const Vec h=p.half;
        const Vec hit=p.center+Vec{id==FinL?-.8*h.x:id==StabL?.65*h.x:.4*h.x,
                                   id==FinL?.65*h.y:.62*h.y,id==Nose?.65*h.z:-.25*h.z};
        s.crush(id,hit,{},id==Nose?.58:.37,share*work(s,id));
        return s;
    };
    double share=.03;
    while(share<.5 && !struck(share).volume(id).lost)share*=1.1;
    test(share<.5,"half of its crushing work left a shell whole");
    const Structure s=struck(share);
    const Vec h=s.part(id).half;
    const bool upright=id==FinL;
    const int removed=s.volume(id).lost;
    test(!s.part(id).detached,"test must start with a partially pierced member");
    // A steady transverse pressure for a third of a second.
    const auto press=[&](double pressure,double& asked){
        auto specimen=s;
        Structure::AirLoads flow{};
        FlightState f;
        f.nz=1.;
        f.agl_m=f.altitude_m=1300.;
        const double force=4.*pressure*h.z*(upright?h.y:h.x);
        flow.force[id]=upright?Vec{force,0,0}:Vec{0,force,0};
        specimen.update(f,{},{},&flow);
        asked=specimen.part(id).bending_ratio;
        const auto gave=[&]{return specimen.volume(id).lost>removed || specimen.part(id).detached;};
        for(int i=0;i<60 && !gave();++i)specimen.update(f,{},{},&flow);
        const bool broke=gave();
        balance(specimen,initial);
        return broke;
    };
    // Demand over yield grows with the pressure. Above the hardened strength
    // of the metal the cut runs, well below it nothing more is lost.
    const double mild=.1*sound.spec().limit_g*(sound.spec().dry_mass+.75*sound.spec().fuel_capacity_kg)*gravity/sound.spec().area_m2;
    for(double sign:{1.,-1.}){
        double base=0.,asked=0.;
        const bool kept=!press(sign*mild,base);
        std::cout<<name<<" part "<<id<<" pierced by "<<share<<" of its work, demand over yield "<<base<<" at "<<sign*mild<<" Pa\n";
        test(kept && base>0.,"unloaded cut kept shedding");
        const double breaking=mild*rupture_ratio/base;
        test(!press(sign*.6*breaking,asked),"pierced shell shed below its strength");
        test(press(sign*1.4*breaking,asked) && asked>rupture_ratio,"pierced shell carried excessive transverse load");
        std::cout<<name<<" part "<<id<<" pierced by "<<share<<" of its work parts at "<<sign*breaking/mild*.1<<" of the pressure at the limit load\n";
    }
}

void residual_mount(){
    const auto& spec=airframe("B737-800");
    int loss=0;
    // Same work and same missing mass, above and below the centreline.
    // The lower case can tear without removing both pylon attachments.
    for(double y:{-.85,.85}){
        Structure s(spec);
        const auto& p=s.part(MotorR);
        const double initial=attached_mass(s);
        const double energy=.03*p.mass*section_material(spec,MotorR).specific_work();
        for(double z:{-.52,.32}){
            test(!p.detached,"one remaining seat did not retain nacelle");
            s.crush(MotorR,p.center+Vec{0,y*p.half.y,z*p.half.z},{},.34,energy);
        }
        if(y<0.)loss=s.volume(MotorR).lost;
        test(loss>0 && loss==s.volume(MotorR).lost,"unequal case damage in mounting comparison");
        test(p.detached==(y>0.) && !s.part(MotorL).detached,"suspended case bypassed upper mount");
        balance(s,initial);
    }
}

void severed_box(){
    const auto& spec=airframe("Trident-1E");
    const auto& plan=spec.plan;
    const auto rib=plan.at(std::lerp(plan.ribs[0].span,plan.ribs[plan.division].span,.71));
    Structure s(spec);
    const double initial=attached_mass(s);
    s.crush(RootR,rib.point(1,.29),{},.165*rib.chord(),.25*work(s,RootR));
    wind(s,0.);
    test(s.part(WingR).detached && !s.part(RootR).detached && !s.part(WingL).detached,
         "moving skins bridged a severed box");
    balance(s,initial);
}

void residual_support(){
    const int previous=physics_hz;
    set_physics_hz(live_physics_hz);
    // The lower cover is the weaker one under compression.
    test(residual_wing("J-8I",.097)>residual_wing("J-8I",.097,-6.),"wing stronger when pushed than when pulled");
    residual_wing("Trident-1E",.097);
    residual_wing("MiG-29A",.097);
    residual_wing("MiG-29A",.165);
    residual_wing("B737-800",.097);
    retained_case();
    lug_support();
    outboard_fittings();
    last_web();
    wing_mounted_legs();
    trunnion();
    rear_saddle();
    tapered_plate();
    residual_mount();
    severed_box();
    rudder_cutout();
    severed_load();
    residual_shell("MiG-29A",Nose);
    residual_shell("MiG-29A",FinL);
    residual_shell("MiG-29A",StabL);
    residual_shell("B737-800",StabL);
    set_physics_hz(previous);
}
void exercise(const char* id) {
    const auto& spec=airframe(id);
    FlightState state=cruise();
    SystemsState sys;
    ElasticState flex;
    Structure s(spec);
    std::cout<<id<<": "<<s.node_count()<<" nodes, "<<s.link_count()<<" links\n";
    for(int k=0;k<1800;k++)s.update(state,sys,flex);
    test(!s.lost() && s.effects().aero.lift==1 && s.broken_links()==0,"spurious damage");
    const auto& panel=s.part(WingL);
    const Vec impact=panel.center+panel.half;
    // Enough to bend the outer panel: 20.5 m/s. At 18 m/s the one of the MiG-29,
    // which starts at the inner end of its aileron, has only begun to yield.
    // At 5 m/s the box takes the blow as a spring. What is left of that swing
    // is the scale for a set.
    double spring=0;
    {
        auto mild=s;
        mild.hit(WingL,{impact,{0,1,.26},.4});
        for(int k=0;k<164;k++)mild.update(state,sys,flex);
        for(auto d:mild.part(WingL).delta)spring=std::max(spring,d.length());
        std::cout<<"left after an elastic blow="<<spring<<'\n';
        test(spring<.0005 && !mild.broken_links() && mild.plastic_work(WingL)<=0.,"elastic response");
    }
    s.hit(WingL,{impact,{0,1,.26},.8});
    for(int k=0;k<164;k++)s.update(state,sys,flex);
    double permanent=0;
    for(auto d:panel.delta) {
        test(d.finite(),"non-finite skin");permanent=std::max(permanent,d.length());
    }
    std::cout<<"residual deflection="<<permanent<<" broken="<<s.broken_links()<<'\n';
    test(permanent>5.*spring && permanent<1 && s.plastic_work(WingL)>0. && panel.bent && !panel.detached,"plastic response");
    test(s.effects().aero.roll<1 && s.effects().aero.roll_bias<0,"asymmetric aero coupling");
    s.hit(RootL,{s.part(RootL).center,{.5,-.3,.1},2.});
    test(!s.part(RootL).detached,"exercise bypassed solver");
    for(int k=0;k<32;k++)s.update(state,sys,flex);
    test(s.section_health(RootL)<.99 && !s.part(RootR).detached,"local root damage");
    // A hole halfway along a thick root need not break the fuselage ties.
    // Exercise loss of all remaining supports with a measured root couple.
    ElasticState rupture{};
    rupture.wing[0].root_moment_nm=2.*(spec.dry_mass+.75*spec.fuel_capacity_kg)*
        gravity*spec.limit_g*spec.span_m*.074;
    for(int k=0;k<32;k++)s.update(state,sys,rupture);
    test(s.part(RootL).detached && panel.detached && !s.part(RootR).detached,"hierarchical failure");
    // The main trunnions of the F-20 and F-5E lie in the torn wing, outside
    // the keel. The MiG-29 keeps its inboard bearing. Count every
    // released ID exactly once, including the wheel when it left.
    std::array<int,part_count> notifications{};
    for(const auto& event:s.take_detached())++notifications[event.part];
    for(int part=0;part<part_count;++part){
        const bool released=part==RootL || part==WingL || ((spec.id=="F-20" || spec.id=="F-5E") && part==GearL);
        test(notifications[part]==int(released),"missing, extra or repeated separation notification");
    }
    test(s.take_detached().empty(),"separation queue not drained");
    test((!installation(spec.id,"tank1") || s.effects().fuel_path[0]==0.) && s.effects().leak_kg_s[0]==0. &&
         s.effects().hydro_health[0]<.1,"detached tank pumping or bleeding from parent");
    // Apply a couple without changing measured normal acceleration. A
    // normal operating cycle and an extreme off-axis impulse must diverge.
    Structure spar(spec);
    ElasticState bend{};
    const double rated=ElasticAirframe::design_moment(spec);
    bend.wing[0].root_moment_nm=rated;
    for(int i=0;i<48;i++)spar.update(state,sys,bend);
    test(spar.broken_links()==0,"rated bending broke undamaged structure");
    bend.wing[0].root_moment_nm=1.95*rated;
    for(int i=0;i<22;i++)spar.update(state,sys,bend);
    test(spar.part(RootL).detached && !spar.part(RootR).detached,"overloaded cap retained a wing");
    // The same signed peak held in one direction must cost less life
    // than a reversed excursion through both compression and tension.
    {
        Structure steady(spec),alternating(spec);
        ElasticState input{};
        for(int i=0;i<120;++i){
            input.wing[0].root_moment_nm=1.435*rated;
            steady.update(state,sys,input);
            if((i/15)%2)input.wing[0].root_moment_nm*=-.44;
            alternating.update(state,sys,input);
        }
        test(!steady.part(RootR).detached && !alternating.part(RootR).detached,"opposite root overload");
        test(alternating.part(RootL).detached ||
             alternating.cycle_damage(RootL)>steady.cycle_damage(RootL),"reversed root moment lost its strain history");
    }
    Structure station_case(spec);
    station_case.station(0,110.);
    const auto intact=station_case.integrity();
    station_case.station(0,0.);
    test(std::abs(station_case.integrity()-intact)<1.e-10,"release counted as structural loss");
    auto lateral=cruise();
    lateral.p_rad_s=4.;
    Structure roll(spec),reverse(spec),level(spec);
    roll.update(lateral,sys,flex);
    lateral.p_rad_s=-4.;
    reverse.update(lateral,sys,flex);
    level.update(state,sys,flex);
    const auto left=roll.part(WingL).applied_load;
    const auto right=roll.part(WingR).applied_load;
    test(left.x<0. && right.x>0. && std::abs(left.x+right.x)<1.e-5,"roll tension symmetry");
    test(std::abs(left.x-reverse.part(WingL).applied_load.x)<1.e-5 &&
         std::abs(level.part(WingL).applied_load.x)<1.e-5,"centrifugal term at fixed nz");
    lateral.p_rad_s=0.;lateral.angular_accel={0.,0.,7.};
    Structure accelerated(spec);
    accelerated.update(lateral,sys,flex);
    test(accelerated.part(WingL).applied_load.y>0. && accelerated.part(WingR).applied_load.y<0.,
         "angular acceleration did not oppose wing motion");
    Structure hot(spec);
    sys.controls.engines[0].cutoff=false;
    state.engines[0].running=true;
    state.engines[0].egt_c=550.;
    sys.feed[0]=1.;
    // 3.3 m/s opens the casing and its lines. From about 5 m/s the mounting
    // parts and the engine takes its fire along.
    hot.hit(MotorL,{hot.part(MotorL).center,{.22,.2,-.66},.32,true});
    state.tanks_kg={270.,270.,660.};
    const double fuel_before=state.fuel_kg;
    for(int k=0;k<180;k++){
        // A bare Structure has no pump or mass integrator. Deliver the
        // requested line flow just as Systems and Dynamics do in flight.
        sys.controls.leak_kg_s=hot.effects().leak_kg_s;
        for(int i=0;i<3;++i){
            const double m=std::min(state.tanks_kg[i],fixed_dt*sys.controls.leak_kg_s[i]);
            state.tanks_kg[i]-=m;
            state.fuel_kg-=m;
        }
        hot.update(state,sys,flex);
    }
    const auto& gas=hot.part(MotorL);
    test(gas.burned_kg>0. && gas.burned_kg+gas.vented_kg+gas.mist_kg<=fuel_before-state.fuel_kg+.0001,
         "engine fire exceeded supplied mass");
    std::cout<<"hot compartment "<<hot.part(MotorL).fire<<" drive "<<hot.effects().engine_health[0]<<'\n';
    test(hot.effects().engine_health[0]<.62 && hot.part(MotorL).fire>.45,"fire");
    test(hot.effects().engine_health[1]==1,"cross shaft contamination");
    hot.suppress(0);test(hot.part(MotorL).fire==0,"extinguishing");
    Structure miss(spec);
    miss.nearby({100.,-.5,.7},.74);
    test(miss.effects().aero.lift==1.,"distant effect");
    miss.nearby(miss.part(WingL).center+Vec{-.65,.86,-.4},.85);
    // The near wing bears more. Whether it keeps a dent depends on its metal.
    double near_side=0.,far_side=0.;
    for(int k=0;k<32;k++){
        miss.update(state,sys,flex);
        near_side=std::max(near_side,miss.part(WingL).tie_stress);
        far_side=std::max(far_side,miss.part(WingR).tie_stress);
    }
    std::cout<<"near wing "<<near_side<<" of yield, far wing "<<far_side<<'\n';
    test(near_side>1.05*far_side && miss.part(WingL).integrity()<=miss.part(WingR).integrity(),"nearby exposure");
    test(!miss.lost(),"near miss total loss");
    Structure wear(spec);
    state.nz=spec.limit_g*1.47;
    ElasticState proof{};
    proof.wing[0].root_moment_nm=1.65*ElasticAirframe::design_moment(spec);
    for(int k=0;k<4*120;++k)wear.update(state,sys,proof);
    test(wear.effects().hydro_health[1]>.95,"unloaded hydraulic circuit failed with the loaded one");
    test(wear.pilot().incapacitated && wear.pilot().blackout>.9,"G exposure");
    test(wear.effects().hydro_health[0]<.65 && wear.effects().engine_health[0]<.94,
         "systems overload");
    state.nz=1;
    for(int k=0;k<8*120;++k)wear.update(state,sys,flex);
    test(!wear.pilot().incapacitated && wear.pilot().blackout<.09,"vision recovery");
    test(wear.effects().hydro_health[0]<.65,"permanent system damage");
    Structure neg(spec);
    state.nz=-3;
    for(int k=0;k<7*120;++k)neg.update(state,sys,flex);
    test(neg.pilot().redout>.28 && neg.effects().engine_health[0]>.95,"negative g must not destroy the engine on a timer");
    Structure gearFault(spec);
    gearFault.hit(NoseGear,{gearFault.part(NoseGear).center,{0,1,0},1.91});
    for(int k=0;k<32;k++)gearFault.update(cruise(),sys,flex);
    test(gearFault.effects().gear_fault && gearFault.effects().aero.roll==1.,"gear isolated");

    // Verify mirrored aerodynamic coupling from identical left/right damage.
    Structure dmgL(spec),dmgR(spec);
    Actuators actL{},actR{};
    dmgL.hit(WingL,{dmgL.part(WingL).center,{0.,1.,0.},.95});
    dmgR.hit(WingR,{dmgR.part(WingR).center,{0.,1.,0.},.95});
    for(int k=0;k<20;++k){dmgL.update(state,sys,flex);dmgR.update(state,sys,flex);}
    dmgL.aerodynamics(state,sys,flex,actL,{},0.);
    dmgR.aerodynamics(state,sys,flex,actR,{},0.);
    test(actL.aero.roll_bias<0. && actR.aero.roll_bias>0.,"damaged aero roll sign");
    test(std::abs(actL.aero.roll_bias+actR.aero.roll_bias)<.02,"damaged aero mirror mismatch");
    test(std::abs(actL.aero.yaw_bias+actR.aero.yaw_bias)<.02,"damaged yaw mirror mismatch");

    // Verify isolated/damaged non-wing nodes do not explode strain or skin field.
    Structure noseHit(spec);
    const Vec noseAt=noseHit.part(Nose).center;
    noseHit.crush(Nose,noseAt,{0.,15000.,-9000.},.65,noseHit.part(Nose).mass*900.);
    for(int k=0;k<48;++k)noseHit.update(state,sys,flex);
    std::vector<float> tex(Structure::surface_width*Structure::surface_height*4);
    noseHit.field(tex.data(),state);
    for(int id:{Nose,Tail,MotorL,StabL}){
        const auto& member=noseHit.part(id);
        if(!member.active || member.detached)continue;
        test(std::isfinite(noseHit.max_strain(id)) && noseHit.max_strain(id)<1.5,"tetrahedral volume exploded");
        const auto shifted=noseHit.material_point(id,member.center)-member.center;
        test(shifted.finite() && shifted.length()<std::max(1.,member.half.length()),"material drift exceeded bounds");
        for(int j=0;j<24;++j){
            const float* disp=tex.data()+(id*Structure::surface_width+3+j)*4;
            const float* cont=tex.data()+(id*Structure::surface_width+28+j)*4;
            if(cont[3]<=0.f)test(disp[0]==0.f && disp[1]==0.f && disp[2]==0.f,"disconnected node leaked into skin field");
        }
    }

    // Verify bending rupture inboard of a pylon severs the unsupported rack (U250).
    Structure rackCut(spec);
    rackCut.station(2,120.);
    const auto& rack=rackCut.part(Pylon2);
    if(rack.active){
        const int carrier=rack.parent;
        const auto& bay=rackCut.part(carrier);
        const Vec cutPt=Vec{bay.center.x*.5+rack.center.x*.5,bay.center.y,bay.center.z};
        rackCut.crush(carrier,cutPt,{0.,8000.,0.},.95,bay.mass*2800.);
        for(int k=0;k<12;++k)rackCut.update(state,sys,flex);
        if(bay.detached || rackCut.wing_state(0).area_loss[2]>.5)
            test(rack.detached,"unsupported pylon survived severed wing section");
    }

    // High-G overload calibration (U265): design strength must not grow with fuel load.
    // 1.0x rated stays intact; 1.08x tolerates a brief spike; 1.6x ultimate load ruptures rapidly regardless of mass.
    FlightState heavy=state;heavy.mass_kg=spec.dry_mass+spec.fuel_capacity_kg;
    Structure capFresh(spec),capHeavy(spec),capSpike(spec);
    ElasticState spike{};
    const double nominal=ElasticAirframe::design_moment(spec);
    spike.wing[0].root_moment_nm=spike.wing[1].root_moment_nm=1.08*nominal;
    for(int k=0;k<6;++k)capSpike.update(state,sys,spike);
    test(!capSpike.part(RootL).detached,"brief 1.08x transient sheared intact wing root");
    spike.wing[0].root_moment_nm=spike.wing[1].root_moment_nm=1.6*nominal;
    for(int k=0;k<12;++k){capFresh.update(state,sys,spike);capHeavy.update(heavy,sys,spike);}
    test(capFresh.part(RootL).detached && capHeavy.part(RootL).detached,
         "ultimate 1.6x wing root moment did not separate consistently across masses");
}
}
int main() {
    try {
        residual_support();
        for(auto id:{"F-20","MiG-29A","F-5E"})exercise(id);
    }
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
