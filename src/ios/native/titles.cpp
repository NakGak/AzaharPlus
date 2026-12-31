// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#include "ios/native/titles.h"

#include <cstdlib>
#include <fmt/format.h>
#include "common/file_util.h"
#include "core/file_sys/archive_source_sd_savedata.h"
#include "core/file_sys/cia_container.h"
#include "core/file_sys/title_metadata.h"
#include "core/hle/service/fs/archive.h"
#include "core/loader/loader.h"

namespace Titles {

namespace {

constexpr auto SdCard = Service::FS::MediaType::SDMC;
constexpr u32 GameHigh = 0x00040000;
constexpr u32 UpdateHigh = 0x0004000e;
constexpr u32 AddOnHigh = 0x0004008c;

constexpr u64 MakeId(u32 high, u32 low) {
    return static_cast<u64>(high) << 32 | low;
}

bool HasMetadata(u64 title_id) {
    return FileUtil::Exists(Service::AM::GetTitleMetadataPath(SdCard, title_id));
}

} // Anonymous namespace

u64 GetRelatedId(u64 game_id, Kind kind) {
    return MakeId(kind == Kind::Update ? UpdateHigh : AddOnHigh, static_cast<u32>(game_id));
}

std::vector<std::string> ListGames() {
    std::vector<std::string> games;
    const std::string directory =
        fmt::format("{}{:08x}/", Service::AM::GetMediaTitlePath(SdCard), GameHigh);
    if (!FileUtil::Exists(directory)) {
        return games;
    }
    FileUtil::ForeachDirectoryEntry(
        nullptr, directory, [&games](u64*, const std::string&, const std::string& name) {
            char* end = nullptr;
            const u64 id = MakeId(GameHigh, static_cast<u32>(std::strtoul(name.c_str(), &end, 16)));
            // Uninstalled games leave a directory with their save data.
            if (name.size() != 8 || *end != '\0' || !HasMetadata(id)) {
                return true;
            }
            const auto path = Service::AM::GetTitleContentPath(SdCard, id, 0, false, false);
            bool executable = false;
            if (const auto loader = Loader::GetLoader(path);
                loader && loader->IsExecutable(executable) == Loader::ResultStatus::Success &&
                executable) {
                games.push_back(path);
            }
            return true;
        });
    return games;
}

bool IsInstalled(u64 title_id) {
    return HasMetadata(title_id);
}

std::string GetVersion(u64 title_id) {
    FileSys::TitleMetadata metadata;
    if (!HasMetadata(title_id) ||
        metadata.Load(Service::AM::GetTitleMetadataPath(SdCard, title_id)) !=
            Loader::ResultStatus::Success) {
        return "";
    }
    // Games show a version of their own, which can't be calculated from this number.
    return fmt::format("v{}", metadata.GetTitleVersion());
}

Kind GetKind(const std::string& path) {
    FileUtil::IOFile file{path, "rb"};
    FileSys::CIAContainer container;
    if (!file.IsOpen() || container.Load(&file) != Loader::ResultStatus::Success) {
        return Kind::Unknown;
    }
    switch (static_cast<u32>(container.GetTitleMetadata().GetTitleID() >> 32)) {
    case GameHigh:
        return Kind::Game;
    case UpdateHigh:
        return Kind::Update;
    case AddOnHigh:
        return Kind::AddOn;
    default:
        return Kind::Unknown;
    }
}

Service::AM::InstallStatus Install(const std::string& path, std::function<void(double)> progress) {
    int last_percent = -1;
    return Service::AM::InstallCIA(path, [&](std::size_t done, std::size_t total) {
        const int percent = total ? static_cast<int>(done * 100 / total) : 0;
        if (percent != last_percent) {
            last_percent = percent;
            progress(percent / 100.0);
        }
    });
}

bool Uninstall(u64 title_id) {
    return Service::AM::UninstallProgram(SdCard, title_id).IsSuccess();
}

std::string GetSaveDirectory(u64 title_id) {
    return FileSys::ArchiveSource_SDSaveData::GetSaveDataPathFor(
        FileUtil::GetUserPath(FileUtil::UserPath::SDMCDir), title_id);
}

} // namespace Titles
