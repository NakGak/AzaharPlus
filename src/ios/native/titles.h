// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#pragma once

#include <functional>
#include <string>
#include <vector>
#include "common/common_types.h"
#include "core/hle/service/am/am.h"

/// Titles on the emulated SD card, which are installed from CIA files.
namespace Titles {

enum class Kind { Unknown, Game, Update, AddOn };

/// Returns the ID of an application's update or add-on content.
u64 GetRelatedId(u64 game_id, Kind kind);

/// Returns the files of the installed games. They can be started like any other game file.
std::vector<std::string> ListGames();

bool IsInstalled(u64 title_id);

/// Returns something like "v7168", or nothing if the title isn't installed.
std::string GetVersion(u64 title_id);

/// Returns what a CIA file contains. Bundles and compressed files are unknown.
Kind GetKind(const std::string& path);

/// Blocks until the installation has ended. No game may be running. The progress goes from 0 to 1.
Service::AM::InstallStatus Install(const std::string& path, std::function<void(double)> progress);

/// Keeps the save data.
bool Uninstall(u64 title_id);

/// Returns the directory with the save data of a game. It exists once the game has created it.
std::string GetSaveDirectory(u64 title_id);

} // namespace Titles
