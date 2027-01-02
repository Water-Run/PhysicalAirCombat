// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/water.hpp>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <numbers>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool value,const char* reason){if(!value)throw std::runtime_error(reason);}
Mission breeze(double from_deg,double mps){
    Mission m;m.weather=Weather::clear;m.measured=true;
    m.wind_east=-mps*std::sin(from_deg*std::numbers::pi/180.);
    m.wind_north=-mps*std::cos(from_deg*std::numbers::pi/180.);
    return m;
}
// Measured height and slope of the surface against the state it came from.
void statistics(Terrain& land,const Mission& m,Geo at){
    const auto first=water_surface(m,land,at,0.);
    double square=0.,mean=0.;
    int n=0;
    for(int k=0;k<4000;++k){
        const auto s=water_surface(m,land,{at.lat+(k%63)*.0009,at.lon+(k%71)*.0011,0.},k*7.3);
        if(!s.water)continue;
        mean+=s.height;square+=s.height*s.height;++n;
    }
    mean/=n;
    const double measured=4.*std::sqrt(square/n-mean*mean);
    std::cout<<"  wind "<<std::hypot(m.wind_east,m.wind_north)<<" m/s, significant "<<first.significant<<" m, measured "<<measured<<"\n";
    check(std::abs(mean)<.05*first.significant,"waves lift the mean level");
    check(measured>.72*first.significant && measured<1.12*first.significant,"wave energy differs from the sea state");
}
}
int main()try{
    Terrain land("data/terrain/strait.acd");
    check(bool(land.waters()),"water table missing");

    // Rivers run down to the sea and carry a plausible discharge.
    struct Site {const char* name;double lat,lon;};
    const auto min=land.water(26.0479,119.297);
    std::cout<<"Min at Fuzhou "<<min.east_mps<<" east "<<min.north_mps<<" north m/s, depth "<<min.depth_m<<" m, fresh "<<min.fresh<<", silt "<<min.silt<<"\n";
    // Above and below the city both arms of the Min lead to the sea.
    for(const Site r:{Site{"upper",26.085,119.185},{"south arm",25.995,119.33},{"Mawei",26.02,119.445}}){
        const auto w=land.water(r.lat,r.lon);
        std::cout<<"  "<<r.name<<" "<<w.east_mps<<" east "<<w.north_mps<<" north m/s\n";
    }
    check(std::hypot(min.east_mps,min.north_mps)>.1 && min.depth_m>1.5 && min.fresh>.95,"no flow in the Min river");
    const auto sea=land.water(24.6,119.3),lake=land.water(23.858,120.915);
    check(sea.fresh<.02 && sea.depth_m>30. && sea.room_m>15000.,"open strait is not a sea");
    check(std::hypot(lake.east_mps,lake.north_mps)<.05 && lake.fresh>.95 && lake.silt<min.silt,"lake is not still and clear");
    double before=1.;
    // Down the estuary the salt comes in by degrees.
    for(const Site s:{Site{"",26.0479,119.297},{"",26.12,119.66},{"",26.14,119.75},{"",26.10,119.95}}){
        const auto w=land.water(s.lat,s.lon);
        std::cout<<"  "<<s.lon<<" E fresh "<<w.fresh<<" silt "<<w.silt<<" depth "<<w.depth_m<<"\n";
        check(w.fresh<=before+.02,"estuary does not freshen upstream");before=w.fresh;
    }

    // A table of an earlier version is refused by name, not read askew.
    {
        std::ifstream in("data/terrain/waters.bin",std::ios::binary);
        std::vector<char> head(4096);
        in.read(head.data(),std::streamsize(head.size()));
        head[14]=6;
        const auto old=std::filesystem::temp_directory_path()/"aircombat-old-waters.bin";
        std::ofstream(old,std::ios::binary).write(head.data(),std::streamsize(head.size()));
        std::string said;
        try{Waters::open(old.string());}catch(const std::exception& e){said=e.what();}
        std::filesystem::remove(old);
        std::cout<<said<<'\n';
        check(said.find("6 layers")!=std::string::npos && said.find("water_body.py")!=std::string::npos,"old water table not refused clearly");
    }

    // Longer fetch and stronger wind raise higher and longer waves.
    const Geo west{24.3,118.6,0.},east{24.3,120.2,0.},open{23.6,118.9,0.};
    const auto look=[&](const Mission& m,Geo p){return sea_waves(m,land).at(p.lat,p.lon,land.water(p.lat,p.lon));};
    const auto easterly=breeze(100.,10.),westerly=breeze(280.,10.);
    const auto a=look(easterly,west),b=look(easterly,east),c=look(westerly,west),d=look(westerly,east);
    std::cout<<"Easterly 10 m/s: Fujian side "<<a.wind_height<<" m "<<a.period<<" s, Taiwan side "<<b.wind_height<<" m\n"
             <<"Westerly 10 m/s: Fujian side "<<c.wind_height<<" m, Taiwan side "<<d.wind_height<<" m "<<d.period<<" s\n";
    check(a.wind_height>b.wind_height*1.4 && d.wind_height>c.wind_height*1.4,"waves ignore the fetch");
    const auto calm=look(breeze(45.,0.),open),light=look(breeze(45.,5.),open),strong=look(breeze(45.,14.),open);
    std::cout<<"Northeast 0, 5, 14 m/s: "<<calm.wind_height<<", "<<light.wind_height<<", "<<strong.wind_height<<" m, "<<light.period<<", "<<strong.period<<" s, swell "<<calm.swell<<" m\n";
    check(calm.wind_height<.02 && light.wind_height<1. && strong.wind_height>2. && strong.wind_height<5. && strong.period>light.period,"waves do not follow the wind");
    check(look(breeze(45.,14.),{23.858,120.915,0.}).wind_height<.45,"sea waves on a lake");
    check(look(breeze(45.,14.),{23.858,120.915,0.}).swell<.02,"swell on a lake");
    for(double wind:{4.,10.,16.})statistics(land,breeze(45.,wind),open);

    // Heights, slopes and velocities belong to one surface.
    const auto m=breeze(45.,11.);
    for(int k=0;k<50;++k){
        const Geo p{23.6+k*.0007,118.9-k*.0004,0.};
        const double t=3.7*k,e=.02;
        const auto s=water_surface(m,land,p,t);
        const auto height=[&](double x,double z,double later){
            return water_surface(m,land,{p.lat-z/110790.,p.lon+x/100120.,0.},t+later).height;
        };
        const double sx=(height(e,0.,0.)-height(-e,0.,0.))/(2.*e),sz=(height(0.,e,0.)-height(0.,-e,0.))/(2.*e);
        const double rise=(height(0.,0.,e)-height(0.,0.,-e))/(2.*e);
        check(std::abs(s.normal.x/s.normal.y+sx)<.004 && std::abs(s.normal.z/s.normal.y+sz)<.004,"normal does not fit the height");
        check(std::abs(s.velocity.y-rise)<.02,"orbital motion does not fit the height");
    }
    check(!water_surface(m,land,{26.05,118.4,0.},0.).water,"hill counted as water");

    // The patch around a hull is the same sea, without jumps between its
    // moments and the same at any step rate.
    {
        Mission gale=m;gale.weather=Weather::squall;
        const Geo from{23.6,118.9,0.};
        SeaPatch slow,fast;
        double off=0.,all=0.,jump=0.,last=0.;int n=0;
        const Vec side{3.1,0.,-7.7};
        for(int k=0;k<=720*4;++k){
            const double t=5.+k/720.;
            // Under way at 50 m/s to the east.
            const Geo at=Vec{50.*k/720.,0.,0.}.added_to(from);
            fast.cover(gale,land,at,22.,t);
            const double h=fast.at(at,side).height;
            // A fixed place seen from the moving body.
            const double fixed=fast.at(at,Vec::between(at,Vec{100.,0.,5.}.added_to(from))).height;
            if(std::abs(50.*k/720.-100.)<20.){if(last!=0.)jump=std::max(jump,std::abs(fixed-last));last=fixed;}
            if(k%2)continue;
            slow.cover(gale,land,at,22.,t);
            check(slow.at(at,side).height==h,"sea patch depends on the step rate");
            const double real=water_surface(gale,land,side.added_to(at),t).height;
            off+=(h-real)*(h-real);all+=real*real;++n;
        }
        std::cout<<"Sea patch: waves "<<std::sqrt(all/n)<<" m rms, patch off by "<<std::sqrt(off/n)<<" m, largest change in a step "<<jump<<" m\n";
        check(off<.05*all,"sea patch is not the sea");
        check(jump<.012,"sea patch jumps");
        SeaPatch dry;dry.cover(gale,land,{26.05,118.4,0.},22.,1.);
        check(!dry.rough(),"waves on a hill");
        gale.sea_share=0.;dry.cover(gale,land,from,22.,1.);
        check(!dry.rough() && dry.at(from,side).height==0.,"waves in a towing tank");
    }

    // The beach: the page the renderer reads and the single lookup agree, the
    // floor falls away from the coast, and no wave stands higher than it can.
    {
        const auto heights=land.region(119,25,1,1);
        const auto start=std::chrono::steady_clock::now();
        const auto page=shore_distance(heights.data(),901,901,25.);
        const double page_ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
        double worst=0.;
        int wet=0,shallow=0;
        for(int k=0;k<4000;++k){
            const Geo p{25.49+.03*((k*7919)%4000)/4000.,119.79+.04*k/4000.,0.};
            const auto s=water_surface(m,land,p,1.);
            if(!s.water || s.level>0. || land.elevation(p.lat,p.lon)>0.)continue;
            ++wet;
            const double x=(p.lon-119.)*900.,y=(p.lat-25.)*900.;
            const int i=int(x),j=int(y);
            double off=0.;
            for(int q=0;q<4;++q)off+=((q&1)?x-i:1.-x+i)*((q>>1)?y-j:1.-y+j)*(2.*page[std::size_t(j+(q>>1))*901+i+(q&1)]-60.);
            const double drawn=std::min(land.water(p.lat,p.lon).depth_m,beach_depth(off,s.body.bank));
            // One byte resolves 2 m. Past 300 m the cap opens at one in two.
            if(off<295.)worst=std::max(worst,std::abs(drawn-s.body.depth_m));
            else check(std::abs(drawn-s.body.depth_m)<.6,"depth beyond the beach differs");
            check(s.significant<=.6*s.body.depth_m+1.e-6,"wave higher than the water carries");
            shallow+=s.body.depth_m<1.;
        }
        std::cout<<"Beach, "<<wet<<" wet points, "<<shallow<<" below 1 m, depth drawn against felt "<<worst<<" m, page "<<page_ms<<" ms\n";
        check(wet>400 && shallow>10 && worst<.06,"drawn beach differs from the felt one");
    }

    // A pond behind the beach lies below sea level like the sea next to it. It
    // has the waves of its own width, in the picture and for a hull.
    {
        const auto blow=breeze(45.,14.);
        int ponds=0,nangan=0,sea=0,others=0,salt=0,flats=0;
        double highest=0.,worst=0.;
        for(const auto [west,south]:{std::pair{119,26},{118,24},{120,23}}){
            const auto heights=land.region(west,south,1,1);
            const auto start=std::chrono::steady_clock::now();
            const auto page=shore_room(land,heights.data(),901,901,west,south);
            std::cout<<"Enclosed water, page "<<std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count()<<" ms\n";
            for(int y=1;y<900;++y)for(int x=1;x<900;++x){
                const auto n=std::size_t(y)*901+x;
                const Geo p{south+y/900.,west+x/900.,0.};
                if(page[n]==255){
                    sea+=heights[n]<=0.f && (x*7+y)%911==0;
                    // Salt water over ground above the sea is still a flat.
                    if(heights[n]>0.f && land.river(p.lat,p.lon)){
                        const auto flat=water_surface(blow,land,p,1.);
                        flats+=flat.body.fresh<.5 && flat.body.depth_m<=flat_depth;
                    }
                    continue;
                }
                const auto s=water_surface(blow,land,p,1.);
                if(!s.water || (s.level<=0.)!=(heights[n]<=0.f))continue;
                const double wide=std::min(10.*std::expm1(page[n]/255.*std::log1p(2000.)),land.water(p.lat,p.lon).room_m);
                ++ponds;
                salt+=s.body.fresh<.5 || (s.level>0. && s.body.depth_m<=flat_depth && land.water(p.lat,p.lon).fresh<.5);
                const bool here=p.lat>26.13 && p.lat<26.18 && p.lon>119.89 && p.lon<119.96;
                if(here)std::cout<<"  Nangan "<<p.lat<<", "<<p.lon<<": water "<<wide<<" m wide, waves "<<s.significant<<" m\n";
                nangan+=here;
                // Waves that a wind of 14 m/s raises over this room, as at the
                // head of Waves::at, and a little for the steps of the byte.
                if(wide<400.)highest=std::max(highest,s.significant-std::sqrt(2.56e-6*14.*14./9.80665*2.5*std::max(wide,s.body.room_m))*1.04);
                if(s.body.room_m<wide*.97)worst=std::max(worst,wide-s.body.room_m);
                if(s.body.room_m>wide*1.03)++others;
            }
        }
        std::cout<<ponds<<" nodes of enclosed water, "<<nangan<<" on Nangan, waves over those of their width "<<highest<<" m in a wind of 14 m/s, page too wide by "<<worst<<" m, nodes of two ponds "<<others<<'\n';
        check(ponds>1000 && nangan>3 && sea>100,"no enclosed water told from the sea");
        std::cout<<"  "<<salt<<" of them taken for a salt flat, "<<flats<<" nodes of flats joined to the sea\n";
        check(salt==0 && flats>20,"ponds and tidal flats told apart");
        check(highest<.03,"waves of the sea in enclosed water");
        check(worst<10. && others<ponds/10,"the picture and the hull meet other ponds");
    }

    // Each kind of coast has a floor of its own: a wall stands in deep water,
    // a flat stays shallow far out, and a high sea reaches only the first.
    {
        struct Kind {const char* name;Geo at;double low,high;double depth=0.,sea=0.;int count=0;};
        std::array<Kind,4> kinds{{{"wall",{24.4500,118.0200,0.},.15,.45},{"rock",{25.6084,119.8271,0.},.12,.35},
            {"beach",{25.5060,119.8050,0.},.015,.04},{"flat",{24.4717,118.3799,0.},.004,.008}}};
        const auto gale=breeze(45.,14.);
        for(auto& k:kinds){
            const int west=int(k.at.lon),south=int(k.at.lat);
            const auto heights=land.region(west,south,1,1);
            const auto page=shore_distance(heights.data(),901,901,south);
            double bank=0.;
            for(int j=-12;j<=12;++j)for(int i=-12;i<=12;++i){
                const int x=int((k.at.lon-west)*900.)+i,y=int((k.at.lat-south)*900.)+j;
                const double off=2.*page[std::size_t(y)*901+x]-60.;
                if(off<20. || off>120.)continue;
                const auto s=water_surface(gale,land,{south+y/900.,west+x/900.,0.},1.);
                if(!s.water || s.level>0.)continue;
                k.depth+=s.body.depth_m;k.sea+=s.significant;bank+=s.body.bank;++k.count;
            }
            check(k.count>8,"too few points off a coast");
            k.depth/=k.count;k.sea/=k.count;bank/=k.count;
            std::cout<<"Off a "<<k.name<<", 20 to 120 m, "<<k.count<<" points: slope "<<bank<<", depth "<<k.depth<<" m, waves "<<k.sea<<" m\n";
            check(bank>k.low && bank<k.high,"slope does not fit the coast");
        }
        check(kinds[0].depth>2.5*kinds[2].depth && kinds[1].depth>1.5*kinds[2].depth && kinds[3].depth<.5*kinds[2].depth,"depths do not follow the coast");
    }

    // Rocks in deep water, too small for the terrain grid: the floor rises to
    // them, and a few cells away the ocean is as deep as before.
    const double foot=land.water(21.7549,120.8213).depth_m,ocean=land.water(21.70,120.75).depth_m;
    std::cout<<"At the rocks off the southern cape "<<foot<<" m, outside "<<ocean<<" m\n";
    check(foot<200. && ocean>3.*foot,"no shoal around small rocks");

    Mission storm;storm.weather=Weather::cyclone;
    const auto began=std::chrono::steady_clock::now();
    const auto& typhoon=sea_waves(storm,land);
    const double field_ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-began).count();
    double highest=0.,sum=0.;
    for(std::size_t k=0;k<typhoon.state.size();k+=4)highest=std::max(highest,double(typhoon.state[k]));
    const auto again=std::chrono::steady_clock::now();
    for(int k=0;k<100000;++k)sum+=water_surface(m,land,{23.6+k*1.e-7,118.9,0.},k*.01).height;
    const double each_us=std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-again).count()/100000.;
    std::cout<<"Cyclone, highest wind sea "<<highest<<" m. Field "<<field_ms<<" ms, one point "<<each_us<<" us ("<<sum<<")\n";
    check(highest>4. && highest<14.,"cyclone sea out of range");
    return 0;
}catch(const std::exception& e){std::cerr<<"Failure: "<<e.what()<<'\n';return 1;}
