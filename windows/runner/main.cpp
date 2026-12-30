#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <algorithm>
#include <cmath>

#include "flutter_window.h"
#include "utils.h"
#include "window_state.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Only one MyCadence window may run at a time. A second start brings the
  // existing window back to the front and exits.
  HANDLE single_instance =
      ::CreateMutexW(nullptr, TRUE, L"Local\\MyCadence.SingleInstance.v1");
  if (single_instance != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr);
    if (existing != nullptr) {
      if (::IsIconic(existing)) {
        ::ShowWindow(existing, SW_RESTORE);
      }
      ::SetForegroundWindow(existing);
    }
    ::CloseHandle(single_instance);
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  const double desired_width = 1480;
  const double desired_height = 920;
  const double min_width = 860;
  const double min_height = 560;
  const double margin = 24;

  // Flutter's Win32Window::Create expects logical pixels and applies the
  // monitor DPI scale itself. GetMonitorInfo returns physical pixels for this
  // per-monitor-DPI-aware process, so convert the work area to logical pixels
  // first to avoid scaling the window twice on high-DPI displays.
  HMONITOR monitor =
      ::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  MONITORINFO monitor_info = {};
  monitor_info.cbSize = sizeof(monitor_info);
  RECT work_area = {0, 0, 1920, 1080};
  if (::GetMonitorInfo(monitor, &monitor_info)) {
    work_area = monitor_info.rcWork;
  }
  const double work_left = work_area.left / scale;
  const double work_top = work_area.top / scale;
  const double work_width = (work_area.right - work_area.left) / scale;
  const double work_height = (work_area.bottom - work_area.top) / scale;

  const double width =
      (std::min)((std::min)(desired_width, (std::max)(min_width, work_width - margin)),
                 work_width);
  const double height =
      (std::min)((std::min)(desired_height, (std::max)(min_height, work_height - margin)),
                 work_height);
  const int x = static_cast<int>(work_left + (work_width - width) / 2);
  const int y = static_cast<int>(work_top + (work_height - height) / 2);

  // Restore the size and position of the last run when they are still valid.
  int start_x = x;
  int start_y = y;
  unsigned int start_width = static_cast<unsigned int>(width);
  unsigned int start_height = static_cast<unsigned int>(height);
  const window_state::SavedPlacement saved = window_state::Load();
  if (saved.valid) {
    const POINT center = {
        static_cast<LONG>((saved.rect.left + saved.rect.right) / 2),
        static_cast<LONG>((saved.rect.top + saved.rect.bottom) / 2)};
    HMONITOR saved_monitor =
        ::MonitorFromPoint(center, MONITOR_DEFAULTTOPRIMARY);
    const double saved_scale =
        FlutterDesktopGetDpiForMonitor(saved_monitor) / 96.0;
    if (saved_scale > 0.1) {
      const int saved_width = static_cast<int>(
          std::lround((saved.rect.right - saved.rect.left) / saved_scale));
      const int saved_height = static_cast<int>(
          std::lround((saved.rect.bottom - saved.rect.top) / saved_scale));
      start_x = static_cast<int>(std::lround(saved.rect.left / saved_scale));
      start_y = static_cast<int>(std::lround(saved.rect.top / saved_scale));
      start_width = static_cast<unsigned int>((std::max)(saved_width, 400));
      start_height = static_cast<unsigned int>((std::max)(saved_height, 300));
    }
  }

  Win32Window::Point origin(start_x, start_y);
  Win32Window::Size size(start_width, start_height);
  if (!window.Create(L"MyCadence - Music player", origin, size)) {
    if (single_instance != nullptr) ::CloseHandle(single_instance);
    return EXIT_FAILURE;
  }
  window.SetStartMaximized(saved.valid && saved.maximized);
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (single_instance != nullptr) ::CloseHandle(single_instance);
  return EXIT_SUCCESS;
}
