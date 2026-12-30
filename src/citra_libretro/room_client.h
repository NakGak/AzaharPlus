// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#pragma once

namespace Core {
class System;
}

/// Connects the libretro core to an Azahar multiplayer room, so that it can play with the desktop
/// and Android frontends. The libretro frontend has no text entry for core options, so the server
/// details are read from "room.ini" in the user directory.
namespace LibRetro::Room {

/// Creates the network objects. Must be called before a title is loaded.
void Init();

/// Leaves the room and destroys the network objects.
void Shutdown();

/// Joins the room in room.ini if the core option is enabled. Blocks until the server answers or
/// times out. Must be called before the title is loaded, because the emulated console takes its
/// MAC address from the room. A failure is reported to the user and doesn't prevent offline play.
void JoinIfEnabled(Core::System& system);

/// Leaves the current room, if any.
void Leave();

bool IsConnected();

/// Shows the messages queued by the network thread. Must be called from the frontend's thread.
void ShowPendingMessages();

} // namespace LibRetro::Room
