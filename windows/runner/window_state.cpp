#include "window_state.h"

#include <shlobj.h>

#include <fstream>
#include <string>

namespace window_state {

namespace {

std::wstring AppDataFolder() {
  std::wstring base;
  PWSTR raw = nullptr;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                       &raw)) &&
      raw != nullptr) {
    base.assign(raw);
    ::CoTaskMemFree(raw);
  } else {
    wchar_t buffer[MAX_PATH];
    const DWORD length = ::GetEnvironmentVariableW(L"APPDATA", buffer, MAX_PATH);
    if (length > 0 && length < MAX_PATH) base.assign(buffer, length);
  }
  return base;
}

// State file written by builds named "Rille"; read when the new file does not
// exist yet so the window keeps its size and position after the rename.
std::wstring LegacyStateFilePath() {
  const std::wstring base = AppDataFolder();
  if (base.empty()) return std::wstring();
  return base + L"\\de.rille\\Rille\\window.ini";
}

}  // namespace

std::wstring StateFilePath() {
  const std::wstring base = AppDataFolder();
  if (base.empty()) return std::wstring();
  const std::wstring vendor_folder = base + L"\\de.mycadence";
  const std::wstring folder = vendor_folder + L"\\MyCadence";
  ::CreateDirectoryW(vendor_folder.c_str(), nullptr);
  ::CreateDirectoryW(folder.c_str(), nullptr);
  return folder + L"\\window.ini";
}

SavedPlacement Load() {
  SavedPlacement saved;
  const std::wstring path = StateFilePath();
  if (path.empty()) return saved;
  std::wifstream file;
  file.open(path);
  if (!file.is_open()) {
    file.clear();
    const std::wstring legacy = LegacyStateFilePath();
    if (!legacy.empty()) file.open(legacy);
  }
  if (!file.is_open()) return saved;

  bool has_left = false;
  bool has_top = false;
  bool has_right = false;
  bool has_bottom = false;
  long left = 0;
  long top = 0;
  long right = 0;
  long bottom = 0;
  int maximized = 0;
  std::wstring line;
  try {
    while (std::getline(file, line)) {
      if (!line.empty() && line.back() == L'\r') line.pop_back();
      const size_t equals = line.find(L'=');
      if (equals == std::wstring::npos) continue;
      const std::wstring key = line.substr(0, equals);
      const std::wstring value = line.substr(equals + 1);
      if (key == L"left") {
        left = std::stol(value);
        has_left = true;
      } else if (key == L"top") {
        top = std::stol(value);
        has_top = true;
      } else if (key == L"right") {
        right = std::stol(value);
        has_right = true;
      } else if (key == L"bottom") {
        bottom = std::stol(value);
        has_bottom = true;
      } else if (key == L"maximized") {
        maximized = std::stoi(value);
      }
    }
  } catch (...) {
    return SavedPlacement{};
  }
  if (!has_left || !has_top || !has_right || !has_bottom) return saved;

  // Plausibility checks in physical pixels: the window must be large enough
  // and show a usable part of itself on a monitor that still exists.
  if (right - left < 400 || bottom - top < 300) return SavedPlacement{};
  RECT rect = {left, top, right, bottom};
  HMONITOR monitor = ::MonitorFromRect(&rect, MONITOR_DEFAULTTONULL);
  if (monitor == nullptr) return SavedPlacement{};
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  if (!::GetMonitorInfoW(monitor, &info)) return SavedPlacement{};
  RECT overlap;
  if (!::IntersectRect(&overlap, &rect, &info.rcWork)) return SavedPlacement{};
  if (overlap.right - overlap.left < 80 || overlap.bottom - overlap.top < 80) {
    return SavedPlacement{};
  }

  saved.rect = rect;
  saved.maximized = maximized != 0;
  saved.valid = true;
  return saved;
}

void Save(HWND hwnd) {
  if (hwnd == nullptr) return;
  WINDOWPLACEMENT placement = {};
  placement.length = sizeof(placement);
  if (!::GetWindowPlacement(hwnd, &placement)) return;
  const UINT show = placement.showCmd;
  if (show == SW_SHOWMINIMIZED || show == SW_SHOWMINNOACTIVE ||
      show == SW_MINIMIZE) {
    // Keep the last visible placement while the window is minimized.
    return;
  }
  const std::wstring path = StateFilePath();
  if (path.empty()) return;
  std::wofstream file(path, std::ios::trunc);
  if (!file.is_open()) return;
  const RECT rect = placement.rcNormalPosition;
  file << L"left=" << rect.left << L"\n"
       << L"top=" << rect.top << L"\n"
       << L"right=" << rect.right << L"\n"
       << L"bottom=" << rect.bottom << L"\n"
       << L"maximized=" << (show == SW_SHOWMAXIMIZED ? 1 : 0) << L"\n";
}

}  // namespace window_state
