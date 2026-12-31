// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#pragma once

#include <cstdint>
#include <string>
#include <vector>

/// Connects the libretro core and the iOS app to an Azahar multiplayer room, so that they can play
/// with the desktop and Android frontends. The details are stored in "room.ini" in the user
/// directory, because libretro core options have no text entry.
namespace LibRetro::Room {

struct Config {
    std::string address;
    std::uint16_t port = 24872;
    std::string nickname;
    std::string password;
};

struct Member {
    std::string nickname;
    std::string game;
};

struct Status {
    bool connected = false;
    bool hosting = false;
    std::string room_name;
    std::uint32_t member_slots = 0;
    std::vector<Member> members;
    std::vector<std::string> chat;
    /// Changes whenever any of the other fields may have changed.
    std::uint64_t revision = 0;
};

/// Creates the network objects. Must be called before a title is loaded.
void Init();

/// Leaves the room and destroys the network objects.
void Shutdown();

/// Selects the language of the messages. English is the default.
void SetKorean(bool korean);

/// Reads room.ini. Missing values keep their defaults and the nickname is never empty.
Config LoadConfig();
void SaveConfig(const Config& config);

/// Joins a room. Blocks until the server answers or times out, so don't call it from a UI thread.
/// Returns an empty string on success, or a message for the user.
std::string Join(const Config& config);

/// Hosts a room on this device and joins it. Blocks like Join() and ignores the address.
std::string Create(const Config& config, const std::string& room_name, std::uint32_t max_members);

/// Joins the room of room.ini if the core option is enabled. A failure doesn't prevent offline play.
/// Only available in the libretro core.
void JoinIfEnabled();

/// Leaves the current room, if any, and closes it if it is hosted here.
void Leave();

void SendChat(const std::string& message);

bool IsConnected();
Status GetStatus();

/// Shows the messages queued by the network thread. Must be called from the frontend's thread.
/// Only available in the libretro core.
void ShowPendingMessages();

} // namespace LibRetro::Room
