/*
 * This file is part of the ClassIn AppImage wrapper.
 * Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
 *
 * Shutdown workaround for ClassIn's CEF integration (libCefControl.so).
 *
 * When the window is closed while CEF is still delivering paint callbacks,
 * libCefControl.so's QueueMainTask() calls QObject::thread() on
 * QCoreApplication::self after QApplication has already cleared it. Qt's
 * QObject::thread() does not accept a null this pointer, so the process
 * crashes with SIGSEGV in the CEF browser thread during shutdown.
 *
 * This LD_PRELOAD shim makes QObject::thread() return NULL for a null object
 * and drops queued invocations whose target QObject is NULL. Valid calls are
 * forwarded to the real Qt implementation.
 */

#define _GNU_SOURCE
#include <dlfcn.h>

void *classin_qobject_thread(const void *self)
    __asm__("_ZNK7QObject6threadEv");
void *classin_qobject_thread(const void *self) {
  static void *(*real)(const void *);
  if (!self) {
    return 0;
  }
  if (!real) {
    real = (void *(*)(const void *))dlsym(RTLD_NEXT, "_ZNK7QObject6threadEv");
  }
  return real ? real(self) : 0;
}

void classin_qmetaobject_invoke_method_impl(void *object, void *slot,
                                            int connection_type, void *ret)
    __asm__("_ZN11QMetaObject16invokeMethodImplEP7QObject"
            "PN9QtPrivate15QSlotObjectBaseEN2Qt14ConnectionTypeEPv");
void classin_qmetaobject_invoke_method_impl(void *object, void *slot,
                                            int connection_type, void *ret) {
  static void (*real)(void *, void *, int, void *);
  if (!object) {
    return;
  }
  if (!real) {
    real = (void (*)(void *, void *, int, void *))dlsym(
        RTLD_NEXT,
        "_ZN11QMetaObject16invokeMethodImplEP7QObject"
        "PN9QtPrivate15QSlotObjectBaseEN2Qt14ConnectionTypeEPv");
  }
  if (real) {
    real(object, slot, connection_type, ret);
  }
}
