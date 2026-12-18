/*
 * Copyright (C) 2026 Lai Shulu
 *
 * This library is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation, version 3 of the License.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this library. If not, see <https://www.gnu.org/licenses/>.
 *
 * Compatibility shim for the ONNX Runtime soname shipped inside ClassIn.
 *
 * ClassIn's ASR decoder is linked against libonnxruntime.so.1.12.0 (symbol
 * version VERS_1.12.0) but calls OrtGetApiBase()->GetApi(14), which the
 * bundled ONNX Runtime 1.12 rejects. This shim keeps the old soname and
 * symbol version while forwarding every call to a newer ONNX Runtime
 * library that supports C API version 14.
 */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>

typedef struct OrtApiBase OrtApiBase;
typedef struct OrtSessionOptions OrtSessionOptions;
typedef struct OrtStatus OrtStatus;

#ifndef ORT_REAL_SONAME
#define ORT_REAL_SONAME "libonnxruntime.so.1.14.1"
#endif

static void *real_handle;
static const OrtApiBase *(*real_get_api_base)(void);
static OrtStatus *(*real_append_cpu_ep)(OrtSessionOptions *, int);

/* Fallback used only when the newer runtime cannot be loaded. It matches the
 * failure mode of the old bundled runtime: a valid API base whose GetApi()
 * returns NULL, so the application can still start without ASR support. */
static const void *stub_get_api(unsigned int version) {
  (void)version;
  return NULL;
}

static const char *stub_get_version(void) {
  return "unavailable";
}

typedef struct {
  const void *(*GetApi)(unsigned int);
  const char *(*GetVersionString)(void);
} OrtApiBaseCompat;

static const OrtApiBaseCompat stub_base = {stub_get_api, stub_get_version};

static void *open_real_library(void) {
  /* The shim has an $ORIGIN run path, so the bare soname resolves next to it
   * inside the AppImage. */
  void *handle = dlopen(ORT_REAL_SONAME, RTLD_NOW | RTLD_LOCAL);
  if (handle) {
    return handle;
  }

  /* Fallback for callers that loaded the shim without an $ORIGIN search path. */
  Dl_info info;
  if (dladdr((void *)&open_real_library, &info) && info.dli_fname) {
    const char *slash = strrchr(info.dli_fname, '/');
    if (slash) {
      char path[PATH_MAX];
      size_t dir_len = (size_t)(slash - info.dli_fname);
      if (dir_len + 1 + strlen(ORT_REAL_SONAME) < sizeof(path)) {
        memcpy(path, info.dli_fname, dir_len);
        path[dir_len] = '/';
        strcpy(path + dir_len + 1, ORT_REAL_SONAME);
        handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
      }
    }
  }
  return handle;
}

static void load_real_library(void) {
  if (real_get_api_base || real_handle) {
    return;
  }
  real_handle = open_real_library();
  if (!real_handle) {
    fprintf(stderr, "classin-appimage-wrapper: could not load %s: %s\n",
            ORT_REAL_SONAME, dlerror());
    return;
  }
  real_get_api_base =
      (const OrtApiBase *(*)(void))dlsym(real_handle, "OrtGetApiBase");
  real_append_cpu_ep =
      (OrtStatus *(*)(OrtSessionOptions *, int))dlsym(
          real_handle, "OrtSessionOptionsAppendExecutionProvider_CPU");
}

const OrtApiBase *OrtGetApiBase(void) {
  load_real_library();
  if (real_get_api_base) {
    return real_get_api_base();
  }
  return (const OrtApiBase *)&stub_base;
}

OrtStatus *OrtSessionOptionsAppendExecutionProvider_CPU(
    OrtSessionOptions *options, int use_arena) {
  load_real_library();
  if (real_append_cpu_ep) {
    return real_append_cpu_ep(options, use_arena);
  }
  return NULL;
}
