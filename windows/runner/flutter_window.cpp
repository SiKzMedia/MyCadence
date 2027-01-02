#include "flutter_window.h"

#include <flutter_windows.h>
#include <shellapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Storage.h>

#include <chrono>
#include <cmath>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "window_state.h"

namespace {

// Custom window messages sent to the UI thread.
constexpr UINT kSmtcMessage = WM_APP + 1;
constexpr UINT kTrayMessage = WM_APP + 2;

// Timer id for polling the loopback audio capture.
constexpr UINT_PTR kAudioTimerId = 1;

// Ids passed in wParam of kSmtcMessage.
constexpr int kSmtcToggle = 1;
constexpr int kSmtcNext = 2;
constexpr int kSmtcPrevious = 3;
constexpr int kSmtcStop = 4;

// Tray icon id and context menu commands.
constexpr UINT kTrayId = 1;
constexpr UINT kTrayShow = 1;
constexpr UINT kTrayToggle = 2;
constexpr UINT kTrayNext = 3;
constexpr UINT kTrayPrevious = 4;
constexpr UINT kTrayQuit = 5;

std::wstring Utf8ToWide(const std::string& value) {
  if (value.empty()) return std::wstring();
  const int size = ::MultiByteToWideChar(CP_UTF8, 0, value.data(),
                                         static_cast<int>(value.size()),
                                         nullptr, 0);
  if (size <= 0) return std::wstring();
  std::wstring result(static_cast<size_t>(size), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, value.data(),
                        static_cast<int>(value.size()), result.data(), size);
  return result;
}

std::string WideToUtf8(const std::wstring& value) {
  if (value.empty()) return std::string();
  const int size =
      ::WideCharToMultiByte(CP_UTF8, 0, value.data(),
                            static_cast<int>(value.size()), nullptr, 0,
                            nullptr, nullptr);
  if (size <= 0) return std::string();
  std::string result(static_cast<size_t>(size), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, value.data(),
                        static_cast<int>(value.size()), result.data(), size,
                        nullptr, nullptr);
  return result;
}

const flutter::EncodableValue* FindArg(const flutter::EncodableMap& args,
                                       const char* key) {
  const auto it = args.find(flutter::EncodableValue(std::string(key)));
  if (it == args.end()) return nullptr;
  return &it->second;
}

std::string StringArg(const flutter::EncodableMap& args, const char* key) {
  const auto* value = FindArg(args, key);
  if (value == nullptr) return std::string();
  const auto* text = std::get_if<std::string>(value);
  return text == nullptr ? std::string() : *text;
}

bool BoolArg(const flutter::EncodableMap& args, const char* key) {
  const auto* value = FindArg(args, key);
  if (value == nullptr) return false;
  const auto* flag = std::get_if<bool>(value);
  return flag != nullptr && *flag;
}

int64_t IntArg(const flutter::EncodableMap& args, const char* key) {
  const auto* value = FindArg(args, key);
  if (value == nullptr) return 0;
  if (const auto* value32 = std::get_if<int32_t>(value)) return *value32;
  if (const auto* value64 = std::get_if<int64_t>(value)) return *value64;
  return 0;
}

double DoubleArg(const flutter::EncodableMap& args, const char* key,
                 double fallback) {
  const auto* value = FindArg(args, key);
  if (value == nullptr) return fallback;
  if (const auto* number = std::get_if<double>(value)) return *number;
  if (const auto* value32 = std::get_if<int32_t>(value)) {
    return static_cast<double>(*value32);
  }
  if (const auto* value64 = std::get_if<int64_t>(value)) {
    return static_cast<double>(*value64);
  }
  return fallback;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "mycadence/windows",
          &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "updateMediaControls") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          if (args != nullptr) UpdateMediaControls(*args);
          result->Success();
        } else if (call.method_name() == "clearMediaControls") {
          ClearMediaControls();
          result->Success();
        } else if (call.method_name() == "setMiniMode") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          if (args != nullptr) {
            SetMiniMode(BoolArg(*args, "enabled"), DoubleArg(*args, "width", 470.0),
                        DoubleArg(*args, "height", 140.0));
          }
          result->Success();
        } else if (call.method_name() == "setLanguage") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          SetLanguage(args != nullptr ? StringArg(*args, "language") : "en");
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "mycadence/audio",
          &flutter::StandardMethodCodec::GetInstance());
  audio_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "startAudioLevelMonitor") {
          StartAudioMonitor();
          result->Success();
        } else if (call.method_name() == "stopAudioLevelMonitor") {
          StopAudioMonitor();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  InitSystemMediaControls();
  InitTrayIcon();
  ::DragAcceptFiles(GetHandle(), TRUE);

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    this->Show();
    if (start_maximized_) {
      ::ShowWindow(this->GetHandle(), SW_SHOWMAXIMIZED);
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  StopAudioMonitor();
  audio_channel_.reset();
  RemoveTrayIcon();
  if (smtc_ready_) {
    try {
      if (smtc_token_valid_) smtc_.ButtonPressed(smtc_button_token_);
      smtc_.IsEnabled(false);
    } catch (...) {
      // The system media controls are already gone.
    }
    smtc_token_valid_ = false;
    smtc_ready_ = false;
    smtc_ = nullptr;
  }
  channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::StartAudioMonitor() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || audio_monitor_.active()) return;
  if (!audio_monitor_.Start()) return;
  if (::SetTimer(hwnd, kAudioTimerId, 30, nullptr) == 0) {
    audio_monitor_.Stop();
  }
}

void FlutterWindow::StopAudioMonitor() {
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) ::KillTimer(hwnd, kAudioTimerId);
  audio_monitor_.Stop();
}

void FlutterWindow::PollAudioMonitor() {
  if (!audio_channel_ || !audio_monitor_.active()) return;
  std::vector<AudioLevelFrame> frames;
  if (!audio_monitor_.Poll(&frames)) {
    StopAudioMonitor();
    return;
  }
  for (const AudioLevelFrame& frame : frames) {
    flutter::EncodableMap args;
    args[flutter::EncodableValue(std::string("level"))] =
        flutter::EncodableValue(frame.level);
    args[flutter::EncodableValue(std::string("bass"))] =
        flutter::EncodableValue(frame.bass);
    audio_channel_->InvokeMethod(
        "onAudioLevel",
        std::make_unique<flutter::EncodableValue>(flutter::EncodableValue(args)));
  }
}

void FlutterWindow::InitTrayIcon() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = hwnd;
  data.uID = kTrayId;
  data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  data.uCallbackMessage = kTrayMessage;
  tray_icon_ = static_cast<HICON>(
      ::LoadImageW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON),
                   IMAGE_ICON, ::GetSystemMetrics(SM_CXSMICON),
                   ::GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR));
  tray_icon_owned_ = tray_icon_ != nullptr;
  if (tray_icon_ == nullptr) {
    tray_icon_ = ::LoadIconW(nullptr, IDI_APPLICATION);
  }
  data.hIcon = tray_icon_;
  ::lstrcpynW(data.szTip, L"MyCadence", ARRAYSIZE(data.szTip));
  tray_added_ = ::Shell_NotifyIconW(NIM_ADD, &data) != FALSE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (tray_added_) {
    HWND hwnd = GetHandle();
    if (hwnd != nullptr) {
      NOTIFYICONDATAW data = {};
      data.cbSize = sizeof(data);
      data.hWnd = hwnd;
      data.uID = kTrayId;
      ::Shell_NotifyIconW(NIM_DELETE, &data);
    }
    tray_added_ = false;
  }
  if (tray_icon_owned_ && tray_icon_ != nullptr) {
    ::DestroyIcon(tray_icon_);
  }
  tray_icon_ = nullptr;
  tray_icon_owned_ = false;
}

void FlutterWindow::ShowMainWindow() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  if (!mini_mode_ && ::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd);
}

const wchar_t* FlutterWindow::Localized(const wchar_t* en,
                                        const wchar_t* de,
                                        const wchar_t* cs,
                                        const wchar_t* es,
                                        const wchar_t* it,
                                        const wchar_t* fr) const {
  if (language_ == "de") return de;
  if (language_ == "cs") return cs;
  if (language_ == "es") return es;
  if (language_ == "it") return it;
  if (language_ == "fr") return fr;
  return en;
}

void FlutterWindow::SetLanguage(const std::string& language) {
  language_ = language;
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::SetWindowTextW(
        hwnd,
        Localized(L"MyCadence - Music player",
                  L"MyCadence - Offline-Musikplayer",
                  L"MyCadence - Offline p\u0159ehr\u00e1va\u010d hudby",
                  L"MyCadence - Reproductor de m\u00fasica sin conexi\u00f3n",
                  L"MyCadence - Lettore musicale offline",
                  L"MyCadence - Lecteur de musique hors ligne"));
  }
}

void FlutterWindow::ShowTrayMenu() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) return;
  ::AppendMenuW(menu, MF_STRING, kTrayShow,
                Localized(L"Show MyCadence", L"MyCadence anzeigen",
                          L"Zobrazit MyCadence", L"Mostrar MyCadence",
                          L"Mostra MyCadence", L"Afficher MyCadence"));
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kTrayToggle,
                Localized(L"Play / Pause", L"Abspielen / Pause",
                          L"P\u0159ehr\u00e1t / Pozastavit",
                          L"Reproducir / Pausa", L"Riproduci / Pausa",
                          L"Lire / Pause"));
  ::AppendMenuW(menu, MF_STRING, kTrayNext,
                Localized(L"Next", L"Weiter", L"Dal\u0161\u00ed", L"Siguiente",
                          L"Successivo", L"Suivant"));
  ::AppendMenuW(menu, MF_STRING, kTrayPrevious,
                Localized(L"Previous", L"Zur\u00fcck", L"P\u0159edchoz\u00ed",
                          L"Anterior", L"Precedente", L"Pr\u00e9c\u00e9dent"));
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kTrayQuit,
                Localized(L"Quit", L"Beenden", L"Ukon\u010dit", L"Salir",
                          L"Esci", L"Quitter"));
  POINT cursor = {};
  ::GetCursorPos(&cursor);
  // Required so the menu closes when the user clicks somewhere else.
  ::SetForegroundWindow(hwnd);
  const UINT command = static_cast<UINT>(::TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_BOTTOMALIGN, cursor.x,
      cursor.y, 0, hwnd, nullptr));
  ::DestroyMenu(menu);
  ::PostMessageW(hwnd, WM_NULL, 0, 0);
  switch (command) {
    case kTrayShow:
      ShowMainWindow();
      break;
    case kTrayToggle:
      SendMediaButton("toggle");
      break;
    case kTrayNext:
      SendMediaButton("next");
      break;
    case kTrayPrevious:
      SendMediaButton("previous");
      break;
    case kTrayQuit:
      ::PostMessageW(hwnd, WM_CLOSE, 0, 0);
      break;
    default:
      break;
  }
}

void FlutterWindow::SetMiniMode(bool enabled, double width, double height) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  if (enabled) {
    if (!mini_mode_) {
      mini_mode_ = true;
      // Save the normal placement (rect + maximized state) before shrinking,
      // so coming back and closing the app keep the real window size.
      mini_saved_placement_ = {};
      mini_saved_placement_.length = sizeof(WINDOWPLACEMENT);
      if (!::GetWindowPlacement(hwnd, &mini_saved_placement_)) {
        mini_saved_placement_.length = 0;
      }
      if (::IsZoomed(hwnd)) {
        ::ShowWindow(hwnd, SW_RESTORE);
      }
    }
    UINT dpi = FlutterDesktopGetDpiForHWND(hwnd);
    if (dpi == 0) dpi = 96;
    const double scale = dpi / 96.0;
    // Window frame = whole window minus client area, in physical pixels.
    RECT window_rect = {};
    RECT client_rect = {};
    ::GetWindowRect(hwnd, &window_rect);
    ::GetClientRect(hwnd, &client_rect);
    const int frame_width = (window_rect.right - window_rect.left) -
                            (client_rect.right - client_rect.left);
    const int frame_height = (window_rect.bottom - window_rect.top) -
                             (client_rect.bottom - client_rect.top);
    const int client_width =
        static_cast<int>(std::lround((width > 200 ? width : 470.0) * scale));
    const int client_height =
        static_cast<int>(std::lround((height > 80 ? height : 140.0) * scale));
    const int window_width = client_width + (frame_width > 0 ? frame_width : 0);
    const int window_height =
        client_height + (frame_height > 0 ? frame_height : 0);
    MONITORINFO info = {};
    info.cbSize = sizeof(info);
    RECT work = {0, 0, 1280, 720};
    HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    if (monitor != nullptr && ::GetMonitorInfoW(monitor, &info)) {
      work = info.rcWork;
    }
    const int margin = static_cast<int>(std::lround(24 * scale));
    int x = work.right - window_width - margin;
    int y = work.bottom - window_height - margin;
    if (x < work.left) x = work.left;
    if (y < work.top) y = work.top;
    ::SetWindowPos(hwnd, HWND_TOPMOST, x, y, window_width, window_height,
                   SWP_SHOWWINDOW);
  } else {
    if (!mini_mode_) return;
    mini_mode_ = false;
    // Leave the topmost band first, then put the window back where it was.
    ::SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    if (mini_saved_placement_.length == sizeof(WINDOWPLACEMENT)) {
      ::SetWindowPlacement(hwnd, &mini_saved_placement_);
    } else {
      ::SetWindowPos(hwnd, nullptr, 0, 0, 1480, 920, SWP_NOMOVE | SWP_NOACTIVATE);
    }
    mini_saved_placement_ = {};
  }
}

bool FlutterWindow::InitSystemMediaControls() {
  try {
    auto interop = winrt::get_activation_factory<
        winrt::Windows::Media::SystemMediaTransportControls,
        ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(
        GetHandle(),
        winrt::guid_of<winrt::Windows::Media::SystemMediaTransportControls>(),
        winrt::put_abi(smtc_)));
    smtc_.IsEnabled(true);
    smtc_.IsPlayEnabled(true);
    smtc_.IsPauseEnabled(true);
    smtc_.IsStopEnabled(true);
    smtc_.IsNextEnabled(false);
    smtc_.IsPreviousEnabled(false);
    smtc_.PlaybackStatus(
        winrt::Windows::Media::MediaPlaybackStatus::Stopped);
    smtc_button_token_ =
        smtc_.ButtonPressed({this, &FlutterWindow::OnSmtcButtonPressed});
    smtc_token_valid_ = true;
    smtc_ready_ = true;
  } catch (...) {
    // Without the system media controls playback and the rest still work.
    smtc_ready_ = false;
    smtc_token_valid_ = false;
  }
  return smtc_ready_;
}

void FlutterWindow::OnSmtcButtonPressed(
    winrt::Windows::Media::SystemMediaTransportControls const& sender,
    winrt::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs
        const& args) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) return;
  int id = 0;
  switch (args.Button()) {
    case winrt::Windows::Media::SystemMediaTransportControlsButton::Play:
    case winrt::Windows::Media::SystemMediaTransportControlsButton::Pause:
      id = kSmtcToggle;
      break;
    case winrt::Windows::Media::SystemMediaTransportControlsButton::Next:
      id = kSmtcNext;
      break;
    case winrt::Windows::Media::SystemMediaTransportControlsButton::Previous:
      id = kSmtcPrevious;
      break;
    case winrt::Windows::Media::SystemMediaTransportControlsButton::Stop:
      id = kSmtcStop;
      break;
    default:
      break;
  }
  if (id != 0) {
    ::PostMessageW(hwnd, kSmtcMessage, static_cast<WPARAM>(id), 0);
  }
}

void FlutterWindow::UpdateMediaControls(const flutter::EncodableMap& args) {
  if (!smtc_ready_) return;
  try {
    const bool playing = BoolArg(args, "playing");
    const bool can_next = BoolArg(args, "canNext");
    const bool can_previous = BoolArg(args, "canPrevious");
    const std::wstring title = Utf8ToWide(StringArg(args, "title"));
    const std::wstring artist = Utf8ToWide(StringArg(args, "artist"));
    const std::wstring album = Utf8ToWide(StringArg(args, "album"));
    const std::wstring cover = Utf8ToWide(StringArg(args, "coverPath"));
    const int64_t position_ms = IntArg(args, "positionMs");
    const int64_t duration_ms = IntArg(args, "durationMs");

    smtc_.IsNextEnabled(can_next);
    smtc_.IsPreviousEnabled(can_previous);
    smtc_.PlaybackStatus(
        playing ? winrt::Windows::Media::MediaPlaybackStatus::Playing
                : winrt::Windows::Media::MediaPlaybackStatus::Paused);

    // Only replace the display properties (and reload the cover from disk)
    // when the track changes; timeline ticks keep the existing thumbnail.
    const bool track_changed = title != smtc_title_ ||
                               artist != smtc_artist_ ||
                               album != smtc_album_ || cover != smtc_cover_;
    if (track_changed) {
      smtc_title_ = title;
      smtc_artist_ = artist;
      smtc_album_ = album;
      smtc_cover_ = cover;
      auto updater = smtc_.DisplayUpdater();
      updater.Type(winrt::Windows::Media::MediaPlaybackType::Music);
      auto music = updater.MusicProperties();
      music.Title(winrt::hstring(title));
      music.Artist(winrt::hstring(artist));
      music.AlbumTitle(winrt::hstring(album));
      bool has_thumbnail = false;
      if (!cover.empty() &&
          ::GetFileAttributesW(cover.c_str()) != INVALID_FILE_ATTRIBUTES) {
        try {
          auto file =
              winrt::Windows::Storage::StorageFile::GetFileFromPathAsync(
                  winrt::hstring(cover))
                  .get();
          updater.Thumbnail(
              winrt::Windows::Storage::Streams::
                  RandomAccessStreamReference::CreateFromFile(file));
          has_thumbnail = true;
        } catch (...) {
          has_thumbnail = false;
        }
      }
      if (!has_thumbnail) {
        updater.Thumbnail(nullptr);
      }
      updater.Update();
    }

    winrt::Windows::Media::SystemMediaTransportControlsTimelineProperties
        timeline;
    const auto duration = std::chrono::milliseconds(duration_ms > 0 ? duration_ms : 0);
    auto position = std::chrono::milliseconds(position_ms > 0 ? position_ms : 0);
    if (duration.count() > 0 && position > duration) position = duration;
    timeline.StartTime(std::chrono::milliseconds(0));
    timeline.MinSeekTime(std::chrono::milliseconds(0));
    timeline.MaxSeekTime(duration);
    timeline.Position(position);
    timeline.EndTime(duration);
    smtc_.UpdateTimelineProperties(timeline);
  } catch (...) {
    // A failed update must never interrupt playback.
  }
}

void FlutterWindow::ClearMediaControls() {
  if (!smtc_ready_) return;
  try {
    smtc_.DisplayUpdater().ClearAll();
    smtc_title_.clear();
    smtc_artist_.clear();
    smtc_album_.clear();
    smtc_cover_.clear();
    smtc_.IsNextEnabled(false);
    smtc_.IsPreviousEnabled(false);
    smtc_.PlaybackStatus(
        winrt::Windows::Media::MediaPlaybackStatus::Stopped);
  } catch (...) {
    // Nothing to clear.
  }
}

void FlutterWindow::SendMediaButton(const char* button) {
  if (!channel_) return;
  flutter::EncodableMap args;
  args[flutter::EncodableValue(std::string("button"))] =
      flutter::EncodableValue(std::string(button));
  channel_->InvokeMethod(
      "onMediaButton",
      std::make_unique<flutter::EncodableValue>(flutter::EncodableValue(args)));
}

void FlutterWindow::HandleDroppedFiles(HDROP drop) {
  const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  flutter::EncodableList paths;
  for (UINT i = 0; i < count; i++) {
    const UINT length = ::DragQueryFileW(drop, i, nullptr, 0);
    if (length == 0) continue;
    std::wstring buffer(static_cast<size_t>(length) + 1, L'\0');
    const UINT copied =
        ::DragQueryFileW(drop, i, buffer.data(), length + 1);
    if (copied == 0) continue;
    buffer.resize(copied);
    paths.push_back(flutter::EncodableValue(WideToUtf8(buffer)));
  }
  ::DragFinish(drop);
  if (paths.empty() || !channel_) return;
  channel_->InvokeMethod(
      "onPathsDropped",
      std::make_unique<flutter::EncodableValue>(flutter::EncodableValue(paths)));
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_DROPFILES) {
    HandleDroppedFiles(reinterpret_cast<HDROP>(wparam));
    return 0;
  }
  if (message == WM_TIMER &&
      static_cast<UINT_PTR>(wparam) == kAudioTimerId) {
    PollAudioMonitor();
    return 0;
  }
  if (message == kTrayMessage) {
    const UINT mouse = static_cast<UINT>(lparam);
    if (mouse == WM_RBUTTONUP || mouse == WM_CONTEXTMENU) {
      ShowTrayMenu();
    } else if (mouse == WM_LBUTTONDBLCLK) {
      ShowMainWindow();
    }
    return 0;
  }
  if (message == kSmtcMessage) {
    switch (static_cast<int>(wparam)) {
      case kSmtcToggle:
        SendMediaButton("toggle");
        break;
      case kSmtcNext:
        SendMediaButton("next");
        break;
      case kSmtcPrevious:
        SendMediaButton("previous");
        break;
      case kSmtcStop:
        SendMediaButton("stop");
        break;
      default:
        break;
    }
    return 0;
  }
  if (message == WM_CLOSE) {
    // Leave the mini player first so the normal window size is saved.
    if (mini_mode_) SetMiniMode(false, 0, 0);
    window_state::Save(hwnd);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
