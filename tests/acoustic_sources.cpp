// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/acoustic_field.hpp>
#include <aircombat/acoustics.hpp>
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/windscreen.hpp>
#include <aircombat/interface.h>
#include "audio_capture.hpp"
#include <json.hpp>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <vector>

using namespace aircombat;
using namespace aircombat::audio;
namespace fs=std::filesystem;
using Json=nlohmann::json;

namespace {
fs::path output;
constexpr int block=sample_rate/60;
void require(bool ok,const char* reason){
    if(!ok)throw std::runtime_error(reason);
}

struct Recording{
    std::vector<Stereo> samples;
    double left{},right{},peak{},slope{},received{};
    long first=-1;
    Metrics metrics{};

    void capture(Scene& scene,int count=block){
        auto start=samples.size();
        samples.resize(start+count);
        scene.mix(std::span(samples).subspan(start));
        for(std::size_t i=start;i<samples.size();++i){
            const auto& s=samples[i];
            const double level=std::max(std::abs(s.left),std::abs(s.right));
            require(std::isfinite(s.left+s.right) && level<.904,"PCM clipped or non-finite");
            if(first<0 && level>.000001)first=long(i);
            peak=std::max(peak,level);
            left+=s.left*s.left;right+=s.right*s.right;
            if(i){
                const double change=s.left+s.right-samples[i-1].left-samples[i-1].right;
                slope+=change*change;
            }
        }
        metrics=scene.metrics();
        received+=metrics.arrived_slide_j;
    }
    double rms()const{return std::sqrt((left+right)/(2.*samples.size()));}
    bool same(const Recording& other)const{
        return samples.size()==other.samples.size() && std::equal(samples.begin(),samples.end(),other.samples.begin(),
            [](Stereo a,Stereo b){return a.left==b.left && a.right==b.right;});
    }
    void report(std::string name)const{
        std::cout<<name<<" first="<<first<<" rms="<<rms()<<" peak="<<peak
                 <<" L/R="<<left<<"/"<<right<<" contacts="<<metrics.contacts<<" pulse="<<metrics.pressure_pulses
                 <<" modeHz="<<metrics.mode_hz<<" plateHz="<<metrics.plate_hz<<" loss="<<metrics.plate_loss
                 <<" drops="<<metrics.dropped<<" replaced="<<metrics.voice_replacements<<"\n";
        if(!output.empty())sound_test::write_wav(output/(name+".wav"),samples);
    }
};

const Geo site{25.,119.,900.};
Json position(Vec p={}){
    const auto q=p.added_to(site);
    return Json::array({q.lat,q.lon,q.alt});
}
Json base(int tick){
    Json own={{"id","F-20"},{"slot",0},{"position",position()},{"velocity",{0.,0.,0.}},
              {"angles",{0.,0.,0.}},{"motors",Json::array()},{"canopy",0.}};
    Json s={{"staticPa",101325.},{"airC",15.},{"soundMps",340.},{"humidity",.5},
            {"wind",{0.,0.,0.}},{"agl",900.},{"qbar",0.}};
    return {{"own",own},{"state",s},{"tick",tick},{"hz",480}};
}
Json event(const char* kind,double value=0.){
    return {{"actor",0},{"key",kind},{"part",5},{"position",position()},{"seq",1},
            {"tick",120},{"fraction",.5},{"timeMs",251},{"value",value}};
}

template<class Write>
Recording render(Scene& scene,std::string name,Write edit,int frames=114){
    scene.clear();
    Recording recording;
    for(int i=0;i<=frames;++i){
        Json packet=base(i*8);
        Observer eye{{0,0,16},{1,0,0},{},false};
        edit(i,packet,eye);
        scene.listen(packet.dump(),eye);
        if(i==0)scene.mix({});
        else recording.capture(scene);
    }
    recording.report(name);
    return recording;
}

void weapons(Scene& scene){
    auto gun=[&](int id){
        const auto& g=gun_type(id);
        return render(scene,"gun-"+std::to_string(id),[&](int i,Json& p,Observer&){
            for(int j=0;j<8;++j){
                const double t=120.+j*480.*60./g.rpm;
                if(i!=int(t/8.)+1)continue;
                auto e=event("gun");
                e["seq"]=j+1;e["tick"]=int(t);e["fraction"]=t-int(t);
                e["boreMm"]=g.bore_mm;e["rpm"]=g.rpm;e["barrels"]=g.barrels;
                e["barrel"]=j%g.barrels;e["muzzleJ"]=.5*g.projectile_kg*g.speed_mps*g.speed_mps;
                p["events"].push_back(e);
            }
        },66);
    };
    auto single=gun(1),rotary=gun(5),pair=gun(16),heavy=gun(3);
    require(single.rms()>.001 && pair.rms()>.001 && rotary.rms()>.001 && heavy.rms()>.001 &&
            !single.same(rotary) && !pair.same(rotary) && !single.same(heavy),"flat cannon mix");
    require(pair.same(gun(16)) && !rotary.metrics.dropped,"gun cadence changed in replay");
    auto motor=[&](int code,double power,double radius){
        return render(scene,"rocket-"+std::to_string(code),[&](int i,Json& p,Observer&){
            p["objects"].push_back({{"type",code},{"id",41},{"position",position({8.,0.,0.})},
                {"jetAxis",{0.,0.,1.}},{"power",i<33?power:0.},{"thrustN",i<33?11000.*power:0.},
                {"radiusM",radius}});
        },69);
    };
    const auto cold=motor(10,0.,.064),small=motor(3,1.,.064),large=motor(7,1.,.115);
    require(cold.peak==0. && small.rms()>.001 && !small.same(large),"coast, nozzle or motor audio");
    require(small.first>1800 && small.first<4000,"rocket arrived without propagation");
    auto strike=[&](const char* what,double loose,double release){
        return render(scene,"surface-"+std::string(what)+(release?"-burst":""),[&](int i,Json& p,Observer&){
            if(i!=16)return;
            auto e=event("surface");e["workJ"]=24000.;e["sourceJ"]=release;
            e["ground"]={{"material",what},{"normalJ",19300.},{"loose",loose}};
            if(release){e["caseJ"]=75000.;e["movingKg"]=9.;e["spread"]="annular";}
            p["events"].push_back(e);
        },66);
    };
    const auto wet=strike("water",0.,0.),soft=strike("earth",1.,0.),stone=strike("concrete",.06,0.);
    const auto blast=strike("concrete",.06,2.e7);
    require(wet.rms()>.0001 && stone.rms()>.0001 && soft.rms()>.0001 && !wet.same(soft) && !soft.same(stone) &&
            !stone.metrics.pressure_pulses && blast.metrics.pressure_pulses==1,"wrong surface acoustic excitation");
}

// Normalized waveform checks: independent of the output device's gain.
double duration90(const Recording& r){
    double sum=0.;
    for(std::size_t i=0;i<r.samples.size();++i){
        const auto sample=r.samples[i];
        sum+=sample.left*sample.left+sample.right*sample.right;
        if(sum>=.9*(r.left+r.right))return (double(i)-r.first)/sample_rate;
    }
    return 0.;
}

// The same recording without what the ground adds below the metal.
Recording above(const Recording& r,double hz){
    Recording out;
    out.first=r.first;
    out.samples=r.samples;
    const float a=float(std::exp(-2.*std::numbers::pi*hz/sample_rate));
    for(int pass=0;pass<6;++pass){
        Stereo in{},last{};
        for(auto& s:out.samples){
            const Stereo x=s;
            last={a*(last.left+x.left-in.left),a*(last.right+x.right-in.right)};
            in=x;s=last;
        }
    }
    for(const auto& s:out.samples){out.left+=s.left*s.left;out.right+=s.right*s.right;}
    return out;
}

double coherent_share(const Recording& r,double hz){
    const auto begin=std::size_t(r.first);
    constexpr int n=sample_rate*15/100;
    require(begin+n<=r.samples.size(),"short recording");
    const double a=2.*std::cos(2.*std::numbers::pi*hz/sample_rate);
    double x=0.,y=0.,power=0.;
    for(int i=0;i<n;++i){
        const auto f=r.samples[begin+i];
        const double sample=f.left+f.right;
        power+=sample*sample;
        const double value=sample+a*x-y;
        y=x;x=value;
    }
    return 2.*(x*x+y*y-a*x*y)/(n*std::max(1.e-18,power));
}

void plume_tests(Scene& scene){
    auto sample=[&](const char* name,int count,double radius,double watts,double sign,double hot){
        return render(scene,name,[&](int i,Json& p,Observer& eye){
            eye.offset={};
            auto& clouds=p["plumes"]=Json::array();
            if(i<=12)return;
            for(int j=0;j<count;++j){
                const auto power=i<=24?0.:watts;
                clouds.push_back({{"id",j+1},{"owner",0},{"part",WingR},{"position",position({sign*34.,0.,0.})},
                    {"velocity",{0.,0.,0.}},{"age",(i-12)/60.},{"radius",radius},
                    {"thermalKg",hot/count},{"burnW",power/count}});
            }
        },70);
    };
    const auto first=sample("plume",1,3.,64.e6,1.,.84);
    const auto split=sample("plume-divided",64,3.,64.e6,1.,.84);
    const auto large=sample("plume-diffuse",1,9.,64.e6,1.,.84);
    const auto left=sample("plume-left",1,3.,64.e6,-1.,.84);
    const auto cold=sample("plume-cold",1,3.,0.,1.,.84);
    require(first.right>first.left*4. && left.left>left.right*4.,"plume does not follow its moving position");
    require(first.first>=sample_rate*.48 && first.first<sample_rate*.52,"plume did not propagate from its centre");
    require(first.metrics.burning_w==64.e6 && first.metrics.pressure_pulses==0 && cold.peak==0.,
            "retained heat caused a second flash or lost its source power");
    require(!first.same(large) && std::abs(first.rms()-split.rms())<.00001 &&
            split.metrics.burning_w==first.metrics.burning_w,"cloud size or energy budget ignored");
}

void callback_timing(Scene& scene){
    // Submit several physical updates per audio callback as in slow motion.
    const auto pulses=[&](int batch){
        Recording rec;
        scene.clear();
        for(int i=0;i<=108;++i){
            auto p=base(i*8);
            if(i==13 || i==15){
                auto e=event("fuel_flash",1.);
                e["seq"]=i;e["tick"]=i*8-5;e["fraction"]=.25;e["sourceJ"]=2950000.;
                p["events"]=Json::array({e});
            }
            scene.listen(p.dump(),{{},{1.,0.,0.},{},false});
            if(!i)scene.mix({});
            else if(i%batch==0)rec.capture(scene,batch*block);
        }
        return rec;
    };
    const auto on_time=pulses(1),queued=pulses(4);
    require(on_time.metrics.pressure_pulses==2 && on_time.same(queued),"queued pulses collapsed onto a single sample");
}

void impacts(Scene& scene){
    auto collision=[&](const char* name,SectionMaterial material,double work,double kg,double opening,Vec point=Vec{}){
        return render(scene,name,[&](int i,Json& packet,Observer& eye){
            eye.offset={0.,0.,5.};
            if(i!=16 && i!=17)return; // same sequence appears twice
            auto e=event("impact");
            e["workJ"]=work;
            e["received"]=Json::array({{{"part",5},{"workJ",work},{"openingM2",opening}}});
            e["resonator"]={{"density",material.density},{"youngPa",material.young},{"yieldPa",material.yield},
                {"ductility",material.ductility},{"half",{.5,.12,.25}},{"massKg",kg},
                {"impact",{point.x,point.y,point.z}}};
            packet["events"]=Json::array({e});
        });
    };
    const auto& type=airframe("MiG-29A");
    const auto aluminium=section_material(type,WingL),steel=section_material(type,GearL);
    const auto quiet=collision("contact-zero",aluminium,0.,24.,0.);
    const auto light=collision("contact-light",aluminium,212.,24.,0.);
    const auto hard=collision("contact-aluminium",aluminium,36000.,24.,0.);
    const auto strut=collision("contact-steel",steel,36000.,24.,0.);
    const double same_gauge=24.*steel.density/aluminium.density;
    const auto gauge=collision("contact-steel-same-gauge",steel,36000.,same_gauge,0.);
    const auto edge=collision("contact-offset",aluminium,36000.,24.,0.,{.32,0.,.11});
    const auto torn=collision("contact-torn",aluminium,36000.,24.,.27);
    const auto repeat=collision("contact-repeat",aluminium,36000.,24.,0.);
    require(quiet.peak==0. && light.rms()>0. && hard.rms()>2.*light.rms(),"contact not driven by work");
    require(coherent_share(hard,hard.metrics.plate_hz)<.065 && duration90(hard)<.095,
        "contact dominated by a long single sheet mode");
    require(hard.metrics.contacts==1 && hard.metrics.pressure_pulses==0,"mechanical contact duplicated or detonated");
    require(hard.metrics.mode_hz>1.25*strut.metrics.mode_hz && torn.metrics.mode_hz<hard.metrics.mode_hz,
            "material/remaining area did not affect the mode");
    require(!hard.same(strut) && hard.same(repeat),"contact replay mismatch");
    require(!hard.same(edge) && hard.metrics.plate_hz>0. && strut.metrics.plate_hz>0.,"contact point ignored");
    require(std::abs(hard.metrics.plate_loss-strut.metrics.plate_loss)>.1,"identical modal tails");
    const auto plate=plate_modes(aluminium,{.5,.12,.25},{},24.,0.,0.,{});
    const auto other=plate_modes(steel,{.5,.12,.25},{},same_gauge,0.,0.,{});
    require(std::abs(plate.gauge_m-other.gauge_m)<1.e-9,"equal gauge control diverged");
    require(std::abs(gauge.metrics.mode_hz/hard.metrics.mode_hz-1.)<.05,"arbitrary material pitch shift");
    double total=plate.diffuse*plate.diffuse;
    for(const auto& mode:plate.modes)total+=mode.weight*mode.weight;
    require(std::abs(total-1.)<1.e-6 && plate.diffuse>0.,"duplicated mode budget");
    require(std::abs(plate.modes[1].hz/plate.modes[0].hz-
            std::round(plate.modes[1].hz/plate.modes[0].hz))>.001,"plate collapsed to exact harmonics");
    const auto first=bending_mode(aluminium,{.5,.12,.25},24.,36000.);
    require(std::abs(first.elastic_j+first.friction_j-36000.)<1.e-8,"double-counted modal energy");
}

// Loudness-weighted mean pitch of the first 340 ms, on a scale of 24
// frequencies per octave.
double pitch(const Recording& r){
    const auto begin=std::size_t(std::max(0L,r.first));
    const int n=std::min<int>(sample_rate*34/100,int(r.samples.size()-begin));
    double sum=0.,at=0.;
    for(double hz=50.;hz<12000.;hz*=std::exp2(1./24.)){
        const double a=2.*std::cos(2.*std::numbers::pi*hz/sample_rate);
        double x=0.,y=0.;
        for(int i=0;i<n;++i){
            const double next=r.samples[begin+i].left+r.samples[begin+i].right+a*x-y;
            y=x;x=next;
        }
        const double f2=hz*hz;
        const double ear=148.6e6*f2*f2/((f2+424.4)*std::sqrt((f2+11599.)*(f2+544496.))*(f2+148.6e6));
        const double energy=std::max(0.,x*x+y*y-a*x*y)*ear*ear*hz;
        sum+=energy;at+=energy*std::log(hz);
    }
    return std::exp(at/std::max(1.e-30,sum));
}

// Wreckage of one crash is not a row of identical cans. The struck body
// sets the pitch and how long it lasts, and only a small loose sheet has
// single modes that stand clear of their neighbours.
void bodies(Scene& scene){
    const auto& type=airframe("B737-800");
    struct Body{const char* name;int part;Vec half;double kg,speed;};
    const Body list[]={
        {"body-flake",RootL,{.21,.011,.16},2.1,9.},
        {"body-door",Keel,{.6,.05,.9},38.,4.},
        {"body-panel",WingL,{1.3,.17,2.3},420.,6.},
        {"body-barrel",Keel,{1.9,2.,3.2},6300.,7.},
        {"body-barrel-fast",Keel,{1.9,2.,3.2},6300.,20.},
    };
    std::array<double,std::size(list)> hz{},last{},deep{},whole{};
    for(std::size_t k=0;k<std::size(list);++k){
        const auto& body=list[k];
        const auto metal=section_material(type,body.part);
        const auto sound=render(scene,body.name,[&](int i,Json& packet,Observer&){
            if(i!=16)return;
            packet["own"]["id"]="B737-800";
            auto e=event("part_impact");
            e["part"]=body.part;e["workJ"]=.5*body.kg*body.speed*body.speed;
            e["resonator"]={{"density",metal.density},{"youngPa",metal.young},{"yieldPa",metal.yield},
                {"ductility",metal.ductility},{"half",{body.half.x,body.half.y,body.half.z}},{"massKg",body.kg},
                {"impact",{.4*body.half.x,-body.half.y,.3*body.half.z}}};
            packet["events"]=Json::array({e});
        });
        const auto metal_only=above(sound,700.),upper=above(sound,125.);
        hz[k]=pitch(sound);last[k]=duration90(metal_only);
        deep[k]=1.-(upper.left+upper.right)/(sound.left+sound.right);
        whole[k]=duration90(sound);
        std::cout<<body.name<<" pitch="<<hz[k]<<" Hz d90="<<1000.*last[k]<<" ms, with the ground "
                 <<1000.*whole[k]<<" ms, low share "<<deep[k]<<"\n";
        require(sound.rms()>0. && last[k]<.2,"a struck body kept ringing like a bell");
    }
    require(hz[0]>1.35*hz[2] && hz[2]>1.35*hz[4] && hz[0]>2.2*hz[4],"different bodies share one pitch");
    require(last[4]>2.*last[0],"flake and barrel last equally long");
    // Tonnes landing hard shake the ground. A flake or a door does not.
    require(deep[4]>deep[0]+.3 && whole[4]>.25 && whole[0]<.2 && whole[1]<.2,
            "a heavy fall sounded as hollow as a loose sheet");
    // One barrel, one speed, three kinds of ground.
    std::array<double,3> low{},span{};
    const std::array<std::pair<const char*,Soil>,3> beds{{{"ground-paved",Soil::paved},{"ground-field",Soil::field},{"ground-marsh",Soil::marsh}}};
    for(std::size_t k=0;k<beds.size();++k){
        const auto metal=section_material(type,Keel);
        const auto soil=Subsoil::of(beds[k].second);
        const auto sound=render(scene,beds[k].first,[&](int i,Json& packet,Observer&){
            if(i!=16)return;
            packet["own"]["id"]="B737-800";
            auto e=event("part_impact");
            e["part"]=Keel;e["workJ"]=.5*6300.*20.*20.;
            e["ground"]={{"shear",soil.shear_mps},{"density",soil.density},{"loose",soil.loose}};
            e["resonator"]={{"density",metal.density},{"youngPa",metal.young},{"yieldPa",metal.yield},
                {"ductility",metal.ductility},{"half",{1.9,2.,3.2}},{"massKg",6300.},{"impact",{.76,-2.,.96}}};
            packet["events"]=Json::array({e});
        });
        const auto upper=above(sound,125.);
        low[k]=sound.left+sound.right-upper.left-upper.right;span[k]=duration90(sound);
        const auto answer=ground_shock({},{1.9,2.,3.2},6300.,.5*6300.*20.*20.,soil);
        std::cout<<beds[k].first<<" low energy "<<low[k]<<" d90 "<<1000.*span[k]<<" ms, band "<<answer.field.band_hz
                 <<" Hz push "<<1000.*answer.field.width<<" ms gain "<<answer.gain<<" rain "<<answer.rain<<"\n";
    }
    require(low[2]>1.5*low[1] && low[1]>1.5*low[0] && span[1]>span[0],"the ground under a wreck made no difference");
    const auto metal=section_material(type,Keel);
    const auto share=[](const PanelSound& p){
        double alone=0.;
        for(const auto& mode:p.modes)alone+=mode.weight*mode.weight;
        return alone;
    };
    const double bay=type.plan.hull_support.width;
    const auto sheet=plate_modes(metal,{.21,.011,.16},{.08,0.,.05},2.1,0.,0.,{},0.,bay);
    const auto barrel=plate_modes(metal,{1.9,2.,3.2},{.8,-2.,1.},6300.,0.,0.,{},0.,bay);
    require(bay>0. && share(sheet)>8.*share(barrel) && share(barrel)<.05,
            "a riveted barrel put its energy into a few pure tones");
    require(structural_damping(metal,0.,20.,bay)>3.*structural_damping(metal,0.,.01,bay),"laps added no loss");
    std::cout<<"Separate modes carry "<<share(sheet)<<" of a sheet, "<<share(barrel)<<" of a barrel\n";
}

// Locks, hooks and the hood used to play one recording.
void latches(Scene& scene){
    const auto gear=render(scene,"lock-gear",[](int i,Json& p,Observer& eye){
        eye.inside=true;eye.offset={0.,.4,-2.};
        p["own"]["legs"]={1.,i<16?.995:1.,1.};
    });
    const auto hood=render(scene,"lock-hood",[](int i,Json& p,Observer& eye){
        eye.inside=true;eye.offset={0.,.4,-2.};
        p["own"]["canopy"]=i<16?.005:0.;
    });
    const auto hook=render(scene,"lock-hook",[](int i,Json& p,Observer& eye){
        eye.inside=true;eye.offset={0.,.4,-2.};
        if(i==16)p["events"]=Json::array({event("release")});
    });
    const double a=pitch(gear),b=pitch(hood),c=pitch(hook);
    std::cout<<"gear "<<a<<" Hz "<<1000.*duration90(gear)<<" ms, hood "<<b<<" Hz "<<1000.*duration90(hood)
             <<" ms, hook "<<c<<" Hz "<<1000.*duration90(hook)<<" ms\n";
    require(gear.rms()>0. && hood.rms()>0. && hook.rms()>0.,"a lock went silent");
    require(std::max({a,b,c})>1.5*std::min({a,b,c}),"locks still share one sound");
    require(duration90(gear)<.2 && duration90(hood)<.2 && duration90(hook)<.2,"a lock rings on");
}

void external_tanks(Scene& scene){
    const auto& tank=*external_tank(Weapon::eagle_tank);
    const auto alloy=tank.skin;
    const Vec half=Avionics::envelope(tank.type),point{.044,-.17,-.82};
    const double dry=tank.dry_kg,liquid=tank.capacity()*.5;
    const auto shell=bending_mode(alloy,half,dry,42000.);
    const auto wet=bending_mode(alloy,half,dry,42000.,0.,0.,liquid);
    require(std::abs(wet.hz/shell.hz-std::sqrt(dry/(dry+liquid)))<1.e-7,
            "liquid did not load the shell");
    require(wet.elastic_j==shell.elastic_j && wet.friction_j==shell.friction_j,
            "liquid changed metal strength or impact budget");
    auto a=plate_modes(alloy,half,point,dry,0.,0.,{});
    auto b=plate_modes(alloy,half,point,dry,0.,0.,{},liquid);
    std::cout<<"Tank skin band "<<a.low_hz<<"-"<<a.high_hz<<" Hz dry, "<<b.low_hz<<"-"<<b.high_hz<<" Hz with fuel\n";
    require(a.gauge_m==b.gauge_m && std::abs(b.high_hz/a.high_hz-1.)>.05,
            "liquid was counted in the gauge or omitted from the modes");
    auto knock=[&](const char* name,double fuel){
        return render(scene,name,[&](int i,Json& packet,Observer&){
            if(i!=16)return;
            auto e=event("part_impact");
            e["part"]=-1;e["workJ"]=42000.;e["weapon"]=int(tank.type);
            e["resonator"]={{"density",alloy.density},{"youngPa",alloy.young},{"yieldPa",alloy.yield},
                {"ductility",alloy.ductility},{"half",{half.x,half.y,half.z}},{"massKg",dry},
                {"liquidKg",fuel},{"openingM2",.0001},{"impact",{point.x,point.y,point.z}}};
            packet["events"]=Json::array({e});
        });
    };
    const auto hollow=knock("tank-empty",0.);
    const auto loaded=knock("tank-partial",liquid);
    require(hollow.metrics.loose_contacts==1 && loaded.metrics.loose_contacts==1 &&
            hollow.first>=0 && loaded.first>=0 && !loaded.same(hollow),"empty and loaded strikes became identical");
    auto flow=[&](const char* name,double rate,double burn){
        return render(scene,name,[&](int,Json& packet,Observer&){
            packet["debris"]=Json::array({{{"serial",12},{"owner",0},{"part",-1},{"store",17},
                {"mass",dry+liquid},{"rest",true},{"position",position({2.,0.,0.})},
                {"angles",{0.,0.,0.}},{"vent",{.1,.2,.1}},{"qbar",900.},
                {"leakKgS",rate},{"mistKg",rate*.07},{"burnW",burn}}});
        });
    };
    const auto sealed=flow("tank-closed",0.,0.);
    const auto cold=flow("tank-leaking",.85,0.);
    const auto lit=flow("tank-burning",.85,3.e6);
    require(cold.rms()>sealed.rms() && lit.rms()>cold.rms(),"loose tank lost spray or flame source");
    require(cold.metrics.burning_w==0. && lit.metrics.burning_w==3.e6,"mechanical work became a flame");
}

void propagation(Scene& scene){
    auto pressure=[&](const char* name,double pa,double wind,double heat,bool inside=false,double canopy=0.,double hole=0.){
        return render(scene,name,[&](int i,Json& packet,Observer& eye){
            eye.offset={102.,0.,0.};eye.inside=inside;
            packet["state"]["wind"]={0.,wind,0.};
            packet["state"]["staticPa"]=pa;
            packet["own"]["canopy"]=canopy;
            if(hole>0.)packet["own"]["damage"]=Json::array({{{"id",Nose},{"openedM2",hole}}});
            if(i!=16)return;
            auto e=event("fuel_flash",.39);
            e["sourceJ"]=heat;
            packet["events"]=Json::array({e});
        });
    };
    for(double wind:{-24.,0.,24.}){
        auto wave=pressure(wind==0.?"flash-still":wind>0.?"flash-downwind":"flash-upwind",101325.,wind,1.85e6);
        const double expected=(120.5/480.+102./(340.+wind))*sample_rate;
        std::cout<<"wind="<<wind<<" onset error samples="<<wave.first-expected<<"\n";
        require(std::abs(wave.first-expected)<5. && wave.metrics.pressure_pulses==1,"subtick or wind arrival incorrect");
    }
    const auto thin=pressure("flash-thin",29000.,0.,1.85e6);
    const auto dense=pressure("flash-dense",101325.,0.,1.85e6);
    const auto weak=pressure("flash-small",101325.,0.,18000.);
    const auto closed=pressure("flash-closed",101325.,0.,1.85e6,true);
    const auto open=pressure("flash-open",101325.,0.,1.85e6,true,1.);
    const auto breach=pressure("flash-breached",101325.,0.,1.85e6,true,0.,.37);
    require(thin.rms()<dense.rms() && thin.metrics.pulse_s>dense.metrics.pulse_s,"static pressure absent from pulse");
    require(duration90(dense)>.19 && duration90(dense)>1.45*duration90(weak),
            "expansion lost its pressure-dependent broad tail");
    require(weak.rms()<dense.rms() && weak.metrics.pulse_s<dense.metrics.pulse_s,"released energy absent from pulse");
    require(closed.rms()<breach.rms() && breach.rms()<open.rms(),"cabin seal did not filter exterior wave");
    require(pressure("flash-zero",101325.,0.,0.).peak==0.,"zero release emitted pressure");
    require(pressure("flash-vacuum",0.,0.,1.85e6).peak==0.,"vacuum carried pressure");
    auto turn=[&](const char* name,bool shut){
        return render(scene,name,[&](int i,Json& p,Observer& ear){
            ear.offset={102.,0.,0.};
            if(i>=39){ear.right={-1.,0.,0.};ear.inside=shut;}
            if(i==16){
                auto e=event("fuel_flash",.39);
                e["sourceJ"]=1.85e6;
                p["events"]=Json::array({e});
            }
        });
    };
    const auto rotated=turn("flash-turned",false),switched=turn("flash-entered",true);
    const auto end_power=[](const Recording& r,int ear){
        double sum=0.;
        for(std::size_t i=sample_rate*7/10;i<r.samples.size();++i){
            const auto x=ear?r.samples[i].right:r.samples[i].left;
            sum+=x*x;
        }
        return sum;
    };
    require(end_power(rotated,1)>4.*end_power(rotated,0) && end_power(dense,0)>4.*end_power(dense,1) &&
            end_power(switched,1)<end_power(rotated,1) && switched.metrics.pressure_pulses==1,
            "camera motion left a blast on the wrong side or replayed its attack");
    auto same_tick=render(scene,"two-contacts",[](int i,Json& packet,Observer&){
        if(i==16 || i==17){
            auto e=event("scrape",2000.);
            e["seq"]=i-15;
            packet["events"]=Json::array({e});
        }
    });
    require(same_tick.metrics.contacts==2,"second event in a tick lost");
}

void mechanisms(Scene& scene){
    auto wheel=[&](const char* name,int side,double load,double slip){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,.46,-2.};
            auto& own=p["own"];auto& s=p["state"];
            own["legs"]={1.,1.,1.};
            own["wheelRate"]={0.,0.,0.};own["wheelMps"]={0.,0.,0.};
            own["wheelMps"][side]=35.;
            own["wheelRate"][side]=(35.-slip)/gear_wheel_radius(airframe("F-20"),side);
            s["gearLoad"]={0.,0.,0.};s["gearLoad"][side]=load;
        });
    };
    const auto free=wheel("wheel-unloaded",1,0.,9.);
    const auto roll=wheel("wheel-roll",1,27100.,0.);
    const auto skid=wheel("wheel-slip",1,27100.,9.);
    const auto right=wheel("wheel-right",2,27100.,9.);
    require(free.peak==0. && roll.rms()>0. && skid.metrics.wheel_w>roll.metrics.wheel_w && skid.rms()>roll.rms(),
            "tyre load and slip did not modulate contact");
    require(skid.left>skid.right && right.right>right.left,"wheel location lost");
    auto centre=[&](const char* name,double brake,double load){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,.46,-2.};
            auto& own=p["own"];auto& s=p["state"];
            own["id"]="A340-313";own["legs"]={1.,1.,1.,1.};
            own["wheelMps"]={0.,0.,0.,25.};
            own["wheelRate"]={0.,0.,0.,25./gear_wheel_radius(airframe("A340-313"),3)};
            s["gearLoad"]={0.,0.,0.,load};s["brake"]=brake;s["pedal"]={brake,brake};
        });
    };
    const auto underbody=centre("centre-rolling",0.,299000.);
    const auto pedal=centre("centre-no-brakes",1.,299000.);
    const auto lifted=centre("centre-unloaded",1.,0.);
    require(underbody.rms()>0. && std::abs(underbody.metrics.wheel_w-.014*299000.*25.)<.1 &&
            underbody.same(pedal) && lifted.peak==0.,"unbraked centre wheels lost load or inherited a pedal");
    auto actuator=[&](const char* name,double watts){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,0.,0.};
            p["state"]["gearDown"]=true;
            p["state"]["pressure"]={1.,1.};
            p["state"]["hydraulics"]={{"actuatorW",{watts,0.}},{"actuatorLps",{watts/21000.,0.}}};
        });
    };
    const auto held=actuator("gear-held",0.);
    const auto powered=actuator("gear-moving",6400.);
    require(held.peak==0. && powered.rms()>.004 && powered.left>powered.right,"actuator sound follows switch");
    auto flex=[&](const char* name,double amount){
        return render(scene,name,[&](int i,Json& p,Observer& eye){
            eye.inside=true;
            p["own"]["flex"]={{.21+amount*std::sin(i*.32),0.,0.},{.21,0.,0.}};
            p["state"]["sectionLoads"]={134000.,134000.};
            p["state"]["nz"]=5.;
        });
    };
    const auto static_wing=flex("wing-held",0.);
    const auto flexing=flex("wing-vibration",.08);
    require(static_wing.peak==0. && flexing.rms()>.005,"static flex or cyclic work sound incorrect");
    auto scrape=[&](const char* name,double speed,double power){
        return render(scene,name,[&](int i,Json& p,Observer& eye){
            eye.inside=true;
            const double joules=i*power/60.;
            p["state"]["mass"]=9500.;
            p["state"]["surfaceWork"]={{"slideJ",joules},{"normalJ",0.},{"speedWork",speed*joules},
                                        {"part",Keel},{"point",{.1,-.53,.87}}};
        });
    };
    const auto slow=scrape("slide-slow",22.,1300000.);
    const auto rapid=scrape("slide-rapid",104.,5300000.);
    const auto stopped=scrape("slide-rest",0.,0.);
    require(stopped.peak==0. && slow.rms()>0. && rapid.rms()>2.*slow.rms(),"surface work not driving scrape");
    require(std::abs(rapid.metrics.slide_speed-104.)<.001 &&
            std::abs(rapid.metrics.sliding_w-5300000.)<.01,"lost inter-frame sliding work");
}

// A fixed microphone beside the flight path. Only the contact meter
// changes: no turbine, gear, wind, event sample or explosion is present.
void runway_pass(Scene& scene){
    auto pass=[&](const char* name,int part,double pa,double speed,double power){
        return render(scene,name,[&](int i,Json& p,Observer& eye){
            const double x=speed*(i/60.-1.);
            p["own"]["position"]=position({x,0.,0.});
            p["own"]["velocity"]={speed,0.,0.};
            eye.offset={-x,0.,27.};
            p["state"]["mass"]=9900.;
            p["state"]["staticPa"]=pa;
            const auto joules=std::clamp(i-10,0,90)*power/60.;
            p["state"]["surfaceWork"]={{"slideJ",joules},{"normalJ",.08*joules},
                {"speedWork",92.*joules},{"part",part},{"point",{2.,-.4,0.}}};
        },150);
    };
    const auto& fighter=airframe("F-20");
    const auto support=fighter.plan.wing_support;
    const auto alloy=section_material(fighter,WingR);
    const auto mode=sliding_panel(alloy,support,{});
    auto wider=support;
    wider.width*=2.;
    auto thicker=support;
    thicker.gauge*=1.25;
    const auto liner=sliding_panel(alloy,airframe("B737-800").plan.wing_support,{});
    require(mode.hz>liner.hz && liner.hz>60. && mode.loss_per_s>0.,"support mode lacks measured spacing");
    require(std::abs(sliding_panel(alloy,wider,{}).hz/mode.hz-.25)<1.e-10 &&
            std::abs(sliding_panel(alloy,thicker,{}).hz/mode.hz-1.25)<1.e-10 &&
            sliding_panel(alloy,{},{}).weight==0.,"support spacing/gauge or missing-panel fallback");
    require(sliding_panel(alloy,support,Medium::local(0.,15.,0.,340.)).loss_per_s<mode.loss_per_s,
            "atmospheric damping missing from the sliding panel");
    const auto steel=section_material(fighter,MotorL);
    const auto grain=abrasion(alloy,5.3e6,0.,92.,9900.);
    const auto hard=abrasion(steel,5.3e6,0.,92.,9900.);
    require(hard.cutoff>grain.cutoff && hard.grain!=grain.grain &&
            abrasion(alloy,5.3e6,0.,0.,9900.).grain==0.,"rubbing response ignored local material or slip");
    std::cout<<"Patches F-20 / 737 wing Hz "<<mode.hz<<" / "<<liner.hz<<" grain corner "
             <<grain.cutoff<<" / "<<hard.cutoff<<'\n';
    const auto wing=pass("slide-runway-wing",WingR,101325.,120.,5.3e6);
    const auto motor=pass("slide-runway-cowl",MotorL,101325.,120.,5.3e6);
    const auto thin=pass("slide-runway-thin",WingR,34000.,120.,5.3e6);
    const auto vacuum=pass("slide-runway-vacuum",WingR,0.,120.,5.3e6);
    const auto stopped=pass("slide-runway-cold",WingR,101325.,120.,0.);
    const auto below=pass("slide-runway-34",WingR,101325.,34.,5.3e6);
    const auto above=pass("slide-runway-36",WingR,101325.,36.,5.3e6);
    const auto fast=pass("slide-runway-front",WingR,101325.,383.,5.3e6);
    require(std::abs(wing.received-7.95e6)<.001 && std::abs(fast.received-wing.received)<.001,
            "receiver omitted or duplicated moving interval work");
    require(wing.rms()>.001 && motor.rms()>.001,"moving airframe lost its contact sound at a fixed observer");
    require(!wing.same(motor),"surface material had no influence");
    require(vacuum.peak==0. && stopped.peak==0. && thin.rms()>0. && thin.rms()<.7*wing.rms(),
            "missing surface work or pressure response");
    require(above.rms()>.84*below.rms() && above.rms()<1.16*below.rms(),"camera speed gated scrape noise");
    const auto energy=[](const Recording& r,int begin,int end){
        double side=0.;
        for(int j=begin;j<end;++j){
            const auto& sample=r.samples[j];
            side+=sample.left*sample.left-sample.right*sample.right;
        }
        return side;
    };
    require(energy(wing,sample_rate/2,sample_rate)>0. && energy(wing,sample_rate*5/4,sample_rate*7/4)<0.,
            "fixed listener failed to hear the passing airframe cross");
    const double delay=std::sqrt(98.*98.+27.*27.+.16)/340.;
    require(std::abs(wing.first-sample_rate*(10./60.+delay))<5.,
            "initial ground contact arrived before its displaced patch");
    if(!output.empty()){
        std::vector<Stereo> group;
        for(const Recording* take:{&wing,&motor,&thin}){
            group.insert(group.end(),take->samples.begin(),take->samples.end());
            group.resize(group.size()+sample_rate/2);
        }
        sound_test::write_wav(output/"runway-abrasion.wav",group);
    }
}

void work_intervals(Scene& scene){
    // Exactly one 1/60 s rub, followed by a constant meter. Any extra
    // publication (or a step of rest just after the rub) must neither
    // lose the final increment nor charge it again from the running sum.
    constexpr double work=78000.;
    const auto burst=[&](int stride,int source,double wind,double offset,bool cabin=false){
        scene.clear();
        double delivered=0.;
        Recording rec;
        const int start=120,stop=128;
        for(int tick=0;tick<=480;tick+=stride){
            auto p=base(tick);
            p["state"]["wind"]={0.,0.,wind};
            if(cabin)p["state"]["staticPa"]=0.;
            p["state"]["mass"]=6200.;
            const auto amount=work*std::clamp((tick-start)/double(stop-start),0.,1.);
            const Json meter={{"slideJ",amount},{"normalJ",0.},{"speedWork",84.*amount},
                              {"part",WingR},{"point",{0.,offset,0.}}};
            if(source==0)p["state"]["surfaceWork"]=meter;
            else if(source==1){
                auto other=p["own"];
                other["slot"]=1;
                other["state"]={{"surfaceWork",meter},{"mass",6200.}};
                p["peers"]=Json::array({other});
            }else{
                Json piece={{"serial",42},{"mass",6200.},{"owner",0},{"part",WingR},
                            {"angles",{0.,0.,0.}},{"position",position()},{"rest",tick>=stop}};
                if(tick>start)piece["surfaceWork"]=meter;
                p["debris"]=Json::array({piece});
            }
            scene.listen(p.dump(),{{0.,68.,0.},{1.,0.,0.},{},cabin});
            if(tick==0)scene.mix({});
            else rec.capture(scene,stride*(sample_rate/480));
            delivered+=scene.metrics().arrived_slide_j;
        }
        std::cout<<"Surface interval "<<source<<" stride "<<stride<<" wind "<<wind<<" received "<<delivered
                 <<" J onset "<<rec.first<<" samples rms "<<rec.rms()<<'\n';
        require(rec.rms()>.0001,"short rub lost between updates");
        if(cabin)require(delivered==0. && rec.first>=12000 && rec.first<12024,"structure used exterior air");
        else{
            require(std::abs(delivered-work)<1.e-6,"omitted or repeated rubbing work");
            const double expected=sample_rate*(.25+(68.-offset)/(340.+wind));
            // The gain smoother starts at zero. Allow up to 0.5 ms to
            // cross the audible-sample threshold, never an early block.
            require(rec.first>=std::floor(expected) && rec.first-expected<24.,
                    "one-step contact ignored flight time");
        }
        return rec;
    };
    const auto full=burst(8,0,0.,0.);
    burst(4,0,0.,0.);
    burst(1,0,0.,0.);
    burst(12,0,0.,0.);
    burst(8,1,25.,.2);
    burst(8,2,-21.,.2);
    burst(8,0,0.,0.,true);
    require(full.same(burst(8,0,0.,0.)),"independent rescan altered surface waveform");
}

// Sum both ears' coherent power over the last half second. Use the
// absolute projection, not a percentage of a differently filtered mix.
double line_power(const Recording& r,double hz){
    constexpr int n=sample_rate/2;
    require(r.samples.size()>=n,"short fan recording");
    const double a=2.*std::cos(2.*std::numbers::pi*hz/sample_rate);
    double x=0.,y=0.,u=0.,v=0.;
    for(const auto& s:std::span(r.samples).last(n)){
        const double left=s.left+a*x-y,right=s.right+a*u-v;
        y=x;x=left;v=u;u=right;
    }
    return 2.*(x*x+y*y-a*x*y+u*u+v*v-a*u*v)/(double(n)*n);
}

void single_spool_tones(Scene& scene){
    for(const auto* name:{"Lightning-F6","Mirage-2000-5"}){
        const auto& aircraft=airframe(name);
        const auto id=aircraft.units[0].id;
        const double reference=single_spool_rpm(id);
        require(reference>0.,"missing fitted single shaft");
        const auto warm=jet_rotor(id,340.,.966);
        const auto cold=jet_rotor(id,286.,.966);
        require(warm.low_hz==cold.high_hz && warm.high_hz==cold.low_hz &&
            warm.low_hz==reference/60.,"single spool lost rotor synchronisation");
        constexpr double speed=.75;
        const auto capture=[&](std::string tag,double shaft_rpm){
            return render(scene,std::string(name)+"-"+tag,[&](int,Json& p,Observer& ear){
                ear.offset={0.,2.,-14.};
                auto& own=p["own"];
                own["id"]=name;
                for(int i=0;i<aircraft.engine_count;++i)
                    own["motors"].push_back(Json::array({speed,.49,0.,speed,3,
                        1260.,1.,15300.,shaft_rpm,0.,0.,581.,.87,false}));
            },121);
        };
        const auto live=capture("single-shaft",speed*reference);
        const auto old=capture("without-rpm",0.);
        const double shaft=speed*reference/60.;
        const double main=line_power(live,shaft);
        const double overtone=line_power(live,13.*shaft);
        const double sideband=.5*(line_power(live,shaft+17.)+line_power(live,shaft-17.));
        const double upper=.5*(line_power(live,13.*shaft+17.)+line_power(live,13.*shaft-17.));
        std::cout<<name<<" shaft "<<shaft<<" Hz fundamental "<<main<<" neighbours "<<sideband
                 <<" compressor "<<overtone<<" neighbours "<<upper<<"\n";
        require(main>sideband*2. && overtone>upper*2.,"missing mechanical shaft orders");
        require(old.same(live),"legacy single shaft failed to recover from ratio");
    }
}

void fan_tones(Scene& scene){
    const auto air=Medium::local(101325.,15.,.5,340.);
    const auto thin=Medium::local(39000.,-44.,.5,303.);
    const auto rotor=jet_rotor("CFM56-7B26",340.,1.85);
    const auto warm=inlet_field(rotor,air,.755,0.,26000.,-1.,false);
    const auto cold=inlet_field(rotor,thin,.755,0.,26000.,-1.,false);
    require(warm.shock==0. && cold.shock>0. && warm.pass_hz==cold.pass_hz,
            "temperature changed the shaft speed or ignored relative Mach");
    require(!jet_rotor("unknown",340.,1.85).blades,"invented fan geometry");
    for(const char* id:{"B737-800","A320-214","A340-313"}){
        const auto& aircraft=airframe(id);
        const auto fan=jet_rotor(aircraft.units[0].id,340.,3.);
        const std::string tag=std::string("fan-")+id;
        constexpr double shaft=76.;
        auto record=[&](const char* label,double hz,Vec eye,bool cabin=false,int only=-1){
            return render(scene,tag+label,[&](int i,Json& p,Observer& ear){
                ear.offset=eye;ear.inside=cabin;
                auto& own=p["own"];
                own["id"]=id;
                for(int unit=0;unit<aircraft.engine_count;++unit){
                    const bool gone=(only>=0 && unit!=only) || (only==-2 && i>=30);
                    own["motors"].push_back(Json::array({hz/fan.low_hz,.4,0.,.937,3,
                        2900.,1.,88000.,0.,0.,0.,721.,2.2,gone}));
                }
            },90);
        };
        const auto front=record("-inlet",shaft,{0.,6.,-31.});
        const auto aft=record("-exhaust",shaft,{0.,6.,31.});
        const auto seat=record("-cabin",shaft,aircraft.eye,true);
        const auto low=record("-subsonic",46.,{0.,6.,-31.});
        // Skip the ordinary low rotor harmonics (1,2,3,5,7) and the
        // blade-passing tone. Only nonuniform blade intervals remain.
        const auto comb=[&](const Recording& r,double speed){
            double power=0.;
            for(int k=8;k<fan.blades;++k)power+=line_power(r,k*speed);
            return power;
        };
        const auto intake=comb(front,shaft),out=comb(aft,shaft),room=comb(seat,shaft),idle=comb(low,46.);
        const double pass=shaft*fan.blades;
        std::cout<<tag<<" relative tip Mach "<<inlet_field(fan,air,shaft/fan.low_hz,0.,88000.,-1.,false).relative_mach
            <<" BPF "<<pass<<" Hz, order power inlet/aft/cabin/subsonic "
            <<intake<<"/"<<out<<"/"<<room<<"/"<<idle<<"\n";
        require(intake>4.*out && intake>1.2*room && intake>4.*idle,"fan orders leaked through inlet or speed gate");
        require(line_power(front,pass)>5.*line_power(front,pass+32.),"blade-passage peak missing");
        require(line_power(low,46.*fan.blades)>4.*line_power(low,46.*fan.blades+32.),"subsonic blade passing gone");
        const auto left=record("-left",shaft,{0.,6.,-31.},false,0);
        const auto right=record("-right",shaft,{0.,6.,-31.},false,aircraft.engine_count-1);
        require(left.left>left.right && right.right>right.left,"motor bearing did not follow its mount");
        require(intake>comb(left,shaft) && intake>comb(right,shaft),"installed engine count ignored");
        const auto lost=record("-gone",shaft,{0.,6.,-31.},false,-2);
        require(lost.peak>.005 && std::all_of(lost.samples.end()-sample_rate/2,lost.samples.end(),
            [](Stereo s){return std::abs(s.left)+std::abs(s.right)<2.e-5f;}),"removed fan kept emitting");
        if(output.empty())continue;
        // Controlled listening sweep. Each engine has its own specified
        // N1 input; the mixer never detunes an otherwise equal pair.
        render(scene,tag+"-sweep",[&](int i,Json& p,Observer& ear){
            ear.offset={0.,6.,-31.};
            auto& own=p["own"];
            own["id"]=id;
            const double t=i/60.;
            const double u=saturate((t-.45)/3.75)*saturate((7.94-t)/2.12);
            const double w=u*u*(3.-2.*u);
            for(int j=0;j<aircraft.engine_count;++j){
                const double speed=.39+(.58-.0014*j)*w;
                own["motors"].push_back(Json::array({speed,.4,0.,.62+.335*w,3,
                    590.+3100.*w,1.,8000.+105000.*w,0.,0.,0.,398.+490.*w,2.2,false}));
            }
        },480);
    }
}

void systems(Scene& scene){
    auto motor=[&](const char* name,bool left,bool right,double flow,double core,double diameter){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,.45,-2.};
            auto& body=p["own"];
            body["id"]="MiG-29A";
            for(auto detached:{!left,!right})
                body["motors"].push_back(Json::array({.82,.67,.21,core,3,flow,1.,flow>0.?46000.:0.,0.,0.,0.,550.,diameter,detached}));
        });
    };
    // Identical recorded poses isolate the engine-dependent timbre.
    auto signature=[&](const char* model){
        return render(scene,std::string("jet-")+model,[&](int,Json& p,Observer& eye){
            eye.offset={3.,.45,15.};
            auto& own=p["own"];own["id"]=model;
            own["motors"].push_back(Json::array({.87,.67,0.,.9,3,1460.,1.,46000.,0.,0.,0.,550.,.97,false}));
        });
    };
    auto first=signature("MiG-29A"),other=signature("J-8I");
    require(first.rms()>.0001 && other.rms()>.0001 && !first.same(other),"engine-specific spectral balance lost");
    const auto left=motor("engine-left",true,false,1460.,.9,.97);
    const auto right=motor("engine-right",false,true,1460.,.9,.97);
    const auto coast=motor("engine-windmill",true,false,0.,.9,.97);
    const auto delayed=render(scene,"engine-exterior-delay",[](int,Json& p,Observer& eye){
        eye.offset={102.,0.,0.};
        p["own"]["motors"].push_back(Json::array({.89,.42,0.,.96,3,1750.,1.,35300.}));
    });
    require(delayed.first>=sample_rate*.28 && delayed.first<=sample_rate*.33,
            "stationary exterior engine ignored the sound cone");
    require(left.left>left.right && right.right>right.left && left.rms()>coast.rms() && coast.rms()>0.,"engine source or flow");
    require(!left.same(motor("engine-core",true,false,1460.,.64,.97)),"independent spool ignored");
    require(!left.same(motor("engine-diameter",true,false,1460.,.90,1.57)),"installed engine size ignored");
    require(motor("engine-detached",false,false,1460.,.9,.97).peak==0.,"detached engines left on aircraft");
    const auto torn=render(scene,"engine-cut",[](int i,Json& p,Observer& eye){
        eye.inside=true;
        p["own"]["motors"].push_back(Json::array({.96,.6,.3,.96,3,3100.,1.,52000.}));
        // Older tapes can carry residual spool values on a detached cradle.
        if(i>=38)p["own"]["damage"]=Json::array({{{"id",MotorL},{"detached",true}}});
    },210);
    require(torn.peak>.01 && std::all_of(torn.samples.end()-sample_rate,torn.samples.end(),
        [](const Stereo& s){return std::max(std::abs(s.left),std::abs(s.right))<1.e-5f;}),
        "detached legacy spool continues to radiate from the former mount");
    auto fire=[&](const char* name,double watts,double mist,bool legacy,bool flowing=true){
        return render(scene,name,[&](int,Json& p,Observer&){
            Json section={{"id",3},{"fire",.7},{"heat",1.},{"breach",{-4.,0.,0.}},{"vent",{-5.,0.,0.}}};
            if(!legacy){
                section["burnW"]=watts;section["burnKgS"]=watts/3.e7;
                section["mistKg"]=mist;
            }
            if(flowing && mist>0.)p["state"]["tanks"]=Json::array({{{"wallKgS",mist*1.45},{"wallM2",.0002}}});
            p["own"]["damage"]=Json::array({section});
        });
    };
    const auto cold=fire("mist-cold",0.,.52,false);
    const auto lit=fire("mist-burning",6.e6,.52,false);
    require(cold.rms()>0. && lit.rms()>cold.rms() && lit.metrics.burning_w==6.e6,"combustion power ignored");
    require(fire("mist-none",0.,0.,false).peak==0.,"measured zero overwritten by legacy flag");
    require(fire("mist-static",0.,.52,false,false).peak==0.,"stationary mist hissed without flow");
    require(fire("mist-legacy",0.,0.,true).rms()>.01,"legacy flame missing");
    const auto spill=render(scene,"spill",[](int i,Json& p,Observer&){
        if(i==16){
            auto breakup=event("breakup",88.);
            breakup["seq"]=2;
            p["events"]=Json::array({event("spill",.9),breakup});
        }
    });
    require(spill.rms()>0. && spill.metrics.pressure_pulses==0,"cold fuel release exploded");
}

void local_effects(Scene& scene){
    auto shower=[&](const char* name,double rate,double lateral,bool inside=false){
        return render(scene,name,[&](int,Json& packet,Observer& ear){
            ear.offset={0.,0.,1100.};ear.rain_mm_h=rate;ear.inside=inside;
            packet["state"]["wind"]={0.,lateral,0.};
            packet["state"]["windscreen"]={{"caughtKgM2S",0.}};
        });
    };
    const auto light=shower("eye-drizzle",1.,0.);
    const auto wet=shower("eye-shower",32.,0.);
    const auto east=shower("eye-east",32.,18.);
    const auto west=shower("eye-west",32.,-18.);
    require(shower("eye-clear",0.,0.).peak==0. && light.rms()>0. && wet.rms()>light.rms()
            && wet.first<block && east.left>east.right && west.right>west.left,
            "local rain followed a distant aircraft or lost its approach direction");
    require(shower("eye-inside",32.,0.,true).peak==0.,"outside drops bypassed windscreen catch");
    auto leak=[&](const char* name,double side,double area,double q,double watts,bool twin=false){
        return render(scene,name,[&](int,Json& packet,Observer& ear){
            ear.offset={0.,0.,5.};
            packet["state"]["qbar"]=q;
            Json hit={{"id",WingL},{"openedM2",area},{"breach",{side,0.,0.}},
                      {"vent",{side,0.,0.}},{"burnW",watts},{"burnKgS",watts/jet_fuel_heat_j_kg}};
            auto& damage=packet["own"]["damage"]=Json::array({hit});
            if(twin){
                hit["id"]=WingR;
                hit["vent"]={-side,0.,0.};
                damage.push_back(hit);
            }
        });
    };
    const auto a=leak("breach-left",-7.,.24,17400.,0.);
    const auto b=leak("breach-right",7.,.24,17400.,0.);
    require(a.left>a.right && b.right>b.left && leak("breach-still",7.,.24,0.,0.).peak==0.,
            "torn edge ignored relative flow or breach position");
    const auto pair=leak("fire-pair",-7.,0.,0.,4.e6,true);
    const auto centre=leak("fire-centre",0.,0.,0.,8.e6);
    require(pair.metrics.burning_w==centre.metrics.burning_w && pair.metrics.burning_w==8.e6 &&
            !pair.same(centre) && pair.rms()<1.4*centre.rms(),"vent separation or heat budget lost");
    const auto wreck=[&](const char* name,double watts){
        return render(scene,name,[&](int i,Json& packet,Observer& ear){
            ear.offset={68.,0.,0.};
            packet["own"]["end"]=6;
            packet["wreckage"]=Json::array({{{"id",8},{"owner",0},{"at",position()},
                {"work",1.e7},{"age",i/60.},{"hotGasKg",.14},{"burnW",watts}},
                {{"rangeOnly",true},{"owner",0},{"count",7}}});
        });
    };
    const auto hot=wreck("wreck-burning",3.e6);
    require(wreck("wreck-cooling",0.).peak==0. && hot.metrics.burning_w==3.e6 &&
            hot.first>=int(.18*sample_rate) && hot.first<int(.25*sample_rate) &&
            hot.left>hot.right && hot.metrics.pressure_pulses==0,
            "wreck did not keep its measured fire, path and propagation delay");
    const auto hit=[&](const char* name,Soil soil){
        return render(scene,name,[&](int i,Json& packet,Observer&){
            if(i!=16)return;
            const auto bed=Subsoil::of(soil);
            auto e=event("part_impact");
            e["workJ"]=16000.;
            e["ground"]={{"shear",bed.shear_mps},{"density",bed.density},{"loose",bed.loose}};
            e["resonator"]={{"massKg",17.},{"half",{.48,.05,.26}}};
            packet["events"]=Json::array({e});
        });
    };
    const auto pavement=hit("sheet-pavement",Soil::paved);
    const auto bog=hit("sheet-marsh",Soil::marsh);
    require(pavement.metrics.mode_hz==bog.metrics.mode_hz && pavement.slope>bog.slope*1.05,
            "ground compliance did not filter the metal excitation");
    double prior=0.;
    for(double release:{0.,2.e6,66.88e6}){
        // Follow the decay for the whole audible event. A short, fixed
        // capture truncated large releases near their maximum rumble.
        const int seconds=int(std::ceil(1.+10.*expansion({},release).tail_s));
        const auto burst=render(scene,"expansion-"+std::to_string(int(release)),[&](int i,Json& packet,Observer&){
            if(i!=16 && i!=17)return;
            auto e=event("proximity");
            e["sourceJ"]=release;
            e["workJ"]=0.;
            packet["events"]=Json::array({e});
        },seconds*60);
        require(burst.metrics.pressure_pulses==(release>0.?1u:0u) && (burst.peak>0.)==(release>0.),
                "release without deposited work lost or repeated its pressure wave");
        if(release>0.){
            const auto length=duration90(burst);
            require(length>prior && std::all_of(burst.samples.end()-block,burst.samples.end(),[](Stereo x){
                return std::max(std::abs(x.left),std::abs(x.right))<.001f;
            }),"large release lost its weight or ended before the tail decayed");
            prior=length;
        }
    }
}

void weather(Scene& scene){
    auto air=[&](const char* name,double q,double rain,double shear){
        return render(scene,name,[&](int,Json& p,Observer& listener){
            listener.inside=true;
            p["state"]["qbar"]=q;
            p["state"]["atmosphere"]={{"rain",rain},{"wingWindDelta",shear}};
        });
    };
    const auto calm=air("still-air",0.,0.,0.);
    const auto wind=air("airflow",19200.,0.,0.);
    const auto gust=air("airflow-gust",19200.,0.,12.);
    const auto rain=air("rain",0.,26.,0.);
    require(calm.peak==0. && rain.rms()>0. && wind.rms()>0. && !wind.same(gust),"weather field not audible");
    auto sweep=[&](const char* key,bool dry,bool stopped){
        return render(scene,key,[&](int i,Json& p,Observer& eye){
            eye.inside=true;
            const double phase=stopped?.25:std::fmod(i*.017,1.);
            p["own"]["wipe"]=.5-.5*std::cos(phase*6.28318530718);
            p["state"]["volts"]=stopped?0.:28.;
            p["state"]["windscreen"]={{"wipers",2},{"phase",phase},
                {"water",dry?0.:.011},{"caughtKgM2S",0.}};
        },180);
    };
    const auto blade=sweep("rubber-dry",true,false);
    const auto film=sweep("rubber-wet",false,false);
    const auto held=sweep("motor-stopped",true,true);
    require(blade.rms()>0. && film.rms()>0. && !blade.same(film) && held.peak==0.,
            "windshield wipe did not follow drive, water or voltage");
    const auto thunder=render(scene,"thunder",[](int i,Json& p,Observer& eye){
        eye.offset={60.,0.,0.};
        if(i!=16)return;
        auto flash=event("lightning",1.);
        flash["actor"]=-1;
        p["events"]=Json::array({flash});
        p["lightning"]=Json::array({{{"channel",{position({0.,270.,0.}),position({0.,136.,0.}),position(),position({0.,-70.,0.})}}}});
    },160);
    const double first=(120.5/480.+60./340.)*sample_rate;
    require(thunder.metrics.thunder_sources==3 && std::abs(thunder.first-first)<5. && thunder.rms()>0.,
            "earliest sound did not come from the nearest point of the lit channel");
    require(duration90(thunder)>.5 && thunder.left>thunder.right && thunder.metrics.pressure_pulses==0,
            "discharge lost its distributed tail or became an instantaneous blast");
}

void precipitation(Scene& scene){
    auto pane=[&](const char* name,double rate,Vec wind,double film,bool open=false,bool mist=false){
        Windscreen glass;
        Shower conditions;
        conditions.rain=rate;conditions.stream=wind;conditions.droplets=mist?.0007:0.;
        glass.advance(1./480.,conditions);
        Json flux=Json::array(),panes=Json::array();
        for(const auto& face:glass.faces)flux.push_back(face.rain_flux);
        for(int i=0;i<3;++i)panes.push_back({film,0.});
        return render(scene,name,[&](int,Json& frame,Observer& ear){
            ear.inside=true;ear.offset={};ear.rain_mm_h=rate;ear.surface_m=1.8;
            frame["own"]["canopy"]=open?1.:0.;
            frame["state"]["atmosphere"]={{"rain",rate}};
            frame["state"]["windscreen"]={{"rainKgM2S",flux},{"water",film},{"panes",panes},
                {"caughtKgM2S",glass.faces[0].caught}};
        });
    };
    const auto calm=pane("pane-dry",0.,{},.009);
    const auto cloud=pane("pane-cloud",0.,{0.,0.,94.},.009,false,true);
    const auto drizzle=pane("pane-drizzle",1.,{},.001);
    const auto wet=pane("pane-heavy",32.,{},.001);
    const auto head=pane("pane-headwind",32.,{0.,0.,62.},.001);
    const auto film=pane("pane-film",32.,{0.,0.,62.},.018);
    const auto left=pane("pane-left",32.,{21.,0.,0.},.002);
    const auto right=pane("pane-right",32.,{-21.,0.,0.},.002);
    const auto open=pane("pane-open",32.,{},.001,true);
    require(calm.peak==0. && cloud.peak==0. && drizzle.rms()>0. && wet.rms()>2.*drizzle.rms(),
            "wet glass, cloud water and incoming rain were confused");
    require(head.metrics.rain_glass>wet.metrics.rain_glass && head.rms()>wet.rms() &&
            film.slope<head.slope && film.metrics.rain_glass==head.metrics.rain_glass,
            "rain force or film damping did not follow the pane");
    require(left.left>left.right && right.right>right.left && !open.same(wet),
            "the four pane fluxes did not reach their respective sides");
    require(above(wet,700.).rms()<.78*wet.rms(),"rain collapsed back to one high ringing band");
    auto at=[&](const char* name,double h){
        return render(scene,name,[&](int,Json&,Observer& ear){
            ear.offset={0.,0.,1100.};ear.rain_mm_h=32.;ear.surface_m=h;
        });
    };
    auto ground=at("shower-ground",2.),sky=at("shower-aloft",140.);
    require(ground.metrics.rain_surface>0. && sky.metrics.rain_surface==0. &&
            sky.rms()>0. && ground.rms()>2.*sky.rms(),"ground spray followed aircraft altitude");
}

void lightning(Scene& scene){
    // The closest point is far from the centre of this span. Repeat the
    // visible channel for its whole life, with and without the event row.
    auto strike=[&](const char* name,double range,double breeze,int stride,bool row,bool inside=false,
                    double strength=.73){
        scene.clear();
        Recording result;
        const double emission=.25;
        const double predicted=emission+std::abs(range)/(340.+std::copysign(1.,range)*breeze);
        const auto channel=Json::array({position({0.,770.,0.}),position({0.,-19.,0.})});
        const int frames=int(std::ceil((predicted+3.5)*480./stride));
        for(int i=0;i<=frames;++i){
            auto packet=base(i*stride);
            packet["state"]["wind"]={0.,breeze,0.};
            const double age=i*stride/480.-emission;
            if(age>=0. && age<.24){
                packet["lightning"]=Json::array({{{"id",12},{"age",age},{"excitation",strength},{"channel",channel}}});
                if(row){
                    auto e=event("lightning",strength);
                    e["actor"]=-1;e["fraction"]=0.;
                    packet["events"]=Json::array({e});
                }
            }
            scene.listen(packet.dump(),{{range,0.,0.},{1.,0.,0.},{},inside});
            if(i==0)scene.mix({});else result.capture(scene,sample_rate*stride/480);
        }
        result.report(name);
        if(strength>0.){
            std::cout<<name<<" first arrival error "<<result.first-predicted*sample_rate<<" samples\n";
            require(std::abs(result.first-predicted*sample_rate)<=8. && result.metrics.thunder_sources==1 &&
                    result.metrics.thunder_arrivals==1 && result.metrics.pressure_pulses==0,
                    "missing, early or repeated thunder channel");
        }
        return result;
    };
    const auto near=strike("thunder-near",102.,0.,8,true);
    const auto repeat=strike("thunder-visible",102.,0.,8,false);
    const auto counter=strike("thunder-opposite",-102.,0.,8,true);
    const auto closed=strike("thunder-sealed",102.,0.,8,true,true);
    require(near.same(repeat) && near.left>near.right && counter.left<counter.right &&
            closed.rms()<near.rms() && closed.slope<near.slope,"channel source, side or canopy diverged");
    strike("thunder-wind",102.,23.,4,true);
    strike("thunder-against",102.,-23.,16,true);
    const auto far=strike("thunder-far",7280.,0.,16,true);
    require(far.rms()>0. && far.rms()<near.rms() && far.slope/(far.left+far.right)<
            near.slope/(near.left+near.right),"distant flash vanished or kept a nearby crack");
    require(strike("thunder-unpowered",102.,0.,8,true,false,0.).peak==0.,
            "silent channel produced thunder");
}

// A listening position under a real cell. The world supplies the channel
// and its energy proxy. The microphone and the closed, parked cabin probe
// the same air, without having to wait for a flash at a specific runway.
void storm_recordings(Scene& scene){
    Terrain terrain("data/terrain/strait.acd");
    Mission mission;
    mission.weather=Weather::thunder;mission.seed=3;
    mission.environment_rate=60.;mission.physics_hz=120;
    World world("data/fdm",terrain,mission);
    for(int i=0;i<360 && world.flashes.empty();++i)world.step();
    require(!world.flashes.empty(),"empty storm");
    const auto& bolt=world.flashes.front();
    Json channel=Json::array();
    for(auto p:bolt.channel)channel.push_back({p.lat,p.lon,p.alt});
    Geo point=Vec{310.,0.,-140.}.added_to(bolt.channel.back());
    const double floor=terrain.surface(point.lat,point.lon);
    point.alt=std::max(floor+2.,bolt.channel.back().alt);
    const double at=(bolt.tick+bolt.fraction)/mission.physics_hz;
    // Sample this weather at real-time speed, keeping the charge and
    // geometry that came from the accelerated search above.
    const double epoch=at*mission.environment_rate;
    mission.environment_rate=1.;
    auto record=[&](bool inside){
        Windscreen glass;
        return render(scene,inside?"storm-cabin":"storm-outside",[&](int i,Json& frame,Observer& ear){
            const double age=i/60.-1.;
            const auto local=air_at(mission,point,epoch+age,floor);
            const auto w=local.wind;
            const auto rate=local.weather.rain;
            ear={{},{1.,0.,0.},{},inside,false,rate,point.alt-floor};
            frame["own"]["position"]={point.lat,point.lon,point.alt};
            frame["state"]={{"staticPa",local.pressure_pa},{"airC",local.temperature_c},
                {"humidity",local.humidity},{"soundMps",local.sound_mps},{"agl",point.alt-floor},
                {"wind",{-w.z,w.x,w.y}},{"atmosphere",{{"rain",rate}}}};
            Shower shower;
            shower.stream=w;shower.rain=rate;shower.density=local.density;
            shower.air_c=local.temperature_c;shower.humidity=local.humidity;
            for(int k=0;k<8;++k)glass.advance(1./480.,shower);
            auto& panes=frame["state"]["windscreen"];
            panes["water"]=glass.pane[0].liquid;
            for(const auto& f:glass.faces)panes["rainKgM2S"].push_back(f.rain_flux);
            for(const auto& f:glass.rest)panes["panes"].push_back({f.liquid,f.ice});
            if(age>=0. && age<.24)frame["lightning"]=Json::array({{{"channel",channel},
                {"excitation",bolt.excitation},{"id",bolt.id},{"age",age}}});
            if(i==60)std::cout<<"storm rate "<<rate<<" mm/h AGL "<<point.alt-floor<<" m\n";
        },720);
    };
    const auto outside=record(false),inside=record(true);
    require(outside.metrics.thunder_sources==bolt.channel.size()-1 && outside.metrics.thunder_arrivals>0 &&
            inside.metrics.thunder_arrivals==outside.metrics.thunder_arrivals && !inside.same(outside) &&
            !outside.metrics.dropped && !inside.metrics.dropped,"live discharge or listening paths lost");
}

void equipment(Scene& scene){
    auto circuit=[&](const char* name,double pump,double leak,double generator,double flow,bool inside=true){
        return render(scene,name,[&](int,Json& p,Observer& ear){
            ear.inside=inside;ear.offset=inside?Vec{}:Vec{0.,1.,9.};
            auto& s=p["state"];
            s["volts"]=generator>0.?28.:0.;
            s["electrical"]={{"generatorW",generator},{"loadW",generator}};
            s["pressure"]={.94,.18};
            s["hydraulics"]={{"pumpW",{pump,0.}},{"actuatorW",{0.,0.}},{"leakW",{0.,leak}}};
            p["own"]["flapJets"]=Json::array({{{"kgS",flow},{"speedMS",223.}}});
        },60);
    };
    const auto silent=circuit("circuit-rest",0.,0.,0.,0.);
    const auto pump=circuit("pump-left",3150.,0.,0.,0.);
    const auto leak=circuit("hydraulic-leak",0.,2200.,0.,0.);
    const auto bus=circuit("electrical-cooling",0.,0.,1180.,0.);
    const auto jet=circuit("flap-jet",0.,0.,0.,.91,false);
    require(silent.peak==0. && pump.left>pump.right && leak.right>leak.left &&
            pump.metrics.actuator_w==0. && leak.metrics.actuator_w==0. && bus.rms()>.001 &&
            jet.left>jet.right && jet.first>0,"power, pump, leak or bleed path lost");
    auto alert=[&](const char* label,bool inside,bool monitor,bool powered,Seeker phase=Seeker::tracking,bool radio=false){
        return render(scene,label,[&](int,Json& p,Observer& ear){
            ear.inside=inside;ear.cockpit_feedback=monitor;
            p["state"]={{"powered",powered},{"mode",3},{"signal",radio?0.:.65},{"locked",true},
                {"seeker",int(phase)},{"armed",true},{"weapon",int(radio?Weapon::aim7:Weapon::aim9l)},{"quality",.78}};
        },42);
    };
    const auto cabin=alert("lock-headset",true,false,true);
    require(cabin.rms()>.001 && cabin.same(alert("lock-monitor",false,true,true)) &&
            alert("lock-exterior",false,false,true).peak==0. && alert("lock-off",true,false,false).peak==0.,
            "seeker feedback escaped the headset or ignored power");
    require(alert("lock-preparing",true,false,true,Seeker::preparing).peak==0. &&
            alert("lock-lost",true,false,true,Seeker::lost).peak==0. &&
            alert("lock-radio",true,false,true,Seeker::tracking,true).rms()>.001,
            "instrument signal did not follow its receiver or status");
    int fitted=0;
    for(const auto id:airframe_ids()){
        const auto& model=airframe(id);
        if(model.engine_count==0)continue;
        auto play=[&](bool gone){
            scene.clear();
            Recording r;
            for(int i=0;i<=9;++i){
                auto p=base(i*8);
                p["own"]["id"]=std::string(id);
                for(int k=0;k<model.engine_count;++k){
                    const auto& engine=model.units[k];
                    p["own"]["motors"].push_back({.84,.65,0.,.9,3,1380.,1.,36500.,
                        engine.rpm*.8,17.,0.,551.,1.12,gone});
                }
                scene.listen(p.dump(),{{3.,1.,12.},{1.,0.,0.},{},false});
                if(!i)scene.mix({});else r.capture(scene);
            }
            return r;
        };
        const auto live=play(false);
        require(live.rms()>.001 && live.metrics.dropped==0 && play(true).peak==0.,
                "engine installation remained audible after separation");
        fitted+=model.engine_count;
    }
    std::cout<<"Acoustic mount sweep "<<airframe_ids().size()<<" configurations, "<<fitted<<" engines\n";
}

void contact_flight(Scene& scene,bool rollout=false,bool high=false,bool fixed=false){
    std::unique_ptr<void,decltype(&ac_close)> sim(ac_open("data"),&ac_close);
    require(bool(sim),"flight setup");
    constexpr auto start=R"({"op":"start","config":{"aircraft":"B737-800","scenario":0,"runway":0,"weather":0,"assist":false,"physicsHz":480,"loadout":3,"fuel":0.75,"hour":11,"sandbox":1,"testHeight":26,"testSpeed":142,"testSink":23,"testBank":46,"testPitch":-13}})";
    const std::string name=fixed?"sideline-737":rollout?"rollout-737":high?"contact-737-39m":"contact-737";
    auto setup=Json::parse(start);
    if(high)setup["config"]["testHeight"]=39.;
    std::vector<std::string> packets{ac_request(sim.get(),setup.dump().c_str())};
    int contacts=0;
    double sliding=0.,normal=0.;
    int late_contacts=0;
    const int frames=rollout?1800:output.empty()?128:540;
    for(int i=0;i<frames;++i){
        packets.emplace_back(ac_request(sim.get(),R"({"op":"frame","steps":8,"archive":true,"packedDebris":true})"));
        const auto packet=Json::parse(packets.back());
        require(packet.value("ok",false),"contact flight failed");
        if(packet.at("state").contains("surfaceWork")){
            const auto& meter=packet.at("state").at("surfaceWork");
            const double a=meter.at("slideJ"),b=meter.at("normalJ");
            require(a>=sliding && b>=normal,"contact energy counters ran backwards");
            sliding=a;normal=b;
        }
        for(const auto& e:packet.at("events")){
            const auto key=e.at("key").get<std::string>();
            if(key=="part_impact" && i>180){
                require(e.contains("resonator") && e.value("workJ",0.)>0.,"residual strike lost its own material");
                ++late_contacts;
            }
            if(key!="impact" && key!="scrape")continue;
            if(e.value("workJ",0.)<=0. || !e.contains("resonator") || !e.contains("received"))continue;
            double sum=0.;
            for(const auto& row:e.at("received"))sum+=row.value("workJ",0.);
            require(std::abs(sum-e.at("workJ").get<double>())<.25,"mechanical receipts lost work");
            ++contacts;
        }
    }
    require(contacts>0 && sliding>0. && normal>0.,"no resolved airframe contact");
    std::cout<<"Flight contact slip="<<sliding<<" J normal="<<normal<<" J secondary impacts past 3 s="<<late_contacts<<'\n';
    const auto first=Json::parse(packets.front());
    const auto location=[](const Json& p){
        const auto& a=p.at("own").at("position");
        return Geo{a.at(0),a.at(1),a.at(2)};
    };
    const auto initial=location(first);
    const Frame facing(first.at("own").at("angles").at(2),0.,0.);
    // Microphone on the right of the runway, facing left. It stays
    // fixed in world space through the first contact and later breakup.
    const Vec point=facing.right*35.-facing.back*156.+Vec{0.,3.-double(first.at("state").at("agl")),0.};
    auto play=[&](bool trace){
        scene.clear();
        Recording result;
        int updates=0;
        std::ofstream csv;
        if(trace && !output.empty()){
            fs::create_directories(output);
            csv.open(output/(name+"-state.csv"));
            csv<<"seconds,tas_mps,dynamic_pa,sliding_mps,sliding_w,normal_w,fragment_slide_w,fragment_impacts,"
                 "thermal_w,active_voices,voice_replacements,scheduling_drops\n";
        }
        for(const auto& text:packets){
            const auto packet=Json::parse(text);
            const auto& v=packet.at("own").at("velocity");
            if(fixed)scene.listen(text,{point-Vec::between(initial,location(packet)),-facing.back,{},false});
            else scene.listen(text,{{0.,6.,31.},{1.,0.,0.},{v[0],v[1],v[2]},false});
            if(updates==0)scene.mix({});
            else result.capture(scene);
            if(trace && !output.empty()){
                const auto& m=result.metrics;
                const auto& state=packet.at("state");
                csv<<updates/60.<<','<<state.at("tas")<<','<<state.at("qbar")<<','<<m.slide_speed<<','
                   <<m.sliding_w<<','<<m.normal_w<<','<<m.loose_sliding_w<<','<<m.loose_contacts<<','
                   <<m.burning_w<<','<<m.voices<<','<<m.voice_replacements<<','<<m.dropped<<'\n';
                if(updates%60==0)std::cout<<"instant "<<updates/60<<" s speed="<<state.at("tas")
                    <<" slip="<<m.slide_speed<<" work_per_second="<<m.sliding_w<<" normal_w="<<m.normal_w
                    <<" fragments_w="<<m.loose_sliding_w<<" hits="<<m.loose_contacts<<" voices="<<m.voices<<'\n';
            }
            ++updates;
        }
        return result;
    };
    const auto original=play(true);
    const auto replay=play(false);
    original.report(name);
    require(original.same(replay) && original.metrics.contacts>0 && original.rms()>.001,"contact replay mismatch");
    require(original.metrics.dropped==0,"commands lost in contact flight");
    if(fixed){
        require(original.received>0. && replay.received==original.received,"lost sideline rubbing work on replay");
        std::cout<<"Runway edge microphone received "<<original.received<<" J of contact drive\n";
    }
}

Recording from_recording(Scene& scene,const fs::path& path,std::string& model){
    std::ifstream input(path);
    require(input.good(),"cannot open generated packet sequence");
    scene.clear();
    Recording result;
    std::string line;
    int last=-1;
    while(std::getline(input,line)){
        if(line.empty())continue;
        const auto packet=Json::parse(line);
        const auto& own=packet.at("own");
        const auto& v=own.at("velocity");
        const auto& type=airframe(own.at("id").get<std::string>());
        if(model.empty())model=type.id;
        require(model==type.id,"unexpected aircraft change");
        const int tick=packet.at("tick").get<int>();
        const int hz=packet.at("hz").get<int>();
        require(tick>=0 && tick>last && hz>0 && (last>=0 || tick==0),"discontinuous record");
        Observer listener{{0.,6.,31.},{1.,0.,0.},{v[0],v[1],v[2]},false};
        if(type.player){listener.inside=true;listener.offset=type.eye;}
        scene.listen(line,listener);
        if(last<0)scene.mix({});
        else{
            const int n=int(std::llround(double(tick)*sample_rate/hz)-std::llround(double(last)*sample_rate/hz));
            require(n>0 && n<=sample_rate,"invalid presentation gap");
            result.capture(scene,n);
        }
        last=tick;
    }
    require(!result.samples.empty() && result.peak>.005,"silent record");
    return result;
}
} // namespace

int main(int argc,char** argv){
    try{
        if(argc<2)return 2;
        fs::current_path(argv[1]);
        if(argc>2)output=argv[2];
        Scene scene("data");
        if(argc==4 && std::string_view(argv[3])=="--weapons"){
            weapons(scene);
            return 0;
        }
        if(argc==4 && std::string_view(argv[3])=="--storm"){
            storm_recordings(scene);
            return 0;
        }
        if(argc==4 && (std::string_view(argv[3])=="--rollout" || std::string_view(argv[3])=="--height39")){
            contact_flight(scene,std::string_view(argv[3])=="--rollout",std::string_view(argv[3])=="--height39");
            return 0;
        }
        if(argc==4 && std::string_view(argv[3])=="--weather"){
            local_effects(scene);
            weather(scene);
            precipitation(scene);
            lightning(scene);
            return 0;
        }
        if(argc==4 && std::string_view(argv[3])=="--runway"){
            runway_pass(scene);
            work_intervals(scene);
            contact_flight(scene,false,false,true);
            return 0;
        }
        if(argc==5){
            std::string model;
            const auto live=from_recording(scene,argv[3],model);
            const auto replay=from_recording(scene,argv[4],model);
            require(live.same(replay),"restored ACR audio differs from live packet mix");
            replay.report("archive-"+model);
            std::cout<<"Exact stereo sample pairs "<<replay.samples.size()<<"\n";
            return 0;
        }
        if(argc==4 && std::string_view(argv[3])=="--single-spool"){
            single_spool_tones(scene);
            return 0;
        }
        if(argc==4 && std::string_view(argv[3])=="--fans"){
            fan_tones(scene);
            return 0;
        }
        weapons(scene);
        single_spool_tones(scene);
        fan_tones(scene);
        impacts(scene);
        bodies(scene);
        latches(scene);
        plume_tests(scene);
        callback_timing(scene);
        external_tanks(scene);
        propagation(scene);
        mechanisms(scene);
        runway_pass(scene);
        work_intervals(scene);
        systems(scene);
        equipment(scene);
        local_effects(scene);
        weather(scene);
        precipitation(scene);
        lightning(scene);
        contact_flight(scene);
        if(output.empty())contact_flight(scene,false,false,true);
    }catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}
}
