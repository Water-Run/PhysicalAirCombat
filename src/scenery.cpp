// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/scenery.hpp>
#include <aircombat/housing.hpp>
#include "civic_solids.hpp"
#include "shards.hpp"
#include <aircombat/terrain.hpp>
#include <json.hpp>
#include <algorithm>
#include <bit>
#include <cmath>
#include <cstring>
#include <fstream>
#include <limits>
#include <stdexcept>
#include <string_view>
#include <unordered_map>

namespace aircombat {
namespace {
constexpr DistanceSigns signs[]={
#include "signs.inc"
};
using Record=std::array<float,10>;
using Deck=std::array<float,25>;
using json=nlohmann::json;

SkinCell solid(Vec center,Vec size,const Frame& heading,SolidKind kind){
    SkinCell out;
    const Shape cube{{},size*.5,int(kind)};
    for(int i=0;i<8;++i)out.point[i]=center+heading.world(cube.corner(i));
    out.fit(int(kind));
    return out;
}
bool includes(const SkinCell& cell,Vec p,double r){
    const auto d=cell.bounds.center-p,h=cell.bounds.half;
    return std::abs(d.x)<=h.x+r && std::abs(d.y)<=h.y+r && std::abs(d.z)<=h.z+r;
}
template<class T>
T get(std::istream& in){
    static_assert(std::endian::native==std::endian::little);
    T v{};
    if(!in.read(reinterpret_cast<char*>(&v),sizeof(T)))throw std::runtime_error("Truncated municipal cell");
    return v;
}
uint32_t header(std::istream& in,const char* expected){
    const auto label=get<std::array<char,4>>(in);
    if(std::memcmp(label.data(),expected,4))throw std::runtime_error("Unrecognized scenery data");
    return get<uint32_t>(in);
}
int grid(double x,double z,double pitch){
    return (int(std::floor(x/pitch))+1000)*4096+int(std::floor(z/pitch))+1000;
}
struct Batch {
    uint32_t first=0,count=0;
    double top=0.,reach=0.;
};
struct Tile {
    std::vector<Batch> layers;
    std::vector<Record> records;
    unsigned long long stamp=0;
};
struct Sector {
    std::string path;
    const housing::Lots* lots=nullptr;
    double lat=0.,lon=0.,width=0.,depth=0.,east=100000.,north=110800.;
    double pitch=1600.;
    unsigned original_count=0;
    std::vector<uint32_t> rail_clearance,landmark_clearance,tunnel_clearance;
    std::unordered_map<uint32_t,float> canopies;
    bool ready=false;
    unsigned long long last_use=0;
    std::unordered_map<int,Tile> tiles;
    std::unordered_map<int,std::vector<Deck>> spans;
    void index(){
        std::ifstream map(path+".cells",std::ios::binary);
        std::ifstream data(path+".blocks",std::ios::binary);
        ready=true;
        if(!map || !data)return;
        const auto n=header(data,"BL01");
        if(lots && lots->size()!=n)throw std::runtime_error("Stale residential archive");
        if(original_count && original_count!=n)throw std::runtime_error("Stale rail clearance data");
        lon=get<double>(data);lat=get<double>(data);east=get<double>(data);north=get<double>(data);
        const auto step=header(map,"CX01"),count=get<uint32_t>(map);
        if(n>2000000||step<1||step>16000||count>200000)
            throw std::runtime_error("Invalid city page count");
        pitch=step;
        for(uint32_t i=0;i<count;++i){
            const auto x=get<int32_t>(map),z=get<int32_t>(map),tier=get<int32_t>(map);
            const auto first=get<uint32_t>(map),num=get<uint32_t>(map);
            const auto h=get<float>(map),radius=get<float>(map);
            if(first>n || num>n-first || std::abs(double(x))>500 || std::abs(double(z))>500)
                throw std::runtime_error("Invalid city page bounds");
            float top=h;
            for(const auto& [index,height]:canopies)if(index>=first && index-first<num)top=std::max(top,height);
            float reach=radius+(lots?14.f:0.f);
            if(lots)lots->enlarge(first,num,top,reach);
            tiles[(x+1000)*4096+z+1000].layers.push_back({first,num,top,reach});
            (void)tier;
        }
        std::ifstream bank(path+".spans",std::ios::binary);
        if(!bank)return;
        auto nb=header(bank,"SP01");
        if(nb>500000)throw std::runtime_error("Invalid bridge count");
        for(unsigned i=0;i<nb;++i){
            const auto s=get<Deck>(bank);
            if(!std::all_of(s.begin(),s.end(),[](float v){return std::isfinite(v) && std::abs(v)<120000.;}))
                throw std::runtime_error("Invalid bridge geometry");
            const double x=.25*(s[0]+s[3]+s[12]+s[15]);
            const double z=.25*(s[2]+s[5]+s[14]+s[17]);
            spans[grid(x,z,128.)].push_back(s);
        }
    }
    void read(Tile& tile){
        std::ifstream source(path+".blocks",std::ios::binary);
        std::vector<Record> raw;
        for(const auto& batch:tile.layers){
            raw.resize(batch.count);
            source.seekg(40+std::streamoff(batch.first)*40);
            if(!source.read(reinterpret_cast<char*>(raw.data()),std::streamsize(batch.count)*40))
                throw std::runtime_error("Invalid scenery chunk");
            for(const auto& [index,height]:canopies){
                if(index<batch.first || index-batch.first>=batch.count)continue;
                auto& roof=raw[index-batch.first];
                if(roof[9]!=0.)throw std::runtime_error("Invalid station canopy");
                roof[2]=height-1.35f;roof[4]=1.35f;roof[9]=4.;
            }
            auto omit=std::lower_bound(rail_clearance.begin(),rail_clearance.end(),batch.first);
            auto cut=std::lower_bound(landmark_clearance.begin(),landmark_clearance.end(),batch.first);
            auto gate=std::lower_bound(tunnel_clearance.begin(),tunnel_clearance.end(),batch.first);
            for(unsigned i=0;i<batch.count;++i){
                const auto index=batch.first+i;
                bool skip=false;
                if(cut!=landmark_clearance.end() && *cut==index){
                    ++cut;
                    skip=true;
                }
                if(omit!=rail_clearance.end() && *omit==index){
                    if(raw[i][9]!=1.)throw std::runtime_error("Unexpected measured rail exclusion");
                    ++omit;skip=true;
                }
                if(gate!=tunnel_clearance.end() && *gate==index){
                    if(raw[i][7]!=6. || raw[i][9]!=3.)throw std::runtime_error("Non-portal in tunnel mask");
                    ++gate;skip=true;
                }
                if(!skip)housing::emit_at(raw[i],lots,index,
                    [&](const Record& row){tile.records.push_back(row);});
            }
        }
    }
    void collect(Geo point,double range,std::vector<SkinCell>& out,unsigned long long stamp){
        if(!ready)index();
        last_use=stamp;
        const double x=(point.lon-lon)*east,z=(lat-point.lat)*north;
        const Vec eye{x,point.alt,z};
        for(int i=int(std::floor((x-range-360.)/pitch));i<=int(std::floor((x+range+360.)/pitch));++i)
        for(int j=int(std::floor((z-range-360.)/pitch));j<=int(std::floor((z+range+360.)/pitch));++j){
            auto lookup=tiles.find((i+1000)*4096+j+1000);
            if(lookup==tiles.end())continue;
            auto& tile=lookup->second;
            const double ax=std::abs((i+.5)*pitch-x)-pitch*.5-range;
            const double az=std::abs((j+.5)*pitch-z)-pitch*.5-range;
            if(std::none_of(tile.layers.begin(),tile.layers.end(),[&](const auto& b){
                return point.alt<=b.top+range && std::max(ax,az)<=b.reach;
            }))continue;
            if(tile.records.empty())read(tile);
            tile.stamp=stamp;
            for(const auto& v:tile.records){
                const int type=int(v[9]);
                if(type==2 || point.alt-range>v[2]+v[4]+2.5 || point.alt+range<v[2]-3.7)continue;
                const double dx=v[0]-x,dz=v[1]-z;
                const double bound=range+.5*(v[3]+v[5]);
                if(std::abs(dx)>bound || std::abs(dz)>bound)continue;
                const double u=type==0?3.7:type==1?3.2:0.;
                const Frame turn(-v[6]/radians,0.,0.);
                // Tunnel portals and bus platforms share the rigid box
                // format with supports, but are ordinary structures.
                const auto kind=type==1?SolidKind::infill:type==4?SolidKind::platform:
                                type==3 && v[7]<5.5f?SolidKind::pier:SolidKind::footprint;
                const auto cell=solid({dx,v[2]+(v[4]-u)*.5-point.alt,dz},{v[3],v[4]+u,v[5]},turn,kind);
                if(includes(cell,{},range))out.push_back(cell);
                if(type==1 && v[4]>34.){
                    const auto roof=solid({dx,v[2]+v[4]+1.13-point.alt,dz},
                                 {v[3]*.369,2.39,v[5]*.54},turn,SolidKind::infill);
                    if(includes(roof,{},range))out.push_back(roof);
                }
            }
        }
        const double nearby=range+61.;
        for(int i=int(std::floor((x-nearby)/128.));i<=int(std::floor((x+nearby)/128.));++i)
        for(int k=int(std::floor((z-nearby)/128.));k<=int(std::floor((z+nearby)/128.));++k){
            auto it=spans.find((i+1000)*4096+k+1000);
            if(it==spans.end())continue;
            for(const auto& d:it->second){
                // Some long box girders are deeper than two metres. Use
                // the true SP01 soffit and rail at both ends, including
                // the wearing surface used by the narrow-phase sweep.
                constexpr double wearing=.066;
                const double bottom=std::min({d[7],d[10],d[19],d[22]})+wearing;
                const double top=std::max({d[1],d[4],d[13],d[16]})+wearing+d[24];
                if(std::abs(d[0]-x)>nearby || std::abs(d[2]-z)>nearby ||
                   top+range<point.alt || bottom-range>point.alt)continue;
                std::array<Vec,8> corners;
                for(int j=0;j<8;++j)corners[j]=Vec{d[j*3],d[j*3+1]+wearing,d[j*3+2]}-eye;
                for(auto& cell:Scenery::bridge(corners,d[24]))if(includes(cell,{},range))out.push_back(cell);
            }
        }
    }
};

// RR02 preserves the MultiMesh transform layout and groups tracks by
// reported gauge. A narrower gauge on a mixed line shares the left rail.
struct RailIndex {
    using Segment=std::array<float,16>;
    struct Page {
        std::size_t file=0;
        std::streamoff offset;
        unsigned kind,count;
        double half_gauge=.7175,inner_gauge=0.;
        unsigned long long used=0;
        std::vector<Segment> rows;
    };
    static constexpr double pitch=4000.,east=100120.,north=110790.;
    std::vector<std::string> files;
    std::unordered_map<int,std::vector<Page>> pages;
    void open(const std::string& path){
        std::ifstream input(path,std::ios::binary);
        if(!input)return;
        files.push_back(path);
        const auto tag=get<std::array<char,4>>(input);
        const bool measured=std::memcmp(tag.data(),"RR02",4)==0;
        if(!measured && std::memcmp(tag.data(),"RR01",4))
            throw std::runtime_error("Invalid rail header");
        const auto size=get<unsigned>(input);
        if(size>120000)throw std::runtime_error("Rail page count");
        for(unsigned i=0;i<size;i++){
            const auto x=get<int>(input),z=get<int>(input);
            const auto flags=get<unsigned>(input),n=get<unsigned>(input);
            const auto kind=measured?(flags&7U):flags;
            if(x< -900 || x>900 || z< -900 || z>900 || kind>4 || n>250000 || n==0)
                throw std::runtime_error("Invalid rail page");
            auto& page=pages[grid((x+.5)*pitch,(z+.5)*pitch,pitch)].emplace_back();
            page.file=files.size()-1;page.offset=input.tellg();page.kind=kind;page.count=n;
            if(measured && kind<2){
                const auto gauge=(flags>>8)&4095U,inner=flags>>20;
                if(gauge<450 || gauge>2000 || (inner && (inner<450 || inner>=gauge)))
                    throw std::runtime_error("Invalid track gauge");
                page.half_gauge=gauge*.0005;
                page.inner_gauge=inner*.001;
            }
            input.seekg(std::streamoff(sizeof(Segment))*n,std::ios::cur);
        }
    }
    void collect(Geo origin,double range,std::vector<SkinCell>& out,unsigned long long now){
        if(pages.empty())return;
        const double x=(origin.lon-119.)*east,z=(26.-origin.lat)*north;
        const double reach=range+54.;
        const auto east_unit=Vec::between(origin,{origin.lat,origin.lon+1./east,origin.alt}).x;
        const auto north_unit=Vec::between(origin,{origin.lat-1./north,origin.lon,origin.alt}).z;
        for(int i=int(std::floor((x-reach)/pitch));i<=std::floor((x+reach)/pitch);i++)
        for(int j=int(std::floor((z-reach)/pitch));j<=std::floor((z+reach)/pitch);j++){
            const double cx=(i+.5)*pitch,cz=(j+.5)*pitch;
            auto it=pages.find(grid(cx,cz,pitch));
            if(it==pages.end())continue;
            for(auto& page:it->second){
                if(page.rows.empty()){
                    std::ifstream input(files[page.file],std::ios::binary);
                    input.seekg(page.offset);
                    page.rows.resize(page.count);
                    if(!input.read(reinterpret_cast<char*>(page.rows.data()),page.count*sizeof(Segment)))
                        throw std::runtime_error("Truncated railway batch");
                    for(const auto& q:page.rows)for(float f:q)if(!std::isfinite(f))
                        throw std::runtime_error("Invalid railway coordinates");
                }
                page.used=now;
                for(const auto& r:page.rows){
                    const Vec a{r[3]+cx-x,r[7]-origin.alt,r[11]+cz-z};
                    if(std::abs(a.x)>reach || std::abs(a.z)>reach || std::abs(a.y)>reach+40.)continue;
                    const Vec right{r[0],0.,r[8]},end{r[2],r[6],r[10]};
                    auto add=[&](double offset,double half,double low,double high,SolidKind kind,bool column){
                        SkinCell patch;
                        for(int k=0;k<8;++k){
                            const double t=(k&4)?1.:0.;
                            const Vec normal=right+Vec{r[14],0.,r[15]}*t;
                            Vec q=a+normal*(offset+((k&1)?half:-half))+end*(column?t-.5:t);
                            q.y+=(k&2)?high:low;
                            patch.point[k]={q.x*east_unit,q.y,q.z*north_unit};
                        }
                        patch.fit(int(kind));
                        if(includes(patch,{},range))out.push_back(patch);
                    };
                    if(page.kind==2 || page.kind==3){
                        add(0.,.5,0.,r[5],page.kind==2?SolidKind::rail_pier:SolidKind::rail_post,true);
                        if(page.kind==3)add(-7.38,7.85,r[5]*.955,r[5]*.973,SolidKind::rail_post,true);
                    }else if(page.kind==4){
                        add(0.,1.,-1.05,0.,SolidKind::platform,false);
                    }else{
                        add(0.,2.08,page.kind==1?-1.09:-.32,0.,SolidKind::track,false);
                        for(double side:{-1.,1.})add(page.half_gauge*side,.049,0.,.192,SolidKind::track,false);
                        if(page.inner_gauge>0.)add(page.inner_gauge-page.half_gauge,.049,0.,.192,SolidKind::track,false);
                        if(r[13]<0.)add(0.,.011,5.435,5.465,SolidKind::rail_post,false);
                    }
                }
            }
        }
        if(now%8192==0)for(auto& [key,batch]:pages)for(auto& p:batch)
            if(!p.rows.empty() && now-p.used>50000)std::vector<Segment>().swap(p.rows);
    }
};
}

struct Scenery::Impl {
    std::vector<Sector> zones;
    // A quarter-degree bucket contains every district that could answer
    // a query within 1 km. Keep original ordering for coincident surfaces.
    std::unordered_map<int,std::vector<unsigned>> nearby_zones;
    RailIndex railway;
    detail::CivicSolids civic;
    housing::Index housing_index;
    std::vector<SkinCell> fixtures,signs;
    Geo threshold;
    Chart chart;
    struct Neighbours {
        Geo origin{};
        double range=0.;
        std::vector<SkinCell> cells;
    };
    // Nearby shards share the same search. Cache only static solids.
    std::array<Neighbours,257> fragments{};
    unsigned long long stamp=0;
    explicit Impl(const std::string& root,int runway,const std::string& city) {
        const auto& airfield=runways()[runway];
        threshold=airfield.threshold;
        fixtures=Scenery::airport(airfield);
        // airport() puts the distance signs last.
        const auto count=std::ptrdiff_t(distance_signs(airfield)?std::size(distance_signs(airfield)->at):0);
        signs.assign(fixtures.end()-count,fixtures.end());
        fixtures.erase(fixtures.end()-count,fixtures.end());
        const auto directory=city.empty()?root+"/../city/":city;
        for(const auto& path:detail::shard_paths(directory,"railways.rls"))railway.open(path);
        if(const auto map=directory+"../strait.json";std::ifstream(map))chart=Chart::read(map);
        const auto replaced=civic.open(directory,chart);
        json tunnels=json::object();
        if(std::ifstream mask(directory+"tunnel-junctions.json");mask){
            const auto table=json::parse(mask);
            if(table.value("format",0)!=1 || !table.at("zones").is_object())
                throw std::runtime_error("Invalid tunnel junction table");
            tunnels=table.at("zones");
        }
        json exclusions=json::object();
        std::ifstream clear(directory+"rail-clearance.json");
        if(clear && !railway.pages.empty())exclusions=json::parse(clear);
        std::ifstream file(directory+"districts.json");
        if(!file)return;
        auto registry=json::parse(file);
        housing_index.open(directory+"housing.bin");
        for(const auto& entry:registry){
            const std::string name=entry.at("key").get<std::string>();
            if(name.size()>55 || name.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_-")!=std::string::npos)
                throw std::runtime_error("Invalid city ID");
            auto& zone=zones.emplace_back();
            zone.lat=entry.at("lat");zone.lon=entry.at("lon");zone.path=directory+name;
            zone.lots=housing_index.find(name,entry.value("boxes",0u));
            zone.width=entry.at("width");zone.depth=entry.at("height");
            if(!(chart.contains(zone.lat,zone.lon) && zone.width>0. && zone.width<=100000. && zone.depth>0. && zone.depth<=100000.))
                throw std::runtime_error("Invalid district extent");
            const double dx=(.5*zone.width+1500.)/96800.,dz=(.5*zone.depth+1500.)/110300.;
            for(int i=int(std::floor((zone.lon-dx)*4));i<=std::floor((zone.lon+dx)*4);++i)
            for(int j=int(std::floor((zone.lat-dz)*4));j<=std::floor((zone.lat+dz)*4);++j)
                nearby_zones[i*4096+j].push_back(static_cast<unsigned>(zones.size()-1));
            if(replaced.contains(name)){
                const auto& mask=replaced.at(name);
                zone.original_count=mask.at("count").get<unsigned>();
                zone.landmark_clearance=mask.at("skip").get<std::vector<uint32_t>>();
                const auto& skip=zone.landmark_clearance;
                if(!std::is_sorted(skip.begin(),skip.end()) || (!skip.empty() && skip.back()>=zone.original_count))
                    throw std::runtime_error("Invalid landmark clearance index");
            }
            if(tunnels.contains(name)){
                const auto& mask=tunnels.at(name);
                const auto count=mask.at("count").get<unsigned>();
                if(entry.at("boxes")!=count || (zone.original_count && count!=zone.original_count))
                    throw std::runtime_error("Tunnel geometry does not match the district");
                zone.original_count=count;
                auto& skip=zone.tunnel_clearance;
                skip=mask.at("skip").get<std::vector<uint32_t>>();
                if(skip.size()%7 || !std::is_sorted(skip.begin(),skip.end()) ||
                   std::adjacent_find(skip.begin(),skip.end())!=skip.end() ||
                   (!skip.empty() && skip.back()>=count))
                    throw std::runtime_error("Invalid underground junction mask");
            }
            if(exclusions.contains(name)){
                const auto& skipped=exclusions.at(name);
                const auto count=skipped.at("count").get<unsigned>();
                if(zone.original_count && zone.original_count!=count)
                    throw std::runtime_error("Inconsistent building replacement tables");
                zone.original_count=count;
                if(skipped.contains("covers"))for(const auto& roof:skipped.at("covers"))
                    zone.canopies.emplace(roof.at(0).get<unsigned>(),roof.at(2).get<float>());
                zone.rail_clearance=skipped.at("skip").get<std::vector<uint32_t>>();
                if(!std::is_sorted(zone.rail_clearance.begin(),zone.rail_clearance.end()))
                    throw std::runtime_error("Invalid railway clearance index");
            }
        }
    }
};

const DistanceSigns* distance_signs(const Runway& r){
    for(const auto& row:signs)if(row.airport==r.airport && row.number==r.number)return &row;
    return nullptr;
}

Scenery::Scenery(const std::string& root,int runway,const std::string& city):impl_(std::make_unique<Impl>(root,runway,city)){}
Scenery::~Scenery()=default;
Scenery::Scenery(Scenery&&)noexcept=default;
Scenery& Scenery::operator=(Scenery&&)noexcept=default;

std::vector<SkinCell> Scenery::airport(const Runway& r){
    const Frame heading(r.heading_deg,0.,0.);
    std::vector<SkinCell> pieces;
    auto add=[&](Vec p,Vec dimensions,SolidKind id,double pitch=0.){
        pieces.push_back(solid(heading.world(p),dimensions,Frame(r.heading_deg,pitch/radians,0.),id));
    };
    const auto length=r.length_m;
    // Only the original training yard uses this procedural row of hangars.
    // Public terminal hulls and apron furniture are loaded by CivicSolids
    // regardless of which runway was selected when the mission started.
    if(r.airport=="YIXU"){
        for(int i=-6;i<=6;++i)if(std::abs(i)>1){
            const auto pos=Vec{239.,0.,-(length*.51+i*63.1)};
            add(pos+Vec{0.,5.47,0.},{41.,11.,52.},SolidKind::hangar);
            for(int side:{-1,1}){
                add(pos+Vec{.18,12.314,13.15*side},{44.,.582,27.21},SolidKind::hangar,.112*side);
                add(pos+Vec{-20.86,4.65,10.12*side},{.531,9.32,20.1},SolidKind::hangar);
            }
        }
        const Vec tower{220.,0.,-length*.5};
        add(tower+Vec{10.,4.,0.},{23.,8.,46.},SolidKind::tower);
        add(tower+Vec{0.,11.5,0.},{8.,23.,8.},SolidKind::tower);
        add(tower+Vec{0.,25.,0.},{13.25,5.,13.25},SolidKind::tower);
        add(tower+Vec{0.,27.67,0.},{16.32,.764,16.32},SolidKind::tower);
        add(tower+Vec{0.,28.55,0.},{8.17,1.3,7.8},SolidKind::tower);
        for(int j=-1;j<=1;++j)add(tower+Vec{2.42*j,31.92,1.},{.164,8.96,.16},SolidKind::light);
        for(int i=0;i<12;++i){
            const auto z=-(length*.51+(i-5.5)*63.1);
            add({212.,8.5,z},{.22,17.,.22},SolidKind::light);
            add({212.,17.,z},{.61,.55,3.},SolidKind::light);
        }
        add({-141.,.83,43.},{1.61,1.66,19.91},SolidKind::sign);
    }
    // A panel this high stands 15 to 22.5 m from the pavement, FAA AC
    // 150/5340-18G table 2-1, size 4. Its near side is 21.5 m out: the
    // outer nacelles of a 747 reach 18.1 m with the wheels on the edge, and
    // 3 m are for a wander beyond it. tools/runway_signs.py found the side and
    // the stations clear of the taxi links and aprons. airfield.gd draws the same.
    if(const auto* row=distance_signs(r))
        for(const double at:row->at)add({row->side*(r.width_m*.5+sign_offset_m),.94,-at},
                                        {4.09,1.05,.189},SolidKind::sign);
    return pieces;
}
std::vector<SkinCell> Scenery::bridge(const std::array<Vec,8>& rows,double rail){
    std::vector<SkinCell> result(rail>0.?3:1);
    for(int j=0;j<8;++j){
        // Recorded rows are upper-left, upper-right, lower-left, lower-right.
        result[0].point[j]=rows[j^2];
        if(rail<=0.)continue;
        for(int i=0;i<2;++i){
            const int edge=(j&4)+i;
            const auto dir=(rows[edge^1]-rows[edge]).normalized();
            result[i+1].point[j]=rows[edge]+dir*((j&1)?.19:0.)+Vec{0.,(j&2)?rail:0.,0.};
        }
    }
    for(int i=0;i<int(result.size());++i)
        result[i].fit(int(i==0?SolidKind::deck:SolidKind::rail));
    return result;
}

void Scenery::nearby(Geo center,double range,std::vector<SkinCell>& out,bool signs){
    out.clear();
    auto& scene=*impl_;
    ++scene.stamp;
    scene.railway.collect(center,range,out,scene.stamp);
    scene.civic.collect(center,range,out);
    const auto d=Vec::between(scene.threshold,center);
    if(std::abs(d.y)<range+42. && d.squared()<36.e6){
        const auto place=[&](const std::vector<SkinCell>& cells){
            for(const auto& fixture:cells)if(includes(fixture,d,range)){
                auto& translated=out.emplace_back(fixture);
                translated.bounds.center-=d;
                for(auto& v:translated.point)v-=d;
            }
        };
        place(scene.fixtures);
        if(signs)place(scene.signs);
    }
    auto collect=[&](Sector& zone){
        if(std::abs(center.lon-zone.lon)>(.5*zone.width+range+500.)/96800. ||
           std::abs(center.lat-zone.lat)>(.5*zone.depth+range+500.)/110300.)return;
        zone.collect(center,range,out,scene.stamp);
    };
    // Use the quarter-degree lookup along the runway approaches beyond the
    // chart as well. Its margins are computed from each loaded district.
    if(range<=1000. && center.lon>=std::floor(scene.chart.west) && center.lon<=scene.chart.east+1. &&
       center.lat>=scene.chart.south-1. && center.lat<=scene.chart.north+1.){
        const int key=int(std::floor(center.lon*4))*4096+int(std::floor(center.lat*4));
        const auto it=scene.nearby_zones.find(key);
        if(it!=scene.nearby_zones.end())for(auto i:it->second)collect(scene.zones[i]);
    }else{
        for(auto& zone:scene.zones)collect(zone);
    }
    if(scene.stamp%480==0)for(auto& zone:scene.zones)if(zone.ready){
        if(scene.stamp-zone.last_use>38400){
            zone.tiles.clear();
            zone.spans.clear();
            zone.ready=false;
            continue;
        }
        for(auto& entry:zone.tiles){
            auto& tile=entry.second;
            if(scene.stamp-tile.stamp>3840&&!tile.records.empty())
                std::vector<Record>().swap(tile.records);
        }
    }
}
void Scenery::fell(Geo foot){
    const auto d=Vec::between(impl_->threshold,foot);
    std::erase_if(impl_->signs,[&](const SkinCell& c){return std::hypot(c.bounds.center.x-d.x,c.bounds.center.z-d.z)<1.;});
}
FlightSurface Scenery::sweep(Geo start,Vec displacement,double radius,bool signs){
    const int x=int(std::round(start.lon*2500.)),z=int(std::round(start.lat*2500.));
    const int y=int(std::round(start.alt/40.));
    auto& bins=impl_->fragments;
    auto& bin=bins[(unsigned(x)*7129U+unsigned(z)*337U+unsigned(y))%bins.size()];
    const Geo centre{z/2500.,x/2500.,40.*y};
    const auto offset=Vec::between(centre,start);
    const auto reach=offset.length()+displacement.length()+radius;
    if(bin.range<reach || bin.origin.lat!=centre.lat || bin.origin.lon!=centre.lon || bin.origin.alt!=centre.alt){
        bin.origin=centre;
        bin.range=std::max(48.,reach+1.);
        nearby(centre,bin.range,bin.cells,false);
    }
    FlightSurface hit;
    if(!bin.cells.empty())hit=sweep_skin(bin.cells,offset,offset+displacement,radius);
    if(signs && !impl_->signs.empty()){
        const auto d=Vec::between(impl_->threshold,start);
        for(const auto& cell:impl_->signs){
            if(!includes(cell,d,displacement.length()+radius+1.))continue;
            auto other=sweep_skin({cell},d,d+displacement,radius);
            if(other.part<0 || other.fraction>=hit.fraction)continue;
            other.local+=offset-d;other.surface+=offset-d;
            hit=other;
        }
    }
    if(hit.part>=0){hit.local-=offset;hit.surface-=offset;}
    return hit;
}
} // namespace aircombat
