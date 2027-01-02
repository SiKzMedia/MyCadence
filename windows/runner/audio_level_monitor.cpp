#include "audio_level_monitor.h"

#include <audioclient.h>
#include <ksmedia.h>
#include <mmdeviceapi.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr double kBassCutoffHz = 140.0;
constexpr double kPi = 3.14159265358979323846;
constexpr UINT32 kWindowDivisor = 25;  // 25 windows per second (40 ms each).

double ReadSample(const BYTE* bytes, bool is_float, UINT32 bytes_per_sample) {
  if (is_float && bytes_per_sample == 4) {
    float value = 0.0f;
    std::memcpy(&value, bytes, sizeof(value));
    return static_cast<double>(value);
  }
  if (bytes_per_sample == 2) {
    int16_t value = 0;
    std::memcpy(&value, bytes, sizeof(value));
    return static_cast<double>(value) / 32768.0;
  }
  if (bytes_per_sample == 3) {
    int32_t value = static_cast<int32_t>(bytes[0]) |
                    (static_cast<int32_t>(bytes[1]) << 8) |
                    (static_cast<int32_t>(bytes[2]) << 16);
    if ((value & 0x800000) != 0) value |= ~0xFFFFFF;
    return static_cast<double>(value) / 8388608.0;
  }
  if (bytes_per_sample == 4) {
    int32_t value = 0;
    std::memcpy(&value, bytes, sizeof(value));
    return static_cast<double>(value) / 2147483648.0;
  }
  return 0.0;
}

}  // namespace

AudioLevelMonitor::~AudioLevelMonitor() { Release(); }

bool AudioLevelMonitor::Start() {
  if (active()) return true;
  Release();

  if (FAILED(::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&enumerator_)))) {
    Release();
    return false;
  }
  if (FAILED(enumerator_->GetDefaultAudioEndpoint(eRender, eConsole, &device_))) {
    Release();
    return false;
  }
  if (FAILED(device_->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                               reinterpret_cast<void**>(&client_)))) {
    Release();
    return false;
  }
  if (FAILED(client_->GetMixFormat(&format_)) || format_ == nullptr) {
    Release();
    return false;
  }

  sample_rate_ = format_->nSamplesPerSec;
  channels_ = format_->nChannels;
  block_align_ = format_->nBlockAlign;
  bytes_per_sample_ = channels_ > 0 ? block_align_ / channels_ : 0;
  is_float_ = format_->wFormatTag == WAVE_FORMAT_IEEE_FLOAT;
  if (format_->wFormatTag == WAVE_FORMAT_EXTENSIBLE && format_->cbSize >= 22) {
    const auto* extended =
        reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(format_);
    is_float_ = ::IsEqualGUID(extended->SubFormat,
                             KSDATAFORMAT_SUBTYPE_IEEE_FLOAT) != 0;
  }
  const bool pcm_ok = !is_float_ && (bytes_per_sample_ == 2 ||
                                     bytes_per_sample_ == 3 ||
                                     bytes_per_sample_ == 4);
  const bool format_ok =
      sample_rate_ > 0 && channels_ > 0 && channels_ <= 32 &&
      block_align_ > 0 && (pcm_ok || (is_float_ && bytes_per_sample_ == 4));
  if (!format_ok) {
    Release();
    return false;
  }

  HRESULT hr = client_->Initialize(AUDCLNT_SHAREMODE_SHARED,
                                   AUDCLNT_STREAMFLAGS_LOOPBACK, 1000000, 0,
                                   format_, nullptr);
  if (FAILED(hr)) {
    hr = client_->Initialize(AUDCLNT_SHAREMODE_SHARED,
                             AUDCLNT_STREAMFLAGS_LOOPBACK, 0, 0, format_,
                             nullptr);
  }
  if (FAILED(hr)) {
    Release();
    return false;
  }
  if (FAILED(client_->GetService(IID_PPV_ARGS(&capture_)))) {
    Release();
    return false;
  }

  low1_ = 0.0;
  low2_ = 0.0;
  sum_all_ = 0.0;
  sum_bass_ = 0.0;
  window_fill_ = 0;
  low_alpha_ = 1.0 -
               std::exp(-2.0 * kPi * kBassCutoffHz /
                        static_cast<double>(sample_rate_));
  window_samples_ = (std::max<UINT32>)(1, sample_rate_ / kWindowDivisor);

  if (FAILED(client_->Start())) {
    Release();
    return false;
  }
  started_ = true;
  return true;
}

void AudioLevelMonitor::Stop() { Release(); }

void AudioLevelMonitor::Release() {
  if (client_ != nullptr && started_) {
    client_->Stop();
  }
  started_ = false;
  if (capture_ != nullptr) {
    capture_->Release();
    capture_ = nullptr;
  }
  if (client_ != nullptr) {
    client_->Release();
    client_ = nullptr;
  }
  if (format_ != nullptr) {
    ::CoTaskMemFree(format_);
    format_ = nullptr;
  }
  if (device_ != nullptr) {
    device_->Release();
    device_ = nullptr;
  }
  if (enumerator_ != nullptr) {
    enumerator_->Release();
    enumerator_ = nullptr;
  }
  low1_ = 0.0;
  low2_ = 0.0;
  sum_all_ = 0.0;
  sum_bass_ = 0.0;
  window_fill_ = 0;
}

bool AudioLevelMonitor::Poll(std::vector<AudioLevelFrame>* frames) {
  if (capture_ == nullptr || frames == nullptr) return false;

  bool ok = true;
  for (;;) {
    UINT32 packet_frames = 0;
    HRESULT hr = capture_->GetNextPacketSize(&packet_frames);
    if (FAILED(hr)) {
      ok = false;
      break;
    }
    if (packet_frames == 0) break;

    BYTE* data = nullptr;
    UINT32 frames_read = 0;
    DWORD flags = 0;
    hr = capture_->GetBuffer(&data, &frames_read, &flags, nullptr, nullptr);
    if (hr == AUDCLNT_S_BUFFER_EMPTY) break;
    if (FAILED(hr)) {
      ok = false;
      break;
    }

    const bool silent =
        (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data == nullptr;
    for (UINT32 i = 0; i < frames_read; ++i) {
      double mono = 0.0;
      if (!silent) {
        const BYTE* frame =
            data + static_cast<size_t>(i) * static_cast<size_t>(block_align_);
        for (UINT32 channel = 0; channel < channels_; ++channel) {
          mono += ReadSample(
              frame + static_cast<size_t>(channel) * bytes_per_sample_,
              is_float_, bytes_per_sample_);
        }
        mono /= static_cast<double>(channels_);
      }
      // Two cascaded low passes keep the bass band near 140 Hz.
      low1_ += low_alpha_ * (mono - low1_);
      low2_ += low_alpha_ * (low1_ - low2_);
      sum_all_ += mono * mono;
      sum_bass_ += low2_ * low2_;
      ++window_fill_;
      if (window_fill_ >= window_samples_) {
        const double divisor = static_cast<double>(window_fill_);
        AudioLevelFrame result;
        result.level = std::sqrt(sum_all_ / divisor);
        result.bass = std::sqrt(sum_bass_ / divisor);
        frames->push_back(result);
        sum_all_ = 0.0;
        sum_bass_ = 0.0;
        window_fill_ = 0;
      }
    }

    capture_->ReleaseBuffer(frames_read);
    if (frames_read == 0) break;
  }

  if (!ok) {
    Release();
    return false;
  }
  return true;
}
