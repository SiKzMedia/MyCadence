#ifndef RUNNER_AUDIO_LEVEL_MONITOR_H_
#define RUNNER_AUDIO_LEVEL_MONITOR_H_

#include <windows.h>
#include <mmreg.h>

#include <vector>

struct IMMDeviceEnumerator;
struct IMMDevice;
struct IAudioClient;
struct IAudioCaptureClient;

// One short analysis window of the audio output.
struct AudioLevelFrame {
  // RMS of the full band, from 0 to 1.
  double level = 0.0;
  // RMS of the low band below about 140 Hz, from 0 to 1.
  double bass = 0.0;
};

// Captures the default Windows audio output in loopback mode and turns it
// into short level windows. It runs on the UI thread and is polled by a timer,
// so no extra thread or synchronization is needed.
class AudioLevelMonitor {
 public:
  AudioLevelMonitor() = default;
  ~AudioLevelMonitor();

  AudioLevelMonitor(const AudioLevelMonitor&) = delete;
  AudioLevelMonitor& operator=(const AudioLevelMonitor&) = delete;

  // Starts capturing. Returns false when no usable output device exists.
  bool Start();
  void Stop();
  bool active() const { return client_ != nullptr; }

  // Reads the available audio and appends complete analysis windows.
  // Returns false when the device was lost and the monitor stopped.
  bool Poll(std::vector<AudioLevelFrame>* frames);

 private:
  void Release();

  IMMDeviceEnumerator* enumerator_ = nullptr;
  IMMDevice* device_ = nullptr;
  IAudioClient* client_ = nullptr;
  IAudioCaptureClient* capture_ = nullptr;
  WAVEFORMATEX* format_ = nullptr;
  bool started_ = false;

  UINT32 sample_rate_ = 0;
  UINT32 channels_ = 0;
  UINT32 block_align_ = 0;
  UINT32 bytes_per_sample_ = 0;
  bool is_float_ = false;
  UINT32 window_samples_ = 1;

  double low1_ = 0.0;
  double low2_ = 0.0;
  double low_alpha_ = 0.0;
  double sum_all_ = 0.0;
  double sum_bass_ = 0.0;
  UINT32 window_fill_ = 0;
};

#endif  // RUNNER_AUDIO_LEVEL_MONITOR_H_
