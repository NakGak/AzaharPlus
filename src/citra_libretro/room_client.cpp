// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#include <algorithm>
#include <atomic>
#include <charconv>
#include <chrono>
#include <memory>
#include <mutex>
#include <string_view>
#include <thread>
#include <utility>
#include <fmt/format.h>

#ifdef HAVE_LIBRETRO
#include "citra_libretro/core_settings.h"
#include "citra_libretro/environment.h"
#endif
#include "citra_libretro/room_client.h"
#include "common/file_util.h"
#include "common/logging/log.h"
#include "common/string_util.h"
#include "core/core.h"
#include "core/hle/service/cfg/cfg.h"
#include "network/network.h"
#include "network/verify_user.h"

namespace LibRetro::Room {

namespace {

using Network::RoomMember;

constexpr std::chrono::seconds JoinReplyTimeout{5};
constexpr std::size_t MaxChatLines = 100;
/// The limits that the server enforces for nicknames, and Android for room names.
constexpr std::size_t MinNameLength = 3;
constexpr std::size_t MaxNameLength = 20;

std::atomic<bool> use_korean{false};

/// Serializes joining and leaving, which RoomMember doesn't support concurrently.
std::mutex connection_mutex;

/// Guards everything below, which is shared with the network thread.
std::mutex state_mutex;
std::vector<std::string> pending_messages;
std::vector<std::string> chat_lines;
std::vector<Member> members;
std::string last_error;
std::uint64_t revision = 0;

RoomMember::CallbackHandle<RoomMember::State> state_callback;
RoomMember::CallbackHandle<RoomMember::Error> error_callback;
RoomMember::CallbackHandle<Network::RoomInformation> information_callback;
RoomMember::CallbackHandle<Network::StatusMessageEntry> status_callback;
RoomMember::CallbackHandle<Network::ChatEntry> chat_callback;

const char* Text(const char* english, const char* korean) {
    return use_korean ? korean : english;
}

/// Queues a message for ShowPendingMessages(). Only the libretro core has to show them this way.
void QueueMessage(std::string message) {
    LOG_INFO(Network, "{}", message);
#ifndef HAVE_LIBRETRO
    return;
#endif
    std::scoped_lock lock{state_mutex};
    pending_messages.push_back(std::move(message));
}

/// Must be called with state_mutex held.
void AddChatLine(std::string line) {
    if (chat_lines.size() >= MaxChatLines) {
        chat_lines.erase(chat_lines.begin());
    }
    chat_lines.push_back(std::move(line));
    ++revision;
}

const char* DescribeError(RoomMember::Error error) {
    switch (error) {
    case RoomMember::Error::LostConnection:
        return Text("Connection to the room was lost", "방과의 연결이 끊어졌습니다");
    case RoomMember::Error::HostKicked:
        return Text("You were kicked from the room", "방에서 내보내졌습니다");
    case RoomMember::Error::NameCollision:
        return Text("The nickname is invalid or already in use",
                    "닉네임이 올바르지 않거나 이미 사용 중입니다");
    case RoomMember::Error::MacCollision:
        return Text("Another player has the same MAC address",
                    "같은 MAC 주소를 쓰는 참가자가 있습니다");
    case RoomMember::Error::ConsoleIdCollision:
        return Text("Another player has the same console ID",
                    "같은 콘솔 ID를 쓰는 참가자가 있습니다");
    case RoomMember::Error::WrongVersion:
        return Text("The room uses a different network version", "방과 통신 버전이 다릅니다");
    case RoomMember::Error::WrongPassword:
        return Text("Wrong room password", "방 비밀번호가 틀렸습니다");
    case RoomMember::Error::CouldNotConnect:
        return Text("The room server did not respond", "방 서버가 응답하지 않습니다");
    case RoomMember::Error::RoomIsFull:
        return Text("The room is full", "방이 가득 찼습니다");
    case RoomMember::Error::HostBanned:
        return Text("You are banned from the room", "방에서 차단되었습니다");
    case RoomMember::Error::PermissionDenied:
        return Text("You don't have permission to do that", "권한이 없습니다");
    default:
        return Text("Unknown room error", "알 수 없는 오류가 발생했습니다");
    }
}

std::string GetConfigPath() {
    return FileUtil::GetUserPath(FileUtil::UserPath::UserDir) + "room.ini";
}

bool IsValidNickname(const std::string& nickname) {
    return nickname.size() >= MinNameLength && nickname.size() <= MaxNameLength &&
           std::all_of(nickname.begin(), nickname.end(), [](char c) {
               return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
                      c == ' ' || c == '.' || c == '_' || c == '-';
           });
}

std::string GetConsoleIdHash() {
    // The console identity is stored here, but nothing has created the directory on a first run.
    FileUtil::CreateFullPath(FileUtil::GetUserPath(FileUtil::UserPath::SysDataDir));
    return Service::CFG::GetConsoleIdHash(Core::System::GetInstance());
}

/// Must be called with connection_mutex held.
std::string JoinLocked(const Config& config) {
    auto member = Network::GetRoomMember().lock();
    if (!member) {
        return Text("The network is not available", "네트워크를 사용할 수 없습니다");
    }
    if (member->IsConnected()) {
        return Text("Already in a room", "이미 방에 참가 중입니다");
    }
    if (config.address.empty()) {
        return Text("Enter the server address", "서버 주소를 입력하세요");
    }
    if (config.port == 0) {
        return Text("Invalid port", "포트가 올바르지 않습니다");
    }
    if (!IsValidNickname(config.nickname)) {
        return Text("The nickname needs 3-20 letters or digits",
                    "닉네임은 영문, 숫자로 3~20자여야 합니다");
    }

    const std::string console_id_hash = GetConsoleIdHash();
    {
        std::scoped_lock lock{state_mutex};
        last_error.clear();
        chat_lines.clear();
        members.clear();
        ++revision;
    }

    member->Join(config.nickname, console_id_hash, config.address.c_str(), config.port, 0,
                 Service::CFG::GetConsoleMacAddress(Core::System::GetInstance()), config.password);

    // Join() returns once the server is reached, but the room may still refuse the player.
    const auto deadline = std::chrono::steady_clock::now() + JoinReplyTimeout;
    while (member->GetState() == RoomMember::State::Joining &&
           std::chrono::steady_clock::now() < deadline) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }

    // IsConnected() also covers the joining state, so that has to be ruled out first.
    if (member->GetState() == RoomMember::State::Joining) {
        member->Leave();
        return Text("The server did not answer the join request",
                    "서버가 참가 요청에 응답하지 않습니다");
    }
    if (member->IsConnected()) {
        return {};
    }

    // The network thread changes the state right before it reports the reason.
    for (int i = 0; i < 20; ++i) {
        {
            std::scoped_lock lock{state_mutex};
            if (!last_error.empty()) {
                return last_error;
            }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return DescribeError(RoomMember::Error::UnknownError);
}

/// Must be called with connection_mutex held.
void LeaveLocked() {
    if (auto member = Network::GetRoomMember().lock(); member && member->IsConnected()) {
        member->Leave();
    }
    if (auto room = Network::GetRoom().lock();
        room && room->GetState() == Network::Room::State::Open) {
        room->Destroy();
    }
}

} // Anonymous namespace

void Init() {
    if (!Network::Init()) {
        return;
    }
    auto member = Network::GetRoomMember().lock();
    if (!member) {
        return;
    }

    state_callback = member->BindOnStateChanged([](const RoomMember::State&) {
        std::scoped_lock lock{state_mutex};
        ++revision;
    });
    error_callback = member->BindOnError([](const RoomMember::Error& error) {
        const std::string description = DescribeError(error);
        {
            std::scoped_lock lock{state_mutex};
            last_error = description;
            ++revision;
        }
        // Failures to join are returned by Join(), which holds the mutex while it waits.
        if (std::unique_lock lock{connection_mutex, std::try_to_lock}; lock.owns_lock()) {
            QueueMessage(description);
        }
    });
    information_callback =
        member->BindOnRoomInformationChanged([](const Network::RoomInformation&) {
            const auto current = Network::GetRoomMember().lock();
            if (!current) {
                return;
            }
            // This runs on the thread that updates the list, so reading it here is safe.
            std::vector<Member> updated;
            for (const auto& information : current->GetMemberInformation()) {
                updated.push_back({information.nickname, information.game_info.name});
            }
            std::scoped_lock lock{state_mutex};
            members = std::move(updated);
            ++revision;
        });
    status_callback =
        member->BindOnStatusMessageReceived([](const Network::StatusMessageEntry& entry) {
            const char* format = nullptr;
            switch (entry.type) {
            case Network::IdMemberJoin:
                format = Text("{} joined", "{} 님이 들어왔습니다");
                break;
            case Network::IdMemberLeave:
                format = Text("{} left", "{} 님이 나갔습니다");
                break;
            case Network::IdMemberKicked:
                format = Text("{} was kicked", "{} 님이 내보내졌습니다");
                break;
            case Network::IdMemberBanned:
                format = Text("{} was banned", "{} 님이 차단되었습니다");
                break;
            default:
                return;
            }
            const std::string message = fmt::format(fmt::runtime(format), entry.nickname);
            {
                std::scoped_lock lock{state_mutex};
                AddChatLine("* " + message);
            }
            QueueMessage(message);
        });
    chat_callback = member->BindOnChatMessageRecieved([](const Network::ChatEntry& entry) {
        const std::string message = fmt::format("{}: {}", entry.nickname, entry.message);
        {
            std::scoped_lock lock{state_mutex};
            AddChatLine(message);
        }
        QueueMessage(message);
    });
}

void Shutdown() {
    std::scoped_lock connection_lock{connection_mutex};
    LeaveLocked();
    if (auto member = Network::GetRoomMember().lock()) {
        const auto unbind = [&member](auto& handle) {
            if (handle) {
                member->Unbind(handle);
            }
            handle.reset();
        };
        unbind(state_callback);
        unbind(error_callback);
        unbind(information_callback);
        unbind(status_callback);
        unbind(chat_callback);
    }
    Network::Shutdown();

    std::scoped_lock lock{state_mutex};
    pending_messages.clear();
    chat_lines.clear();
    members.clear();
}

void SetKorean(bool korean) {
    use_korean = korean;
}

Config LoadConfig() {
    Config config;
    std::string contents;
    if (const std::string path = GetConfigPath(); FileUtil::Exists(path)) {
        FileUtil::ReadFileToString(true, path, contents);
    }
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
            std::uint16_t port{};
            const auto [parsed_end, error] = std::from_chars(value.data(), end, port);
            config.port = error == std::errc{} && parsed_end == end ? port : 0;
        }
    }

    if (config.nickname.empty()) {
        config.nickname = "Player-" + GetConsoleIdHash().substr(0, 6);
    }
    return config;
}

void SaveConfig(const Config& config) {
    const std::string contents = fmt::format(
        "# Azahar multiplayer room. Enable \"Join Multiplayer Room\" in the core options to join "
        "it when a title starts.\n"
        "# nickname: 3-20 characters (a-z A-Z 0-9 . _ - and space), different for every player.\n"
        "address={}\nport={}\nnickname={}\npassword={}\n",
        config.address, config.port, config.nickname, config.password);
    FileUtil::WriteStringToFile(true, GetConfigPath(), contents);
}

std::string Join(const Config& config) {
    std::scoped_lock lock{connection_mutex};
    return JoinLocked(config);
}

std::string Create(const Config& config, const std::string& room_name, std::uint32_t max_members) {
    std::scoped_lock lock{connection_mutex};
    const auto member = Network::GetRoomMember().lock();
    const auto room = Network::GetRoom().lock();
    if (!member || !room) {
        return Text("The network is not available", "네트워크를 사용할 수 없습니다");
    }
    if (member->IsConnected() || room->GetState() == Network::Room::State::Open) {
        return Text("Already in a room", "이미 방에 참가 중입니다");
    }
    if (room_name.size() < MinNameLength) {
        return Text("The room name is too short", "방 이름이 너무 짧습니다");
    }
    if (config.port == 0) {
        return Text("Invalid port", "포트가 올바르지 않습니다");
    }

    if (!room->Create(room_name, "", "", config.port, config.password,
                      std::clamp<std::uint32_t>(max_members, 2, 16), config.nickname, "", 0,
                      std::make_unique<Network::VerifyUser::NullBackend>(), {})) {
        return Text("The room could not be created. The port may be in use.",
                    "방을 만들 수 없습니다. 포트가 사용 중일 수 있습니다.");
    }

    Config local = config;
    local.address = "127.0.0.1";
    std::string error = JoinLocked(local);
    if (!error.empty()) {
        room->Destroy();
    }
    return error;
}

#ifdef HAVE_LIBRETRO
void JoinIfEnabled() {
    if (!settings.join_room || IsConnected()) {
        return;
    }
    if (!FileUtil::Exists(GetConfigPath())) {
        SaveConfig({});
    }
    const Config config = LoadConfig();
    if (config.address.empty()) {
        QueueMessage("Room: enter the server details in " + GetConfigPath());
        return;
    }

    const std::string error = Join(config);
    QueueMessage(error.empty() ? fmt::format("Room: connected to {} as {}", GetStatus().room_name,
                                             config.nickname)
                               : "Room: " + error);
}
#endif

void Leave() {
    std::scoped_lock lock{connection_mutex};
    LeaveLocked();
}

void SendChat(const std::string& message) {
    const auto member = Network::GetRoomMember().lock();
    if (!member || message.empty() || !IsConnected()) {
        return;
    }
    member->SendChatMessage(message);
    // The server doesn't send the message back to its author.
    const std::string line = fmt::format("{}: {}", member->GetNickname(), message);
    std::scoped_lock lock{state_mutex};
    AddChatLine(line);
}

bool IsConnected() {
    const auto member = Network::GetRoomMember().lock();
    return member && (member->GetState() == RoomMember::State::Joined ||
                      member->GetState() == RoomMember::State::Moderator);
}

Status GetStatus() {
    Status status;
    status.connected = IsConnected();
    if (const auto room = Network::GetRoom().lock()) {
        status.hosting = room->GetState() == Network::Room::State::Open;
    }
    if (const auto member = Network::GetRoomMember().lock(); member && status.connected) {
        const auto information = member->GetRoomInformation();
        status.room_name = information.name;
        status.member_slots = information.member_slots;
    }
    std::scoped_lock lock{state_mutex};
    status.members = members;
    status.chat = chat_lines;
    status.revision = revision;
    return status;
}

#ifdef HAVE_LIBRETRO
void ShowPendingMessages() {
    std::vector<std::string> messages;
    {
        std::scoped_lock lock{state_mutex};
        messages.swap(pending_messages);
    }
    for (const std::string& message : messages) {
        LibRetro::DisplayMessage(message.c_str());
    }
}
#endif

} // namespace LibRetro::Room
