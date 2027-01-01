// SPDX-License-Identifier: GPL-3.0-or-later
// Weapons in service (data/traits/armament-*.csv) against the stations of
// src/stores.cpp. Every difference is listed in armament-gaps.csv.
// armament-era.csv gives the year and the operator each default loadout stands
// for. No default store may be newer than that year or come from another
// operator. Aircraft that never entered service have no service record: their
// stores were fired in trials or are inferred from the date.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace aircombat;

namespace {
using Row=std::vector<std::string>;
std::vector<Row> read(const std::string& path,const std::string& header){
    std::ifstream in(path);
    if(!in)throw std::runtime_error("cannot read "+path);
    std::string line;
    std::getline(in,line);
    if(line!=header)throw std::runtime_error(path+": header differs from "+header);
    std::vector<Row> rows;
    while(std::getline(in,line)){
        Row row(1);
        bool quoted=false;
        for(char c:line){
            if(c=='"')quoted=!quoted;
            else if(c==',' && !quoted)row.emplace_back();
            else row.back()+=c;
        }
        rows.push_back(row);
    }
    return rows;
}
const std::map<std::string,Weapon> stores{
    {"aim9l",Weapon::aim9l},{"aim9m",Weapon::aim9m},{"r60",Weapon::r60},{"r73",Weapon::r73},{"aim7",Weapon::aim7},
    {"r27",Weapon::r27},{"aim9b",Weapon::aim9b},{"r3s",Weapon::r3s},{"pl2",Weapon::pl2},{"pl5e",Weapon::pl5e},
    {"pl8",Weapon::pl8},{"r27t",Weapon::r27t},{"aim120",Weapon::aim120},{"pl12",Weapon::pl12},{"tc1",Weapon::tc1},
    {"tc2",Weapon::tc2},{"aim9p4",Weapon::aim9p4},{"mica",Weapon::mica},
    {"aim120b",Weapon::aim120b},{"aim120c5",Weapon::aim120c5},{"mica_ir",Weapon::mica_ir},{"magic2",Weapon::magic2},{"aim9x",Weapon::aim9x},
    {"aim7f",Weapon::aim7f},{"pl2b",Weapon::pl2b}};
// Training shapes, pods and tanks have no service record.
bool combat(Weapon w){
    return std::any_of(stores.begin(),stores.end(),[w](const auto& s){return s.second==w;});
}
bool is_year(const std::string& s){
    return s.size()==4 && s.find_first_not_of("0123456789")==std::string::npos;
}
struct Type{std::string store,year;bool proxy=false;};
struct Entry{std::string aircraft,weapon,user,from,to,basis;};
struct Era{std::string status,ended,year,user;};
bool built(const std::string& id){try{airframe(id);return true;}catch(const std::invalid_argument&){return false;}}
}
int main(int argc,char** argv)try{
    if(argc<2)throw std::runtime_error("source directory expected");
    const std::string traits=std::string(argv[1])+"/data/traits/",dir=traits+"armament-";
    const std::string number_table="aircraft,system,item,value,unit,kind,source,used_by,note";
    const bool list=argc>2 && std::string(argv[2])=="--list";
    std::vector<std::string> faults;
    for(int code=2;code<int(Weapon::count);++code){
        auto w=Weapon(code);
        if(receiver(w)==Receiver::none)continue;
        if(!combat(w) || !payload(w))faults.push_back("No service or trial metadata for "+std::to_string(code));
        if(Avionics::weight_of(w)<=0 || Avionics::envelope(w).z<=0)faults.push_back("Missing mass or bounds for "+std::to_string(code));
    }
    std::map<std::string,Type> types;
    for(const auto& r:read(dir+"types.csv","weapon,class,guidance,length_m,diameter_m,span_m,service_year,store,source,note")){
        if(r.size()!=10){faults.push_back("types: "+r[0]+" has "+std::to_string(r.size())+" columns");continue;}
        if(!is_year(r[6]) && r[6]!="未查到")faults.push_back("types: "+r[0]+" year "+r[6]);
        // An old family proxy must not count as a finished second model.
        const bool proxy=r[7].starts_with("~");
        const auto code=r[7].substr(proxy?1:0);
        if(proxy && (code.empty() || r[9].empty()))faults.push_back("types: proxy needs a name and note for "+r[0]);
        if(!code.empty() && !stores.count(code))faults.push_back("types: "+r[0]+" names unknown store "+r[7]);
        if(r[8].rfind("https://",0)!=0)faults.push_back("types: "+r[0]+" has no source");
        if(!types.emplace(r[0],Type{code,r[6],proxy}).second)faults.push_back("types: "+r[0]+" repeated");
    }
    for(const auto& [key,w]:stores){
        if(std::count_if(types.begin(),types.end(),[&](const auto& e){return !e.second.proxy && e.second.store==key;})!=1)
            faults.push_back("Expected one armament type for "+key);
    }
    std::map<std::string,Era> eras;
    for(const auto& r:read(dir+"era.csv","aircraft,status,first_flight,ended,fit_year,operator,source,note")){
        if(r.size()!=8){faults.push_back("era: "+r[0]+" has "+std::to_string(r.size())+" columns");continue;}
        const bool never=r[1]=="未服役";
        if(!never && r[1]!="服役" && r[1]!="少量交付")faults.push_back("era: "+r[0]+" status "+r[1]);
        if(!is_year(r[2]) && r[2]!="未查到")faults.push_back("era: "+r[0]+" first flight "+r[2]);
        if(!is_year(r[3]) && (never || (r[3]!="服役中" && r[3]!="未查到")))faults.push_back("era: "+r[0]+" end "+r[3]);
        if(!is_year(r[4]) || (is_year(r[2]) && r[4]<r[2]) || (is_year(r[3]) && r[4]>r[3]))
            faults.push_back("era: "+r[0]+" fit year "+r[4]+" outside its years");
        if(r[6].rfind("https://",0)!=0)faults.push_back("era: "+r[0]+" has no source");
        if(!eras.emplace(r[0],Era{r[1],r[3],r[4],r[5]}).second)faults.push_back("era: "+r[0]+" repeated");
    }
    const std::set<std::string> words{"现役","未查到","试飞","未服役"},trust{"高","中","低"},
        grounds{"有记录","试射过","按年代推断"};
    std::vector<Entry> entries;
    // Weapon that no station takes, with the reason.
    std::map<std::string,std::string> missing;
    std::set<std::string> seen;
    for(const auto& r:read(dir+"service.csv","aircraft,operator,weapon,from,to,basis,confidence,source,note")){
        const std::string key=r[0]+","+(r.size()>2?r[2]:"");
        if(r.size()!=9){faults.push_back("service: "+key+" has "+std::to_string(r.size())+" columns");continue;}
        for(int k:{3,4})if(!words.count(r[k]) && !is_year(r[k]))faults.push_back("service: "+key+" year "+r[k]);
        if(!grounds.count(r[5]))faults.push_back("service: "+key+" basis "+r[5]);
        if(!trust.count(r[6]))faults.push_back("service: "+key+" confidence "+r[6]);
        if(r[7].rfind("https://",0)!=0)faults.push_back("service: "+key+" has no source");
        if(!seen.insert(key+","+r[1]).second)faults.push_back("service: "+key+" repeated");
        const auto type=types.find(r[2]);
        if(type==types.end()){faults.push_back("service: "+r[2]+" is not in the type table");continue;}
        const auto era=eras.find(r[0]);
        const bool never=era!=eras.end() && era->second.status=="未服役";
        // A record is a claim of service, so a prototype cannot have one.
        if(never==(r[5]=="有记录"))faults.push_back("service: "+key+" basis "+r[5]+" contradicts the status of the aircraft");
        if(never){
            if(r[3]!="试飞" || r[4]!="试飞")faults.push_back("service: "+key+" years of an aircraft never in service");
            if(r[8].empty())faults.push_back("service: "+key+" gives no ground");
            // Trials prove themselves. An inferred store has to be dated.
            const auto& year=type->second.year;
            if(!is_year(year)){if(r[5]!="试射过")faults.push_back("service: "+key+" inferred without a year");}
            else if(year>era->second.ended)
                faults.push_back("service: "+key+" of "+year+" is newer than the trials, ended "+era->second.ended);
        }
        if(r[3]=="未服役")continue;
        entries.push_back({r[0],r[2],r[1],r[3],r[4],r[5]});
        if(!built(r[0])){missing[key]="机型待建";continue;}
        if(type->second.store.empty()){missing[key]="没有这个型号";continue;}
        const auto& a=airframe(r[0]);
        bool fits=false;
        for(int k=0;k<a.carrier_count();++k)fits=fits || Avionics::accepts(a,k,stores.at(type->second.store));
        if(!fits)missing[key]="挂架不接受";
        else if(type->second.proxy)missing[key]="借用其他改型";
    }
    // Default loadouts and the choices offered on every station.
    std::ifstream script(std::string(argv[1])+"/native/designations.gd");
    const std::string names{std::istreambuf_iterator<char>(script),{}};
    int checked=0;
    std::map<std::string,std::string> shown;
    std::set<std::string> models;
    for(const auto& r:read(traits+"stations.csv",number_table))models.insert(r[0]);
    for(const auto& id:models){
        if(!built(id))continue;
        const auto& a=airframe(id);
        const auto era=eras.find(id);
        const auto rows=[&](Weapon w){
            std::vector<Entry> found;
            for(const auto& e:entries){
                const auto& code=types.at(e.weapon).store;
                if(e.aircraft==id && !code.empty() && stores.at(code)==w)found.push_back(e);
            }
            return found;
        };
        std::set<int> tried,inferred;
        for(const auto& [code,w]:stores){
            bool offered=false;
            for(int k=0;k<a.carrier_count();++k)offered=offered || Avionics::accepts(a,k,w);
            if(!offered)continue;
            const auto found=rows(w);
            if(found.empty())faults.push_back(id+" offers "+code+" without a record");
            for(const auto& e:found){
                if(e.basis=="试射过")tried.insert(int(w));
                if(e.basis=="按年代推断")inferred.insert(int(w));
            }
        }
        if(!tried.empty() || !inferred.empty()){
            const auto text=[](const std::set<int>& s){
                std::string t;
                for(int k:s)t+=(t.empty()?"":",")+std::to_string(k);
                return t;
            };
            const std::string row="\""+id+"\":{\"year\":"+(era==eras.end()?"":era->second.year)+
                ",\"tried\":["+text(tried)+"],\"inferred\":["+text(inferred)+"]}";
            shown[id]=row;
            if(names.find(row)==std::string::npos)faults.push_back("native/designations.gd TEST_FITS should hold "+row);
        }
        for(int preset:{0,1,2})for(Scenario scenario:{Scenario::free,Scenario::range}){
            Mission m;
            m.aircraft=id;m.loadout=preset;m.scenario=scenario;
            Avionics v;
            v.set_loadout(m,a);
            std::set<Weapon> carried;
            for(const auto& slot:v.mounts)if(slot.attached() && combat(slot.store))carried.insert(slot.store);
            for(const Weapon w:carried){
                const std::string what=id+" preset "+std::to_string(preset)+" store "+std::to_string(int(w));
                if(era==eras.end()){faults.push_back(what+": no row in armament-era.csv");continue;}
                ++checked;
                bool matched=false,undated=false;
                std::string why="no record for "+era->second.user;
                for(const auto& e:rows(w)){
                    if(e.user!=era->second.user)continue;
                    const std::string& year=is_year(e.from)?e.from:types.at(e.weapon).year;
                    if(!is_year(year)){undated=true;continue;}
                    if(year>era->second.year)why=e.weapon+" of "+year+" is newer than the fit of "+era->second.year;
                    else if(is_year(e.to) && e.to<era->second.year)why=e.weapon+" left service in "+e.to;
                    else matched=true;
                }
                if(matched)continue;
                if(undated)for(const auto& e:rows(w))missing[id+","+e.weapon]="年份未查到";
                else faults.push_back(what+": "+why);
            }
        }
    }
    // Rounds per type. An aircraft without a row must have no gun.
    std::map<std::string,int> rounds;
    for(const auto& r:read(traits+"guns.csv",number_table))if(r[2]=="rounds")rounds[r[0]]=std::stoi(r[3]);
    for(const auto& id:models)if(built(id)){
        const int now=Avionics::gun_capacity(airframe(id));
        if(now!=rounds[id])faults.push_back(id+" carries "+std::to_string(now)+" rounds, guns.csv has "+std::to_string(rounds[id]));
    }
    for(const auto& [id,e]:eras)if(e.status=="未服役" && names.find("\""+id+"\":{\"year\"")!=std::string::npos && !shown.count(id))
        faults.push_back("native/designations.gd TEST_FITS lists "+id+" without stores");
    if(list){
        std::cout<<"aircraft,weapon,reason\n";
        for(const auto& [key,why]:missing)std::cout<<key<<","<<why<<"\n";
        return 0;
    }
    std::map<std::string,std::string> known;
    for(const auto& r:read(dir+"gaps.csv","aircraft,weapon,reason"))if(r.size()==3)known[r[0]+","+r[1]]=r[2];
    for(const auto& [key,why]:missing)if(!known.count(key))faults.push_back("no longer offered or not listed: "+key+" ("+why+")");
    for(const auto& [key,why]:known){
        if(!missing.count(key))faults.push_back("closed, delete the line: "+key);
        else if(missing[key]!=why)faults.push_back("reason is now "+missing[key]+": "+key);
    }
    for(const auto& f:faults)std::cerr<<f<<"\n";
    std::cout<<seen.size()<<" service entries, "<<checked<<" default stores dated, "<<missing.size()<<" not offered, "<<faults.size()<<" faults\n";
    return faults.empty()?0:1;
}catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
