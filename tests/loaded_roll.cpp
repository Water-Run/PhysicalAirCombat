// SPDX-License-Identifier: GPL-3.0-or-later
// Full lateral control from level flight and from a held pull at the same
// speed and height, through the production world and the keyboard assistance.
#include <aircombat/flight.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <string>
using namespace aircombat;

namespace {
struct Roll {
    double nz=0.,kept=0.,q=0.,alpha=0.,aileron=0.,demand=0.,peak=0.,quarter=99.,left=0.,stress=0.;
    unsigned broken=0;
    bool alive=true;
};
struct Case {
    const char* aircraft;
    double load,speed=240.,height=5000.,stick=1.;
    int law=2,hz=540;
    bool keep=false; // the stick goes on flying the load during the roll
};
void check(bool ok,const std::string& what){if(!ok)throw std::runtime_error(what);}

Roll fly(const std::string& root,Terrain& ground,const Case& c){
    Mission m;m.aircraft=c.aircraft;m.weather=Weather::clear;m.physics_hz=c.hz;
    m.assist=c.law>0;m.assist_level=c.law;m.bare_controls=c.law==3;m.fuel=.5;
    m.airborne=AirStart{};m.airborne->height=c.height;m.airborne->speed=c.speed;
    World w(root+"/data/fdm",ground,m);
    auto& a=w.at(0);
    InputFrame in;
    double sum=0.,held=0.;
    // The stick flies the load. No state is written.
    const auto pull=[&]{
        const auto& f=a.flight;
        const double error=c.load-f.nz;
        sum=std::clamp(sum+error/w.hz*.25,-1.,1.);
        in.touch.pitch=std::clamp(.09*error+sum-.25*f.q_rad_s,-1.,1.);
        return error;
    };
    for(int i=0;i<w.hz*10;++i){
        const auto& f=a.flight;
        const double error=pull();
        in.touch.roll=std::clamp(-.02*f.roll_deg-.3*f.p_rad_s,-.5,.5);
        in.touch.throttle=std::clamp(.6+.05*(c.speed-f.tas_mps),0.,1.);
        w.issue(0,in);w.step();
        held=std::abs(error)<.2?held+1./w.hz:0.;
        if(held>.35 && (c.load>1.2 || i>w.hz*2))break;
    }
    Roll out;
    out.nz=a.flight.nz;out.q=a.flight.qbar_pa;out.alpha=a.flight.alpha_deg;
    double bank=0.;
    for(int i=0;i<w.hz*3;++i){
        in.touch.roll=i<w.hz*2?c.stick:0.;
        if(c.keep)pull();
        w.issue(0,in);w.step();
        const auto& f=a.flight;
        const double rate=f.p_rad_s/radians;
        out.stress=std::max({out.stress,a.structure.part(RootL).stress,a.structure.part(RootR).stress});
        if(i<w.hz*2){
            bank+=rate/w.hz;
            out.peak=std::max(out.peak,std::abs(rate));
            if(out.quarter>90. && std::abs(bank)>=90.)out.quarter=(i+1.)/w.hz;
            if(i==int(w.hz*(c.keep?1.:.35))){out.demand=a.systems.state().column.x;out.kept=f.nz;}
            if(i==int(w.hz*.35))out.aileron=.5*(a.structure.wing_state(0).aileron.angle-
                                                 a.structure.wing_state(1).aileron.angle)/radians;
        }
        out.left=rate;
    }
    out.broken=a.structure.broken_links();out.alive=a.alive();
    std::cout<<c.aircraft<<" law "<<c.law<<" "<<c.hz<<" Hz stick "<<c.stick<<"  nz "<<out.nz<<" q "<<out.q
             <<" alpha "<<out.alpha<<"  demand "<<out.demand<<" aileron "<<out.aileron<<" deg  peak "<<out.peak<<" deg/s  90 deg in "
             <<out.quarter<<" s  after release "<<out.left<<" deg/s  root "<<out.stress<<"\n";
    return out;
}
}

int main(int argc,char** argv)try{
    const std::string root=argc>1?argv[1]:".";
    Terrain ground(root+"/data/terrain/strait.acd");
    // Class IV, flight phase CO, medium speed. MIL-F-8785C tables IXc and
    // IXd: 90 degrees in 1.0 s from 1 g and 1.1 s from up to 0.8 of the
    // limit load at level 1, 1.4 s at level 2.
    const auto level=fly(root,ground,{"F-15C",1.});
    const auto pull=fly(root,ground,{"F-15C",4.8});
    check(level.quarter<=1.,"F-15C level roll below MIL-F-8785C level 1");
    check(pull.nz>4.5 && pull.quarter<=1.1,"F-15C loaded roll below MIL-F-8785C level 1");
    check(std::abs(pull.aileron)>=.95*std::abs(level.aileron),
          "assistance withheld aileron inside the rolling design envelope");
    const auto fulcrum=fly(root,ground,{"MiG-29A",4.4});
    check(fulcrum.quarter<=1.4,"MiG-29A loaded roll below MIL-F-8785C level 2");
    // Mirror image, the other clocks and the damper after release.
    const auto mirror=fly(root,ground,{"F-15C",4.8,240.,5000.,-1.});
    check(std::abs(mirror.quarter-pull.quarter)<.02 && std::abs(mirror.aileron+pull.aileron)<.3,"left and right roll differ");
    const auto coarse=fly(root,ground,{"F-15C",4.8,240.,5000.,1.,2,120});
    check(std::abs(coarse.quarter-pull.quarter)<.06,"loaded roll depends on the flight clock");
    for(const auto& r:{level,pull,mirror,fulcrum}){
        check(std::abs(r.left)<14.,"roll damper did not stop the roll after release");
        check(r.alive && r.broken==0 && r.stress<1.,"rolling pull inside the envelope damaged the wing");
    }
    // Lift still decides what the ailerons can do. A stalled wing must
    // not gain any authority.
    const auto stalled=fly(root,ground,{"F-20",7.5,170.,5000.});
    check(stalled.alpha>17. && stalled.peak<.4*pull.peak,"stalled wing kept its roll response");
    const auto direct=fly(root,ground,{"F-15C",4.8,240.,5000.,1.,3});
    check(direct.peak>=pull.peak && std::abs(direct.aileron)>=std::abs(pull.aileron),"assistance exceeds the bare surface response");
    // A transport is certified for full aileron at two thirds of its limit
    // load. Beyond that the assistance eases the roll demand.
    // Its spoilers spill lift as the roll begins, 0.2 g of 1.9 here. The demand
    // is read after a second, when the pull has brought the load back.
    const auto cruise=fly(root,ground,{"B737-800",1.5,200.,4000.,1.,2,540,true});
    const auto steep=fly(root,ground,{"B737-800",2.05,200.,4000.,1.,2,540,true});
    check(cruise.demand>.99 && steep.nz>1.8 && steep.kept>1.8 && steep.demand<.95 && steep.demand>.6,"transport roll demand not eased near limit load");
    std::cout<<"loaded roll response OK\n";
}catch(const std::exception& e){std::cerr<<"Failure: "<<e.what()<<'\n';return 1;}
