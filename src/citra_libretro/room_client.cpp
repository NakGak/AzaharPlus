// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#include <charconv>
#include <chrono>
#include <mutex>
#include <string>
#include <string_view>
#include <thread>
#include <utility>
#include <vector>
#include <fmt/format.h>

#include "citra_libretro/core_settings.h"
#include "citra_libretro/environment.h"
#include "citra_libretro/room_client.h"
#include "common/file_util.h"
#include "common/logging/log.h"
#include "common/string_util.h"
#include "core/core.h"
#include "core/hle/service/cfg/cfg.h"
#include "network/network.h"

namespace LibRetro::Room {

namespace {

using Network::RoomMember;

constexpr std::chrono::seconds JoinReplyTimeout{5};

constexpr std::string_view DefaultConfig =
    "# Azahar multiplayer room. Enable \"Join Multiplayer Room\" in the core options to use it.\n"
    "# nickname: 3-20 characters (a-z A-Z 0-9 . _ - and space), different for every player.\n"
    "address=\n"
    "port=24872\n"
    "nickname=\n"
    "password=\n";

struct Config {
    std::string address;
    u16 port = Network::DefaultRoomPort;
    std::string nickname;
    std::string password;
};

std::mutex message_mutex;
std::vector<std::string> pending_messages;

RoomMember::CallbackHandle<RoomMember::Error> error_callback;
RoomMember::CallbackHandle<Network::StatusMessageEntry> status_callback;

void QueueMessage(std::string message) {
    LOG_INFO(Network, "{}", message);
    std::scoped_lock lock{message_mutex};
    pending_messages.push_back(std::move(message));
}

const char* DescribeError(RoomMember::Error error) {
    switch (error) {
    case RoomMember::Error::LostConnection:
        return "Connection to the room was lost";
    case RoomMember::Error::HostKicked:
        return "You were kicked from the room";
    case RoomMember::Error::NameCollision:
        return "The nickname is invalid or already in use";
    case RoomMember::Error::MacCollision:
        return "Another player has the same MAC address";
    case RoomMember::Error::ConsoleIdCollision:
        return "Another player has the same console ID";
    case RoomMember::Error::WrongVersion:
        return "The room uses a different network version";
    case RoomMember::Error::WrongPassword:
        return "Wrong room password";
    case RoomMember::Error::CouldNotConnect:
        return "The room server did not respond";
    case RoomMember::Error::RoomIsFull:
        return "The room is full";
    case RoomMember::Error::HostBanned:
        return "You are banned from the room";
    default:
        return "Unknown room error";
    }
}

std::string GetConfigPath() {
    return FileUtil::GetUserPath(FileUtil::UserPath::UserDir) + "room.ini";
}

bool ReadConfig(Config& config) {
    const std::string path = GetConfigPath();
    if (!FileUtil::Exists(path)) {
        FileUtil::WriteStringToFile(true, path, DefaultConfig);
        QueueMessage("Room: enter the server details in " + path);
        return false;
    }

    std::string contents;
    FileUtil::ReadFileToString(true, path, contents);
    if (contents.starts_with("\xEF\xBB\xBF")) {
        contents.erase(0, 3);
    }

    for (const std::string& raw_line : Common::SplitString(contents, '\n')) {
        const std::string line = Common::StripSpaces(raw_line);
        const std::size_t separator = line.find('=');
        if (line.empty() || line.front() == '#' || separator == std::string::npos) {
            continue;
        }
        const std::string key = Common::StripSpaces(line.substr(0, separator));
        const std::string value = Common::StripSpaces(line.substr(separator + 1));
        if (key == "address") {
            config.address = value;
        } else if (key == "nickname") {
            config.nickname = value;
        } else if (key == "password") {
            config.password = value;
        } else if (key == "port") {
            const char* end = value.data() + value.size();
            const auto [parsed_end, error] = std::from_chars(value.data(), end, config.port);
            if (error != std::errc{} || parsed_end != end || config.port == 0) {
                QueueMessage("Room: invalid port in " + path);
                return false;
            }
        }
    }

    if (config.address.empty()) {
        QueueMessage("Room: no server address in " + path);
        return false;
    }
    return true;
}

} // Anonymous namespace

void Init() {
    if (!Network::Init()) {
        return;
    }
    if (auto member = Network::GetRoomMember().lock()) {
        error_callback = member->BindOnError([](const RoomMember::Error& error) {
            QueueMessage(fmt::format("Room: {}", DescribeError(error)));
        });
        status_callback =
            member->BindOnStatusMessageReceived([](const Network::StatusMessageEntry& entry) {
                if (entry.type == Network::IdMemberJoin) {
                    QueueMessage(fmt::format("Room: {} joined", entry.nickname));
                } else if (entry.type == Network::IdMemberLeave) {
                    QueueMessage(fmt::format("Room: {} left", entry.nickname));
                }
            });
    }
}

void Shutdown() {
    if (auto member = Network::GetRoomMember().lock()) {
        if (error_callback) {
            member->Unbind(error_callback);
        }
        if (status_callback) {
            member->Unbind(status_callback);
        }
    }
    error_callback.reset();
    status_callback.reset();
    Network::Shutdown();

    std::scoped_lock lock{message_mutex};
    pending_messages.clear();
}

void JoinIfEnabled(Core::System& system) {
    auto member = Network::GetRoomMember().lock();
    if (!settings.join_room || !member || member->IsConnected()) {
        return;
    }

    Config config;
    if (!ReadConfig(config)) {
        return;
    }

    // The console identity is stored here, but nothing has created the directory on a first run.
    FileUtil::CreateFullPath(FileUtil::GetUserPath(FileUtil::UserPath::SysDataDir));

    const std::string console_id_hash = Service::CFG::GetConsoleIdHash(system);
    if (config.nickname.empty()) {
        config.nickname = "Player-" + console_id_hash.substr(0, 6);
    }

    member->Join(config.nickname, console_id_hash, config.address.c_str(), config.port, 0,
                 Service::CFG::GetConsoleMacAddress(system), config.password);

    // Join() returns once the server is reached, but the room may still refuse the player.
    const auto deadline = std::chrono::steady_clock::now() + JoinReplyTimeout;
    while (member->GetState() == RoomMember::State::Joining &&
           std::chrono::steady_clock::now() < deadline) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }

    // IsConnected() also covers the joining state, so that has to be ruled out first.
    if (member->GetState() == RoomMember::State::Joining) {
        member->Leave();
        QueueMessage("Room: the server did not answer the join request");
    } else if (member->IsConnected()) {
        QueueMessage(fmt::format("Room: connected to {} as {}", member->GetRoomInformation().name,
                                 config.nickname));
    }
}

void Leave() {
    if (auto member = Network::GetRoomMember().lock(); member && member->IsConnected()) {
        member->Leave();
    }
}

bool IsConnected() {
    const auto member = Network::GetRoomMember().lock();
    return member && member->IsConnected();
}

void ShowPendingMessages() {
    std::vector<std::string> messages;
    {
        std::scoped_lock lock{message_mutex};
        messages.swap(pending_messages);
    }
    for (const std::string& message : messages) {
        LibRetro::DisplayMessage(message.c_str());
    }
}

} // namespace LibRetro::Room
