// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/weather_kinds.hpp>
#include <cmath>
#include <iostream>
#include <algorithm>
#include <chrono>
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
void span_gradient(){
    Mission m;
    m.measured=true;m.wind_east=6.;m.wind_north=-2.;
    m.weather=Weather::overcast;m.weather_seed=23;
    const auto p=point(5342.,12571.,1480.);
    const Frame heading(14.,8.,53.);
    const auto& spec=airframe("B737-800");
    const auto sample=wind_across(m,p,0.,heading,spec.span_m,spec.length_m);
    const auto base=wind_at(m,p,0.);
    check((sample.velocity()-base.velocity()).length()<1.e-10,"centre wind differs");
    // Same column and eddies travel with the measured mean wind.
    const auto advected=wind_at(m,point(5342.+6.*4.,12571.+2.*4.,1480.),4.);
    check((base.velocity()-advected.velocity()).length()<.001,"advected field not coherent");
    const double radius=.5*spec.span_m;
    auto actual=[&](Vec arm){return wind_at(m,arm.added_to(p),0.).velocity();};
    const Vec left=actual(heading.right*-radius),right=actual(heading.right*radius);
    check(std::abs(sample.shear-heading.up.dot(left-right)*.5)<1.e-9,"wingtip difference or bank sign");
    check((sample.gradient.lateral*spec.span_m-heading.body(right-left)).length()<1.e-9,
          "wind gradient did not use both wing locations");
    const auto reverse=wind_across(m,p,0.,Frame(180.,0.,0.),spec.span_m,spec.length_m);
    const auto forward=wind_across(m,p,0.,Frame(0.,0.,0.),spec.span_m,spec.length_m);
    check(std::abs(forward.shear)>.001 && std::abs(forward.shear+reverse.shear)<1.e-8,
          "reversing aircraft did not exchange updrafts");
    // Along one track, a wide wing feels less of the small eddies than a
    // probe does. A very short one feels the same. Above the clouds the air
    // is much calmer than below.
    const auto rough=[&](double span,double height){
        double sum=0.;Vec last{};
        for(int i=0;i<=4000;++i){
            const auto air=wind_across(m,point(5342.,12571.-6.*i,height),0.,Frame(0.,0.,0.),span,spec.length_m).carried;
            if(i)sum+=(air.y-last.y)*(air.y-last.y);
            last=air;
        }
        return std::sqrt(sum/4000.);
    };
    const double probe=rough(.1,1480.),wide=rough(spec.span_m,1480.),aloft=rough(.1,9500.);
    std::cout<<"updraft change per 6 m: probe "<<probe<<", span of "<<spec.span_m<<" m "<<wide<<", above the clouds "<<aloft<<" m/s\n";
    check(wide<.8*probe && wide>.3*probe,"small eddies moved the whole wing");
    check(aloft<.3*probe && aloft>0.,"air above the clouds as rough as below");
    m.environment_rate=0.;
    const auto frozen=wind_across(m,p,1600.,heading,spec.span_m,spec.length_m);
    check(sample.shear==frozen.shear && (sample.velocity()-frozen.velocity()).squared()==0.,"frozen gradient changed");
    m.weather=Weather::clear;
    const auto calm=wind_across(m,p,16.,heading,spec.span_m,spec.length_m);
    check(calm.shear==0. && calm.gradient.at({13.,4.,-2.}).squared()==0.,"clear-air phantom gradient");
    std::cout<<"wingtip gust difference "<<2.*sample.shear<<" m/s, reversed "<<2.*reverse.shear<<'\n';
}

// Weather of different kinds, or of different days, must not be one picture
// with other colours. Each airfield has to meet the weather it asked for.
void organisation(){
    const auto likeness=[](const WeatherGrid& a,const WeatherGrid& b){
        const int n=int(a.pixels.size()/4);
        double ma=0.,mb=0.,ab=0.,aa=0.,bb=0.;
        for(int i=0;i<n;++i){ma+=a.pixels[4*i+2];mb+=b.pixels[4*i+2];}
        ma/=n;mb/=n;
        for(int i=0;i<n;++i){
            const double x=a.pixels[4*i+2]-ma,y=b.pixels[4*i+2]-mb;
            ab+=x*y;aa+=x*x;bb+=y*y;
        }
        return ab/std::sqrt(std::max(1.,aa*bb));
    };
    const std::array kinds{Weather::scattered,Weather::overcast,Weather::squall,Weather::thunder,Weather::cyclone};
    std::vector<WeatherGrid> days;
    const auto began=std::chrono::steady_clock::now();
    for(const auto kind:kinds)for(unsigned seed:{20u,71u})days.push_back(climate_grid(kind,seed,0));
    const double spent=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-began).count()/double(days.size());
    double alike=0.;
    for(std::size_t i=0;i<days.size();++i)for(std::size_t j=0;j<i;++j)alike=std::max(alike,std::abs(likeness(days[i],days[j])));
    std::cout<<"cloud fields: closest pair "<<alike<<", "<<spent<<" ms each\n";
    check(alike<.4,"two kinds of weather share one cloud field");
    check(WeatherGrid::period>=(125.-109.75)*100120.,"clouds repeat inside the chart");
    for(int runway=0;runway<int(runways().size());runway+=9){
        const auto site=runways()[runway].threshold;
        const auto around=[&](Weather kind,double radius,auto read){
            Mission m;m.weather=kind;m.runway=runway;m.seed=31;
            double best=0.;
            for(int j=-6;j<=6;++j)for(int i=-6;i<=6;++i){
                const Geo p{site.lat+j*radius/6./110790.,site.lon+i*radius/6./100120.,site.alt+300.};
                best=std::max(best,double(read(wind_at(m,p,0.))));
            }
            return best;
        };
        const auto cover=[](const WeatherSample& s){return s.cover;};
        const auto rain=[](const WeatherSample& s){return s.rain;};
        check(around(Weather::scattered,30000.,cover)>.3,"no cloud near the field in broken cloud");
        check(around(Weather::overcast,8000.,cover)>.75,"no overcast at the field");
        check(around(Weather::squall,25000.,rain)>8.,"no squall at the field");
        check(around(Weather::thunder,40000.,rain)>15.,"no storm within reach of the field");
        check(around(Weather::cyclone,90000.,rain)>15.,"no cyclone at the field");
    }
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
// The shared column must equal the one the flight model integrates.
void column(){
    const auto near=[](double a,double b,double part){return std::abs(a-b)<=part*std::abs(b);};
    // US Standard Atmosphere 1976, geometric altitude.
    const double table[][3]={{0.,101325.,1.2250},{5000.,54048.,.73643},{11000.,22700.,.36480},
                             {15000.,12111.,.19476},{20000.,5529.3,.088910}};
    for(const auto& row:table){
        const auto air=air_column(row[0],1013.25,15.,0.);
        check(near(air.pressure_pa,row[1],.0006) && near(air.density,row[2],.0006),"standard atmosphere table");
    }
    const auto hot=air_column(3000.,1013.25,40.,0.),cold=air_column(3000.,1013.25,-10.,0.);
    check(hot.density<cold.density && hot.pressure_pa>cold.pressure_pa,"temperature did not change the column");
    Terrain terrain("data/terrain/strait.acd");
    double worst=0.;
    for(const auto weather:{Weather::clear,Weather::overcast,Weather::cyclone})
        for(const double height:{900.,4200.,9000.,13500.}){
            Mission m;
            m.weather=weather;m.measured=true;m.seed=11;
            m.temperature=weather==Weather::clear?36.:4.;m.pressure_msl=weather==Weather::clear?1021.:996.;
            m.wind_east=7.;m.wind_north=-3.;
            m.airborne.emplace();m.airborne->height=height;
            World w("data/fdm",terrain,m);
            w.advance(30);
            const auto& a=*w.slots.front();
            const auto air=air_at(w.mission,a.geo(),w.time(),a.initial.ground_m);
            const auto& f=a.flight;
            worst=std::max({worst,std::abs(air.pressure_pa/f.static_pressure_pa-1.),
                            std::abs(air.temperature_c-f.static_air_c)/288.,std::abs(air.sound_mps/f.sound_mps-1.)});
            check(a.equipment.instruments().static_pressure>0.,"static port reads nothing");
        }
    check(worst<.002,"shared air differs from the flight model");
    std::cout<<"shared column error "<<worst<<'\n';
}
// Saved plans and tapes store the number of a preset. Its meaning, its cloud
// field and its wind must not move when presets are added. "weather_test
// reference" prints this table. Change it only together with the weather
// of an old number, and say so in the commit.
struct Reference {int kind;unsigned seed;int runway;std::array<double,4> mean;std::array<int,8> texels;std::array<double,8> air;};
Reference measure(int kind,unsigned seed,int runway){
    Reference r{kind,seed,runway,{},{},{}};
    const auto& grid=climate_grid(Weather(kind),seed,runway);
    for(std::size_t i=0;i<grid.pixels.size();++i)r.mean[i%4]+=grid.pixels[i]*4./double(grid.pixels.size());
    for(std::size_t i=0;i<r.texels.size();++i)r.texels[i]=grid.pixels[(i*33179+2621)%grid.pixels.size()];
    Mission m;m.weather=Weather(kind);m.seed=seed;m.runway=runway;
    const auto site=runways()[std::size_t(runway)].threshold;
    for(int i=0;i<2;++i){
        const auto s=wind_at(m,{site.lat+.03*i,site.lon-.05*i,site.alt+400.+2100.*i},37.+600.*i);
        const std::array v{s.north,s.east,s.cover,s.rain};
        std::copy(v.begin(),v.end(),r.air.begin()+4*i);
    }
    return r;
}
const std::array<Reference,12> references{
#include "weather_reference.inc"
};
void numbers(bool print){
    if(print){
        std::cout.precision(9);
        for(int kind=0;kind<6;++kind)for(unsigned seed:{20u,8107u}){
            const auto r=measure(kind,seed,kind*7);
            std::cout<<"    Reference{"<<kind<<','<<seed<<','<<r.runway;
            const auto list=[](const auto& v){char c='{';std::cout<<',';for(auto x:v){std::cout<<c<<x;c=',';}std::cout<<'}';};
            list(r.mean);list(r.texels);list(r.air);
            std::cout<<"},\n";
        }
        return;
    }
    constexpr std::array<std::string_view,6> first{"clear","scattered","overcast","squall","thunder","cyclone"};
    check(weather_kinds.size()>=first.size() && std::equal(first.begin(),first.end(),weather_kinds.begin()),"an old weather number changed its meaning");
    double worst=0.;
    for(const auto& r:references){
        const auto now=measure(r.kind,r.seed,r.runway);
        // One step of the eight bits is left to another compiler's rounding.
        for(std::size_t i=0;i<4;++i)check(std::abs(now.mean[i]-r.mean[i])<.01,"an old weather number has another cloud field");
        for(std::size_t i=0;i<8;++i){
            check(std::abs(now.texels[i]-r.texels[i])<=1,"an old weather number has another cloud field");
            worst=std::max(worst,std::abs(now.air[i]-r.air[i])/(1.+std::abs(r.air[i])));
        }
    }
    std::cout<<"old weather numbers: air differs by "<<worst<<'\n';
    check(worst<.02,"an old weather number has another wind, cloud or rain");
    bool refused=false;
    try{climate_grid(Weather(weather_kinds.size()),20,0);}catch(const std::invalid_argument&){refused=true;}
    check(refused,"a weather number beyond the list was accepted");
    Terrain terrain("data/terrain/strait.acd");
    Mission m;m.weather=Weather(weather_kinds.size()-1);
    World last("data/fdm",terrain,m);
    m.weather=Weather(weather_kinds.size());refused=false;
    try{World beyond("data/fdm",terrain,m);}catch(const std::invalid_argument&){refused=true;}
    check(refused,"the world accepted a weather number beyond the list");
}
}
int main(int argc,char** argv){
    try{
        if(argc>1){numbers(true);return 0;}
        numbers(false);
        column();compare();organisation();span_gradient();discharge();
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
