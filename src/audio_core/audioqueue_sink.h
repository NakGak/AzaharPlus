// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#pragma once

#include <array>
#include <cstddef>
#include <functional>
#include <AudioToolbox/AudioToolbox.h>
#include "audio_core/audio_types.h"
#include "audio_core/sink.h"

namespace AudioCore {

/// Plays audio with AudioQueue, which is available on every Apple system.
class AudioQueueSink final : public Sink {
public:
    AudioQueueSink();
    ~AudioQueueSink() override;

    unsigned int GetNativeSampleRate() const override;
    void SetCallback(std::function<void(s16*, std::size_t)> cb) override;

private:
    static void OnBufferDone(void* user_data, AudioQueueRef queue, AudioQueueBufferRef buffer);

    AudioQueueRef queue{};
    std::array<AudioQueueBufferRef, 3> buffers{};
    std::function<void(s16*, std::size_t)> callback;
};

} // namespace AudioCore
