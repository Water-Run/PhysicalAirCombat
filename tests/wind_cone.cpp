// SPDX-License-Identifier: GPL-3.0-or-later
// The cloth of a wind direction indicator against what its standard asks.
#include <aircombat/wind_cone.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <numbers>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
void check(bool ok,const std::string& why){if(!ok)throw std::runtime_error(why);}
constexpr double knot=.514444,degree=180./std::numbers::pi;
// Mean slope of the cloth beyond the frame, degrees below the horizontal.
double slope(const WindCone& c){
    double sum=0.;
    for(int i=WindCone::framed;i<WindCone::links;++i)sum+=c.droop[i];
    return sum/(WindCone::links-WindCone::framed)*degree;
}
}
int main()try{
    // ICAO Annex 14, 5.1.1.3: at least 3.6 m long and 0.9 m across the mouth.
    check(WindCone::length>=3.6 && 2.*WindCone::mouth>=.9 && WindCone::tail<WindCone::mouth,"the cone is too small");
    const auto still=wind_cone(0.,1.225);
    check(std::abs(slope(still)-90.)<1. && still.drag==0.,"cloth does not hang in still air");
    check(8*WindCone::framed==3*WindCone::links,"the frame is not three eighths of the cone");
    // FAA AC 150/5345-27B, 4.2.4 and 4.2.6: the cone aligns with a wind of
    // 3 kt, and one of 10 kt fills it to its whole length. Its figure 2 has
    // the free part of such a cone bend down by some 25 degrees at the end.
    const auto light=wind_cone(3.*knot,1.225),full=wind_cone(10.*knot,1.225);
    check(slope(light)<80. && light.filled[WindCone::framed]>.05,"3 kt does not move the cloth");
    check(*std::min_element(full.filled.begin(),full.filled.end())==1. && full.droop.back()*degree<30.,"10 kt does not extend the cloth");
    double before=91.;
    for(double kt=0.;kt<=100.;kt+=.5){
        const auto c=wind_cone(kt*knot,1.225);
        check(c.residual<1.e-6,"out of balance at "+std::to_string(kt)+" kt");
        check(slope(c)<before+1.e-9,"more wind lets the cloth down at "+std::to_string(kt)+" kt");
        before=slope(c);
        // What hangs on the swivel: the free cloth, less what the air carries.
        for(int i=WindCone::framed+1;i<WindCone::links;++i)
            check(c.droop[i]>=c.droop[i-1]-1.e-3 && c.droop[i]<=.5*std::numbers::pi+1.e-9,"the cloth folds upwards at "+std::to_string(kt)+" kt");
    }
    // The same dynamic pressure in thinner air gives the same cloth.
    const auto high=wind_cone(8.*knot*std::sqrt(1.225/.9),.9),low=wind_cone(8.*knot,1.225);
    check(std::abs(slope(high)-slope(low))<1.e-6,"density does not act through the dynamic pressure");
    check(slope(wind_cone(8.*knot,.9))>slope(low)+1.,"density has no effect");
    std::cout<<"slope of the free cloth at 3, 5, 10, 15, 25 kt: ";
    for(const double kt:{3.,5.,10.,15.,25.})std::cout<<std::lround(slope(wind_cone(kt*knot,1.225)))<<' ';
    std::cout<<"degrees\n";
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
