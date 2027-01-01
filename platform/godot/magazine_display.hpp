// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/store_flight.hpp>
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
            item["title"]=String::utf8(weapon.label.data(),weapon.label.size());
            item["bore"]=weapon.bore_mm;item["count"]=feed.rounds;
            item["mass"]=weapon.projectile_kg;
            item["muzzle"]=Vector3(feed.muzzle.x,feed.muzzle.y,feed.muzzle.z);
            item["support"]=feed.support;
            rows.push_back(item);
        }
        return rows;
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
