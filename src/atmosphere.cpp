// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr int size=WeatherGrid::edge;
constexpr double scale=WeatherGrid::metres;
constexpr double width=WeatherGrid::period;
double curve(double t){return t*t*(3.-2.*t);}
double smooth(double a,double b,double x){return curve(saturate((x-a)/(b-a)));}
double wrap(double x){return std::remainder(x,width);}
double rand01(int x,int z,unsigned seed){
    unsigned h=seed+0x51401badu+0x1f1f25u*unsigned(x)+0x5a7061u*unsigned(z);
    h^=h>>16;h*=0x7feb352du;h^=h>>15;h*=0x846ca68bu;h^=h>>16;
    return double(h)/4294967296.;
}
double noise(double x,double z,int scale_cells,unsigned seed){
    const double u=x/scale_cells,v=z/scale_cells;
    const int ix=int(std::floor(u)),iz=int(std::floor(v)),mask=size/scale_cells-1;
    auto row=[&](int y){
        return std::lerp(rand01(ix&mask,y&mask,seed),rand01((ix+1)&mask,y&mask,seed),curve(u-ix));
    };
    return std::lerp(row(iz),row(iz+1),curve(v-iz));
}
struct Column { double base,top,cover,up; };
constexpr std::array<double,6> covers={0.,.462,.935,1.,.76,.87};
constexpr std::array<double,6> winds={0.,1.14,3.28,7.51,5.4,4.6};
constexpr std::array<double,6> gusts={0.,.49,1.87,4.1,3.4,2.6};
double east(Geo point){return (point.lon-119.)*100120.;}
double south(Geo point){return (26.-point.lat)*110790.;}
WeatherGrid generate(Weather preset,unsigned seed,int runway){
    WeatherGrid grid;
    grid.pixels.resize(size*size*4);
    if(preset==Weather::clear)return grid;
    const auto site=runways()[runway].threshold;
    const auto bearing=2.*std::numbers::pi*rand01(23,13,seed);
    const double shift=32000.+35000.*rand01(3,0,seed);
    grid.eye_east=east(site)+std::cos(bearing)*shift;
    grid.eye_south=south(site)+std::sin(bearing)*shift;
    for(int j=0;j<size;++j)for(int i=0;i<size;++i){
        const double x=i+.5,z=j+.5;
        const double vapour=noise(x,z,16,seed);
        const double front=noise(x+3.*vapour,z,8,seed+11);
        const double humid=.24*vapour+.43*front+.33*noise(x,z,2,seed+20);
        const double anomaly=2.*(humid-.5);
        const double small=noise(x,z,1,seed+64);
        const double growth=.69*noise(x,z,4,seed+47)+.31*small;
        const double instability=smooth(.39,.78,growth+.22*anomaly);
        double base=2370.+1840.*(1.-humid)+550.*(small-.5);
        double top=base+370.+1770.*instability;
        double cover=smooth(.31,.79,humid);
        double uplift=.1*instability;
        if(preset==Weather::overcast){
            base=610.+980.*(1.-humid);
            top=base+660.+1400.*growth;
            cover=.6+.4*smooth(.25,.63,humid);
        }else if(preset>=Weather::squall){
            double wall=0.;
            double eye=1.;
            if(preset==Weather::cyclone){
                const double e=wrap(x*scale-grid.eye_east);
                const double s=wrap(z*scale-grid.eye_south);
                const double r=std::hypot(e,s);
                const double theta=std::atan2(s,e);
                // Moisture gradients fragment bands and change the width
                // of the eyewall. Reduce the tangential perturbation at
                // radius zero and blend to the regional field at the edge.
                const double eye_r=r*(1.+.085*std::sin(2.*theta+bearing)+.078*(front-.5));
                eye=smooth(13800.,23500.,eye_r);
                wall=std::exp(-std::pow((eye_r-26700.)/9400.,2));
                const double phase=theta+bearing-3.15*std::log1p(r/27700.);
                const double curl=(vapour-.5)*2.4+smooth(17000.,126000.,r)*
                                  (3.21*(front-.5)+.76*(small-.5));
                const double bands=.43+.31*std::sin(3.*phase+curl)+.185*std::sin(phase+curl*2.)+
                                   .24*(growth-.5)+.13*std::sin(7.*phase+curl*1.42);
                const double spiral=smooth(.16,.77,bands)*(1.-smooth(40000.,205000.,r));
                const double arm=smooth(28000.,67000.,r);
                uplift=eye*saturate(.84*wall+.68*spiral+.51*instability);
                cover=eye*saturate(.11+.53*humid+.91*wall+.69*spiral+.32*instability+.12*arm*anomaly);
            }else{
                const double storm=preset==Weather::thunder?1.:.43;
                uplift=storm*instability;
                cover=saturate(.18+.72*cover+.47*uplift);
            }
            base=std::max(195.,450.+885.*(1.-humid)-410.*uplift);
            top=base+840.+1810.*growth+10500.*uplift;
        }
        auto byte=[](double v){return std::uint8_t(std::clamp(std::round(v),0.,255.));};
        const auto k=4*(j*size+i);
        grid.pixels[k]=byte(base/20.);
        grid.pixels[k+1]=byte(top/60.);
        grid.pixels[k+2]=byte(255.*cover);
        grid.pixels[k+3]=byte(255.*uplift);
    }
    // Distinct convective maxima, including peaks that straddle a tile edge.
    if(preset>=Weather::thunder){
        auto potential=[&](int i,int j){
            const auto p=&grid.pixels[4*((j&(size-1))*size+(i&(size-1)))];
            return double(p[2])*double(p[3])/(255.*255.);
        };
        for(int j=0;j<size;++j)for(int i=0;i<size;++i){
            const double q=potential(i,j);
            if(q<.44)continue;
            bool peak=true;
            for(int dz=-3;dz<=3 && peak;dz++)for(int dx=-3;dx<=3;dx++){
                double p=potential(i+dx,j+dz);
                if(p>q || (p==q && (dz<0 || (dz==0 && dx<0)))){peak=false;break;}
            }
            if(peak)grid.cells.push_back({(i+.5)*scale,(j+.5)*scale,rand01(i,j,seed+13),
                                           seed+unsigned(j*size+i)});
        }
    }
    return grid;
}
Column sample(const WeatherGrid& grid,double x,double z){
    const double u=x/scale-.5,v=z/scale-.5;
    const int ix=int(std::floor(u)),iz=int(std::floor(v));
    auto address=[](int x,int z){return 4*((z&(size-1))*size+(x&(size-1)));};
    const auto* p=grid.pixels.data();
    const auto a=p+address(ix,iz),b=p+address(ix+1,iz),c=p+address(ix,iz+1),d=p+address(ix+1,iz+1);
    auto at=[&](int k){
        return std::lerp(std::lerp(double(a[k]),double(b[k]),u-ix),
                         std::lerp(double(c[k]),double(d[k]),u-ix),v-iz);
    };
    return {20.*at(0),60.*at(1),at(2)/255.,at(3)/255.};
}
// Frozen turbulence convected with the weather grid. A compact vortex
// has velocity (axis cross radius) * (1 - r^2)^3, the curl of a smooth
// radial potential. Velocity and its slope vanish at the boundary.
// Each band is solenoidal before the cloud-dependent envelope is applied.
Vec eddies(Vec pos,unsigned seed){
    Vec total{};
    // Factor four between length scales. A velocity increment varies
    // roughly as length^(1/3). The gain preserves the former order of
    // RMS gust speed (about .41 of the preset intensity per component).
    constexpr std::array<double,4> gains{1.,.629960525,.396850263,.25};
    for(int k=0;k<4;++k){
        const int cells=500<<(2*k);
        const unsigned band=seed+0x89f1bu*unsigned(k+1);
        const auto q=pos*(cells/width)+Vec{.331+.134*k,.597-.113*k,.174+.211*k};
        const int ix=int(std::floor(q.x)),iy=int(std::floor(q.y)),iz=int(std::floor(q.z));
        Vec velocity{};
        for(int x=ix;x<=ix+1;++x)for(int z=iz;z<=iz+1;++z)for(int y=iy;y<=iy+1;++y){
            const Vec r=q-Vec{double(x),double(y),double(z)};
            const double taper=1.-r.squared();
            if(taper<=0.)continue;
            const int u=(x%cells+cells)%cells,v=(z%cells+cells)%cells;
            const unsigned key=band+unsigned(y)*0x741db5u;
            const Vec axis{2.*rand01(u,v,key)-1.,2.*rand01(u,v,key+1)-1.,2.*rand01(u,v,key+2)-1.};
            velocity+=axis.cross(r)*(taper*taper*taper);
        }
        total+=velocity*gains[k];
    }
    return total*3.04625;
}
struct Field {
    const Mission& mission;
    const WeatherGrid& grid;
    double clock,dx,dz,amount;
    unsigned seed;
    explicit Field(const Mission& m,double seconds)
        :mission(m),grid(climate_grid(m.weather,m.weather_seed.value_or(m.seed),m.runway)),
         clock(seconds*m.environment_rate),seed(m.weather_seed.value_or(m.seed)){
        const auto breeze=prevailing_speed(m.weather);
        dx=-clock*(m.measured?m.wind_east:.671*breeze);
        dz=clock*(m.measured?m.wind_north:-.741*breeze);
        const double nominal=covers[int(m.weather)];
        amount=m.cover>=0.?m.cover/std::max(.01,nominal):1.;
    }
    WeatherSample at(Geo pos,bool dynamics)const{
        WeatherSample out;
        out.pressure_hpa=mission.pressure_msl;
        const double x=east(pos)+dx,z=south(pos)+dz;
        auto cell=sample(grid,x,z);
        // The upper flow travels faster. A second sample spreads an anvil
        // away from the updraft. Keep these envelopes in cloud_field too.
        const auto upper=sample(grid,x-8400.-clock*6.,z+3300.+clock*2.);
        const double anvil=smooth(.38,.92,upper.up)*upper.cover;
        const double evolution=.87+.13*std::sin(clock*.0033+cell.up*6.2+cell.cover*4.7);
        const double activity=cell.up*evolution;
        const double depth=std::max(80.,cell.top-cell.base);
        out.base=cell.base;
        out.top=cell.base+depth*(.8+.2*evolution);
        out.cover=saturate(cell.cover*amount);
        out.convection=activity*out.cover;
        const double h=(pos.alt-out.base)/(out.top-out.base);
        const double head=upper.base+.87*(upper.top-upper.base);
        const double cirrus=anvil*smooth(head-1420.,head-200.,pos.alt)*(1.-smooth(head,head+490.,pos.alt));
        const double inside=smooth(0.,.125,h)*(1.-smooth(.69,1.,h));
        out.condensate=saturate(inside*out.cover+.52*cirrus);
        out.rain=mission.weather<Weather::squall?0.:
            (1.-smooth(.06,.72,h))*out.cover*(1.7+39.*activity*activity);
        if(!dynamics)return out;
        const double strength=gusts[int(mission.weather)];
        // Shear and heating stir the air up to the cloud tops. Above them
        // the stable free atmosphere keeps a small remainder, a fit.
        const double stirred=1.-.85*smooth(0.,900.,pos.alt-out.top);
        const double gust=strength*(.74*stirred+.44*out.condensate+.71*out.convection);
        const Vec perturbation=eddies({wrap(x),pos.alt,wrap(z)},seed)*gust;
        out.north=-perturbation.z;
        out.east=perturbation.x;
        const double w=out.convection*(1.-smooth(.67,1.12,h));
        out.up=perturbation.y+w*15.*smooth(-.08,.34,h)-.17*out.rain;
        out.cooling=.11*out.rain+1.65*out.condensate;
        out.pressure_hpa+=strength*(.21-.4*out.cover)-2.85*out.convection;
        if(mission.weather==Weather::cyclone){
            const double e=wrap(x-grid.eye_east),s=wrap(z-grid.eye_south);
            const double radius=std::hypot(e,s),q=radius/29600.;
            const double r=std::max(1.,radius);
            const double gradient=1./(1.+q*q);
            const double envelope=1.-smooth(216000.,308000.,radius);
            const double surface=1.-smooth(0.,2300.,pos.alt);
            const double aloft=smooth(8100.,14500.,pos.alt);
            const double velocity=38.*(2.*q*gradient)*envelope*(1.-.18*surface-.71*aloft);
            const double inflow=velocity*(.32*surface-.43*aloft);
            out.pressure_hpa-=43.*std::sqrt(gradient)*envelope;
            out.east+=(velocity*s-inflow*e)/r;
            out.north+=(velocity*e+inflow*s)/r;
        }
        return out;
    }
};
} // namespace

double prevailing_speed(Weather w){return winds.at(int(w));}

double moisture(const Mission& m,const WeatherSample& local,double height_m){
    // Surface observations are percentages. Aloft, blend the observation
    // into a fitted vertical profile and the current advected cloud.
    constexpr std::array<double,6> fraction{.39,.59,.73,.84,.88,.93};
    const double base=m.humidity<0.?fraction.at(int(m.weather)):saturate(m.humidity*.01);
    const double background=std::lerp(base,.32,smooth(1350.,11600.,height_m));
    const double moisture=saturate(local.condensate*1.14+.24*local.cover+.033*local.rain);
    return std::lerp(background,1.,moisture);
}

static double saturation_pa(double t,bool ice=false){
    t=std::clamp(t,-92.,72.);
    return ice ? 611.15*std::exp(22.452*t/(272.55+t))
               : 611.2*std::exp(17.67*t/(243.5+t));
}

double ice_saturation(double temperature,double humidity){
    if(temperature>=0.)return 0.;
    return saturate(humidity)*saturation_pa(temperature)/saturation_pa(temperature,true);
}

double condensate(double t,double p,double humidity,double drop){
    if(p<1500. || drop<=0. || humidity<=0. || t< -75.)return 0.;
    // Unsaturated adiabatic expansion followed by a short, local moist
    // adjustment. The return value is kg of water per kg of dry air.
    const double ratio=std::clamp(1.-drop/p,.55,1.);
    const double cooled=(t+273.15)*std::pow(ratio,2./7.)-273.15;
    const auto mixing=[](double pressure,double vapor){
        return .622*vapor/std::max(1.,pressure-vapor);
    };
    const double initial=mixing(p,saturate(humidity)*saturation_pa(t));
    if(initial<=mixing(p*ratio,saturation_pa(cooled)))return 0.;
    double lo=0.,hi=initial;
    for(int i=0;i<14;++i){
        const double liquid=(lo+hi)*.5;
        const double warmed=cooled+liquid*(2.5e6/1005.);
        if(initial-liquid>mixing(p*ratio,saturation_pa(warmed)))lo=liquid;
        else hi=liquid;
    }
    return lo;
}
const WeatherGrid& climate_grid(Weather preset,unsigned seed,int runway){
    if(unsigned(preset)>unsigned(Weather::cyclone) || unsigned(runway)>=runways().size())
        throw std::invalid_argument("Invalid weather grid");
    struct Cache {Weather preset{};unsigned seed=0;int runway=-1;WeatherGrid data;};
    static thread_local Cache cache;
    if(cache.preset!=preset || cache.seed!=seed || cache.runway!=runway)
        cache={preset,seed,runway,generate(preset,seed,runway)};
    return cache.data;
}

WeatherSample wind_at(const Mission& mission,Geo pos,double time){
    if(mission.weather==Weather::clear){
        WeatherSample clear;clear.pressure_hpa=mission.pressure_msl;return clear;
    }
    return Field(mission,time).at(pos,true);
}

WeatherSample wind_across(const Mission& m,Geo pos,double seconds,const Frame& body,double span,double length){
    if(m.weather==Weather::clear)return wind_at(m,pos,seconds);
    const Field field(m,seconds);
    auto sample=field.at(pos,true);
    // Sample the physical baseline, including bank, pitch and heading.
    // The mean wind is already integrated by JSBSim. Only differences
    // around the centre enter the local dynamic pressure and incidence.
    auto derivative=[&](Vec direction,double extent){
        const double radius=.5*std::max(.1,extent);
        const auto offset=direction*radius;
        const auto plus=field.at(offset.added_to(pos),true).velocity();
        const auto minus=field.at((-offset).added_to(pos),true).velocity();
        return body.body(plus-minus)/(2.*radius);
    };
    sample.gradient={derivative(body.right,span),derivative(body.up,.17*span),
                     derivative(body.back,length)};
    // The wing averages the air over its span. For elliptic lift three
    // samples are exact to the fifth power of span (Chebyshev, second kind).
    // An eddy smaller than the span cannot push the whole aircraft.
    const auto arm=body.right*(.5*std::numbers::sqrt2*.5*std::max(.1,span));
    sample.carried=sample.velocity()*.5+(field.at(arm.added_to(pos),true).velocity()+
                                         field.at((-arm).added_to(pos),true).velocity())*.25;
    // Positive when the port wing sees an updraft relative to starboard.
    sample.shear=-.5*span*sample.gradient.lateral.y;
    return sample;
}

Transmission transmission(const Mission& m,Geo a,Geo b,double seconds){
    const double d=Vec::between(a,b).length();
    if(d<1.e-6)return {};
    if(m.weather==Weather::clear)return {std::exp(-d/84000.),std::exp(-d/96000.),1.};
    const Field flow(m,seconds);
    const int n=std::clamp(int(std::ceil(d/650.)),2,56);
    double liquid=0.,rain=0.;
    for(int i=0;i<n;++i){
        const double t=(i+.5)/n;
        auto q=flow.at({std::lerp(a.lat,b.lat,t),std::lerp(a.lon,b.lon,t),std::lerp(a.alt,b.alt,t)},false);
        liquid+=q.condensate;
        rain+=q.rain;
    }
    liquid*=d/n;rain*=d/n;
    // Beer-Lambert extinction in three broad game bands. Coefficients
    // are illustrative, with no sensor- or frequency-specific calibration.
    return {std::exp(-d/58500.-liquid*.00184-rain*.000006),
            std::exp(-d/86000.-liquid*.00113-rain*.000003),
            std::exp(-liquid*.0000018-rain*.00000047)};
}
Air air_column(double altitude_m,double msl_hpa,double observed_c,double observed_at_m){
    constexpr double earth=6356766.,gas=287.0529,g0=9.80665;
    const auto geopotential=[&](double h){return h*earth/(earth+h);};
    const auto standard=[](double h){return h<11000.?288.15-.0065*h:h<20000.?216.65:216.65+.001*(h-20000.);};
    const double h=geopotential(std::clamp(altitude_m,-500.,31500.));
    // An observation shifts the whole column. Lapse rates stay standard.
    const double bias=observed_c+273.15-standard(geopotential(observed_at_m));
    const auto climb=[&](double base,double top,double rate){
        const double t=standard(base)+bias;
        return rate==0.?std::exp(-g0*(top-base)/(gas*t)):std::pow(t/(t+rate*(top-base)),g0/(gas*rate));
    };
    double p=msl_hpa*100.*climb(0.,std::min(h,11000.),-.0065);
    if(h>11000.)p*=climb(11000.,std::min(h,20000.),0.);
    if(h>20000.)p*=climb(20000.,h,.001);
    const double kelvin=standard(h)+bias;
    Air air;
    air.pressure_pa=p;
    air.temperature_c=kelvin-273.15;
    air.density=p/(gas*kelvin);
    air.sound_mps=std::sqrt(1.4*gas*kelvin);
    return air;
}
Vec prevailing_wind(const Mission& m){
    const double breeze=prevailing_speed(m.weather);
    const double north=m.measured?m.wind_north:-.741*breeze;
    const double east=m.measured?m.wind_east:.671*breeze;
    return {east,0.,-north};
}
Air air_at(const Mission& m,Geo pos,double seconds,double surface_m){
    const auto local=wind_at(m,pos,seconds);
    auto air=air_column(pos.alt,local.pressure_hpa,m.temperature_at(seconds)-local.cooling,surface_m);
    air.humidity=moisture(m,local,pos.alt);
    air.wind=prevailing_wind(m)+local.velocity();
    air.weather=local;
    return air;
}
double visibility(const Mission& m,Geo a,Geo b,double seconds){return transmission(m,a,b,seconds).visible;}
// Discharges originate at convective peaks in the moving air mass.
// A neighbouring aircraft does not attract a bolt. Only a channel that
// actually crosses its surviving surface transfers a transient to its bus.
void World::weather_step(){
    std::erase_if(flashes,[&](const Discharge& flash){return (tick-flash.tick-flash.fraction)*step_dt>.24;});
    if(mission.environment_rate<=0.)return;
    const double now=(tick+1)*step_dt*mission.environment_rate;
    // Integrate the charging current in covered time. A fixed amount per
    // frame would make storm intensity depend on the host's physics rate.
    const double elapsed=now-storm_clock_;
    if(elapsed<.125)return;
    storm_clock_=now;
    const Field flow(mission,(tick+1)*step_dt);
    const double release=std::exp(-elapsed/125.);
    const auto origin=slots.front()->geo();
    for(auto& cell:charge_){
        const double x=wrap(cell.east-flow.dx-east(origin))+east(origin);
        const double z=wrap(cell.south-flow.dz-south(origin))+south(origin);
        auto geo=[&](double e,double s,double h){return Geo{26.-s/110790.,119.+e/100120.,h};};
        const auto column=flow.at(geo(x,z,0.),false);
        const double cold=saturate((column.top-4100.)/5650.);
        const double source=cold*column.convection*column.convection;
        cell.charge=cell.charge*release+source*2.8*(1.-release);
        if(cell.charge<1.)continue;
        cell.charge-=1.;
        const auto phase=++cell.phase;
        const Geo top=geo(x,z,column.base+.68*(column.top-column.base));
        if(std::none_of(slots.begin(),slots.end(),[&](const auto& a){
            return Vec::between(a->geo(),top).squared()<58000.*58000.;
        }))continue;
        const double fall=top.alt-ground.surface(top.lat,top.lon);
        if(fall<1.)continue;
        const bool grounded=rand01(0,0,phase)<.28;
        const double de=(rand01(0,1,phase)-.5)*fall*(grounded?.33:1.56);
        const double ds=(rand01(0,2,phase)-.5)*fall*(grounded?.33:1.56);
        const Geo foot=geo(x+de,z+ds,0.);
        const double base=grounded?ground.surface(foot.lat,foot.lon):top.alt-.38*fall;
        Discharge flash{tick,1.,++flash_id_,{}};
        for(int i=0;i<=26;++i){
            double t=i/26.;
            double skew=fall*.038*std::sin(std::numbers::pi*t);
            flash.channel.push_back(geo(x+t*de+skew*(rand01(1,i,phase)-.5),
                                        z+t*ds+skew*(rand01(2,i,phase)-.5),std::lerp(top.alt,base,t)));
        }
        record("lightning",*slots.front(),-1,-1,source,Weapon::none,flash.channel[13],1.);
        history.back().actor=-1;
        for(auto& agent:slots){
            if(!agent->alive() || Vec::between(agent->geo(),top).length()>2.*fall)continue;
            const auto surface=collision_skin(agent->structure,agent->flight,agent->systems.state().controls.gear);
            const auto local=[&](Geo p){return agent->frame().body(Vec::between(agent->geo(),p));};
            for(size_t i=1;i<flash.channel.size();++i){
                const auto touch=sweep_skin(surface,local(flash.channel[i-1]),local(flash.channel[i]),.04);
                if(touch.part<0)continue;
                const double exposure=source*(1.+agent->structure.missing(touch.part));
                const double heat=106.*exposure;
                agent->systems.receive_surge(heat);
                record("lightning_contact",*agent,-1,touch.part,heat,Weapon::none,
                       agent->frame().world(touch.surface).added_to(agent->geo()),1.);
                break;
            }
        }
        flashes.push_back(std::move(flash));
    }
}
} // namespace aircombat
