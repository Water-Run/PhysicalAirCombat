// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/scenery.hpp>
#include <aircombat/housing.hpp>
#include <json.hpp>
#include <algorithm>
#include <array>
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

void water(const std::string& root){
    Terrain ground(root+"/terrain/strait.acd");
    // Wet sample and dry cell immediately west of the same mapped run.
    struct Sample {double latitude,water,bank;};
    for(const Sample q: std::array<Sample,5>{{
        {25.06,121.5058594,121.5034993}, {22.60,120.2966309,120.2948405},
        {25.946,119.2378743,119.2354329}, {26.26,117.6268717,117.6257324},
        {24.14,120.6201172,120.6195475}}}){
        require(ground.river(q.latitude,q.water),"River absent");
        require(!ground.river(q.latitude,q.bank),"River extends onto bank");
    }
    require(!ground.river(20.9,119.31) && !ground.river(25.,125.),"River beyond map");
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
    // Over the strait the deck must retain its height. Extend only the
    // bottom of the pier to the water. Test both its head and its shaft.
    const Geo pier{25.667559326,119.643705939,2.};
    require(std::abs(down({25.667406763,119.64377352,36.62},SolidKind::track)-36.62)<.02,
            "Sea correction lowered a high bridge deck");
    require(std::abs(down({pier.lat,pier.lon,35.53},SolidKind::rail_pier)-35.53)<.02,
            "Pier no longer meets bridge soffit");
    crossing(pier,SolidKind::rail_pier,{-3.,0.,0.},{3.,0.,0.});
}

void railways(const std::string& root){
    std::ifstream file(root+"/city/railways.rls",std::ios::binary);
    const auto pages=records(file,"RR02");
    std::unordered_set<unsigned> tested;
    Scenery scene(root+"/fdm",0);
    Terrain terrain(root+"/terrain/strait.acd");
    std::vector<SkinCell> hits;
    double max_error=0.;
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
                max_error=std::max(max_error,std::abs(height-floor-rise));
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
    require(max_error<.01,"Rail atlas and terrain disagree by "+std::to_string(max_error)+" m");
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

void objects(const std::string& root){
    Scenery world(root+"/fdm",0);
    const auto city=root+"/city/";
    const Json registry=Json::parse(std::ifstream(city+"districts.json"));
    const Json cleared=Json::parse(std::ifstream(city+"rail-clearance.json"));
    std::vector<SkinCell> hits;
    std::array<unsigned,4> tested{};
    unsigned decks=0,island=0,houses=0,resized=0;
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
            if(type==2 || (type==3 && q[7]>5.5f) || omit.contains(index))continue;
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
    require(houses>500 && resized>200,"Missing residential contact data");
    require(island==233 && decks>200 && tested[0]>200 && tested[1]>200,"Incomplete strait coverage");
}
}

int main(int argc,char** argv){
    if(argc!=2)return 2;
    try {
        water(argv[1]);
        islands(argv[1]);
        railways(argv[1]);
        road_fittings(argv[1]);
        objects(argv[1]);
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
