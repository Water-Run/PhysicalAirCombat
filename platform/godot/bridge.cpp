// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/interface.h>
#include <aircombat/acoustics.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/ref_counted.hpp>

namespace godot {
// A persistent native instance for each independent world. No file server,
// networking, HTML, JavaScript or browser process participates in simulation.
class FlightRuntime final : public RefCounted {
    GDCLASS(FlightRuntime, RefCounted)
    void* session = nullptr;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("open","data_root"), &FlightRuntime::open);
        ClassDB::bind_method(D_METHOD("exchange","payload"), &FlightRuntime::exchange);
        ClassDB::bind_method(D_METHOD("close"), &FlightRuntime::close);
    }
public:
    bool open(const String& root) {
        close();
        session=ac_open(root.utf8().get_data());
        return session!=nullptr;
    }
    String exchange(const String& message) {
        return String::utf8(ac_request(session,message.utf8().get_data()));
    }
    void close() {
        if (session) ac_close(session);
        session=nullptr;
    }
    ~FlightRuntime() override {close();}
};

class FlightSound final : public RefCounted {
    GDCLASS(FlightSound, RefCounted)
    std::unique_ptr<aircombat::audio::Scene> audio;
    std::vector<aircombat::audio::Stereo> pcm;
    static aircombat::Vec geometry(const Vector3& v){return {v.x,v.y,v.z};}
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("open","data_root"), &FlightSound::open);
        ClassDB::bind_method(D_METHOD("submit","frame","offset","right","velocity","inside"), &FlightSound::submit);
        ClassDB::bind_method(D_METHOD("mix","frames"), &FlightSound::mix);
        ClassDB::bind_method(D_METHOD("clear"), &FlightSound::clear);
    }
public:
    bool open(const String& root) {
        try{
            audio=std::make_unique<aircombat::audio::Scene>(root.utf8().get_data());
            return true;
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return false;}
    }
    bool submit(const String& frame,Vector3 eye,Vector3 right,Vector3 velocity,bool inside) {
        if(!audio)return false;
        try{
            audio->listen(frame.utf8().get_data(),{geometry(eye),geometry(right),geometry(velocity),inside});
            return true;
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return false;}
    }
    PackedVector2Array mix(int32_t frames) {
        PackedVector2Array out;
        if(!audio || frames<1 || frames>16384)return out;
        pcm.resize(frames);
        audio->mix(pcm);
        out.resize(frames);
        auto* dst=out.ptrw();
        for(int i=0;i<frames;++i)dst[i]=Vector2(pcm[i].left,pcm[i].right);
        return out;
    }
    void clear(){if(audio)audio->clear();}
};

static void initialize(ModuleInitializationLevel level) {
    if(level==MODULE_INITIALIZATION_LEVEL_SCENE){
        GDREGISTER_CLASS(FlightRuntime);
        GDREGISTER_CLASS(FlightSound);
    }
}
static void terminate(ModuleInitializationLevel) {}
}

extern "C" GDExtensionBool GDE_EXPORT aircombat_init(
    GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library,
    GDExtensionInitialization* initialization) {
    godot::GDExtensionBinding::InitObject init(get_proc,library,initialization);
    init.register_initializer(godot::initialize);
    init.register_terminator(godot::terminate);
    init.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
