#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>

#include <memory>
#include <string>

#include "audio_level_monitor.h"
#include "win32_window.h"

// A window that hosts a Flutter view and connects it with Windows features:
// system media controls, the tray icon, the mini player and dropped files.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Shows the window maximized once the first frame is ready.
  void SetStartMaximized(bool maximized) { start_maximized_ = maximized; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool InitSystemMediaControls();
  void OnSmtcButtonPressed(
      winrt::Windows::Media::SystemMediaTransportControls const& sender,
      winrt::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs
          const& args);
  void UpdateMediaControls(const flutter::EncodableMap& args);
  void ClearMediaControls();
  void SendMediaButton(const char* button);
  void HandleDroppedFiles(HDROP drop);

  // Tray icon with quick playback controls.
  void InitTrayIcon();
  void RemoveTrayIcon();
  void ShowTrayMenu();
  void ShowMainWindow();

  // Updates window title and tray menu to the selected app language.
  void SetLanguage(const std::string& language);

  // Returns the text for the active language, with English as the fallback.
  const wchar_t* Localized(const wchar_t* en, const wchar_t* de,
                           const wchar_t* cs, const wchar_t* es,
                           const wchar_t* it, const wchar_t* fr) const;

  // Small always-on-top mini player window and back.
  void SetMiniMode(bool enabled, double width, double height);

  // Loopback audio analysis for the now playing pulse.
  void StartAudioMonitor();
  void StopAudioMonitor();
  void PollAudioMonitor();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Channel to the Dart side ("mycadence/windows").
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // Channel to the Dart side ("mycadence/audio") for loopback audio levels.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      audio_channel_;
  AudioLevelMonitor audio_monitor_;

  bool start_maximized_ = false;
  bool smtc_ready_ = false;
  winrt::Windows::Media::SystemMediaTransportControls smtc_{nullptr};
  winrt::event_token smtc_button_token_{};
  bool smtc_token_valid_ = false;
  // Last metadata sent to the system media controls. Timeline updates keep
  // the thumbnail; the display properties are only replaced when a track
  // changes.
  std::wstring smtc_title_;
  std::wstring smtc_artist_;
  std::wstring smtc_album_;
  std::wstring smtc_cover_;

  bool tray_added_ = false;
  HICON tray_icon_ = nullptr;
  bool tray_icon_owned_ = false;
  bool mini_mode_ = false;
  std::string language_ = "en";
  // Saved before the window shrinks: keeps the normal rect and the maximized
  // state, unlike GetWindowRect which would report the maximized frame.
  WINDOWPLACEMENT mini_saved_placement_ = {};
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
