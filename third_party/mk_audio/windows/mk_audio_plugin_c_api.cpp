#include "include/mk_audio/mk_audio_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

void MkAudioPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  // The bundled libmpv-2.dll is loaded directly by package:media_kit.
  // This plugin exists to download, extract and bundle that library.
}
