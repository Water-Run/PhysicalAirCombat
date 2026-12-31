// SPDX-License-Identifier: GPL-3.0-or-later
// Weapons in service (data/traits/armament-*.csv) against the stations of
// src/stores.cpp. Every difference is listed in armament-gaps.csv.
#include <aircombat/flight.hpp>
#include <fstream>
#include <iostream>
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
    {"tc2",Weapon::tc2},{"aim9p4",Weapon::aim9p4},{"mica",Weapon::mica}};
bool built(const std::string& id){try{airframe(id);return true;}catch(const std::invalid_argument&){return false;}}
}
int main(int argc,char** argv)try{
    if(argc<2)throw std::runtime_error("source directory expected");
    const std::string dir=std::string(argv[1])+"/data/traits/armament-";
    const bool list=argc>2 && std::string(argv[2])=="--list";
    std::vector<std::string> faults;
    std::map<std::string,std::string> types;
    for(const auto& r:read(dir+"types.csv","weapon,class,guidance,length_m,diameter_m,span_m,store,source,note")){
        if(r.size()!=9){faults.push_back("types: "+r[0]+" has "+std::to_string(r.size())+" columns");continue;}
        if(!r[6].empty() && !stores.count(r[6]))faults.push_back("types: "+r[0]+" names unknown store "+r[6]);
        if(r[7].rfind("https://",0)!=0)faults.push_back("types: "+r[0]+" has no source");
        if(!types.emplace(r[0],r[6]).second)faults.push_back("types: "+r[0]+" repeated");
    }
    const std::set<std::string> words{"现役","未查到","试飞","未服役"},trust{"高","中","低"};
    // Weapon that no station takes, with the reason.
    std::map<std::string,std::string> missing;
    std::set<std::string> seen;
    for(const auto& r:read(dir+"service.csv","aircraft,operator,weapon,from,to,confidence,source,note")){
        const std::string key=r[0]+","+(r.size()>2?r[2]:"");
        if(r.size()!=8){faults.push_back("service: "+key+" has "+std::to_string(r.size())+" columns");continue;}
        for(int k:{3,4})if(!words.count(r[k]) && (r[k].size()!=4 || r[k].find_first_not_of("0123456789")!=std::string::npos))
            faults.push_back("service: "+key+" year "+r[k]);
        if(!trust.count(r[5]))faults.push_back("service: "+key+" confidence "+r[5]);
        if(r[6].rfind("https://",0)!=0)faults.push_back("service: "+key+" has no source");
        if(!seen.insert(key+","+r[1]).second)faults.push_back("service: "+key+" repeated");
        const auto type=types.find(r[2]);
        if(type==types.end()){faults.push_back("service: "+r[2]+" is not in the type table");continue;}
        if(r[3]=="未服役")continue;
        if(!built(r[0])){missing[key]="机型待建";continue;}
        if(type->second.empty()){missing[key]="没有这个型号";continue;}
        const auto& a=airframe(r[0]);
        bool fits=false;
        for(int k=0;k<a.carrier_count();++k)fits=fits || Avionics::accepts(a,k,stores.at(type->second));
        if(!fits)missing[key]="挂架不接受";
    }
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
    std::cout<<seen.size()<<" service entries, "<<missing.size()<<" not offered, "<<faults.size()<<" faults\n";
    return faults.empty()?0:1;
}catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
