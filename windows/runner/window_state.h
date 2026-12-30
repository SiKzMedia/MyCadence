#ifndef RUNNER_WINDOW_STATE_H_
#define RUNNER_WINDOW_STATE_H_

#include <windows.h>

#include <string>

// Remembers the window size and position between runs.
namespace window_state {

struct SavedPlacement {
  bool valid = false;

  // Normal (restored) window rectangle in physical pixels.
  RECT rect = {0, 0, 0, 0};
  bool maximized = false;
};

// Reads `%APPDATA%\de.mycadence\MyCadence\window.ini`, or the file of builds
// named "Rille" (`%APPDATA%\de.rille\Rille\window.ini`) when the new file is
// missing. The result is invalid when the file is missing, broken or the saved
// rectangle is off every monitor.
SavedPlacement Load();

// Writes the current placement. A minimized window keeps its old entry.
void Save(HWND hwnd);

// Full path of the state file; also creates its folder.
std::wstring StateFilePath();

}  // namespace window_state

#endif  // RUNNER_WINDOW_STATE_H_
