// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#ifdef __cplusplus
extern "C" {
#endif
#if defined(_WIN32)
#define AC_API __declspec(dllexport)
#else
#define AC_API __attribute__((visibility("default")))
#endif

// One owner thread per session. UTF-8 strings. Returned data is valid until
// the next call on the same instance. Network access is delegated to the host.
AC_API void* ac_open(const char* data_root);
// The map may live outside the core data. Null or empty keeps ac_open's.
AC_API void* ac_open_with(const char* data_root,const char* terrain_file);
AC_API const char* ac_request(void* session, const char* json);
// Query with a null destination for the instance count. A populated buffer
// contains sixteen floats per visible piece, all relative to the named seat.
AC_API int ac_fragments(void* session,int slot,float* destination,int capacity);
// Local packedDebris requests publish ten doubles per burn site. Values
// are immutable until the next ac_request. Capacity is in doubles.
AC_API int ac_burn_sites(void* session,double* destination,int capacity);
AC_API int ac_skin_field(void* session,int slot,float* destination,int floats);
// Optional split view of an archive packet. Both UTF-8 strings are
// owned by this session and expire on its next request. Null if absent.
AC_API const char* ac_recorded_frame(void* session,const char* input,const char** members);
// IDs in the latest recorded frame, owner first, then visible peers in
// rendering order. Query with a null destination before copying.
AC_API int ac_recorded_slots(void* session,int* destination,int capacity);
AC_API void ac_close(void* session);

#ifdef __cplusplus
}
#endif
