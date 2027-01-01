// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/scenery.hpp>
#include <aircombat/housing.hpp>
#include <aircombat/motion.hpp>
#include <aircombat/water.hpp>
#include <json.hpp>
#include "undivided.hpp"
#include <algorithm>
#include <array>
#include <chrono>
#include <filesystem>
#include <iterator>
#include <utility>
#include <vector>
#include <cmath>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <unordered_set>

namespace {
using namespace aircombat;
using Json=nlohmann::json;

void require(bool condition,const std::string& name){
    if(!condition)throw std::runtime_error(name);
}

template<typename T>
T get(std::istream& source){
    T value{};
    if(!source.read(reinterpret_cast<char*>(&value),sizeof(value)))
        throw std::runtime_error("Truncated district");
    return value;
}

unsigned records(std::istream& source,const std::string& tag){
    const auto name=get<std::array<char,4>>(source);
    require(std::string(name.begin(),name.end())==tag,"Unexpected "+tag+" entry");
    return get<std::uint32_t>(source);
}

// Cross the full elevation grid, including the old western edge. Check
// the renderer and the native contact queries against the same lattice.
void extent(const std::string& root){
    Terrain t(root+"/terrain/strait.acd");
    const auto width=t.columns(),height=t.rows();
    const double north=t.south()+height;
    const int east=t.west()+width;
    std::ifstream definition(root+"/strait.json");
    const auto map=Json::parse(definition);
    const auto frame=map.at("bounds_deg"),sheet=map.at("chart_bounds_deg");
    require(t.west()==frame.at("west").get<int>() && east==frame.at("east").get<int>() &&
            t.south()==frame.at("south").get<int>() && north==frame.at("north").get<double>() &&
            t.chart().west==sheet.at("west").get<double>(),"Atlas and map definition");
    require(t.coarse().size()==static_cast<std::size_t>((width*75+1)*(height*75+1)),"Overview dimensions");
    double seam=0.,overview=0.;
    for(int lat=t.south();lat<north;++lat)for(int lon=t.west();lon<east;++lon){
        for(int i=0;i<75;++i){
            const double u=i/75.,h=t.elevation(lat+u,lon+u);
            overview=std::max(overview,std::abs(h-t.overview(lat+u,lon+u)));
            if(lon>t.west())seam=std::max(seam,std::abs(t.elevation(lat+u,lon)-t.elevation(lat+u,lon-1e-10)));
            if(lat>t.south())seam=std::max(seam,std::abs(t.elevation(lat,lon+u)-t.elevation(lat-1e-10,lon+u)));
        }
    }
    require(seam<.001 && overview<.001 && t.resident()==4,"Terrain seams or eviction");
    {
        const auto margin=relative({24.4,t.chart().west,0.},{24.4,114.+14./60.,0.}).horizontal();
        require(margin>30000.,"Heyuan margin");
        if(t.north_limit()>north){
            require(t.coarse(true).size()==static_cast<std::size_t>((width*75+1)*(height*75+39)),"Approach overview height");
            for(int lon=t.west();lon<east;++lon){
                auto chart=t.region(lon,int(north)-1,1,2);
                for(unsigned sample=0;sample<900;sample+=12){
                    const auto x=lon+sample/900.;
                    const auto y=north+(sample%456)/900.;
                    require(std::abs(t.elevation(north,x)-t.elevation(north-1e-10,x))<.001,"North join");
                    require(std::abs(t.overview(y,x)-t.elevation(y,x))<.001,"Approach far terrain");
                    require(std::abs(t.elevation(y,x)-chart[(900+sample%456)*901+sample])<.001,"Near and physical terrain");
                }
            }
            require(t.contains(north+.5,118.) && !t.contains(north+.51,118.),"Approach clipping");
        }
        require(t.surface(23.746777,114.695448)>10. && t.surface(24.376142,114.488513)>50.,
                "Missing elevation in western Guangdong");
        std::cout<<"Western chart margin "<<margin<<" m ";
    }
    std::cout<<width*height<<" pages, seam "<<seam<<" m, overview "<<overview<<" m"<<std::endl;
}

// SG01 is optional for old atlases, mandatory for this packaged region.
// Read each affected page as the renderer does, then check every corrected
// vertex, including the duplicate owner at a page edge and the far atlas.
void shore_grades(const std::string& root){
    std::ifstream file(root+"/city/shore-grades.bin",std::ios::binary);
    require(get<std::array<char,4>>(file)==std::array<char,4>{'S','G','0','1'},"Missing SG01");
    Terrain ground(root+"/terrain/strait.acd");
    const int cols=ground.columns(),rows=ground.rows(),origin=ground.west(),base=ground.south();
    const unsigned stride=unsigned(cols*900+1);
    for(const int v:std::array<int,5>{origin,base,cols,rows,900})
        require(get<unsigned short>(file)==v,"Shore grade dimensions");
    const auto count=get<unsigned>(file);
    require(count>0 && count<=1000000,"Shore grade count");
    const auto distant=ground.coarse();
    struct Probe{unsigned address;float value;};
    std::vector<std::vector<Probe>> pages(cols*rows);
    unsigned previous=0,edges=0,coarse=0;
    for(unsigned i=0;i<count;++i){
        const auto id=get<unsigned>(file);
        const int before=get<std::int8_t>(file),after=get<std::int8_t>(file);
        require(id<stride*unsigned(rows*900+1) && (i==0 || id>previous),"Shore grade index");
        require(before<=0 && before>=-6 && after>=1 && after<=5,"Shore grade range");
        previous=id;
        const int x=int(id%stride),y=int(id/stride);
        for(int ty=std::max(0,(y-1)/900);ty<=std::min(rows-1,y/900);++ty)
            for(int tx=std::max(0,(x-1)/900);tx<=std::min(cols-1,x/900);++tx){
                const auto offset=unsigned((y-ty*900)*901+x-tx*900);
                pages[ty*cols+tx].push_back({offset,float(after)});
                ++edges;
            }
        if(x%12==0 && y%12==0){
            require(distant[(y/12)*(cols*75+1)+x/12]==float(after),"Incorrect far shore elevation");
            ++coarse;
        }
    }
    for(int k=0;k<cols*rows;++k){
        if(pages[k].empty())continue;
        const auto h=ground.region(origin+k%cols,base+k/cols,1,1);
        for(auto probe:pages[k])require(h[probe.address]==probe.value,"Incorrect near shore elevation");
    }
    require(file.peek()==std::char_traits<char>::eof() && coarse,"Missing coarse grades");
    // The road on the seaward side of the stadium should bear on dry
    // fill. The neighbouring retained inlet remains a water contact.
    const Geo causeway{24.561160,118.197355,0.},inlet{24.5633333,118.1955556,0.};
    require(ground.surface(causeway.lat,causeway.lon)>0.3 &&
            !Floor::sample(ground,causeway).water,"Coastal road still submerged");
    require(Floor::sample(ground,inlet).water,"Retained inlet lost");
    std::cout<<"shore grades="<<count<<" shared="<<edges-count<<" overview="<<coarse<<'\n';
}

// The archive may only hold dry whole grades. Read copies of the published
// table with one altered record through the ordinary constructor.
void grade_limits(const std::string& root){
    namespace fs=std::filesystem;
    const auto stamp=std::chrono::steady_clock::now().time_since_epoch().count();
    const auto base=fs::temp_directory_path()/("shore-grades-"+std::to_string(stamp));
    fs::create_directories(base/"terrain");
    fs::create_directories(base/"city");
    struct Cleanup{fs::path path;~Cleanup(){std::error_code e;fs::remove_all(path,e);}} cleanup{base};
    fs::copy_file(root+"/terrain/strait.acd",base/"terrain/strait.acd");
    std::ifstream source(root+"/city/shore-grades.bin",std::ios::binary);
    const std::vector<char> table{std::istreambuf_iterator<char>(source),{}};
    require(table.size()>24,"Missing SG01");
    for(const int height:{0,1,2,5,6}){
        auto edited=table;
        edited[18+5]=char(height);
        std::ofstream(base/"city/shore-grades.bin",std::ios::binary|std::ios::trunc)
            .write(edited.data(),std::streamsize(edited.size()));
        bool accepted=true;
        try{Terrain ground((base/"terrain/strait.acd").string());}
        catch(const std::runtime_error&){accepted=false;}
        require(accepted==(height>=1 && height<=5),"Shore grade limit "+std::to_string(height));
    }
    std::cout<<"shore grade limits 1 to 5 m checked\n";
}

// Reclaimed land raised by only a metre or two must still carry a wheel.
void reclaimed(const std::string& root){
    Terrain ground(root+"/terrain/strait.acd");
    struct Place{const char* name;Geo at;bool water;};
    const Place places[]{
        // Each dry point is a node that buildings or decks hold at 1 or 2 m.
        // The first choices, 22.5244444/113.8955556 in Qianhai and
        // 22.5211111/113.9433333 and 22.5111111/113.9466667 in Houhai, now
        // stand at 3 to 4 m, since every node rises to its own limit.
        // If a later table lifts one of these too, take another low node.
        {"Qianhai",{22.5200000,113.9000000,0.},false},
        {"Houhai west",{22.5244444,113.9322222,0.},false},
        {"Houhai",{22.5122222,113.9466667,0.},false},
        {"West Kowloon",{22.3011111,114.1566667,0.},false},
        {"Kowloon Bay",{22.3222222,114.1944444,0.},false},
        {"Victoria Harbour",{22.2900000,114.1650000,0.},true},
    };
    for(const auto& place:places){
        const auto floor=Floor::sample(ground,place.at);
        require(floor.water==place.water,std::string(place.name)+" has the wrong contact surface");
        if(place.water)continue;
        require(floor.elevation>=.5 && floor.elevation<2.6 && floor.normal.y>.95,
                std::string(place.name)+" is not low dry ground");
        // A tyre footprint pressed two centimetres in while sinking at
        // 1 m/s. Dry ground must stop it in one tick. Water only floats
        // the immersed volume, far too little for this load.
        const auto press=[&](const Floor& surface){
            Motion body{{place.at.lat,place.at.lon,surface.elevation-.02},Frame(0,0,0),
                        surface.normal*-1.,{},{400.,500.,450.},1000.};
            const auto patch=strike_floor(body,surface,{},.08,.3,1./120.);
            return std::pair{patch,body.velocity.dot(surface.normal)};
        };
        auto sea=floor;
        sea.water=true;
        const auto [solid,rebound]=press(floor);
        const auto [wet,sink]=press(sea);
        require(!solid.wet && rebound>=-1.e-9,std::string(place.name)+" does not carry a wheel");
        require(wet.wet && sink<-.5,"Water contact sample no longer sinks");
    }
    std::cout<<"reclaimed ground and wheel samples checked\n";
}

// Land newer than the land cover, listed by tools/reclaimed.py. The ground
// contact, the water surface and the depth beside it must all follow the one
// list. A node raised for a road may still lie in a pond, above the sea.
void new_shore(const std::string& root){
    Terrain ground(root+"/terrain/strait.acd");
    std::ifstream file(root+"/terrain/reclaimed.json"),extent(root+"/strait.json");
    const auto record=Json::parse(file);
    const auto bounds=Json::parse(extent).at("bounds_deg");
    const double step=record.at("step"),west=record.at("west"),south=record.at("south");
    const auto columns=std::int64_t((bounds.at("east").get<double>()-west)*step)+1;
    const Mission mission{};
    unsigned land=0,ditches=0,banks=0,ponds=0,shores=0;
    double deepest=0.;
    for(const auto* name:{"filled","roads","ponds"}){
        const bool filled=std::string(name)=="filled";
        const auto& ids=record.at(name).at(0);
        const auto& heights=record.at(name).at(1);
        require(ids.size()==heights.size() && !ids.empty(),"Reclaimed land without heights");
        for(const auto& id:ids){
            const auto n=id.get<std::int64_t>();
            const double x=double(n%columns),y=double(n/columns);
            const auto at=[&](double dx,double dy){return Geo{south+(y+dy)/step,west+(x+dx)/step,0.};};
            const Geo place=at(0.,0.);
            const auto floor=Floor::sample(ground,place);
            const auto water=water_surface(mission,ground,place,0.);
            require(ground.surface(place.lat,place.lon)>=.5,"Reclaimed land below the sea");
            require(floor.water==water.water,"Contact and water surface disagree on reclaimed land");
            // A mapped ditch or pond is the only water left, and it lies above the sea.
            require(!water.water || (ground.river(place.lat,place.lon) && water.level>=.5),"Reclaimed land still answers as sea");
            ++(filled?land:std::string(name)=="roads"?banks:ponds);
            ditches+=filled && water.water;
            // One node further out the sea goes on, and its floor rises to the new shore.
            for(const auto& [dx,dy]:{std::pair{1.,0.},{-1.,0.},{0.,1.},{0.,-1.}}){
                const Geo off=at(dx,dy);
                if(ground.surface(off.lat,off.lon)>0.)continue;
                const auto sea=water_surface(mission,ground,off,0.);
                require(sea.water && sea.level<=0. && sea.body.depth_m>0.,"The sea beside reclaimed land is gone");
                require(sea.body.depth_m<=beach_depth(125.,sea.body.bank)+1.e-6,"Deep water at the foot of reclaimed land");
                deepest=std::max(deepest,sea.body.depth_m);
                ++shores;
            }
        }
    }
    require(land>100 && 20*ditches<land && shores>100,"Reclaimed land is mostly water");
    std::cout<<"reclaimed nodes="<<land<<" in ditches="<<ditches<<" road banks="<<banks<<" ponds="<<ponds<<" shore nodes="<<shores<<" deepest="<<deepest<<'\n';
}
void water(const std::string& root){
    Terrain ground(root+"/terrain/strait.acd");
    // Two adjoining open-river edges between the Ruyi and South Gate
    // bridges. Check both banks in the same callbacks as the flight.
    constexpr std::array<Geo,3> axis{{
        {25.8681322,118.9267414,0.}, {25.8666901,118.9283326,0.},
        {25.8654877,118.9295159,0.}
    }};
    for(size_t k=1;k<axis.size();++k){
        const auto a=axis[k-1],b=axis[k];
        const double dx=(b.lon-a.lon)*100120.,dy=(b.lat-a.lat)*110790.;
        const double scale=42./std::hypot(dx,dy);
        for(int j=0;j<=200;++j){
            const double lat=std::lerp(a.lat,b.lat,j*.005);
            const double lon=std::lerp(a.lon,b.lon,j*.005);
            require(ground.river(lat,lon),"Dry step in Qingliang Creek");
            for(int side:{-1,1}){
                const double north=side*dx*scale,east=-side*dy*scale;
                require(!ground.river(lat+north/110790.,lon+east/100120.),
                        "Qingliang channel flooded the dry bank");
            }
        }
    }
    // Wet sample and dry cell immediately west of the same mapped run.
    struct Sample {double latitude,water,bank;};
    for(const Sample q: std::array<Sample,5>{{
        {25.06,121.5058594,121.5034993}, {22.60,120.2966309,120.2948405},
        {25.946,119.2378743,119.2354329}, {26.26,117.6268717,117.6257324},
        {24.14,120.6201172,120.6195475}}}){
        require(ground.river(q.latitude,q.water),"River absent");
        require(!ground.river(q.latitude,q.bank),"River extends onto bank");
    }
    require(!ground.river(ground.south()-.1,119.31) && !ground.river(25.,125.),"River beyond map");
    // Six former positive DEM samples on open water. Exercise the actual
    // physics floor and the raw page supplied to the renderer separately.
    struct Channel {int lon,lat,x,y;};
    for(const auto q:std::array<Channel,6>{{
            {119,23,513,503}, {119,23,507,469}, {119,25,615,818},
            {121,22,434,571}, {121,22,501,12}, {116,23,638,295}}}){
        const Geo site{q.lat+q.y/900.,q.lon+q.x/900.,0.};
        const auto grid=ground.region(q.lon,q.lat,1,1);
        const auto floor=Floor::sample(ground,site);
        require(grid[901*q.y+q.x]<0.f && ground.elevation(site.lat,site.lon)<0. &&
                floor.water && floor.elevation==0.,"Coastal water became dry at "+std::to_string(site.lat));
    }
    const Geo inlet{23.559029,119.569938,0.};
    const Geo bank{23.573830,119.570304,0.};
    require(Floor::sample(ground,inlet).water && !Floor::sample(ground,bank).water &&
            ground.surface(bank.lat,bank.lon)>1.,"Penghu harbour and dry bank merged");
}

void islands(const std::string& root){
    Terrain terrain(root+"/terrain/strait.acd");
    std::ifstream source(root+"/city/islets.shore",std::ios::binary);
    const auto groups=records(source,"SI01");
    const auto step=get<std::uint32_t>(source);
    const auto origin=get<std::array<double,4>>(source);
    unsigned triangles=0;
    for(unsigned i=0;i<groups;++i){
        const auto x=get<std::int32_t>(source),z=get<std::int32_t>(source);
        const auto count=get<std::uint32_t>(source);
        for(unsigned j=0;j<count;++j){
            const auto v=get<std::array<float,9>>(source);
            const double dx=(x+.5)*step+(double(v[0])+v[3]+v[6])/3.;
            const double dz=(z+.5)*step+(double(v[2])+v[5]+v[8])/3.;
            const double y=(double(v[1])+v[4]+v[7])/3.;
            const double lat=origin[1]-dz/origin[3],lon=origin[0]+dx/origin[2];
            const auto height=terrain.elevation(lat,lon);
            require(height+.0001>=y,"Terrain below the visible island surface");
            if(y>.001)require(!terrain.river(lat,lon),"Dry islet still marked as river");
            ++triangles;
        }
    }
    require(triangles>100000,"Missing island faces");
    const Geo rock{21.75849331,120.82506384,0.};
    const auto land=Floor::sample(terrain,rock);
    const auto sea=Floor::sample(terrain,{rock.lat,rock.lon+.003,0.});
    require(!land.water && sea.water && terrain.surface(rock.lat,rock.lon)>3.,
            "Small offshore rock and adjacent water have identical contacts");
    std::cout<<"island pages="<<groups<<" triangles="<<triangles<<'\n';
}

// Sweep through the game geometry, including the former ghost track
// height, rather than querying the RR02 records directly a second time.
void shoreline_tracks(Scenery& scene,Terrain& terrain){
    const auto crossing=[&](Geo p,SolidKind kind,Vec a,Vec b){
        std::vector<SkinCell> cells;
        scene.nearby(p,42.,cells);
        std::erase_if(cells,[&](const auto& c){return c.bounds.part!=int(kind);});
        const auto hit=sweep_skin(cells,a,b);
        require(hit.part==int(kind),"Missing coastal railway contact");
        return hit.surface.y+p.alt;
    };
    const auto down=[&](Geo p,SolidKind kind){
        return crossing(p,kind,{0.,15.,0.},{0.,-1.,0.});
    };
    // The ground bed moved down ~11 m. The platform and a low bridge
    // approach also follow the corrected coastline.
    const Geo flat{24.6084592,120.766374175,9.28};
    require(std::abs(down(flat,SolidKind::track)-terrain.surface(flat.lat,flat.lon)-.22)<.01,
            "Ground track still suspended above the shore");
    require(std::abs(down({26.345172775,119.6962062,2.77},SolidKind::track)-2.765)<.02,
            "Bridge ramp detached from the shoreline");
    require(std::abs(down({24.978584528,121.946026682,19.45},SolidKind::platform)-19.453)<.02,
            "Coastal platform has a stale elevation");
    // The fitted truss now follows one grade across the island and
    // the old offshore point. Keep the corrected pier footing in the
    // water and check that the seat still meets the raised rail deck.
    const Geo pier{25.667559326,119.643705939,2.};
    require(std::abs(down({25.667406763,119.64377352,70.809},SolidKind::track)-70.809)<.02,
            "Wrong Pingtan deck grade over the strait");
    require(std::abs(down({pier.lat,pier.lon,69.314},SolidKind::rail_pier)-69.314)<.02,
            "Pier no longer meets bridge soffit");
    std::vector<SkinCell> old;
    scene.nearby({25.667406763,119.64377352,36.62},.09,old);
    require(std::none_of(old.begin(),old.end(),[](const auto& c){
        return c.bounds.part==int(SolidKind::track);
    }),"Residual rail at pre-fit elevation");
    crossing(pier,SolidKind::rail_pier,{-3.,0.,0.},{3.,0.,0.});
}

// A new runway grade once left 730 houses floating or buried by up to two
// metres. tools/city_regrade.py moves what stands on changed ground.
void houses(const std::string& root){
    Terrain terrain(root+"/terrain/strait.acd");
    const auto index=Json::parse(std::ifstream(root+"/city/districts.json"));
    unsigned total=0,above=0,below=0;
    double highest=0.,lowest=0.;
    for(const auto& district:index){
        std::ifstream file(root+"/city/"+district.at("key").get<std::string>()+".blocks",std::ios::binary);
        require(get<std::array<char,4>>(file)==std::array{'B','L','0','1'},"Invalid district blocks");
        const auto n=get<unsigned>(file);
        const auto [lon,lat,east,north]=get<std::array<double,4>>(file);
        std::vector<std::array<float,10>> rows(n);
        file.read(reinterpret_cast<char*>(rows.data()),std::streamsize(n*sizeof(rows[0])));
        require(bool(file),"Truncated district blocks");
        for(const auto& row:rows){
            if(row[9]>=2.f)continue; // Road decks and piers.
            const double gap=row[2]-terrain.surface(lat-row[1]/north,lon+row[0]/east);
            ++total;
            above+=gap>.11;
            below+=gap< -.11;
            highest=std::max(highest,gap);
            lowest=std::min(lowest,gap);
        }
    }
    std::cout<<"houses="<<total<<" above ground="<<above<<" up to "<<highest
             <<" m, below="<<below<<" down to "<<lowest<<" m\n";
    // Along the coast the sea mask and the shore grades were revised after the
    // houses had been fitted: 3,969 stand too high and 24,039 too low. Both
    // numbers may only fall. A forgotten runway grade adds several hundred.
    require(total>6000000 && above<=4000 && highest<3.7,"Houses float above the ground");
    require(below<=24100 && lowest> -3.6,"Houses are buried");
}

void railways(const std::string& root){
    auto file=undivided_rails(root+"/city/");
    const auto pages=records(file,"RR02");
    std::unordered_set<unsigned> tested;
    Scenery scene(root+"/fdm",0);
    Terrain terrain(root+"/terrain/strait.acd");
    std::vector<SkinCell> hits;
    double max_error=0.;
    Geo worst;
    unsigned endpoints=0,footings=0;
    for(unsigned i=0;i<pages;++i){
        const double cx=(get<std::int32_t>(file)+.5)*4000.;
        const double cz=(get<std::int32_t>(file)+.5)*4000.;
        const auto code=get<unsigned>(file),n=get<unsigned>(file);
        const auto kind=code&7U;
        require(n && n<=250000,"Invalid railway batch length");
        std::array<float,16> first{};
        for(unsigned j=0;j<n;++j){
            const auto r=get<std::array<float,16>>(file);
            if(j==0)first=r;
            // Piers use a 1.87 m lateral scale. The same batch also
            // contains narrower station roof columns based on platforms.
            const bool pier=kind==2 && std::hypot(r[0],r[8])>1.;
            if(!pier && kind!=0 && kind!=1 && kind!=4)continue;
            for(int k=0;k<(pier?1:2);++k){
                const double lon=119.+(cx+r[3]+k*r[2])/100120.;
                const double lat=26.-(cz+r[11]+k*r[10])/110790.;
                const double height=double(r[7])+k*r[6];
                const double rise=pier?-.48:std::abs(r[12+k]);
                const double floor=terrain.surface(lat,lon);
                require(std::isfinite(height) && std::isfinite(rise),"Non-finite railway elevation");
                const double error=std::abs(height-floor-rise);
                if(error>max_error){max_error=error;worst={lat,lon,height};}
                if(pier)++footings;else ++endpoints;
            }
        }
        if(kind>1 || !tested.insert(code).second)continue;
        const auto& r=first;
        const double half=((code>>8)&4095U)*.0005,inner=(code>>20)*.001;
        std::vector<double> offsets{-half,half};
        if(inner>0.)offsets.push_back(inner-half);
        for(double offset:offsets){
            const double x=cx+r[3]+.5*r[2]+offset*(r[0]+.5*r[14]);
            const double z=cz+r[11]+.5*r[10]+offset*(r[8]+.5*r[15]);
            const Geo p{26.-z/110790.,119.+x/100120.,double(r[7])+.5*r[6]+.096};
            scene.nearby(p,.025,hits);
            require(std::any_of(hits.begin(),hits.end(),[](const SkinCell& cell){
                if(cell.bounds.part!=int(SolidKind::track))return false;
                Vec centre{};
                for(const auto& point:cell.point)centre+=point*.125;
                return centre.length()<.01;
            }),"Track centre not at its declared gauge");
        }
    }
    require(endpoints>550000 && footings>70000,"Incomplete rail bed or pier coverage");
    require(max_error<.01,"Rail atlas and terrain disagree by "+std::to_string(max_error)+" m at "+
            std::to_string(worst.lat)+", "+std::to_string(worst.lon)+", height "+std::to_string(worst.alt));
    shoreline_tracks(scene,terrain);
    require(tested.size()>8,"Missing mixed railway geometry");
    std::cout<<"track profiles="<<tested.size()<<" endpoints="<<endpoints
             <<" pier bases="<<footings<<" maximum grade error m="<<max_error<<"\n";
}

void road_fittings(const std::string& root){
    Scenery scene(root+"/fdm",0);
    std::vector<SkinCell> cells;
    auto occupied=[&](Geo point){
        scene.nearby(point,.06,cells);
        return std::any_of(cells.begin(),cells.end(),[](const auto& cell){
            return cell.bounds.part==int(SolidKind::footprint);
        });
    };
    // A branch joining another underground way is not a street opening.
    // Verify each formerly exported jamb, wing and lintel against the
    // live scene, retaining any nearby but distinct obstacle.
    const auto cuts=Json::parse(std::ifstream(root+"/city/tunnel-junctions.json"));
    std::size_t removed=0;
    for(const auto& [name,group]:cuts.at("zones").items()){
        std::ifstream archive(root+"/city/"+name+".blocks",std::ios::binary);
        const auto n=records(archive,"BL01");
        const auto origin=get<std::array<double,4>>(archive);
        require(n==group.at("count"),"Stale tunnel verification table");
        for(unsigned index:group.at("skip")){
            require(index<n,"Invalid fixture index");
            archive.seekg(40+std::streamoff(index)*40);
            const auto v=get<std::array<float,10>>(archive);
            require(v[9]==3. && v[7]==6.,"Tunnel removal selected a building");
            const Geo point{origin[1]-v[1]/origin[3],origin[0]+v[0]/origin[2],v[2]+.5*v[4]};
            scene.nearby(point,.02,cells);
            require(std::none_of(cells.begin(),cells.end(),[](const auto& cell){
                const auto& box=cell.bounds;
                return box.part==int(SolidKind::footprint) && box.center.length()<.003;
            }),"Phantom solid at a buried road junction");
            ++removed;
        }
    }
    require(removed==7*cuts.at("nodes").size() && removed>0,"Missing tunnel junction masks");
    std::cout<<"underground ties="<<removed/7<<" suppressed fixtures="<<removed<<'\n';
    // The same vertical probe should encounter the bus platform and its
    // canopy, with a usable gap between them. Portal lintels also leave
    // the centre of the entry open.
    Geo station{24.4646097,118.0671119,13.19};
    require(occupied(station),"Bus station slab absent");
    station.alt+=2.;
    require(!occupied(station),"Bus platform lacks headroom");
    station.alt+=1.775;
    require(occupied(station),"Bus shelter roof absent");
    for(Geo entry:std::array<Geo,2>{{{26.1517874,119.1519817,21.58},{25.0052655,121.4472664,17.98}}}){
        require(occupied(entry),"Tunnel portal header absent");
        entry.alt-=2.;
        require(!occupied(entry),"Tunnel entrance obstructed");
    }
}

// Rigid deck/soffit and an unobstructed crossing must agree with the
// geometry used by the near and distant views. Values are checkpoints
// on the fitted simulation surface, not navigation chart measurements.
void bridge_profiles(const std::string& root){
    struct Crossing {const char* name; Geo top; double soffit;};
    constexpr Crossing sections[]={
        {"pingtan",{25.667364645,119.643772945,84.420},83.483},
        {"daoqingzhou",{25.970244738,119.430021695,35.899},34.962},
        {"sanxianzhou",{26.048440083,119.298190186,16.030},14.318},
        {"gushan",{26.044009555,119.352806159,30.650},28.000},
        {"haicang",{24.497007573,118.068570837,58.000},55.000},
        {"langqi",{26.099008963,119.536605981,58.200},55.100},
        {"guandu",{25.125548800,121.457239753,16.444},15.365},
        {"xinbei",{25.046962543,121.484939885,21.243},20.306},
        // In the taper the adjacent lane overlaps the approach. Its top
        // is 0.109 m higher. The lower girder remains the first hit below.
        {"xinbei-ramp",{25.046930114,121.485289334,20.796},19.703},
        {"danjiang",{25.173551273,121.417222772,22.800},20.000},
        {"wuyuan",{24.541485138,118.172673688,14.500},12.700},
        {"kinmen",{24.450065076,118.286097327,47.000},43.000},
        {"changmen",{26.133686406,119.592627896,63.440},60.040},
        {"qingzhou",{25.988421571,119.470556596,48.700},46.000},
        {"nanmen",{25.866426481,118.929652210,45.500},44.563},
        {"kuipu",{26.026923351,119.373894078,31.620},29.100},
        {"sanjiang",{26.000159189,119.429801813,40.650},36.930},
        {"youxizhou",{26.052713359,119.282872206,16.710},14.320},
        {"fuzhou_jiefang",{26.052665749,119.307071014,12.168},11.211},
        {"minjiang",{26.053797794,119.316118047,13.411},12.394},
        {"jinshan",{26.061182536,119.266935008,15.950},14.351},
        {"xiazhang_north",{24.427036769,117.955573413,64.203},60.893},
        {"xiazhang_south",{24.402176358,117.968098607,46.620},43.820},
        {"xinglin",{24.560081107,118.083813009,16.200},14.776},
        {"jimei",{24.572652547,118.125750694,23.170},20.670},
        {"xiamen",{24.559314812,118.097708063,12.720},11.115},
        {"xiangan",{24.563244688,118.174803492,42.300},38.800},
        {"xiangan_west",{24.557750161,118.168178556,30.300},26.800},
        {"xiangan_east",{24.569014990,118.183781602,24.800},21.300},
    };
    Scenery scene(root+"/fdm",0);
    std::vector<SkinCell> cells;
    for(const auto& section:sections){
        // Native contact includes the same 66 mm wearing surface on
        // both faces of SP01. Test the finished wearing level.
        auto p=section.top;
        p.alt+=.066;
        const double underside=section.soffit+.066;
        scene.nearby(p,12.,cells);
        std::erase_if(cells,[](const auto& c){return c.bounds.part!=int(SolidKind::deck);});
        const auto down=sweep_skin(cells,{0.,1.,0.},{0.,-1.,0.});
        auto lower_point=p;
        lower_point.alt=underside-.01;
        scene.nearby(lower_point,.11,cells);
        std::erase_if(cells,[](const auto& c){return c.bounds.part!=int(SolidKind::deck);});
        const auto up=sweep_skin(cells,{0.,-.056,0.},{0.,.1,0.});
        require(down.part==int(SolidKind::deck) && std::abs(down.surface.y)<.02,
                std::string(section.name)+" raised road is not on the contact deck");
        require(up.part==int(SolidKind::deck) && std::abs(up.surface.y+lower_point.alt-underside)<.02,
                std::string(section.name)+" has the wrong underside");
        if(section.soffit<24.)continue;
        const Geo lower{p.lat,p.lon,9.};
        scene.nearby(lower,12.,cells);
        std::erase_if(cells,[](const auto& c){return c.bounds.part!=int(SolidKind::deck) &&
                c.bounds.part!=int(SolidKind::pier);});
        const auto below=sweep_skin(cells,{0.,-6.,0.},{0.,7.,0.},.61);
        require(below.part<0,std::string(section.name)+" retained its former span or centre pier");
    }
    // The one-way road under the east end of Nanmen must not intersect
    // a sloping gallery base. Check both lanes and both shoulders along
    // the public centreline, including the retaining walls on either side.
    const Geo underpass{25.866393494,118.929694589,42.35};
    scene.nearby(underpass,28.,cells);
    for(double x:{-2.7,0.,2.7}){
        const Vec centre{x*.6526,0.,-x*.7577};
        const Vec path{.7577,0.,.6526};
        for(double y:{-1.79,0.,1.79}){
            const Vec mid=centre+Vec{0.,y,0.};
            const auto hit=sweep_skin(cells,mid-path*18.,mid+path*18.,.13);
            require(hit.part<0,"Nanmen covered road obstructed by a walkway or approach");
        }
    }
    std::cout<<"road profiles="<<std::size(sections)<<" overdeck + underdeck checked\n";
}

// Visit the actual SP01/RR02 intervals that changed. A flat abutment
// may merge into a cross-slope at the shoulder. The centre must stay
// at or above the loaded terrain throughout the chord.
void bridge_ground(const std::string& root){
    const auto city=root+"/city/";
    const auto profile=Json::parse(std::ifstream(city+"bridge-profiles.json"));
    const auto windows=profile.at("contact_checks");
    const auto registry=Json::parse(std::ifstream(city+"districts.json"));
    Terrain terrain(root+"/terrain/strait.acd");
    Scenery world(root+"/fdm",0);
    unsigned shafts=0,road_samples=0,rail_samples=0,bank_edges=0;
    double worst=0.;
    const auto bank=[&](double centre,double side,double blend){
        require(centre>=-.002,"Centre line inside the terrain");
        if(side>=-.002)return;
        // Only the landing portion of a surface receives the local DEM
        // correction. A suspended deck cannot use it to hide a collision.
        require(centre<=blend,"Raised shoulder intersects the hill");
        ++bank_edges;
    };
    for(const auto& region:registry){
        const std::string key=region.at("key");
        std::ifstream blocks(city+key+".blocks",std::ios::binary);
        const auto count=records(blocks,"BL01");
        const auto info=get<std::array<double,4>>(blocks);
        const auto ground=[&](double x,double z){
            return terrain.surface(info[1]-z/info[3],info[0]+x/info[2]);
        };
        for(unsigned i=0;i<count;++i){
            const auto q=get<std::array<float,10>>(blocks);
            if(q[9]!=3.f || q[7]!=5.f || std::abs(q[8]-.57f)>.001f)continue;
            worst=std::max(worst,q[2]-ground(q[0],q[1]));
            require(q[4]>0.f,"Non-positive road pier");
            ++shafts;
        }
        if(!windows.at("roads").contains(key))continue;
        std::ifstream spans(city+key+".spans",std::ios::binary);
        const auto n=records(spans,"SP01");
        for(const auto& interval:windows.at("roads").at(key)){
            const unsigned start=interval.at(0),length=interval.at(1);
            require(length>0 && start<n && length<=n-start,"Invalid fitted road range");
            spans.seekg(8+std::streamoff(start)*100);
            for(unsigned i=0;i<length;++i){
                const auto q=get<std::array<float,25>>(spans);
                for(double t:{0.,.25,.5,.75,1.}){
                    const auto test=[&](double side){
                        const auto value=[&](int axis){
                            return (1.-t)*((1.-side)*q[axis]+side*q[axis+3])+
                                 t*((1.-side)*q[axis+12]+side*q[axis+15]);
                        };
                        return value(1)-ground(value(0),value(2));
                    };
                    const auto centre=test(.5);
                    bank(centre,test(.05),.94);
                    bank(centre,test(.95),.94);
                    ++road_samples;
                }
            }
        }
    }
    require(shafts==profile.at("footings").at("inspected") && shafts>160000,
            "Road pier inventory does not match the contact table");
    require(worst<.002,"Road pier foot suspended above surface");
    auto tracks=undivided_rails(city);
    const auto pages=records(tracks,"RR02");
    for(unsigned page=0;page<pages;++page){
        const double cx=(get<std::int32_t>(tracks)+.5)*4000.;
        const double cz=(get<std::int32_t>(tracks)+.5)*4000.;
        const auto code=get<unsigned>(tracks),n=get<unsigned>(tracks);
        const auto key=std::to_string(page);
        const auto pos=tracks.tellg();
        if(windows.at("rails").contains(key)){
            require((code&7)==1,"Unexpected asset in fitted railway range");
            for(const auto& interval:windows.at("rails").at(key)){
                const unsigned start=interval.at(0),length=interval.at(1);
                require(start<n && length>0 && length<=n-start,"Invalid fitted track range");
                tracks.seekg(pos+std::streamoff(start)*64);
                for(unsigned i=0;i<length;++i){
                    const auto r=get<std::array<float,16>>(tracks);
                    for(int step=0;step<=8;++step){
                        const double t=step*.125;
                        const auto test=[&](double f){
                            const double x=cx+r[3]+t*r[2]+f*(r[0]+t*r[14]);
                            const double z=cz+r[11]+t*r[10]+f*(r[8]+t*r[15]);
                            return r[7]+t*r[6]-terrain.surface(26.-z/110790.,119.+x/100120.);
                        };
                        const auto centre=test(0.);
                        bank(centre,test(-2.),.8);
                        bank(centre,test(2.),.8);
                        ++rail_samples;
                    }
                }
            }
        }
        tracks.seekg(pos+std::streamoff(n)*64);
    }
    require(road_samples>33000 && rail_samples>10500,"Incomplete double-deck coverage");
    // This support formerly ended 26 m above the water.
    const Geo sea{25.667434402,119.643900998,2.};
    std::vector<SkinCell> pieces;
    world.nearby(sea,6.,pieces);
    std::erase_if(pieces,[](const auto& s){return s.bounds.part!=int(SolidKind::pier);});
    const auto contact=sweep_skin(pieces,{-3.,0.,0.},{3.,0.,0.});
    require(contact.part==int(SolidKind::pier),"Former floating road pier still ends above water");
    std::cout<<"road shafts="<<shafts<<" worst air gap="<<worst<<" road samples="<<road_samples
             <<" rail samples="<<rail_samples<<" shoulders merging into banks="<<bank_edges<<'\n';
}

void objects(const std::string& root){
    Scenery world(root+"/fdm",0);
    const auto city=root+"/city/";
    const Json registry=Json::parse(std::ifstream(city+"districts.json"));
    const Json cleared=Json::parse(std::ifstream(city+"rail-clearance.json"));
    std::vector<SkinCell> hits;
    std::array<unsigned,4> tested{};
    unsigned decks=0,island=0,houses=0,resized=0,overlays=0,grouped=0;
    const Json landmarks=Json::parse(std::ifstream(city+"landmarks.json")).at("zones");
    housing::Index archive;
    archive.open(city+"housing.bin");
    for(const auto& district:registry){
        const std::string key=district.at("key");
        if(key.starts_with("tw"))++island;
        std::ifstream blocks(city+key+".blocks",std::ios::binary);
        const auto count=records(blocks,"BL01");
        const auto info=get<std::array<double,4>>(blocks);
        require(count==district.at("boxes") && info[0]==district.at("lon") &&
                info[1]==district.at("lat"),"District datum "+key);
        const auto point=[&](double x,double y,double z){
            return Geo{info[1]-z/info[3],info[0]+x/info[2],y};
        };
        std::unordered_set<unsigned> omit;
        if(cleared.contains(key)){
            const auto& record=cleared.at(key);
            for(unsigned k:record.at("skip"))omit.insert(k);
            if(record.contains("covers"))
                for(const auto& roof:record.at("covers"))omit.insert(roof.at(0).get<unsigned>());
        }
        if(landmarks.contains(key))
            for(unsigned k:landmarks.at(key).at("skip"))omit.insert(k);
        const auto* lots=archive.find(key,count);
        bool checked_addition=false,checked_height=false;
        std::array<bool,4> sampled{};
        for(unsigned index=0;index<count;++index){
            const auto q=get<std::array<float,10>>(blocks);
            const int type=int(q[9]);
            require(type>=0 && type<=3,"District material "+key);
            const uint8_t code=lots?(*lots)[index]:0;
            if(code)require(type==1 && q[7]<1.5,"Housing code applied to non-residential block");
            if(lots && lots->plan(index,q)){
                require(type==1 && q[7]<1.5f && code!=255 && !omit.contains(index),
                        "Parcel overlay displaces a reserved or measured object");
                housing::emit_at(q,lots,index,[&](const auto& row){
                    require(row[9]==1.f && row[7]==-1.f && row[4]>=3.f,"Invalid residential plan");
                    const auto roof=point(row[0],row[2]+row[4]-.02,row[1]);
                    world.nearby(roof,.06,hits);
                    require(std::any_of(hits.begin(),hits.end(),[](const auto& cell){
                        const auto& b=cell.bounds;
                        return b.part==int(SolidKind::infill) && std::hypot(b.center.x,b.center.z)<.02 &&
                            std::abs(b.center.y+b.half.y-.02)<.015;
                    }),"Grouped roof mismatch "+key+" record "+std::to_string(index));
                    ++grouped;
                });
                ++overlays;
                continue;
            }
            if(code==255 || type==2 || (type==3 && q[7]>5.5f) || omit.contains(index))continue;
            if(code && ((!checked_addition && code>=16) || (!checked_height && (code&15)))){
                unsigned j=0;
                housing::emit(q,code,[&](const auto& row){
                    require(row[4]<=q[4] && row[4]>=3.,"Roof beyond original approach limit");
                    if(j++==0 && !(code&15))return;
                    const auto roof=point(row[0],row[2]+row[4]-.02,row[1]);
                    world.nearby(roof,.06,hits);
                    require(std::any_of(hits.begin(),hits.end(),[](const auto& cell){
                        const auto& b=cell.bounds;
                        return b.part==int(SolidKind::infill) && std::hypot(b.center.x,b.center.z)<.02 &&
                            std::abs(b.center.y+b.half.y-.02)<.015;
                    }),"Roof contact mismatch "+key+" record "+std::to_string(index));
                    if(j>1){++houses;checked_addition=true;}
                    else {++resized;checked_height=true;}
                });
            }
            if(sampled[type])continue;
            const auto height=(code&15)?std::min(q[4],.9f+3.16f*(code&15)):q[4];
            const auto position=point(q[0],q[2]+height*.5,q[1]);
            world.nearby(position,.10,hits);
            const auto kind=type==0?SolidKind::footprint:type==1?SolidKind::infill:SolidKind::pier;
            require(std::any_of(hits.begin(),hits.end(),[&](const auto& cell){
                const auto& b=cell.bounds;
                return b.part==int(kind) && std::hypot(b.center.x,b.center.z)<.02;
            }),"Collision missing at "+key+" record "+std::to_string(index));
            sampled[type]=true;
            ++tested[type];

        }
        std::ifstream spans(city+key+".spans",std::ios::binary);
        const auto n=records(spans,"SP01");
        require(n==district.at("spans"),"Deck count "+key);
        if(n){
            const auto d=get<std::array<float,25>>(spans);
            Vec p{};
            for(int i=0;i<8;++i)p+=Vec{d[i*3],d[i*3+1],d[i*3+2]}*.125;
            world.nearby(point(p.x,p.y+.066,p.z),.1,hits);
            require(std::any_of(hits.begin(),hits.end(),[](const auto& cell){
                return cell.bounds.part==int(SolidKind::deck);
            }),"Deck collision missing "+key);
            ++decks;
        }
    }
    std::cout<<"districts="<<registry.size()<<" Taiwan="<<island<<" footprints="<<tested[0]
             <<" infill="<<tested[1]<<" pier="<<tested[3]<<" deck="<<decks<<'\n';
    std::cout<<"new homes="<<houses<<" adjusted roofs="<<resized<<'\n';
    if(std::ifstream plan(city+"neighbourhoods.json");plan){
        const auto report=Json::parse(plan);
        require(overlays==report.at("original") && grouped==report.at("fitted"),"Stale parcel register");
        std::cout<<"replaced estimates="<<overlays<<" grouped residential roofs="<<grouped<<'\n';
    }
    require(houses>500 && resized>200,"Missing residential contact data");
    require(island==233 && decks>200 && tested[0]>200 && tested[1]>200,"Incomplete strait coverage");
}
}

int main(int argc,char** argv){
    if(argc!=2 && !(argc==3 && std::string(argv[2])=="--extent"))return 2;
    try {
        extent(argv[1]);
        if(argc==3)return 0;
        shore_grades(argv[1]);
        grade_limits(argv[1]);
        reclaimed(argv[1]);
        new_shore(argv[1]);
        water(argv[1]);
        islands(argv[1]);
        houses(argv[1]);
        railways(argv[1]);
        road_fittings(argv[1]);
        bridge_profiles(argv[1]);
        bridge_ground(argv[1]);
        objects(argv[1]);
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
