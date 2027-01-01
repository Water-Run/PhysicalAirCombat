// SPDX-License-Identifier: GPL-3.0-or-later
// Controlled initial-value tests. The preparation changes the material,
// never the commanded force, angular velocity or attitude after release.
#include <aircombat/flight.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok,const char* text){if(!ok)throw std::runtime_error(text);}
Mission flight(std::string_view aircraft,double pitch,bool assist=false){
    Mission m;
    m.aircraft=aircraft;m.physics_hz=540;m.weather=Weather::clear;m.fuel=.75;m.loadout=3;
    m.assist=assist;m.assist_level=assist?1:0;m.bare_controls=!assist;m.pilot_tolerance=0.;
    m.test={TestConditions::Kind::flight,3000.,175.,0.,0.,pitch};
    m.test.power=.74;
    return m;
}

void prepare(Structure& frame,int id,bool partial=false){
    const auto& p=frame.part(id);
    const auto h=p.half;
    const auto work=section_material(frame.spec(),id).specific_work()*p.mass*frame.compressive_fraction(id);
    if(partial){
        const auto point=p.center+Vec{-.8*h.x,.65*h.y,-.25*h.z};
        frame.crush(id,point,{},.37,.043*work);
        check(frame.volume(id).lost>0 && !p.detached,"partial fixture did not leave a pierced surface");
    }else{
        frame.crush(id,p.center,{},.7*h.length(),work);
        check(p.detached,"prescribed material loss left the surface connected");
    }
}

struct TailResponse {
    double pitch_nm,roll_nm,p,q,cg,port,starboard;
};
TailResponse horizontal(Terrain& terrain,bool assist,int lost,double command){
    World w("data/fdm",terrain,flight("J-8I",3.,assist));
    auto& a=w.at(0);
    if(lost>=0)prepare(a.structure,lost);
    a.input.touch.pitch=command;
    w.advance(132);
    const auto& f=a.flight;
    const auto& s=a.structure;
    check(a.keyboard_help()==assist && a.alive() && !s.part(Tail).detached &&
          !s.part(FinL).detached,"fixture changed the assistance or removed the carrier");
    return {f.aero_pitch_nm,f.aero_roll_nm,f.p_rad_s,f.q_rad_s,f.mass_center.x,
            s.wing_state(0).elevator.angle,s.wing_state(1).elevator.angle};
}

void horizontal_pairs(Terrain& terrain){
    double response[2]{};
    for(bool assist:{false,true}){
        const auto intact=horizontal(terrain,assist,-1,.28);
        const auto pushed=horizontal(terrain,assist,-1,-.28);
        const auto left=horizontal(terrain,assist,StabL,.28);
        const auto right=horizontal(terrain,assist,StabR,.28);
        const auto reverse=horizontal(terrain,assist,StabL,-.28);
        const auto neutral=horizontal(terrain,assist,StabL,0.);
        const double pair=intact.pitch_nm-pushed.pitch_nm;
        const double single=left.pitch_nm-reverse.pitch_nm;
        check(std::abs(intact.p)<.001 && std::abs(intact.roll_nm)<50.,"symmetric command rolled intact tail");
        check(left.cg>0. && right.cg<0. && std::abs(left.cg+right.cg)<1.e-5 &&
              std::abs(left.pitch_nm-right.pitch_nm)<100. &&
              std::abs(left.roll_nm+right.roll_nm)<100. && std::abs(left.p+right.p)<.001,
              "mirrored stabilizer losses did not mirror their moment arms");
        check(left.port==0. && right.starboard==0. && left.starboard<-.05 && right.port<-.05 &&
              left.roll_nm>0. && right.roll_nm<0. && reverse.roll_nm<0.,
              "control force applied at a missing stabilizer");
        check(pair>single && single>0. && left.q>neutral.q && neutral.q>reverse.q,
              "single horizontal surface lost or duplicated its pitch response");
        response[assist]=left.p;
        std::cout<<"J-8I assist "<<assist<<", push/pull differential "<<pair<<" / "<<single
                 <<" N m, left/right loss roll "<<left.roll_nm<<" / "<<right.roll_nm
                 <<" N m, p "<<left.p<<" / "<<right.p<<" rad/s\n";
    }
    check(response[0]>response[1] && response[1]>0.,"assistance failed to change the coupled roll response");
}

enum class Input { slip, spin, pedal };
double vertical(Terrain& terrain,int damage,Input input,double sign){
    World w("data/fdm",terrain,flight("Su-15TM",2.));
    auto& a=w.at(0);
    const auto& f=a.flight;
    if(damage)prepare(a.structure,FinL,damage==1);
    w.step();
    // A transverse impulse at the actual CG adds sideslip. Two opposed
    // impulses at equal distances from it add yaw without translation.
    if(input==Input::slip)a.dynamics.impulse(f.mass_center,{sign*8.*f.mass_kg,0.,0.});
    if(input==Input::spin)for(double k:{-1.,1.})
        a.dynamics.impulse(f.mass_center+Vec{0.,0.,k},{-k*sign*f.inertia_kg_m2[2]*.25*.5,0.,0.});
    if(input==Input::pedal)a.input.touch.yaw=sign*.45;
    w.advance(input==Input::pedal?112:4);
    const double fin=a.structure.fin_support(FinL);
    check(a.alive() && !a.structure.part(Tail).detached && (damage==0?fin>.99:
          damage==1?fin>0. && fin<1.:fin==0.),"vertical surface state changed during the sample");
    if(input==Input::slip)check(f.beta_deg*sign>2. && std::abs(f.r_rad_s)<.04,"uncontrolled slip input");
    if(input==Input::spin)check(f.r_rad_s*sign>.2 && std::abs(f.beta_deg)<.2,"uncontrolled spin input");
    return f.aero_yaw_nm;
}

void vertical_pairs(Terrain& terrain){
    for(auto input:{Input::slip,Input::spin,Input::pedal}){
        double response[3]{};
        for(int damage=0;damage<3;++damage){
            const auto plus=vertical(terrain,damage,input,1.);
            const auto minus=vertical(terrain,damage,input,-1.);
            response[damage]=.5*(plus-minus);
        }
        std::cout<<"Su-15TM "<<(input==Input::slip?"slip":input==Input::spin?"spin":"pedal")
                 <<", yaw differential "<<response[0]<<" / "<<response[1]<<" / "<<response[2]<<" N m\n";
        if(input==Input::spin)
            check(response[0]<0. && response[0]<response[1] && response[1]<response[2],
                  "missing vertical material retained full yaw damping");
        else
            check(response[0]>0. && response[0]>response[1] && response[1]>response[2],
                  "vertical area did not change sideslip or pedal response");
        if(input==Input::pedal)check(std::abs(response[2])<.01*response[0],"rudder still acts in thin air");
    }
}

struct BodySample {
    double normal,datum_moment;
};
BodySample forward_loss(Terrain& terrain,double pitch,bool missing){
    World w("data/fdm",terrain,flight("B737-800",pitch));
    auto& a=w.at(0);
    const auto& f=a.flight;
    const auto initial=f;
    if(missing)prepare(a.structure,Nose);
    w.step();
    // Use the same free-body integration for the intact reference. This
    // isolates the mass, inertia and pressure changes from switching FDM.
    if(!missing)a.enter_wreck(End::wreck);
    else check(a.end==End::wreck && f.mass_center.z>initial.mass_center.z &&
          f.inertia_kg_m2[1]<initial.inertia_kg_m2[1] && f.mass_kg<initial.mass_kg,
          "nose release left the old CG or inertia");
    const auto q=f.q_rad_s;
    w.advance(2);
    // Evaluate the force couple at the new CG, not the absent nose.
    // At the first nearly level sample the roll/yaw cross term is tiny.
    double torque=f.aero_pitch_nm;
    for(int i=0;i<a.spec.engine_count;++i)
        torque-=(a.structure.part(engine_part(i)).center.y-f.mass_center.y)*f.engines[i].thrust_n;
    const double expected=torque/f.inertia_kg_m2[1];
    const BodySample reading{f.aero_normal_n,f.aero_pitch_nm+f.mass_center.cross(f.aero_force).x};
    std::cout<<"B737-800 nose loss "<<missing<<", initial "<<pitch<<" deg, CG "<<f.mass_center.z-initial.mass_center.z
             <<" m, Iyy "<<f.inertia_kg_m2[1]<<" kg m2, air "<<f.aero_pitch_nm
             <<" N m, total "<<torque<<" N m, qdot "<<f.angular_accel.x<<" / "<<expected<<" rad/s2";
    check(std::abs(f.angular_accel.x-expected)<.001 && (f.q_rad_s-q)*expected>0.,
          "pitch acceleration ignored the measured moment");
    w.advance(177);
    std::cout<<", pitch "<<f.pitch_deg<<" deg, climb "<<f.climb_mps<<" m/s\n";
    if(missing && pitch<0.)check(f.pitch_deg>pitch && f.climb_mps<0.,"confused flight path with pitch attitude");
    return reading;
}

void forebody(Terrain& terrain){
    for(bool missing:{false,true}){
        const auto low=forward_loss(terrain,-.5,missing);
        const auto high=forward_loss(terrain,3.,missing);
        forward_loss(terrain,6.,missing);
        // A secant of measured pressure resultants over this interval
        // only. Pitching couples and drag are included in the moment.
        const double force=high.normal-low.normal;
        check(force>0.,"initial incidence did not change normal force");
        const double arm=-(high.datum_moment-low.datum_moment)/force;
        check(std::isfinite(arm),"invalid pressure resultant");
        std::cout<<"B737-800 nose loss "<<missing<<", delta force arm "<<arm<<" m aft\n";
    }
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        horizontal_pairs(terrain);
        vertical_pairs(terrain);
        forebody(terrain);
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
