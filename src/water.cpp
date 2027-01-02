// SPDX-License-Identifier: GPL-3.0-or-later
// Rivers, lakes and the sea as one surface for contacts and for the picture.
#include <aircombat/water.hpp>
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <numbers>
#include <set>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr double g=9.80665;
double smooth(double a,double b,double x){
    const double t=std::clamp((x-a)/(b-a),0.,1.);
    return t*t*(3.-2.*t);
}
unsigned word(const std::uint8_t* p,int bytes){
    unsigned v=0;
    for(int i=bytes;i--;)v=v<<8|p[i];
    return v;
}
// Growth of the wind sea with fetch, JONSWAP. The square of the significant
// height rises linearly with the distance. It stops at the fully developed
// sea of Pierson and Moskowitz.
double growth(double wind){return 2.56e-6*wind*wind/g;}
double developed(double wind){const double h=.21*wind*wind/g;return h*h;}
double peak_period(double height,double wind){
    if(wind<.2 || height<=0.)return Waves::shortest;
    const double fetch=height*height/growth(wind);
    return .286*std::cbrt(g*fetch/(wind*wind))*wind/g;
}
// Fraction of the energy of a JONSWAP sea below frequency f, for peak fp.
double spectrum(double f,double fp){
    if(f<=0.)return 0.;
    const double r=fp/f,sigma=f<=fp?.07:.09;
    const double bump=std::exp(-(f-fp)*(f-fp)/(2.*sigma*sigma*fp*fp));
    return std::pow(r,5.)/fp*std::exp(-1.25*r*r*r*r)*std::pow(3.3,bump);
}
unsigned scramble(unsigned h){
    h^=h>>16;h*=0x7feb352du;h^=h>>15;h*=0x846ca68bu;h^=h>>16;
    return h;
}
// Heights and periods of swell reaching these coasts under each preset. Fits.
constexpr std::array<double,6> swell_height{.6,.6,.9,1.4,1.2,4.5};
constexpr std::array<double,6> swell_seconds{8.,8.,8.5,9.,8.5,12.};
constexpr double swell_from=65.; // degrees, down the strait from the Pacific side
}

std::shared_ptr<const Waters> Waters::open(const std::string& path){
    std::ifstream in(path,std::ios::binary);
    if(!in)return {};
    auto out=std::make_shared<Waters>();
    out->file_.assign(std::istreambuf_iterator<char>(in),{});
    const auto& f=out->file_;
    if(f.size()<24 || std::memcmp(f.data(),"WB01",4))throw std::runtime_error("Invalid water table");
    if(const auto stored=word(f.data()+14,2);stored!=planes)
        throw std::runtime_error("Water table "+path+" holds "+std::to_string(stored)+" layers and this version reads "+
            std::to_string(planes)+". Use the data of the same release, or run tools/water_body.py");
    out->west_=int(word(f.data()+4,2));out->north_=int(word(f.data()+6,2));
    out->nx_=int(word(f.data()+8,2));out->ny_=int(word(f.data()+10,2));
    out->n_=int(word(f.data()+12,2));
    const auto count=std::size_t(out->nx_)*out->ny_;
    if(out->nx_<1 || out->nx_>24 || out->ny_<1 || out->ny_>16 || out->n_<16 || out->n_>2048 ||
       f.size()<20+4*(count+1) || word(f.data()+20,4)!=20+4*(count+1) ||
       word(f.data()+20+4*count,4)!=f.size())throw std::runtime_error("Invalid water table header");
    for(std::size_t i=0;i<count;++i)if(word(f.data()+20+4*i,4)>word(f.data()+24+4*i,4))
        throw std::runtime_error("Invalid water table directory");
    out->pages_=std::make_unique<Page[]>(count);
    return out;
}

const std::vector<std::uint8_t>& Waters::page(int column,int row)const{
    auto& p=pages_[std::size_t(row)*nx_+column];
    std::call_once(p.once,[&]{
        const auto* d=file_.data();
        const auto entry=20+4*(std::size_t(row)*nx_+column);
        auto pos=word(d+entry,4);
        const auto end=word(d+entry+4,4);
        const auto size=std::size_t(n_)*n_;
        std::vector<std::uint8_t> out(size*planes);
        std::size_t k=0;
        while(pos+1<end){
            const auto run=std::size_t(d[pos+1])+1;
            if(k+run>out.size())throw std::runtime_error("Invalid water page");
            for(std::size_t i=0;i<run;++i,++k)out[k%size*planes+k/size]=d[pos];
            pos+=2;
        }
        if(k!=out.size() || pos!=end)throw std::runtime_error("Incomplete water page");
        p.cells=std::move(out);
    });
    return p.cells;
}

WaterBody Waters::at(double lat,double lon)const{
    const double x=(lon-west_)*n_-.5,y=(north_-lat)*n_-.5;
    WaterBody out;
    if(!(x>-1. && y>-1. && x<nx_*n_ && y<ny_*n_))return out;
    const int ix=int(std::floor(x)),iy=int(std::floor(y));
    const double u=x-ix,v=y-iy;
    std::array<double,planes> c{};
    for(int k=0;k<4;++k){
        const int a=std::clamp(ix+(k&1),0,nx_*n_-1),b=std::clamp(iy+(k>>1),0,ny_*n_-1);
        const double w=(k&1?u:1.-u)*(k>>1?v:1.-v);
        const auto* q=page(a/n_,b/n_).data()+planes*(std::size_t(b%n_)*n_+a%n_);
        for(int j=0;j<planes;++j)c[j]+=w*q[j];
    }
    const auto speed=[](double q){q=(q-128.)/127.;return 4.*q*std::abs(q);};
    out.east_mps=speed(c[0]);out.north_mps=speed(c[1]);
    out.depth_m=.5*std::expm1(c[2]/255.*std::log1p(6000./.5));
    out.room_m=10.*std::expm1(c[3]/255.*std::log1p(20000./10.));
    out.fresh=c[4]/255.;out.silt=c[5]*c[5]/65025.;
    out.bank=.004*std::exp(c[6]/255.*std::log(.6/.004));
    return out;
}

namespace {
struct Key {
    Weather weather;unsigned seed;int runway;double east,north;int west,south,nx,ny;
    bool operator==(const Key&)const=default;
};
Waves generate(const Mission& mission,const Terrain& land){
    Waves out;
    constexpr int per=Waves::cells;
    const int w=land.columns()*per,h=land.rows()*per;
    out.wide=w;out.high=h;out.west=land.west();out.south=land.south();
    const auto relief=land.coarse();
    const auto count=std::size_t(w)*h;
    std::vector<std::uint8_t> sea(count);
    for(int j=0;j<h;++j)for(int i=0;i<w;++i){
        double z=0.;
        for(int k=0;k<4;++k)z+=relief[std::size_t(j+(k>>1))*(w+1)+i+(k&1)]<=0.f;
        sea[std::size_t(j)*w+i]=z>=2.;
    }
    const auto lat=[&](int j){return out.south+(j+.5)/per;};
    const auto lon=[&](int i){return out.west+(i+.5)/per;};

    // Wind over the water. Only a cyclone changes it much across the chart.
    const Vec steady=prevailing_wind(mission);
    std::vector<std::array<float,2>> wind(count,{float(steady.x),float(-steady.z)});
    if(mission.weather==Weather::cyclone){
        constexpr int stride=8;
        const int a=w/stride+2,b=h/stride+2;
        std::vector<std::array<double,2>> knots(std::size_t(a)*b);
        for(int j=0;j<b;++j)for(int i=0;i<a;++i){
            const auto air=wind_at(mission,{lat(j*stride),lon(i*stride),10.},0.);
            knots[std::size_t(j)*a+i]={steady.x+air.east,-steady.z+air.north};
        }
        for(int j=0;j<h;++j)for(int i=0;i<w;++i){
            const double u=double(i%stride)/stride,v=double(j%stride)/stride;
            const auto* p=&knots[std::size_t(j/stride)*a+i/stride];
            for(int k=0;k<2;++k)wind[std::size_t(j)*w+i][k]=float(std::lerp(std::lerp(p[0][k],p[1][k],u),std::lerp(p[a][k],p[a+1][k],u),v));
        }
    }

    // Carry the square of the height downwind from cell to cell, for the wind
    // direction and for 30 degrees to either side, which lets some energy
    // reach the water behind headlands. A steady direction needs one sweep in
    // that order. A curved wind takes all four orders, twice.
    const double dx=100120./per,dy=110790./per;
    const auto carry=[&](std::vector<double>& sum,auto&& direction,auto&& step,double beyond,bool curved){
        std::vector<double> e(count);
        for(int side=-1;side<=1;++side){
            const double c=side?.8660254:1.,s=side*.5,weight=side?.25:.5;
            std::fill(e.begin(),e.end(),0.);
            for(int pass=0;pass<(curved?8:1);++pass){
                bool backward=pass&1,down=pass&2;
                if(!curved){
                    const auto a=direction(0);
                    backward=a[0]*c-a[1]*s<0.;down=a[0]*s+a[1]*c<0.;
                }
                for(int jj=0;jj<h;++jj){
                    const int j=down?h-1-jj:jj;
                    for(int ii=0;ii<w;++ii){
                        const int i=backward?w-1-ii:ii;
                        const auto k=std::size_t(j)*w+i;
                        if(!sea[k])continue;
                        const auto heading=direction(k);
                        const double px=(heading[0]*c-heading[1]*s)/dx,py=(heading[0]*s+heading[1]*c)/dy;
                        const double major=std::max(std::abs(px),std::abs(py));
                        if(major<=0.)continue;
                        const int sx=px>0.?-1:1,sy=py>0.?-1:1;
                        const auto look=[&](int a,int b){
                            if(a<0 || b<0 || a>=w || b>=h)return beyond;
                            return e[std::size_t(b)*w+a];
                        };
                        const double straight=std::abs(px)>std::abs(py)?look(i+sx,j):look(i,j+sy);
                        const double diagonal=look(i+sx,j+sy);
                        e[k]=step(k,straight+(diagonal-straight)*std::min(std::abs(px),std::abs(py))/major,1./major);
                    }
                }
            }
            for(std::size_t k=0;k<count;++k)sum[k]+=weight*e[k];
        }
    };
    std::vector<double> local(count),swell(count);
    const auto pace=[&](std::size_t k){return std::hypot(wind[k][0],wind[k][1]);};
    {
        // Off the chart the same wind has blown over 300 km of sea.
        const double u=std::hypot(steady.x,steady.z);
        carry(local,[&](std::size_t k){
            const double v=std::max(1e-6,double(pace(k)));
            return std::array<double,2>{wind[k][0]/v,wind[k][1]/v};
        },[&](std::size_t k,double before,double run){
            const double v=pace(k),full=developed(v);
            return before>full?full+(before-full)*std::exp(-run/200000.):std::min(full,before+growth(v)*run);
        },std::min(developed(u),growth(u)*300000.),mission.weather==Weather::cyclone);
    }
    const int kind=int(mission.weather);
    out.swell_period=swell_seconds.at(kind);
    const double bearing=(swell_from+180.)*std::numbers::pi/180.;
    carry(swell,[&](std::size_t){return std::array<double,2>{std::sin(bearing),std::cos(bearing)};},
          [](std::size_t,double before,double){return before;},
          swell_height[kind]*swell_height[kind],false);

    // Give the dry cells the state of the nearest water, so that a lookup
    // between two cells at the coast keeps the height of the sea.
    std::vector<std::uint8_t> known=sea;
    for(int ring=0;ring<3;++ring){
        const auto before=known;
        for(int j=0;j<h;++j)for(int i=0;i<w;++i){
            const auto k=std::size_t(j)*w+i;
            if(before[k])continue;
            double a=0.,b=0.;int n=0;
            for(int y=std::max(0,j-1);y<=std::min(h-1,j+1);++y)for(int x=std::max(0,i-1);x<=std::min(w-1,i+1);++x){
                const auto q=std::size_t(y)*w+x;
                if(before[q]){a+=local[q];b+=swell[q];++n;}
            }
            if(n){local[k]=a/n;swell[k]=b/n;known[k]=1;}
        }
    }
    out.state.resize(count*4);
    for(std::size_t k=0;k<count;++k){
        const double v=pace(k),height=std::sqrt(local[k]);
        float* p=&out.state[4*k];
        p[0]=float(height);p[1]=float(peak_period(height,v));
        p[2]=float(std::sqrt(swell[k]));p[3]=float(v);
    }

    // Wave trains. Frequencies are spread evenly on a logarithmic scale and
    // directions follow a cosine-squared law about the wind.
    const unsigned seed=mission.weather_seed.value_or(mission.seed)*0x9e3779b9u+0x5ea57a7eu;
    const auto chance=[&](int i,int k){return scramble(seed+unsigned(i)*0x1f1f25u+unsigned(k)*0x5a7061u)/4294967296.;};
    const double toward=std::hypot(steady.x,steady.z)>.1?std::atan2(steady.x,-steady.z):bearing;
    std::array<double,Waves::trains> low{},high_{};
    constexpr double first=.065,last=.95;
    for(int i=0;i<Waves::trains;++i){
        const bool wind_sea=i<Waves::winds;
        double f,direction;
        // An even deal of the directions, whatever the seed.
        double deal=std::fmod((i+.5)*.6180339887+.13,1.);
        // Inverse of the integral of cos^2 over plus and minus 90 degrees.
        double angle=0.;
        for(int k=0;k<20;++k)angle-=(angle+.5*std::sin(2.*angle)-std::numbers::pi*(deal-.5))/std::max(.05,1.+std::cos(2.*angle));
        if(wind_sea){
            const double ratio=std::pow(last/first,1./Waves::winds);
            low[i]=first*std::pow(ratio,i);high_[i]=low[i]*ratio;
            f=low[i]*std::pow(ratio,.2+.6*chance(i,1));
            direction=toward+(mission.weather==Weather::cyclone?2.:1.)*angle;
        }else{
            f=(.84+.045*(i-Waves::winds)+.02*chance(i,1))/out.swell_period;
            direction=bearing+.32*angle;
        }
        const double omega=2.*std::numbers::pi*f,k=omega*omega/g;
        // Half the angle and half the difference in length of the two waves.
        const double cross=(wind_sea?.16+.16*chance(i,3):.07+.06*chance(i,3))*(i&1?1.:-1.),along=.03+.05*chance(i,4);
        const auto wave=[&](double side){
            const double n=k*(1.+side*along),a=direction+side*cross;
            return std::array<double,3>{n*std::sin(a),-n*std::cos(a),std::sqrt(g*n)};
        };
        const auto a=wave(1.),b=wave(-1.);
        out.train[i]={.5*(a[0]+b[0]),.5*(a[1]+b[1]),.5*(a[2]+b[2]),2.*std::numbers::pi*chance(i,2),
                      .5*(a[0]-b[0]),.5*(a[1]-b[1]),.5*(a[2]-b[2]),2.*std::numbers::pi*chance(i,5)};
    }
    for(int grade=0;grade<Waves::grades;++grade){
        const double period=Waves::shortest*std::pow(Waves::longest/Waves::shortest,double(grade)/(Waves::grades-1));
        double total=0.;
        constexpr int fine=4000;
        std::array<double,Waves::winds> band{};
        for(int k=0;k<fine;++k){
            const double f=(k+.5)*(12./period)/fine,e=spectrum(f,1./period);
            total+=e;
            for(int i=0;i<Waves::winds;++i)if(f>=low[i] && f<high_[i])band[i]+=e;
        }
        // The energy of a sea is a sixteenth of the squared significant height.
        for(int i=0;i<Waves::winds;++i)out.share[grade][i]=float(std::sqrt(2.*band[i]/total/16.));
        double bell=0.;
        for(int i=Waves::winds;i<Waves::trains;++i)bell+=std::exp(-.5*std::pow((i-Waves::winds-3.5)/1.9,2.));
        for(int i=Waves::winds;i<Waves::trains;++i)
            out.share[grade][i]=float(std::sqrt(2.*std::exp(-.5*std::pow((i-Waves::winds-3.5)/1.9,2.))/bell/16.));
    }
    return out;
}
}

Waves::Sea Waves::at(double lat,double lon,const WaterBody& body)const{
    const double x=std::clamp((lon-west)*cells-.5,0.,wide-1.001),y=std::clamp((lat-south)*cells-.5,0.,high-1.001);
    const int i=int(x),j=int(y);
    const double u=x-i,v=y-j;
    std::array<double,4> c{};
    for(int k=0;k<4;++k){
        const float* p=&state[4*(std::size_t(j+(k>>1))*wide+i+(k&1))];
        const double w=(k&1?u:1.-u)*(k>>1?v:1.-v);
        for(int q=0;q<4;++q)c[q]+=w*p[q];
    }
    Sea out;
    out.wind=c[3];
    // Rivers, lakes and docks are narrower than a cell. Their fetch is the
    // width of the water, and the waves of the sea do not get in.
    const double near=std::sqrt(std::min(developed(out.wind),growth(out.wind)*2.5*body.room_m));
    const double open=smooth(400.,2500.,body.room_m)*(1.-smooth(.75,.97,body.fresh));
    out.wind_height=std::lerp(near,std::max(near,c[0]),open);
    out.period=std::lerp(peak_period(near,out.wind),c[1],open);
    out.swell=c[2]*open;
    // A wave breaks when it stands higher than about .6 of the depth.
    const double limit=.6*body.depth_m,all=std::hypot(out.wind_height,out.swell);
    if(all>limit){const double k=limit/all;out.wind_height*=k;out.swell*=k;}
    return out;
}

const Waves& sea_waves(const Mission& mission,const Terrain& land){
    const Vec steady=prevailing_wind(mission);
    const Key key{mission.weather,mission.weather_seed.value_or(mission.seed),mission.runway,steady.x,-steady.z,
                  land.west(),land.south(),land.columns(),land.rows()};
    struct Entry {Key key{};std::shared_ptr<const Waves> data;};
    static thread_local Entry mine;
    if(mine.data && mine.key==key)return *mine.data;
    static std::mutex door;
    static std::array<Entry,4> recent;
    static std::size_t turn=0;
    const std::scoped_lock lock(door);
    for(const auto& e:recent)if(e.data && e.key==key){mine=e;return *mine.data;}
    mine={key,std::make_shared<const Waves>(generate(mission,land))};
    recent[turn++%recent.size()]=mine;
    return *mine.data;
}

void raise_waves(WaterSurface& out,const Waves& waves,const Waves::Sea& sea,Geo at,double seconds,double grain){
    const double x=Waves::east_m(at.lon),z=Waves::south_m(at.lat);
    const double grade=std::clamp(std::log(sea.period/Waves::shortest)/std::log(Waves::longest/Waves::shortest),0.,1.)*(Waves::grades-1);
    const int k=std::min(int(grade),Waves::grades-2);
    double height=0.,east=0.,south=0.,up=0.,along_e=0.,along_s=0.;
    for(int i=0;i<Waves::trains;++i){
        const auto& t=waves.train[i];
        double a=(i<Waves::winds?sea.wind_height:sea.swell)*std::lerp(double(waves.share[k][i]),double(waves.share[k+1][i]),grade-k);
        if(grain>0.)a*=smooth(2.,4.,2.*std::numbers::pi/(std::hypot(t.east,t.south)*grain));
        if(a<1.e-5)continue;
        const double angle=t.east*x+t.south*z-t.omega*seconds+t.phase;
        const double group=t.group_east*x+t.group_south*z-t.group_omega*seconds+t.group_phase;
        // The product of two cosines carries half the energy of one.
        const double crest=std::numbers::sqrt2*a*std::cos(group),turn=-std::numbers::sqrt2*a*std::sin(group);
        const double c=crest*std::cos(angle),s=crest*std::sin(angle),side=turn*std::cos(angle);
        const double wave=std::hypot(t.east,t.south);
        height+=c;
        east+=t.group_east*side-t.east*s;south+=t.group_south*side-t.south*s;
        up+=t.omega*s-t.group_omega*side;
        along_e+=t.omega*c*t.east/wave;along_s+=t.omega*c*t.south/wave;
    }
    out.height=height;
    out.significant=std::hypot(sea.wind_height,sea.swell);
    out.normal=Vec{-east,1.,-south}.normalized();
    out.velocity=Vec{out.body.east_mps+along_e,up,-out.body.north_mps+along_s};
}

namespace {
constexpr int shore_reach=4,shore_grid=900;
constexpr double node_north=110790./shore_grid;
// Distance from a node to the coast on the line to a node of the other kind.
double coast_between(double mine,double other,int di,int dj,double node_east){
    const double way=std::hypot(di*node_east,dj*node_north);
    const double step=way/std::max(std::abs(di),std::abs(dj));
    // The surface between the last two nodes is a straight line.
    const double land=std::max(mine,other),sea=std::min(mine,other);
    const double share=land-sea>1.e-6?land/(land-sea):.5;
    return way-step*(mine>0.?1.-share:share);
}
double node_width(double lat){return 111320.*std::cos(lat*std::numbers::pi/180.)/shore_grid;}
}
std::vector<std::uint8_t> shore_distance(const float* heights,int columns,int rows,double south){
    const auto at=[&](int x,int y){return heights[std::size_t(y)*columns+x];};
    std::vector<float> off(std::size_t(columns)*rows);
    for(std::size_t i=0;i<off.size();++i)off[i]=heights[i]>0.f?-1.e6f:1.e6f;
    for(int y=0;y<rows;++y){
        const double wide=node_width(south+double(y)/shore_grid);
        for(int x=0;x<columns;++x){
            const bool land=at(x,y)>0.f;
            // Only nodes on either side of the coast can be the nearest.
            const bool edge=(x>0 && (at(x-1,y)>0.f)!=land) || (x+1<columns && (at(x+1,y)>0.f)!=land) ||
                (y>0 && (at(x,y-1)>0.f)!=land) || (y+1<rows && (at(x,y+1)>0.f)!=land);
            if(!edge)continue;
            for(int dj=-shore_reach;dj<=shore_reach;++dj)for(int di=-shore_reach;di<=shore_reach;++di){
                const int i=x+di,j=y+dj;
                if(i<0 || j<0 || i>=columns || j>=rows)continue;
                const float other=at(i,j);
                if((other>0.f)==land)continue;
                const auto d=float(coast_between(other,at(x,y),di,dj,wide));
                auto& mine=off[std::size_t(j)*columns+i];
                if(other>0.f)mine=std::max(mine,-d);else mine=std::min(mine,d);
            }
        }
    }
    std::vector<std::uint8_t> out(off.size());
    for(std::size_t i=0;i<off.size();++i)out[i]=std::uint8_t(std::clamp(std::lround((off[i]+60.f)*.5f),0L,255L));
    return out;
}
namespace {
std::uint8_t room_byte(double width){
    return std::uint8_t(std::clamp(std::lround(255.*std::log1p(width/10.)/std::log1p(20000./10.)),0L,255L));
}
double pond_width(int nodes,double south){return std::sqrt(4.*nodes*node_north*node_width(south)/std::numbers::pi);}
}
std::vector<std::uint8_t> shore_room(Terrain& land,const float* heights,int columns,int rows,double west,double south){
    std::vector<std::uint8_t> out(std::size_t(columns)*rows,255),seen(out.size());
    std::vector<int> body;
    for(int start=0;start<int(out.size());++start){
        if(seen[start] || heights[start]>0.f)continue;
        body.assign(1,start);seen[start]=1;
        bool open=false;
        for(std::size_t k=0;k<body.size();++k){
            const int x=body[k]%columns,y=body[k]/columns;
            open|=x==0 || y==0 || x==columns-1 || y==rows-1;
            for(int j=std::max(0,y-1);j<=std::min(rows-1,y+1);++j)for(int i=std::max(0,x-1);i<=std::min(columns-1,x+1);++i){
                const int n=j*columns+i;
                if(seen[n] || heights[n]>0.f)continue;
                seen[n]=1;body.push_back(n);
            }
        }
        if(open || int(body.size())>enclosed_nodes)continue;
        const auto size=room_byte(pond_width(int(body.size()),south+double(body[0]/columns)/shore_grid));
        for(const int n:body){
            const int x=n%columns,y=n/columns;
            for(int j=y-1;j<=y+1;++j)for(int i=x-1;i<=x+1;++i)out[std::size_t(j)*columns+i]=std::min(out[std::size_t(j)*columns+i],size);
        }
    }
    // The four nodes around each wet cell, but not those of the sea. Where two
    // waters share a node it goes to the nearer one.
    std::vector<float> nearest(out.size(),9.f);
    const auto ponds=land.pond_rows(west,south,west+double(columns-1)/shore_grid,south+double(rows-1)/shore_grid);
    const int left=int(std::lround(west*shore_grid)),bottom=int(std::lround(south*shore_grid));
    const auto height=[&](int x,int y){return double(heights[std::size_t(std::clamp(y-bottom,0,rows-1))*columns+std::clamp(x-left,0,columns-1)]);};
    std::set<std::uint32_t> tidal;
    for(const auto& r:ponds)if(!tidal.contains(r.body)){
        // The page does not hold all of a water that goes on past its edge.
        const double rim=2./shore_grid,north=south+double(rows-1)/shore_grid,east=west+double(columns-1)/shore_grid;
        const bool past=r.west<west+rim || r.east>east-rim || r.lat<south+rim || r.lat>north-rim;
        if(r.width>Terrain::pond_limit_m || (past?land.joined(r.body):Terrain::meets_sea(r,height)))tidal.insert(r.body);
    }
    for(const auto& r:ponds){
        const auto size=tidal.contains(r.body)?std::uint8_t(255):room_byte(r.width);
        const int j=int(std::floor((r.lat-south)*shore_grid));
        const int from=int(std::floor((r.west-west)*shore_grid)),to=int(std::floor((r.east-west)*shore_grid-1.e-6))+1;
        for(int y=std::max(0,j);y<=std::min(rows-1,j+1);++y)for(int x=std::max(0,from);x<=std::min(columns-1,to);++x){
            const auto n=std::size_t(y)*columns+x;
            if(heights[n]<=0.f)continue;
            const double at=west+double(x)/shore_grid;
            const double dx=std::max({0.,r.west-at,at-r.east})*shore_grid,dy=(r.lat-south)*shore_grid-y;
            const float d=float(dx*dx+dy*dy);
            if(d<nearest[n]){nearest[n]=d;out[n]=size;}
        }
    }
    return out;
}
namespace {
// The same for one place, from the nodes around it.
double enclosed_room(Terrain& land,Geo at){
    struct Known {const Terrain* land=nullptr;int x=0,y=0;double room=0.;};
    static thread_local std::array<Known,16> known;
    static thread_local unsigned turn=0;
    const int ix=int(std::floor(at.lon*shore_grid)),iy=int(std::floor(at.lat*shore_grid));
    for(const auto& k:known)if(k.land==&land && k.x==ix && k.y==iy)return k.room;
    double room=20000.;
    for(int corner=0;corner<4;++corner){
        std::vector<std::array<int,2>> body{{ix+(corner&1),iy+(corner>>1)}};
        if(land.node(body[0][0],body[0][1])>0.)continue;
        std::set<std::array<int,2>> seen{body[0]};
        for(std::size_t k=0;k<body.size() && int(body.size())<=enclosed_nodes;++k)
            for(int j=-1;j<=1;++j)for(int i=-1;i<=1;++i){
                const std::array<int,2> n{body[k][0]+i,body[k][1]+j};
                if(land.node(n[0],n[1])<=0. && seen.insert(n).second)body.push_back(n);
            }
        if(int(body.size())<=enclosed_nodes)room=std::min(room,pond_width(int(body.size()),at.lat));
    }
    known[turn++%known.size()]={&land,ix,iy,room};
    return room;
}
// Distance to the coast from one place.
double offshore(Terrain& land,Geo at){
    const double x=at.lon*shore_grid,y=at.lat*shore_grid;
    const int ix=int(std::floor(x)),iy=int(std::floor(y));
    // One ring more than the reach, to know the nodes next to the coast.
    constexpr int side=2*shore_reach+4,middle=shore_reach+1;
    std::array<float,side*side> h;
    for(int j=0;j<side;++j)for(int i=0;i<side;++i)h[j*side+i]=float(land.node(ix+i-middle,iy+j-middle));
    const auto edge=[&](int i,int j){
        const bool dry=h[j*side+i]>0.f;
        return (h[j*side+i-1]>0.f)!=dry || (h[j*side+i+1]>0.f)!=dry || (h[(j-1)*side+i]>0.f)!=dry || (h[(j+1)*side+i]>0.f)!=dry;
    };
    const double u=x-ix,v=y-iy;
    double out=0.;
    for(int k=0;k<4;++k){
        const int a=middle+(k&1),b=middle+(k>>1);
        const double mine=h[b*side+a],wide=node_width(double(iy+(k>>1))/shore_grid);
        double d=1.e6;
        for(int j=b-shore_reach;j<=b+shore_reach;++j)for(int i=a-shore_reach;i<=a+shore_reach;++i)
            if((h[j*side+i]>0.f)!=(mine>0.) && edge(i,j))d=std::min(d,coast_between(mine,h[j*side+i],i-a,j-b,wide));
        d=std::clamp(mine>0.?-d:d,-60.,450.);
        out+=(k&1?u:1.-u)*(k>>1?v:1.-v)*d;
    }
    return out;
}
}

std::vector<std::uint8_t> ripple_tile(int edge){
    const auto cells=std::size_t(edge)*edge;
    std::vector<float> x(cells),y(cells);
    std::uint32_t state=0x9e3779b9u;
    const auto draw=[&]{state^=state<<13;state^=state>>17;state^=state<<5;return state/4294967296.;};
    std::vector<std::array<float,2>> along(edge);
    for(int n=0;n<160;){
        const double length=10.*std::pow(2.8,draw()),angle=(draw()+draw()+draw()-1.5)*1.1;
        const int kx=int(std::lround(length*std::cos(angle))),ky=int(std::lround(length*std::sin(angle)));
        if(kx<=0)continue;
        ++n;
        const double phase=2.*std::numbers::pi*draw(),size=std::hypot(kx,ky),turn=2.*std::numbers::pi/edge;
        const float ux=float(kx/size),uy=float(ky/size);
        for(int i=0;i<edge;++i)along[i]={float(std::cos(turn*kx*i)),float(std::sin(turn*kx*i))};
        for(int j=0;j<edge;++j){
            const float c=float(std::cos(turn*ky*j+phase)),s=float(std::sin(turn*ky*j+phase));
            for(int i=0;i<edge;++i){
                const float wave=along[i][1]*c+along[i][0]*s;
                x[std::size_t(j)*edge+i]+=ux*wave;y[std::size_t(j)*edge+i]+=uy*wave;
            }
        }
    }
    double energy=0.;
    for(std::size_t i=0;i<cells;++i)energy+=x[i]*x[i]+y[i]*y[i];
    const double scale=127.5/3./std::sqrt(energy/cells);
    std::vector<std::uint8_t> out(2*cells);
    for(std::size_t i=0;i<cells;++i){
        out[2*i]=std::uint8_t(std::clamp(std::lround(127.5+scale*x[i]),0L,255L));
        out[2*i+1]=std::uint8_t(std::clamp(std::lround(127.5+scale*y[i]),0L,255L));
    }
    return out;
}

WaterSurface water_surface(const Mission& mission,Terrain& land,Geo at,double seconds,double grain){
    WaterSurface out;
    out.level=land.surface(at.lat,at.lon);
    out.water=out.level<=0. || land.river(at.lat,at.lon);
    if(!out.water)return out;
    out.body=land.water(at.lat,at.lon);
    double cut=20000.; // room of water that land cuts off from the sea
    if(out.level<=0.){
        const double off=offshore(land,at);
        out.body.depth_m=std::min(out.body.depth_m,beach_depth(off,out.body.bank));
        // Only water near a coast, or with banks on all sides, can be cut off.
        if(off<440. || out.body.room_m<2500.)cut=enclosed_room(land,at);
    }
    else cut=land.pond(at.lat,at.lon);
    out.body.room_m=std::min(out.body.room_m,cut);
    if(out.body.fresh<.5){
        if(cut<=Terrain::pond_limit_m){
            out.body.east_mps=out.body.north_mps=0.;
            out.body.fresh=1.;out.body.silt=pond_silt;
            if(out.level>0.)out.body.depth_m=pond_depth;
        }
        else if(out.level>0.)out.body.depth_m=std::min(out.body.depth_m,flat_depth);
    }
    const auto& waves=sea_waves(mission,land);
    auto sea=waves.at(at.lat,at.lon,out.body);
    sea.wind_height*=mission.sea_share;sea.swell*=mission.sea_share;
    raise_waves(out,waves,sea,at,seconds,grain);
    return out;
}

void SeaPatch::cover(const Mission& mission,Terrain& land,Geo centre,double reach,double seconds){
    constexpr double beat=1./30.;
    const double grain=std::clamp(reach/8.,.75,5.);
    const int n=int(std::ceil(2.*reach/grain))+4;
    const long now=long(std::floor(seconds/beat));
    blend_=seconds/beat-double(now);
    const int ci=int(std::floor(Waves::east_m(centre.lon)/grain)),cj=int(std::floor(Waves::south_m(centre.lat)/grain));
    const bool inside=rough_ && n==n_ && grain==grain_ && std::abs(ci-i0_-n/2)<=1 && std::abs(cj-j0_-n/2)<=1;
    if(inside && now==beat_)return;
    const auto here=water_surface(mission,land,centre,seconds);
    rough_=here.water && mission.sea_share>0. &&
        (here.significant>.02 || std::hypot(here.body.east_mps,here.body.north_mps)>.05);
    if(!rough_){beat_=-1;return;}
    // The chart map and the local metres differ by some parts in a thousand.
    const Geo aside=Vec{1000.,0.,1000.}.added_to(centre);
    east_=(Waves::east_m(aside.lon)-Waves::east_m(centre.lon))/1000.;
    south_=(Waves::south_m(aside.lat)-Waves::south_m(centre.lat))/1000.;
    if(!inside){i0_=ci-n/2;j0_=cj-n/2;n_=n;grain_=grain;}
    const auto fill=[&](std::vector<Node>& out,double when){
        out.resize(std::size_t(n_)*n_);
        for(int j=0;j<n_;++j)for(int i=0;i<n_;++i){
            const auto w=water_surface(mission,land,{26.-(j0_+j)*grain_/110790.,119.+(i0_+i)*grain_/100120.,0.},when,grain_);
            out[std::size_t(j)*n_+i]={w.height,-w.normal.x/w.normal.y,-w.normal.z/w.normal.y,w.velocity};
        }
    };
    if(inside && now==beat_+1)std::swap(moment_[0],moment_[1]);
    else fill(moment_[0],now*beat);
    fill(moment_[1],(now+1)*beat);
    beat_=now;
}

SeaPatch::Place SeaPatch::at(Geo from,Vec offset)const{
    Place out;
    if(!rough_)return out;
    const double x=std::clamp((Waves::east_m(from.lon)+offset.x*east_)/grain_-i0_,0.,n_-1.001);
    const double y=std::clamp((Waves::south_m(from.lat)+offset.z*south_)/grain_-j0_,0.,n_-1.001);
    const int i=int(x),j=int(y);
    const double u=x-i,v=y-j;
    double east=0.,south=0.;
    for(int q=0;q<8;++q){
        const auto& node=moment_[q>>2][std::size_t(j+(q>>1&1))*n_+i+(q&1)];
        const double w=(q&1?u:1.-u)*(q>>1&1?v:1.-v)*(q>>2?blend_:1.-blend_);
        out.height+=node.height*w;east+=node.east*w;south+=node.south*w;out.velocity+=node.velocity*w;
    }
    out.normal=Vec{-east,1.,-south}.normalized();
    return out;
}
} // namespace aircombat
