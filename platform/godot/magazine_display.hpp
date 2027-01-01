// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/store_flight.hpp>
#include <memory>
#include <cmath>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/array.hpp>

namespace godot {
// Local display fixture. Uses the game's magazines, cycling order and
// heat balance without constructing a second World or spawning anything.
class FlightMagazine final:public RefCounted {
    GDCLASS(FlightMagazine,RefCounted)
    std::array<aircombat::GunFeed,4> feeds{};
    static constexpr double dt=1./120.;
    uint64_t tick=0;
    double outgoing=0.;
protected:
    static void _bind_methods(){
        ClassDB::bind_method(D_METHOD("configure","aircraft"),&FlightMagazine::configure);
        ClassDB::bind_method(D_METHOD("coupon","index","kind","fixture","light"),&FlightMagazine::coupon);
        ClassDB::bind_method(D_METHOD("advance","steps","trigger","enabled","airflow"),&FlightMagazine::advance);
    }
public:
    Array configure(const String& id){
        const auto& installation=aircombat::gun_mount(id.utf8().get_data());
        feeds=installation.feeds;
        tick=0;outgoing=0.;
        Array rows;
        for(const auto& feed:feeds)if(feed.type){
            const auto& weapon=aircombat::gun_type(feed.type);
            Dictionary item;
            item["title"]=String::utf8(feed.label().data(),feed.label().size());
            item["barrels"]=weapon.barrels;
            const auto delta=feed.half_spacing;
            item["halfSpacing"]=Vector3(delta.x,delta.y,delta.z);
            item["bore"]=weapon.bore_mm;item["count"]=feed.rounds;
            item["mass"]=weapon.projectile_kg;
            item["id"]=feed.type;
            item["roundKind"]=int(weapon.kind);
            item["speedMps"]=weapon.speed_mps;
            item["rpm"]=weapon.rpm;
            item["muzzle"]=Vector3(feed.muzzle.x,feed.muzzle.y,feed.muzzle.z);
            item["support"]=feed.support;
            rows.push_back(item);
        }
        return rows;
    }
    // The handbook uses a virtual pair of material cells, not an
    // aircraft silhouette or an empirical penetration table. These are
    // the very same contact and transport routines used by the world.
    Dictionary coupon(int index,int kind,int fixture,bool light)const{
        using namespace aircombat;
        Dictionary answer;
        if(index<0 || index>=int(feeds.size()) || !feeds[index].type ||
           kind<0 || kind>int(RoundKind::incendiary) || fixture<0 || fixture>2)return answer;
        const int id=feeds[index].type;
        const auto& gun=gun_type(id);
        const auto mode=gun.resolve(RoundKind(kind));
        // One common reference section for every feed. Its material
        // frame is fixed to this exhibit. No aircraft is spawned.
        auto specimen=std::make_unique<Structure>(airframe("F-15C"));
        std::vector<SkinCell> skin;
        Array sheets;
        auto plate=[&](double front,double back){
            SkinCell piece;
            for(int i=0;i<8;++i)
                piece.point[i]={i&1?.75:-.75,i&2?.55:-.55,i&4?back:front};
            piece.fit(Keel);
            skin.push_back(piece);
            sheets.push_back(Vector2(front,back));
        };
        if(fixture>=1)plate(-.64,-.617);
        if(fixture>=2)plate(-.28,.69);
        const Vec axis{0.,0.,1.};
        FlightState still;
        still.static_pressure_pa=101325.;
        still.static_air_c=15.;
        const double speed=gun.speed_mps*(light?.08:1.);
        const auto contact=store_contact(skin,-axis,axis,{},{},0.,false);
        const auto result=receive_store(*specimen,still,0.,skin,contact,Weapon::gun,id,
                              axis,axis*speed,gun.projectile_kg,false,{},{mode});
        const auto& path=result.contact;
        const auto& cloud=result.burst;
        const auto& release=result.round;
        const bool touched=!path.samples.empty();
        const auto incoming=.5*gun.projectile_kg*speed*speed;
        answer["touched"]=touched;
        answer["broken"]=path.fractured;
        answer["mode"]=int(mode);
        answer["sheets"]=sheets;
        answer["speed"]=speed;
        answer["incident"]=incoming;
        answer["remaining"]=touched?path.remaining_j:incoming;
        answer["shell"]=path.shell_j;
        answer["carry"]=path.carried_j;
        answer["reserve"]=release.reserve_j;
        answer["recoil"]=release.recoil_j;
        answer["heat"]=cloud.heat_j;
        answer["outHeat"]=std::max(0.,release.medium.thermal_j-cloud.heat_j);
        answer["dispersed"]=cloud.work;
        answer["air"]=cloud.air_work;
        answer["escaped"]=cloud.escaped;
        const auto start=contact.surface.surface.z;
        const double time=touched?(start+1.)/speed:0.;
        const double stop=touched?start+path.last_m:1.;
        const double exit=std::sqrt(2.*path.remaining_j/gun.projectile_kg);
        answer["entry"]=start;
        answer["entryTime"]=time;
        answer["stop"]=stop;
        answer["openTime"]=time+path.last_s;
        double direct=0.,end=time+path.last_s;
        if(!touched)end=2./speed;
        else if(exit>0.)end+=(1.-stop)/exit;
        Array contacts;
        PackedVector2Array travel;
        travel.push_back(Vector2(0.,-1.));
        auto append=[&](const ContactSample& hit,bool fragment){
            const auto t=time+hit.arrival_s+(fragment?path.last_s:0.);
            end=std::max(end,t);
            Array mark;
            mark.push_back(t);
            mark.push_back(Vector2(hit.point.z,hit.point.x));
            mark.push_back(hit.work);
            mark.push_back(hit.heat_j);
            mark.push_back(fragment);
            mark.push_back(hit.opening);
            contacts.push_back(mark);
        };
        for(const auto& hit:path.samples){
            direct+=hit.work;append(hit,false);
            travel.push_back(Vector2(time+hit.arrival_s,hit.point.z));
        }
        if(touched)travel.push_back(Vector2(time+path.last_s,stop));
        if(!touched || exit>0.)travel.push_back(Vector2(end,1.));
        answer["travel"]=travel;
        for(const auto& hit:cloud.samples)append(hit,true);
        answer["work"]=direct;
        answer["samples"]=contacts;
        answer["time"]=end;
        return answer;
    }
    Dictionary advance(int steps,bool trigger,int enabled,bool airflow){
        Dictionary state;
        if(steps<0 || steps>360)return state;
        PackedVector2Array pulses;
        for(int i=0;i<int(feeds.size());++i)feeds[i].connected=enabled&(1<<i);
        for(int i=0;i<steps;++i){
            for(auto& feed:feeds)if(feed.type)feed.cool(1.225,airflow?160.:0.,dt);
            if(trigger)for(;;){
                const auto [k,at]=aircombat::next_feed(feeds,dt);
                if(k<0)break;
                auto& feed=feeds[k];
                const auto& round=aircombat::gun_type(feed.type);
                feed.discharge(dt,at);
                outgoing+=round.projectile_kg;
                pulses.push_back(Vector2(real_t(tick*dt+at),real_t(k)));
            }
            aircombat::advance_feeds(feeds,dt);
            ++tick;
        }
        Array samples;
        for(const auto& feed:feeds)if(feed.type){
            Dictionary row;
            row["rounds"]=feed.rounds;row["heat"]=feed.level();
            row["cycle"]=feed.cycling_s;
            row["nextBarrel"]=feed.barrel;
            Array energy;
            for(int i=0;i<aircombat::gun_type(feed.type).barrels;++i)energy.push_back(feed.retained[i]);
            row["barrelJ"]=energy;
            row["inputJ"]=feed.input_j;row["heldJ"]=feed.heat_j;row["outJ"]=feed.released_j;
            samples.push_back(row);
        }
        state["pulses"]=pulses;
        state["feeds"]=samples;
        state["time"]=tick*dt;
        state["outgoingKg"]=outgoing;
        state["period"]=dt;
        return state;
    }
};
} // namespace godot
