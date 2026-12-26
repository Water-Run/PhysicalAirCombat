// SPDX-License-Identifier: GPL-3.0-or-later
#include <jni.h>
#include <aircombat/interface.h>

extern "C" JNIEXPORT jlong JNICALL
Java_org_aircombat_sim_MainActivity_openCore(JNIEnv* env, jclass, jstring root) {
    const char* path=env->GetStringUTFChars(root,nullptr);
    if(!path)return 0;
    auto* instance=ac_open(path);
    env->ReleaseStringUTFChars(root,path);
    return reinterpret_cast<jlong>(instance);
}

extern "C" JNIEXPORT jstring JNICALL
Java_org_aircombat_sim_MainActivity_exchange(JNIEnv* env,jclass,jlong handle,jstring request) {
    auto* core=reinterpret_cast<void*>(handle);
    const char* utf8=env->GetStringUTFChars(request,nullptr);
    if(!utf8)return nullptr;
    const char* reply=ac_request(core,utf8);
    env->ReleaseStringUTFChars(request,utf8);
    return env->NewStringUTF(reply);
}

extern "C" JNIEXPORT void JNICALL
Java_org_aircombat_sim_MainActivity_destroyCore(JNIEnv*,jclass,jlong handle) {
    ac_close(reinterpret_cast<void*>(handle));
}
