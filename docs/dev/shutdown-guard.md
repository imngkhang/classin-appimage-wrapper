# Shutdown crash workaround

When the ClassIn window is closed, its CEF integration (`libCefControl.so`) can deliver a paint callback after `QApplication` has already cleared `QCoreApplication::self`. That callback calls `QObject::thread()` on the null pointer and crashes with `SIGSEGV`, leaving a core dump. The AppImage preloads a small `libClassInExitGuard.so` shim that makes null `QObject::thread()` calls safe and drops queued invocations with a null target object, so ClassIn exits cleanly.

The [build_exit_guard.sh](../../buildscripts/build_exit_guard.sh) build script verifies that the bundled `libQt5Core.so.5` exports both intercepted symbols (`_ZNK7QObject6threadEv` and `_ZN11QMetaObject16invokeMethodImpl...`, both with the `Qt_5` symbol version) and aborts if a future ClassIn release changes the Qt version or ABI. The guard is compiled for the target architecture; the symbol names are identical on x86_64 and aarch64.

The shutdown guard library ([guard/classin_exit_guard.c](../../guard/classin_exit_guard.c), installed as `libClassInExitGuard.so`) is licensed under **LGPL-3.0-only**; see [LICENSE.LGPL3](../../LICENSE.LGPL3).
