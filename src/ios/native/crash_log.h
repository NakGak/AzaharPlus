// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#pragma once

#include <string>

namespace CrashLog {

/// Records crashes in crash.txt and the messages of system libraries in stderr.txt. The directory
/// has to end with a slash.
void Install(const std::string& directory);

/// Lets the calling thread report a stack overflow, which needs a separate stack.
void SetUpThread();

} // namespace CrashLog
