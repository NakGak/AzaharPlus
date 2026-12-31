// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#include "audio_core/audioqueue_sink.h"
#include "common/logging/log.h"

namespace AudioCore {

constexpr UInt32 BytesPerFrame = 2 * sizeof(s16);
constexpr UInt32 FramesPerBuffer = 512;

AudioQueueSink::AudioQueueSink() {
    AudioStreamBasicDescription format{};
    format.mSampleRate = native_sample_rate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    format.mBytesPerPacket = BytesPerFrame;
    format.mFramesPerPacket = 1;
    format.mBytesPerFrame = BytesPerFrame;
    format.mChannelsPerFrame = 2;
    format.mBitsPerChannel = 16;

    const OSStatus status =
        AudioQueueNewOutput(&format, &OnBufferDone, this, nullptr, nullptr, 0, &queue);
    if (status != noErr) {
        LOG_CRITICAL(Audio_Sink, "AudioQueueNewOutput failed with {}", status);
        queue = nullptr;
    }
}

AudioQueueSink::~AudioQueueSink() {
    if (queue) {
        // Stops synchronously, so the callback isn't running afterwards. Also frees the buffers.
        AudioQueueStop(queue, true);
        AudioQueueDispose(queue, true);
    }
}

unsigned int AudioQueueSink::GetNativeSampleRate() const {
    return native_sample_rate;
}

void AudioQueueSink::SetCallback(std::function<void(s16*, std::size_t)> cb) {
    callback = std::move(cb);
    if (!queue || buffers[0]) {
        return;
    }
    for (auto& buffer : buffers) {
        if (AudioQueueAllocateBuffer(queue, FramesPerBuffer * BytesPerFrame, &buffer) != noErr) {
            LOG_CRITICAL(Audio_Sink, "Failed to allocate an audio buffer");
            return;
        }
        OnBufferDone(this, queue, buffer);
    }
    if (const OSStatus status = AudioQueueStart(queue, nullptr); status != noErr) {
        LOG_CRITICAL(Audio_Sink, "AudioQueueStart failed with {}", status);
    }
}

void AudioQueueSink::OnBufferDone(void* user_data, AudioQueueRef queue,
                                  AudioQueueBufferRef buffer) {
    const auto* sink = static_cast<AudioQueueSink*>(user_data);
    sink->callback(static_cast<s16*>(buffer->mAudioData), FramesPerBuffer);
    buffer->mAudioDataByteSize = FramesPerBuffer * BytesPerFrame;
    AudioQueueEnqueueBuffer(queue, buffer, 0, nullptr);
}

} // namespace AudioCore
