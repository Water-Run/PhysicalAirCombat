// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool value,const char* reason){if(!value)throw std::runtime_error(reason);}
Geo point(double x,double z,double height){return {26.-z/110790.,119.+x/100120.,height};}
void discharge(){
    Terrain terrain("data/terrain/strait.acd");
    Mission m;m.weather=Weather::thunder;m.seed=3;m.environment_rate=60.;
    m.physics_hz=120;
    World storm("data/fdm",terrain,m);
    int flashes=0;
    for(int k=0;k<360;++k){
        storm.step();
        for(const auto& f:storm.flashes)if(f.tick==k){
            ++flashes;
            check(f.channel.size()==27 && f.channel.front().alt>f.channel.back().alt,"invalid channel");
            check(f.channel.front().alt>1700.,"discharge originated outside cloud");
        }
    }
    check(flashes>0,"unstable cells did not discharge");
    m.environment_rate=0.;
    World frozen("data/fdm",terrain,m);
    frozen.advance(90);
    check(frozen.flashes.empty(),"frozen charge progressed");
    Start init;Systems hot(init),normal(init);
    const auto cmd=Systems::initial(init);
    FlightState state{};
    normal.update(state,cmd);
    hot.receive_surge(90.);
    hot.update(state,cmd);
    check(hot.state().bus_volts<normal.state().bus_volts,"limiter did not respond");
    for(int i=0;i<120;++i)hot.update(state,cmd);
    check(hot.state().surge_heat_j<.02,"protective limiter did not cool");
    std::cout<<"thunder channels "<<flashes<<'\n';
}
void compare(){
    Mission m;
    m.weather=Weather::cyclone;
    m.seed=8727;
    auto grid=climate_grid(m.weather,m.seed,m.runway);
    const double ex=grid.eye_east,ez=grid.eye_south;
    auto at=[&](double d,double h=700.){return wind_at(m,point(ex+d,ez,h),0.);};
    auto centre=at(0.),west=at(-26000.),east=at(26000.),outer=at(163000.);
    check(east.north>10. && west.north< -10.,"vortex circulation");
    check(centre.pressure_hpa<west.pressure_hpa && west.pressure_hpa<outer.pressure_hpa,"pressure gradient");
    check(centre.cover<.02 && east.cover>.72 && east.top>8300. && east.rain>centre.rain,"eye and eyewall");
    check(at(26000.,16600.).rain==0.,"precipitation above top");
    auto a=point(ex+24800.,ez,2340.),b=point(ex+26900.,ez,2340.);
    auto in=transmission(m,a,b,0.);
    auto reverse=transmission(m,b,a,0.);
    check(in.visible<in.infrared && in.infrared<in.radio && in.radio<1.,"spectral ordering");
    check(std::abs(in.visible-reverse.visible)<1.e-11,"path reversal changed extinction");
    auto hi=a,hj=b;hi.alt=hj.alt=17500.;
    check(transmission(m,hi,hj,0.).visible>in.visible,"clear line above cloud");
    auto from=wind_at(m,a,0.);
    auto moving=wind_at(m,a,1423.);
    m.environment_rate=0.;
    auto frozen=wind_at(m,a,1423.);
    check(from.rain==frozen.rain && from.east==frozen.east && from.pressure_hpa==frozen.pressure_hpa,"frozen weather drifted");
    check(std::abs(moving.rain-from.rain)>.02,"cloud does not advect");
    // Read a texel centre back through the exact path used by simulation.
    const int i=71,j=111;
    auto centre_texel=wind_at(m,point((i+.5)*grid.metres,(j+.5)*grid.metres,700.),0.);
    const int k=4*(j*grid.edge+i);
    check(std::abs(centre_texel.base-20.*grid.pixels[k])<1.e-5,"cloud base differs from GPU atlas");
    check(std::abs(centre_texel.cover-grid.pixels[k+2]/255.)<1.e-6,"cloud cover differs from GPU atlas");
    m.weather_seed=55;
    check(climate_grid(m.weather,55,0).pixels!=grid.pixels,"unchanged seed field");
    check(climate_grid(m.weather,m.seed,0).pixels==grid.pixels,"same-seed regression");
    m.weather=Weather::clear;
    auto dry=wind_at(m,a,250.);
    check(dry.rain==0. && dry.cover==0. && dry.pressure_hpa==m.pressure_msl,"clear-air baseline");
    std::cout<<"eye "<<centre.pressure_hpa<<" wall "<<east.pressure_hpa<<" cover "<<east.cover
        <<" optical "<<in.visible<<" infrared "<<in.infrared<<" radio "<<in.radio<<'\n';
}
}
int main(){
    try{
        compare();discharge();
        Mission m;m.weather=Weather::clear;
        m.humidity=24.;
        const auto field=wind_at(m,point(0,0,600.),12.);
        const double dry=moisture(m,field,600.);
        m.humidity=92.;
        const double damp=moisture(m,field,600.);
        check(std::abs(dry-.24)<1.e-8 && std::abs(damp-.92)<1.e-8,"humidity observation lost");
        check(condensate(15.,92000.,dry,5800.)==0.,"cloud formed in dry air");
        const double wet=condensate(15.,92000.,damp,5800.);
        check(wet>0. && wet<.01 && condensate(15.,92000.,damp,0.)==0.,"pressure condensation");
        check(condensate(15.,92000.,damp,6800.)>wet,"lost pressure response");
        check(ice_saturation(-44.,.93)>1. && ice_saturation(3.,.99)==0.,"ice saturation");
        std::cout<<"air parcel kg/kg "<<wet<<" dry "<<dry<<" RH "<<damp<<'\n';
    }
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
