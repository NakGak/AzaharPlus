// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#import "AZCore.h"

#import <AVFAudio/AVFAudio.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <dlfcn.h>
#include <pthread.h>
#include <fmt/format.h>

#include "citra_libretro/room_client.h"
#include "common/dynamic_library.h"
#include "common/file_util.h"
#include "common/logging/backend.h"
#include "common/logging/log.h"
#include "common/param_package.h"
#include "common/scope_exit.h"
#include "common/settings.h"
#include "common/string_util.h"
#include "core/core.h"
#include "core/frontend/applets/default_applets.h"
#include "core/frontend/applets/swkbd.h"
#include "core/frontend/emu_window.h"
#include "core/frontend/input.h"
#include "core/hle/service/cfg/cfg.h"
#include "core/hle/service/service.h"
#include "core/loader/loader.h"
#include "core/loader/smdh.h"
#include "core/savestate.h"
#include "ios/native/crash_log.h"
#include "ios/native/titles.h"
#include "network/network.h"
#include "video_core/gpu.h"
#include "video_core/renderer_base.h"

namespace {

NSString* ToNSString(const std::string& text) {
    return [NSString stringWithUTF8String:text.c_str()] ?: @"";
}

std::string ToString(NSString* text) {
    return text.UTF8String ? text.UTF8String : "";
}

NSString* ToError(const std::string& message) {
    return message.empty() ? nil : ToNSString(message);
}

bool use_korean = false;

NSString* Text(NSString* english, NSString* korean) {
    return use_korean ? korean : english;
}

// Input

std::array<std::atomic<bool>, Settings::NativeButton::NumButtons> button_states{};
std::atomic<float> circle_pad_x{};
std::atomic<float> circle_pad_y{};

class TouchButton final : public Input::ButtonDevice {
public:
    explicit TouchButton(int index_) : index{index_} {}
    bool GetStatus() const override {
        return button_states[index];
    }

private:
    int index;
};

class TouchButtonFactory final : public Input::Factory<Input::ButtonDevice> {
public:
    std::unique_ptr<Input::ButtonDevice> Create(const Common::ParamPackage& params) override {
        const int index = params.Get("index", 0);
        return std::make_unique<TouchButton>(
            std::clamp<int>(index, 0, Settings::NativeButton::NumButtons - 1));
    }
};

class TouchCirclePad final : public Input::AnalogDevice {
public:
    std::tuple<float, float> GetStatus() const override {
        return {circle_pad_x, circle_pad_y};
    }
};

class TouchCirclePadFactory final : public Input::Factory<Input::AnalogDevice> {
public:
    std::unique_ptr<Input::AnalogDevice> Create(const Common::ParamPackage&) override {
        return std::make_unique<TouchCirclePad>();
    }
};

void SetUpInput() {
    Input::RegisterFactory<Input::ButtonDevice>("ios", std::make_shared<TouchButtonFactory>());
    Input::RegisterFactory<Input::AnalogDevice>("ios", std::make_shared<TouchCirclePadFactory>());

    auto& profile = Settings::values.current_input_profile;
    for (int i = 0; i < Settings::NativeButton::NumButtons; ++i) {
        profile.buttons[i] = fmt::format("engine:ios,index:{}", i);
    }
    profile.analogs[Settings::NativeAnalog::CirclePad] = "engine:ios";
    profile.touch_device = "engine:emu_window";
}

// Window

/// MoltenVK is linked into the app, so the app itself is the driver library.
std::shared_ptr<Common::DynamicLibrary> OpenMoltenVK() {
    return std::make_shared<Common::DynamicLibrary>(dlopen(nullptr, RTLD_LAZY));
}

class MetalContext final : public Frontend::GraphicsContext {
public:
    std::shared_ptr<Common::DynamicLibrary> GetDriverLibrary() override {
        return OpenMoltenVK();
    }
};

class EmuWindow_iOS final : public Frontend::EmuWindow {
public:
    EmuWindow_iOS(CAMetalLayer* layer_, unsigned width, unsigned height) : layer{layer_} {
        window_info.type = Frontend::WindowSystemType::MacOS;
        window_info.render_surface = (__bridge void*)layer;
        window_info.render_surface_scale = 1.0f;
        Resize(width, height);
    }

    void Resize(unsigned width, unsigned height) {
        UpdateCurrentFramebufferLayout(width, height, false);
    }

    /// The renderer asks the window itself, not a shared context.
    std::shared_ptr<Common::DynamicLibrary> GetDriverLibrary() override {
        return OpenMoltenVK();
    }

    void PollEvents() override {}
    void MakeCurrent() override {}
    void DoneCurrent() override {}
    std::unique_ptr<Frontend::GraphicsContext> CreateSharedContext() const override {
        return std::make_unique<MetalContext>();
    }

private:
    CAMetalLayer* layer;
};

// Emulation thread

/// A thread with as much stack as the main thread of a desktop system. The 512 KiB of std::thread are
/// little for the shader compilers, which are recursive.
class BigStackThread {
public:
    void Start(std::function<void()> function) {
        pthread_attr_t attributes;
        pthread_attr_init(&attributes);
        pthread_attr_setstacksize(&attributes, 8 * 1024 * 1024);
        auto* argument = new std::function<void()>(std::move(function));
        started = pthread_create(
                      &thread, &attributes,
                      [](void* data) -> void* {
                          const std::unique_ptr<std::function<void()>> run{
                              static_cast<std::function<void()>*>(data)};
                          (*run)();
                          return nullptr;
                      },
                      argument) == 0;
        pthread_attr_destroy(&attributes);
        if (!started) {
            delete argument;
        }
    }

    void Join() {
        if (started) {
            pthread_join(thread, nullptr);
            started = false;
        }
    }

private:
    pthread_t thread{};
    bool started = false;
};

BigStackThread emulation_thread;
std::atomic<bool> stop_requested{false};
std::atomic<bool> pause_requested{false};
std::mutex pause_mutex;
std::condition_variable pause_changed;
/// Guards the window pointer, which the main thread uses for touches and size changes.
std::mutex window_mutex;
std::unique_ptr<EmuWindow_iOS> window;
std::atomic<u64> running_title{0};
std::atomic<int> requested_speed{100};
std::atomic<double> current_speed{0};
std::atomic<double> current_frame_rate{0};
std::atomic<double> processor_time{0};
std::atomic<double> graphics_time{0};
std::atomic<double> display_time{0};

/// The systems in a room have to run at the same speed.
void UpdateSpeedLimit() {
    Settings::values.frame_limit =
        LibRetro::Room::IsConnected() ? 100.0 : static_cast<double>(requested_speed);
}

// Software keyboard

void (^keyboard_handler)(AZKeyboardRequest*) = nil;

NSString* DescribeInputError(Frontend::ValidationError error, const Frontend::KeyboardConfig& config) {
    using Error = Frontend::ValidationError;
    switch (error) {
    case Error::None:
        return nil;
    case Error::MaxDigitsExceeded:
        return Text(@"There are too many digits.", @"숫자가 너무 많습니다.");
    case Error::AtSignNotAllowed:
    case Error::PercentNotAllowed:
    case Error::BackslashNotAllowed:
        return Text(@"The characters @, % and \\ may not be allowed.",
                    @"@, %, \\ 문자는 쓸 수 없습니다.");
    case Error::FixedLengthRequired:
        return [NSString stringWithFormat:Text(@"Enter exactly %u characters.",
                                               @"정확히 %u자를 입력하세요."),
                                          config.max_text_length];
    case Error::MaxLengthExceeded:
        return [NSString stringWithFormat:Text(@"Enter at most %u characters.",
                                               @"%u자까지만 입력할 수 있습니다."),
                                          config.max_text_length];
    case Error::BlankInputNotAllowed:
    case Error::EmptyInputNotAllowed:
        return Text(@"Enter something first.", @"내용을 입력하세요.");
    default:
        return Text(@"This text is not allowed.", @"쓸 수 없는 내용입니다.");
    }
}

/// Asks the main thread for text and blocks the emulation thread until it has been accepted.
class Keyboard_iOS final : public Frontend::SoftwareKeyboard {
public:
    void Execute(const Frontend::KeyboardConfig& config_) override {
        SoftwareKeyboard::Execute(config_);
        AZKeyboardRequest* request = [[AZKeyboardRequest alloc] init];
        request.hint = ToNSString(config.hint_text);
        request.multiline = config.multiline_mode;
        request.buttons = GetButtons();
        {
            std::scoped_lock lock{mutex};
            answered = false;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (keyboard_handler) {
                keyboard_handler(request);
            }
        });
        std::unique_lock lock{mutex};
        changed.wait(lock, [this] { return answered || stop_requested; });
    }

    void ShowError(const std::string& error) override {
        LOG_ERROR(Frontend, "The game rejected the text: {}", error);
    }

    /// Called on the main thread.
    NSString* Submit(NSString* text, NSInteger button) {
        std::scoped_lock lock{mutex};
        if (answered) {
            return nil;
        }
        NSString* error =
            DescribeInputError(Finalize(ToString(text), static_cast<u8>(button)), config);
        if (error == nil) {
            answered = true;
            changed.notify_all();
        }
        return error;
    }

    void Cancel() {
        std::scoped_lock lock{mutex};
        changed.notify_all();
    }

private:
    NSArray<NSString*>* GetButtons() const {
        NSString* cancel = Text(@"Cancel", @"취소");
        NSString* forgot = Text(@"I forgot", @"잊어버렸어요");
        NSString* okay = Text(@"OK", @"확인");
        NSMutableArray<NSString*>* buttons = [NSMutableArray array];
        switch (config.button_config) {
        case Frontend::ButtonConfig::Dual:
            [buttons addObjectsFromArray:@[ cancel, okay ]];
            break;
        case Frontend::ButtonConfig::Triple:
            [buttons addObjectsFromArray:@[ cancel, forgot, okay ]];
            break;
        default:
            [buttons addObject:okay];
            break;
        }
        // Games can replace the texts.
        for (std::size_t i = 0; i < config.button_text.size() && i < buttons.count; ++i) {
            if (!config.button_text[i].empty()) {
                buttons[i] = ToNSString(config.button_text[i]);
            }
        }
        return buttons;
    }

    std::mutex mutex;
    std::condition_variable changed;
    bool answered = false;
};

std::shared_ptr<Keyboard_iOS> keyboard;

NSString* DescribeResult(Core::System::ResultStatus result, const std::string& details) {
    using Status = Core::System::ResultStatus;
    switch (result) {
    case Status::ErrorGetLoader:
    case Status::ErrorLoader_ErrorInvalidFormat:
        return Text(@"This file is not a supported game.", @"지원하지 않는 게임 파일입니다.");
    case Status::ErrorLoader_ErrorEncrypted:
        return Text(@"This game is encrypted and can't be decrypted.",
                    @"암호화된 게임이라 열 수 없습니다.");
    case Status::ErrorLoader_ErrorGbaTitle:
        return Text(@"GBA Virtual Console titles are not supported.",
                    @"GBA 버추얼 콘솔 게임은 지원하지 않습니다.");
    case Status::ErrorSystemFiles:
        return [NSString stringWithFormat:Text(@"A system file is missing: %@",
                                               @"시스템 파일이 없습니다: %@"),
                                          ToNSString(details)];
    default:
        return [NSString stringWithFormat:Text(@"The game stopped with error %u. %@",
                                               @"오류 %u 때문에 게임이 멈췄습니다. %@"),
                                          static_cast<unsigned>(result), ToNSString(details)];
    }
}

NSString* RunGameUnguarded(const std::string& path) {
    using Status = Core::System::ResultStatus;
    auto& system = Core::System::GetInstance();

    FileUtil::SetCurrentRomPath(path);
    u64 program_id{};
    if (auto loader = Loader::GetLoader(path)) {
        loader->ReadProgramId(program_id);
        system.RegisterAppLoaderEarly(loader);
    }
    system.ApplySettings();
    Settings::LogSettings();
    Frontend::RegisterDefaultApplets(system);
    system.RegisterSoftwareKeyboard(keyboard);

    LOG_INFO(Frontend, "Loading the game");
    const Status load_result = system.Load(*window, path);
    LOG_INFO(Frontend, "Loading ended with {}", static_cast<u32>(load_result));
    if (load_result != Status::Success) {
        return DescribeResult(load_result, system.GetStatusDetails());
    }
    SCOPE_EXIT({
        running_title = 0;
        current_speed = 0;
        current_frame_rate = 0;
        system.Shutdown();
    });
    running_title = program_id;

    system.GPU().ApplyPerProgramSettings(program_id);
    system.GPU().Renderer().Rasterizer()->LoadDefaultDiskResources(stop_requested, nullptr);
    system.RegisterCoreLoopThreadId();
    LOG_INFO(Frontend, "Running the game");

    const auto start = std::chrono::steady_clock::now();
    auto last_update = start;
    while (!stop_requested) {
        const auto now = std::chrono::steady_clock::now();
        // Writing every line at once is slow, but keeps the last ones if the game crashes early.
        if (Settings::values.instant_debug_log.GetValue() &&
            now - start > std::chrono::seconds{20}) {
            Settings::values.instant_debug_log = false;
        }
        if (now - last_update > std::chrono::seconds{1}) {
            last_update = now;
            UpdateSpeedLimit();
            const auto stats = system.GetAndResetPerfStats();
            current_speed = stats.emulation_speed * 100.0;
            current_frame_rate = stats.game_fps;
            processor_time =
                (stats.time_remaining + stats.time_hle_svc + stats.time_hle_ipc) * 1000.0;
            graphics_time = stats.time_gpu * 1000.0;
            display_time = stats.time_swap * 1000.0;
        }
        if (pause_requested) {
            const float volume = Settings::values.volume.GetValue();
            Settings::values.volume = 0.0f;
            {
                std::unique_lock lock{pause_mutex};
                pause_changed.wait(lock, [] { return !pause_requested || stop_requested; });
            }
            Settings::values.volume = volume;
            continue;
        }
        const Status result = system.RunLoop();
        if (result == Status::Success) {
            continue;
        }
        if (result == Status::ShutdownRequested) {
            break;
        }
        if (result == Status::ErrorSavestate) {
            LOG_ERROR(Frontend, "Save state error: {}", system.GetStatusDetails());
            continue;
        }
        return DescribeResult(result, system.GetStatusDetails());
    }
    return nil;
}

NSString* RunGame(const std::string& path) {
    Settings::values.instant_debug_log = true;
    SCOPE_EXIT({ Settings::values.instant_debug_log = false; });
    try {
        return RunGameUnguarded(path);
    } catch (const std::exception& e) {
        LOG_CRITICAL(Frontend, "The game stopped with an exception: {}", e.what());
        Core::System::GetInstance().Shutdown();
        return [NSString stringWithFormat:Text(@"The game stopped: %@", @"게임이 멈췄습니다: %@"),
                                          ToNSString(e.what())];
    }
}

LibRetro::Room::Config ToConfig(AZRoomConfig* config) {
    LibRetro::Room::Config result;
    result.address = ToString(config.address);
    result.port = config.port > 0 && config.port <= 65535 ? static_cast<u16>(config.port) : 0;
    result.nickname = ToString(config.nickname);
    result.password = ToString(config.password);
    return result;
}

} // Anonymous namespace

@implementation AZGameInfo
@end
@implementation AZStateInfo
@end
@implementation AZSettings
@end
@implementation AZRoomConfig
@end
@implementation AZRoomStatus
@end

@implementation AZKeyboardRequest
- (nullable NSString*)submitText:(NSString*)text button:(NSInteger)button {
    return keyboard->Submit(text, button);
}
@end

@implementation AZCore

+ (void)setUpWithDirectory:(NSString*)directory korean:(BOOL)korean {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        use_korean = korean;
        setenv("MVK_CONFIG_LOG_LEVEL", "3", 1);

        std::string path = ToString(directory);
        if (!path.ends_with('/')) {
            path += '/';
        }
        FileUtil::CreateFullPath(path);
        FileUtil::SetUserPath(path);
        Common::Log::Initialize();
        Common::Log::Start();
        CrashLog::Install(FileUtil::GetUserPath(FileUtil::UserPath::LogDir));

        for (const auto& service_module : Service::service_module_map) {
            Settings::values.lle_modules.emplace(service_module.name, false);
        }
        // iOS doesn't let normal apps generate code at run time.
        Settings::values.use_cpu_jit = false;
        Settings::values.use_fastinterp = true;
        Settings::values.use_shader_jit = false;
        Settings::values.graphics_api = Settings::GraphicsAPI::Vulkan;
        SetUpInput();
        keyboard = std::make_shared<Keyboard_iOS>();

        LibRetro::Room::SetKorean(korean);
        LibRetro::Room::Init();
    });
}

+ (nullable AZGameInfo*)infoForGameAtPath:(NSString*)path {
    const auto loader = Loader::GetLoader(ToString(path));
    if (!loader) {
        return nil;
    }
    AZGameInfo* info = [[AZGameInfo alloc] init];
    info.title = path.lastPathComponent.stringByDeletingPathExtension;
    info.publisher = @"";

    std::vector<u8> data;
    if (loader->ReadIcon(data, true) == Loader::ResultStatus::Success && Loader::IsValidSMDH(data)) {
        Loader::SMDH smdh{};
        std::memcpy(&smdh, data.data(), sizeof(smdh));
        const auto language = use_korean ? Loader::SMDH::TitleLanguage::Korean
                                         : Loader::SMDH::TitleLanguage::English;
        const auto& title = smdh.titles[static_cast<std::size_t>(language)];
        const auto read = [](const auto& text) {
            const auto end = std::find(text.begin(), text.end(), u'\0');
            return ToNSString(Common::UTF16ToUTF8(std::u16string(text.begin(), end)));
        };
        if (NSString* name = read(title.short_title); name.length > 0) {
            info.title = name;
        }
        info.publisher = read(title.publisher);

        const auto icon = smdh.GetIcon(true);
        NSMutableData* pixels = [NSMutableData dataWithLength:icon.size() * 4];
        u8* out = static_cast<u8*>(pixels.mutableBytes);
        for (const u16 color : icon) {
            *out++ = static_cast<u8>((color >> 11) * 255 / 31);
            *out++ = static_cast<u8>(((color >> 5) & 63) * 255 / 63);
            *out++ = static_cast<u8>((color & 31) * 255 / 31);
            *out++ = 255;
        }
        info.icon = pixels;
    }

    u64 title_id{};
    if (loader->ReadProgramId(title_id) == Loader::ResultStatus::Success && title_id != 0) {
        info.titleID = title_id;
        const auto version = [title_id](Titles::Kind kind) -> NSString* {
            const std::string text = Titles::GetVersion(Titles::GetRelatedId(title_id, kind));
            return text.empty() ? nil : ToNSString(text);
        };
        info.updateVersion = version(Titles::Kind::Update);
        info.addOnVersion = version(Titles::Kind::AddOn);
    }
    return info;
}

+ (NSArray<NSString*>*)installedGames {
    NSMutableArray<NSString*>* paths = [NSMutableArray array];
    for (const auto& path : Titles::ListGames()) {
        [paths addObject:ToNSString(path)];
    }
    return paths;
}

+ (AZTitleKind)kindOfCIAAtPath:(NSString*)path {
    switch (Titles::GetKind(ToString(path))) {
    case Titles::Kind::Game:
        return AZTitleKindGame;
    case Titles::Kind::Update:
        return AZTitleKindUpdate;
    case Titles::Kind::AddOn:
        return AZTitleKindAddOn;
    default:
        return AZTitleKindUnknown;
    }
}

+ (nullable NSString*)installCIAAtPath:(NSString*)path
                              progress:(void (^)(double progress))progress {
    using Status = Service::AM::InstallStatus;
    if (Core::System::GetInstance().IsPoweredOn()) {
        return Text(@"Close the game first.", @"먼저 게임을 종료하세요.");
    }
    Status status = Status::ErrorAborted;
    try {
        status = Titles::Install(ToString(path), [progress](double value) { progress(value); });
    } catch (const std::exception& e) {
        LOG_ERROR(Frontend, "The installation stopped with an exception: {}", e.what());
    }
    switch (status) {
    case Status::Success:
        return nil;
    case Status::ErrorFailedToOpenFile:
    case Status::ErrorFileNotFound:
        return Text(@"The file can't be opened.", @"파일을 열 수 없습니다.");
    case Status::ErrorInvalid:
        return Text(@"This is not a valid CIA file.", @"올바른 CIA 파일이 아닙니다.");
    case Status::ErrorEncrypted:
        return Text(@"This CIA file is encrypted and can't be decrypted.",
                    @"암호화된 CIA 파일이라 설치할 수 없습니다.");
    default:
        return Text(@"The installation failed. Check the free space.",
                    @"설치하지 못했습니다. 저장 공간이 충분한지 확인하세요.");
    }
}

+ (nullable NSString*)uninstall:(AZTitleKind)kind ofGame:(uint64_t)titleID {
    u64 id = titleID;
    if (kind == AZTitleKindUpdate) {
        id = Titles::GetRelatedId(titleID, Titles::Kind::Update);
    } else if (kind == AZTitleKindAddOn) {
        id = Titles::GetRelatedId(titleID, Titles::Kind::AddOn);
    }
    return Titles::Uninstall(id) ? nil : Text(@"It can't be deleted.", @"삭제하지 못했습니다.");
}

+ (NSString*)saveDirectoryOfGame:(uint64_t)titleID {
    return ToNSString(Titles::GetSaveDirectory(titleID));
}

+ (void)applySettings:(AZSettings*)settings {
    Settings::values.resolution_factor = static_cast<u32>(std::clamp<NSInteger>(settings.resolution, 1, 10));
    Settings::values.region_value = static_cast<s32>(settings.region);
    Settings::values.is_new_3ds = settings.new3DS;
    Settings::values.async_shader_compilation = settings.asyncShaders;
    requested_speed = static_cast<int>(std::clamp<NSInteger>(settings.speed, 0, 1000));
    UpdateSpeedLimit();
    Settings::values.volume = std::clamp(settings.volume, 0.0f, 1.0f);

    auto& system = Core::System::GetInstance();
    if (system.IsPoweredOn()) {
        system.ApplySettings();
    } else {
        // The console language is part of the emulated system's own configuration.
        const auto config = Service::CFG::GetModule(system);
        config->SetSystemLanguage(static_cast<Service::CFG::SystemLanguage>(settings.language));
        config->UpdateConfigNANDSavegame();
    }
}

+ (void)setKeyboardHandler:(void (^)(AZKeyboardRequest* request))handler {
    keyboard_handler = [handler copy];
}

+ (void)startGameAtPath:(NSString*)path
                  layer:(CAMetalLayer*)layer
                  width:(NSInteger)width
                 height:(NSInteger)height
                stopped:(void (^)(NSString* _Nullable error))stopped {
    [self stop];

    AVAudioSession* session = AVAudioSession.sharedInstance;
    [session setCategory:AVAudioSessionCategoryAmbient error:nil];
    [session setActive:YES error:nil];

    stop_requested = false;
    pause_requested = false;
    {
        std::scoped_lock lock{window_mutex};
        window = std::make_unique<EmuWindow_iOS>(layer, static_cast<unsigned>(width),
                                                 static_cast<unsigned>(height));
    }

    emulation_thread.Start([rom = ToString(path), stopped] {
        pthread_setname_np("Emulation");
        CrashLog::SetUpThread();
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
        @autoreleasepool {
            NSString* error = RunGame(rom);
            {
                std::scoped_lock lock{window_mutex};
                window.reset();
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                stopped(error);
            });
        }
    });
}

+ (void)resizeToWidth:(NSInteger)width height:(NSInteger)height {
    std::scoped_lock lock{window_mutex};
    if (!window) {
        return;
    }
    window->Resize(static_cast<unsigned>(width), static_cast<unsigned>(height));
    if (running_title != 0 || Core::System::GetInstance().IsPoweredOn()) {
        Core::System::GetInstance().GPU().Renderer().NotifySurfaceChanged(false);
    }
}

+ (void)setPaused:(BOOL)paused {
    {
        std::scoped_lock lock{pause_mutex};
        pause_requested = paused;
    }
    pause_changed.notify_all();
}

+ (void)stop {
    {
        std::scoped_lock lock{pause_mutex};
        stop_requested = true;
    }
    pause_changed.notify_all();
    keyboard->Cancel();
    emulation_thread.Join();
    for (auto& state : button_states) {
        state = false;
    }
    circle_pad_x = 0.0f;
    circle_pad_y = 0.0f;
}

+ (double)currentSpeed {
    return current_speed;
}

+ (double)currentFrameRate {
    return current_frame_rate;
}

+ (double)speedLimit {
    return Settings::GetFrameLimit();
}

+ (double)processorTime {
    return processor_time;
}

+ (double)graphicsTime {
    return graphics_time;
}

+ (double)displayTime {
    return display_time;
}

+ (void)setButton:(NSInteger)button pressed:(BOOL)pressed {
    if (button >= 0 && button < Settings::NativeButton::NumButtons) {
        button_states[button] = pressed;
    }
}

+ (void)setCirclePadX:(float)x y:(float)y {
    circle_pad_x = x;
    circle_pad_y = y;
}

+ (void)touchAtX:(NSInteger)x y:(NSInteger)y {
    std::scoped_lock lock{window_mutex};
    if (window) {
        window->TouchPressed(static_cast<unsigned>(std::max<NSInteger>(x, 0)),
                             static_cast<unsigned>(std::max<NSInteger>(y, 0)));
    }
}

+ (void)releaseTouch {
    std::scoped_lock lock{window_mutex};
    if (window) {
        window->TouchReleased();
    }
}

+ (void)setScreenLayout:(NSInteger)layout {
    using Settings::LayoutOption;
    Settings::values.layout_option = layout == 1   ? LayoutOption::SideScreen
                                     : layout == 2 ? LayoutOption::LargeScreen
                                                   : LayoutOption::Default;
    Settings::values.large_screen_proportion = 1.7f;
    Settings::values.small_screen_position = Settings::SmallScreenPosition::BottomRight;
    [self updateLayout];
}

+ (void)swapScreens {
    Settings::values.swap_screen = !Settings::values.swap_screen.GetValue();
    [self updateLayout];
}

+ (void)updateLayout {
    std::scoped_lock lock{window_mutex};
    if (window) {
        const auto& layout = window->GetFramebufferLayout();
        window->Resize(layout.width, layout.height);
    }
}

+ (NSArray<AZStateInfo*>*)states {
    NSMutableArray<AZStateInfo*>* result = [NSMutableArray array];
    if (running_title == 0) {
        return result;
    }
    for (const auto& state : Core::ListSaveStates(running_title, 0)) {
        AZStateInfo* info = [[AZStateInfo alloc] init];
        info.slot = state.slot;
        info.date = [NSDate dateWithTimeIntervalSince1970:static_cast<double>(state.time)];
        [result addObject:info];
    }
    return result;
}

+ (nullable NSString*)saveState:(NSInteger)slot {
    const bool sent = Core::System::GetInstance().SendSignal(Core::System::Signal::Save,
                                                             static_cast<u32>(slot));
    return sent ? nil : Text(@"Try again in a moment.", @"잠시 뒤 다시 시도하세요.");
}

+ (nullable NSString*)loadState:(NSInteger)slot {
    if (LibRetro::Room::IsConnected()) {
        return Text(@"States can't be loaded while you are in a room.",
                    @"방에 있는 동안에는 불러올 수 없습니다.");
    }
    const bool sent = Core::System::GetInstance().SendSignal(Core::System::Signal::Load,
                                                             static_cast<u32>(slot));
    return sent ? nil : Text(@"Try again in a moment.", @"잠시 뒤 다시 시도하세요.");
}

+ (AZRoomConfig*)roomConfig {
    const auto config = LibRetro::Room::LoadConfig();
    AZRoomConfig* result = [[AZRoomConfig alloc] init];
    result.address = ToNSString(config.address);
    result.port = config.port;
    result.nickname = ToNSString(config.nickname);
    result.password = ToNSString(config.password);
    return result;
}

+ (nullable NSString*)joinRoom:(AZRoomConfig*)config {
    const auto converted = ToConfig(config);
    LibRetro::Room::SaveConfig(converted);
    return ToError(LibRetro::Room::Join(converted));
}

+ (nullable NSString*)createRoom:(AZRoomConfig*)config
                            name:(NSString*)name
                      maxMembers:(NSInteger)maxMembers {
    const auto converted = ToConfig(config);
    LibRetro::Room::SaveConfig(converted);
    return ToError(LibRetro::Room::Create(converted, ToString(name), static_cast<u32>(maxMembers)));
}

+ (void)leaveRoom {
    LibRetro::Room::Leave();
}

+ (void)sendChat:(NSString*)message {
    LibRetro::Room::SendChat(ToString(message));
}

+ (AZRoomStatus*)roomStatus {
    const auto status = LibRetro::Room::GetStatus();
    NSMutableArray<NSString*>* nicknames = [NSMutableArray array];
    NSMutableArray<NSString*>* games = [NSMutableArray array];
    NSMutableArray<NSString*>* chat = [NSMutableArray array];
    for (const auto& member : status.members) {
        [nicknames addObject:ToNSString(member.nickname)];
        [games addObject:ToNSString(member.game)];
    }
    for (const auto& line : status.chat) {
        [chat addObject:ToNSString(line)];
    }
    AZRoomStatus* result = [[AZRoomStatus alloc] init];
    result.connected = status.connected;
    result.hosting = status.hosting;
    result.name = ToNSString(status.room_name);
    result.slots = status.member_slots;
    result.nicknames = nicknames;
    result.games = games;
    result.chat = chat;
    return result;
}

@end
