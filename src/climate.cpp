// SPDX-License-Identifier: GPL-3.0-or-later
// Regional cloud fields. Each kind of weather has its own organisation:
// fair-weather cumulus over warm land with streets along the wind, open and
// closed cells over the sea, a frontal sheet with breaks, a squall line with
// a trailing rain shield, single storms that favour mountains, and a cyclone
// with outer bands. The layouts follow textbook structure and satellite
// pictures. They are not solutions of the moist equations of motion.
#include <aircombat/flight.hpp>
#include <aircombat/weather_kinds.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <memory>
#include <mutex>
#include <numbers>
#include <stdexcept>
#include <vector>

namespace aircombat {
namespace {
#include "relief.inc"
constexpr int size=WeatherGrid::edge,count=size*size;
constexpr double scale=WeatherGrid::metres,period=WeatherGrid::period;
constexpr double km=1000./scale; // cells per kilometre
double curve(double t){return t*t*(3.-2.*t);}
double smooth(double a,double b,double x){return curve(saturate((x-a)/(b-a)));}
double wrap(double x){return std::remainder(x,period);}
unsigned mix(int x,int z,unsigned seed){
    unsigned h=seed+0x51401badu+0x1f1f25u*unsigned(x)+0x5a7061u*unsigned(z);
    h^=h>>16;h*=0x7feb352du;h^=h>>15;h*=0x846ca68bu;h^=h>>16;
    return h;
}
double rand01(int x,int z,unsigned seed){return double(mix(x,z,seed))/4294967296.;}

// Gradient noise that repeats with the grid. Steps are powers of two, and
// may differ along the two axes to stretch the pattern.
double ripple(double x,double z,int along,int across,unsigned seed){
    const double u=x/along,v=z/across;
    const int ix=int(std::floor(u)),iz=int(std::floor(v)),mu=size/along-1,mv=size/across-1;
    const double a=u-ix,b=v-iz;
    const auto corner=[&](int i,int j){
        const unsigned h=mix((ix+i)&mu,(iz+j)&mv,seed);
        return (double(h&0xffffu)/32768.-1.)*(a-i)+(double(h>>16)/32768.-1.)*(b-j);
    };
    const double s=a*a*a*(a*(a*6.-15.)+10.),t=b*b*b*(b*(b*6.-15.)+10.);
    return std::lerp(std::lerp(corner(0,0),corner(1,0),s),std::lerp(corner(0,1),corner(1,1),s),t);
}
double layers(double x,double z,int step,int octaves,double gain,unsigned seed){
    double sum=0.,weight=1.;
    for(int i=0;i<octaves && step>=2;++i,step/=2,weight*=gain)sum+=weight*ripple(x,z,step,step,seed+97u*unsigned(i));
    return sum;
}
// Distance to the nearest and second nearest seed point, in steps.
std::array<double,2> cellular(double x,double z,int step,unsigned seed){
    const double u=x/step,v=z/step;
    const int ix=int(std::floor(u)),iz=int(std::floor(v)),mask=size/step-1;
    double first=9.,second=9.;
    for(int j=-1;j<=1;++j)for(int i=-1;i<=1;++i){
        const unsigned h=mix((ix+i)&mask,(iz+j)&mask,seed);
        const double dx=ix+i+.1+.8*double(h&0xffffu)/65536.-u,dz=iz+j+.1+.8*double(h>>16)/65536.-v;
        const double d=std::hypot(dx,dz);
        if(d<first){second=first;first=d;}else second=std::min(second,d);
    }
    return {first,second};
}
using Sheet=std::vector<float>;
void standard(Sheet& f){
    double mean=0.,power=0.;
    for(float v:f)mean+=v;
    mean/=double(f.size());
    for(float v:f)power+=(v-mean)*(v-mean);
    const double unit=1./std::sqrt(std::max(1.e-12,power/double(f.size())));
    for(float& v:f)v=float((v-mean)*unit);
}
double east(Geo p){return (p.lon-119.)*100120.;}
double south(Geo p){return (26.-p.lat)*110790.;}

// Land share and height under a cell before any drift. Sea beyond the table.
struct Ground { double land=0.,height=0.; };
Ground ground(double x_m,double z_m){
    // The longitudes of the chart span most of one period.
    const double centre_x=(relief_west+.5*relief_columns/relief_cells-119.)*100120.;
    const double centre_z=(26.-(relief_north-.5*relief_rows/relief_cells))*110790.;
    const double lon=119.+(centre_x+wrap(x_m-centre_x))/100120.;
    const double lat=26.-(centre_z+wrap(z_m-centre_z))/110790.;
    const double u=(lon-relief_west)*relief_cells-.5,v=(relief_north-lat)*relief_cells-.5;
    const int i=int(std::floor(u)),j=int(std::floor(v));
    const auto cell=[&](int x,int y)->Ground{
        if(x<0 || y<0 || x>=relief_columns || y>=relief_rows)return {};
        const int raw=relief[y*relief_columns+x];
        return raw?Ground{1.,15.*(raw-1)}:Ground{};
    };
    const auto mixed=[&](auto field){
        return std::lerp(std::lerp(cell(i,j).*field,cell(i+1,j).*field,u-i),
                         std::lerp(cell(i,j+1).*field,cell(i+1,j+1).*field,u-i),v-j);
    };
    return {mixed(&Ground::land),mixed(&Ground::height)};
}
struct Cloud { double base=0.,top=0.,cover=0.,lift=0.; };

WeatherGrid generate(Weather preset,unsigned seed,int runway){
    WeatherGrid grid;
    grid.pixels.resize(std::size_t(count)*4);
    if(preset==Weather::clear)return grid;
    // One seed names a different day for each kind of weather.
    seed+=0x9e3779b9u*unsigned(preset);
    const auto site=runways()[runway].threshold;
    const double site_x=east(site),site_z=south(site);
    const auto bearing=2.*std::numbers::pi*rand01(23,13,seed);
    const double shift=32000.+35000.*rand01(3,0,seed);
    grid.eye_east=site_x+std::cos(bearing)*shift;
    grid.eye_south=site_z+std::sin(bearing)*shift;

    // Large-scale moisture, folded by a slower flow into filaments, and a
    // finer field for the texture inside it.
    Sheet moist(count),fine(count),grain(count);
    std::vector<Ground> land(count);
    for(int j=0;j<size;++j)for(int i=0;i<size;++i){
        const int k=j*size+i;
        const double x=i+.5,z=j+.5;
        const double u=x+34.*layers(x,z,128,3,.5,seed+5),v=z+34.*layers(x,z,128,3,.5,seed+6);
        moist[k]=float(layers(u,v,128,5,.62,seed+11));
        fine[k]=float(layers(u,v,16,4,.68,seed+31));
        grain[k]=float(layers(u,v,4,2,.8,seed+37));
        land[k]=ground(x*scale,z*scale);
    }
    standard(moist);standard(fine);standard(grain);

    // Air is lifted where it runs up a slope. The mean wind blows towards
    // the south-east (.671 east, .741 south).
    const auto slope=[&](int i,int j){
        const auto h=[&](int x,int z){return land[((z&(size-1))*size)+(x&(size-1))].height;};
        const double rise=.671*(h(i+2,j)-h(i-2,j))+.741*(h(i,j+2)-h(i,j-2));
        return std::clamp(rise/900.,-1.,1.);
    };
    // Fair-weather cumulus. Also the background between organised storms.
    const auto fair=[&](int i,int j,double humid){
        const int k=j*size+i;
        const double x=i+.5,z=j+.5;
        const double warm=land[k].land,peak=land[k].height,up=slope(i,j);
        const double supply=moist[k]+humid+.55*(warm-.45)+.7*up+.25*std::min(1.,peak/1200.);
        const double field=smooth(-.95,.95,supply+.22*fine[k]);
        // Streets 9 to 12 km apart along the wind over land, cells of 25 km
        // over the sea: closed where moist, rings around clear air where not.
        // Neither is regular: both drift in and out of the finer texture.
        const double order=smooth(-.6,1.,ripple(x,z,32,32,seed+45)*3.+.3);
        const double street=.5+.85*order*ripple(x+z+3.*fine[k],x-z+1.3*fine[k],32,4,seed+41)+.12*fine[k]+.13*grain[k];
        const auto cell=cellular(x+2.1*fine[k]+.5*grain[k],z+2.1*moist[k]-1.4*fine[k],8,seed+43);
        const double ring=smooth(.0,.5,cell[1]-cell[0]);
        const double deck=std::lerp(1.-ring,ring,smooth(-.3,.6,moist[k]));
        const double shape=std::lerp(.5+.36*order*(deck-.5)+.13*fine[k]+.12*grain[k],street,warm);
        Cloud c;
        c.cover=field*smooth(.2,.82,shape);
        c.lift=.1*smooth(-.2,1.5,supply+.35*fine[k])*(.35+.65*warm);
        // Condensation level: low over the sea, higher over dry land, and
        // never inside the hills.
        c.base=std::max({640.,850.+390.*warm-90.*moist[k]+45.*fine[k],peak+320.});
        c.top=c.base+260.+780.*c.cover+1150.*smooth(.1,1.9,supply+.5*fine[k])*(.4+.6*warm);
        return c;
    };
    // Single storms on a jittered lattice of 48 km. Hills and moist air win.
    struct Storm { double x,z,strength,radius; };
    std::vector<Storm> storms;
    if(preset==Weather::thunder || preset==Weather::squall){
        constexpr int step=16;
        for(int j=0;j<size/step;++j)for(int i=0;i<size/step;++i){
            const double x=(i+.1+.8*rand01(i,j,seed+51))*step,z=(j+.1+.8*rand01(i,j,seed+52))*step;
            const int k=(int(z)&(size-1))*size+(int(x)&(size-1));
            const double favour=.32*moist[k]+.25*land[k].land+.35*std::min(1.,land[k].height/900.)+
                                .5*slope(int(x),int(z))+.9*(rand01(i,j,seed+53)-.5);
            const double strength=smooth(-.1,.85,favour);
            if(strength>.12)storms.push_back({x,z,strength,(4.5+7.*rand01(i,j,seed+54))*km*(.6+.6*strength)});
        }
        // The place that asked for this weather gets one within reach.
        const double range=(13.+9.*rand01(4,1,seed))*km;
        storms.push_back({site_x/scale-.671*range+4.*km*(rand01(5,1,seed)-.5),site_z/scale-.741*range,1.,9.*km});
    }
    Sheet core(storms.empty()?0:count),shield(core.size());
    for(const auto& s:storms){
        // An anvil spreads down the upper wind, east and a little north.
        const double reach=s.radius*(3.2+2.6*s.strength);
        const int n=int(std::ceil(reach*1.7));
        const int cx=int(std::floor(s.x)),cz=int(std::floor(s.z));
        for(int dj=-n;dj<=n;++dj)for(int di=-n;di<=n;++di){
            const int i=(cx+di)&(size-1),j=(cz+dj)&(size-1),k=j*size+i;
            const double x=cx+di+.5-s.x,z=cz+dj+.5-s.z;
            const double r=std::hypot(x,z)*(1.+.16*fine[k]);
            core[k]=std::max(core[k],float(s.strength*std::exp(-std::pow(r/s.radius,2))));
            const double a=(.94*x-.34*z)-.75*reach,b=.34*x+.94*z;
            const double q=std::hypot(a/(1.25*reach),b/(.62*reach))*(1.+.12*fine[k]);
            shield[k]=std::max(shield[k],float(s.strength*(1.-smooth(.45,1.,q))));
        }
    }
    const auto put=[&](int k,const Cloud& c){
        const auto byte=[](double v){return std::uint8_t(std::clamp(std::round(v),0.,255.));};
        auto* p=&grid.pixels[std::size_t(k)*4];
        p[0]=byte(c.base/20.);p[1]=byte(std::max(c.top,c.base+120.)/60.);
        p[2]=byte(255.*saturate(c.cover));p[3]=byte(255.*saturate(c.lift));
    };
    const double tilt=.5*(rand01(7,1,seed)-.5); // of the front, radians
    for(int j=0;j<size;++j)for(int i=0;i<size;++i){
        const int k=j*size+i;
        const double x=(i+.5)*scale,z=(j+.5)*scale;
        const double dx=wrap(x-site_x),dz=wrap(z-site_z);
        const double near=std::exp(-(dx*dx+dz*dz)/(45000.*45000.));
        // Ahead of the front and along it.
        const double angle=std::atan2(.741,.671)+tilt;
        const double ahead=dx*std::cos(angle)+dz*std::sin(angle);
        const double along=-dx*std::sin(angle)+dz*std::cos(angle);
        Cloud c;
        if(preset==Weather::scattered){
            c=fair(i,j,.42+.35*near);
        }else if(preset==Weather::overcast){
            // A stratiform sheet with rolls, holes and thicker rain bands.
            const double up=slope(i,j);
            const double sheet=smooth(-2.,-.7,moist[k]+.3*up+1.5*near+.16*fine[k]);
            const double rolls=ripple(ahead/scale*1.41,along/scale*1.41,4,32,seed+61);
            c.cover=sheet*saturate(.95+.3*rolls+.07*fine[k])+.18*(1.-sheet)*smooth(.2,1.4,fine[k]);
            c.base=std::max(1180.-250.*moist[k]-260.*land[k].land*std::max(0.,up)-120.*near,
                            std::max(600.,land[k].height*.8+180.));
            c.top=std::min(3650.,c.base+430.+520.*sheet+430.*smooth(-.4,1.8,moist[k])+260.*rolls);
            c.lift=.1*smooth(.2,1.9,moist[k]+.4*fine[k]);
        }else if(preset==Weather::squall){
            // Bowed leading line, the rain shield behind it, clearing behind
            // that and broken cumulus in front.
            const double bow=std::pow(along/230000.,2);
            const double line=-7000.-62000.*bow+4200.*fine[k]+
                              15000.*ripple(along/scale,0.,32,32,seed+71);
            const double r=ahead-line;
            const double extent=1.-smooth(250000.,430000.,std::abs(along));
            const double towers=.72+.28*std::clamp(2.6*ripple(along/scale,ahead/scale,8,8,seed+72),-1.,1.);
            const double front=extent*std::exp(-std::pow(r/(r>0.?6500.:12500.),2));
            const double rain=extent*smooth(-155000.,-90000.,r)*(1.-smooth(-6000.,4000.,r));
            const double fanned=extent*(1.-smooth(8000.,46000.,r))*smooth(-9000.,0.,r);
            c=fair(i,j,r>0.?.1:-.75);
            const double storm=.35*core[k];
            const double lift=std::max(front*towers*.66,storm);
            const double low=std::max(600.-360.*front,land[k].height+150.);
            const double deck=std::max({front,rain*(.8+.1*fine[k]),.62*fanned});
            c.base=std::lerp(c.base,low+700.*(1.-std::max(front,.6*rain)),smooth(.05,.5,deck));
            c.top=std::lerp(c.top,std::min(8700.,c.base+2400.+2600.*rain+6000.*lift),smooth(.05,.5,deck));
            c.cover=std::max(c.cover,saturate(deck*1.12));
            c.lift=std::max(c.lift,lift);
        }else{
            const Cloud calm=fair(i,j,preset==Weather::thunder?.42:-.1);
            c=calm;
            if(preset==Weather::thunder){
                const double q=core[k],fan=shield[k];
                const double tower=smooth(.1,.5,q);
                c.lift=std::max(calm.lift*1.6,q);
                c.cover=std::max({calm.cover,smooth(.06,.42,q),.78*fan});
                c.base=std::lerp(calm.base,std::max(420.,land[k].height+200.),tower);
                // Beside the tower only the anvil hangs in the air.
                const double high=smooth(.1,.4,fan)*(1.-tower);
                c.top=std::lerp(calm.top,std::min(14500.,3400.+11200.*q),tower);
                c.base=std::lerp(c.base,4900.,high);
                c.top=std::lerp(c.top,8200.+2600.*fan,high);
            }else{
                const double e=wrap(x-grid.eye_east),s=wrap(z-grid.eye_south);
                const double r=std::hypot(e,s),theta=std::atan2(s,e);
                const double humid=.5+.17*moist[k],growth=.5+.17*fine[k];
                const double front=.5+.16*fine[k];
                const double instability=smooth(.39,.78,growth+.22*(2.*humid-1.));
                // Moisture gradients fragment bands and change the width of
                // the eyewall.
                const double eye_r=r*(1.+.085*std::sin(2.*theta+bearing)+.078*(front-.5));
                const double eye=smooth(13800.,23500.,eye_r);
                const double wall=std::exp(-std::pow((eye_r-26700.)/9400.,2));
                const double phase=theta+bearing-3.15*std::log1p(r/27700.);
                const double curl=.4*moist[k]*smooth(17000.,126000.,r)+.35*(front-.5);
                const double bands=.43+.31*std::sin(3.*phase+curl)+.185*std::sin(phase+curl*2.)+
                                   .24*(growth-.5)+.13*std::sin(7.*phase+curl*1.42);
                // Dense overcast inside, separate feeder bands outside, then
                // sinking dry air at the rim.
                const double inner=1.-smooth(95000.,215000.,r),outer=1.-smooth(300000.,470000.,r);
                const double spiral=smooth(.16,.77,bands)*(.35+.65*inner)*outer;
                const double rim=smooth(330000.,480000.,r)*(1.-smooth(560000.,720000.,r));
                c.lift=eye*saturate(.84*wall+.68*spiral+.4*instability*inner+calm.lift);
                const double disc=eye*saturate(.3*inner+.24*humid*outer+.91*wall+.78*spiral+.28*instability*inner);
                const double cirrus=.3*(1.-smooth(170000.,400000.,r))*saturate(.6+.3*fine[k]);
                c.cover=eye*std::max({disc,cirrus,calm.cover*(1.-inner)*(1.-.8*rim)});
                const double deep=smooth(.12,.55,std::max(disc,wall));
                const double low=std::max(195.,1335.-885.*humid-410.*c.lift);
                c.base=std::lerp(calm.base,std::max(low,land[k].height*.7+120.),deep);
                c.top=std::lerp(calm.top,std::min(14800.,c.base+840.+1810.*growth+10500.*c.lift),deep);
            }
        }
        put(k,c);
    }
    // Distinct convective maxima, including peaks that straddle a tile edge.
    if(preset>=Weather::thunder){
        const auto potential=[&](int i,int j){
            const auto p=&grid.pixels[std::size_t(4)*((j&(size-1))*size+(i&(size-1)))];
            return double(p[2])*double(p[3])/(255.*255.);
        };
        for(int j=0;j<size;++j)for(int i=0;i<size;++i){
            const double q=potential(i,j);
            if(q<.44)continue;
            bool peak=true;
            for(int dz=-3;dz<=3 && peak;dz++)for(int dx=-3;dx<=3;dx++){
                const double p=potential(i+dx,j+dz);
                if(p>q || (p==q && (dz<0 || (dz==0 && dx<0)))){peak=false;break;}
            }
            if(peak)grid.cells.push_back({(i+.5)*scale,(j+.5)*scale,rand01(i,j,seed+13),
                                           seed+unsigned(j*size+i)});
        }
    }
    return grid;
}
} // namespace

const WeatherGrid& climate_grid(Weather preset,unsigned seed,int runway){
    if(std::size_t(preset)>=weather_kinds.size() || unsigned(runway)>=runways().size())
        throw std::invalid_argument("Invalid weather grid");
    // Threads share recent fields. Each keeps its own alive while it reads.
    struct Entry {Weather preset{};unsigned seed=0;int runway=-1;std::shared_ptr<const WeatherGrid> data;};
    static thread_local Entry mine;
    const auto same=[&](const Entry& e){return e.data && e.preset==preset && e.seed==seed && e.runway==runway;};
    if(same(mine))return *mine.data;
    static std::mutex door;
    static std::array<Entry,4> recent;
    static std::size_t turn=0;
    const std::scoped_lock lock(door);
    for(const auto& e:recent)if(same(e)){mine=e;return *mine.data;}
    mine={preset,seed,runway,std::make_shared<const WeatherGrid>(generate(preset,seed,runway))};
    recent[turn++%recent.size()]=mine;
    return *mine.data;
}
} // namespace aircombat
