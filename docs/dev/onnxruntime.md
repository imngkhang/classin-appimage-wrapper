# ONNX Runtime compatibility

ClassIn's ASR decoder (`libeeo_asr_decoder.so`) requests ONNX Runtime C API version 14, but ClassIn 6.0.11 ships `libonnxruntime.so.1.12.0`, which only supports C API versions 1 to 12. Without a fix, the application prints `The given version [14] is not supported, only version 1 to 12 is supported in this build.` at startup and the ASR module cannot initialize.

During the build, an outdated bundled ONNX Runtime is replaced with the pinned ONNX Runtime 1.32.0 runtime from the `Microsoft.ML.OnnxRuntime` NuGet package recorded in [onnxruntime.json](../../sources/onnxruntime.json), and a small shim is installed under the original soname (`libonnxruntime.so.1.12.0`). The manifest records both the original soname (`bundled_soname`) and the replacement runtime soname (`replacement_soname`) so other packagers such as Flatpak can locate and install both libraries. The shim keeps the original `VERS_1.12.0` symbol version and forwards `OrtGetApiBase()` to the newer runtime, while the ASR decoder's run path is pointed at the bundled library, so the decoder receives a valid C API version 14 table.

The ONNX Runtime compatibility shim ([ort/ort_compat_shim.c](../../ort/ort_compat_shim.c), installed as `libonnxruntime.so.1.12.0`) is licensed under **LGPL-3.0-only**; see [LICENSE.LGPL3](../../LICENSE.LGPL3).
