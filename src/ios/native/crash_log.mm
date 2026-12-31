// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

#include "ios/native/crash_log.h"

#import <Foundation/Foundation.h>
#include <algorithm>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <exception>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <mach/mach.h>
#include <pthread.h>
#include <sys/ucontext.h>
#include <unistd.h>

namespace CrashLog {

namespace {

constexpr int Signals[] = {SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGTRAP, SIGFPE};
constexpr std::size_t SignalStackSize = 64 * 1024;

int file = -1;
std::terminate_handler previous_terminate = nullptr;
NSUncaughtExceptionHandler* previous_exception_handler = nullptr;

template <typename... Args>
void Print(const char* format, Args... args) {
    char text[1024];
    const int length = std::snprintf(text, sizeof(text), format, args...);
    if (length > 0) {
        write(file, text, std::min<std::size_t>(length, sizeof(text) - 1));
    }
}

void PrintFrame(int index, uintptr_t address) {
    // Without the random offset of this run, so that it can be looked up in the binary.
    const uintptr_t slide = static_cast<uintptr_t>(_dyld_get_image_vmaddr_slide(0));
    Dl_info info{};
    if (dladdr(reinterpret_cast<void*>(address), &info) == 0) {
        Print("%2d %p\n", index, reinterpret_cast<void*>(address));
        return;
    }
    const char* image = info.dli_fname ? std::strrchr(info.dli_fname, '/') : nullptr;
    const bool own = info.dli_fbase == _dyld_get_image_header(0);
    Print("%2d %s %p %s + %lu\n", index, image ? image + 1 : "?",
          reinterpret_cast<void*>(own ? address - slide : address),
          info.dli_sname ? info.dli_sname : "?",
          static_cast<unsigned long>(address - reinterpret_cast<uintptr_t>(info.dli_saddr)));
}

void OnSignal(int signal, siginfo_t* info, void* context) {
    // A crash in here ends the app normally.
    for (const int number : Signals) {
        std::signal(number, SIG_DFL);
    }

    char thread[64]{};
    pthread_getname_np(pthread_self(), thread, sizeof(thread));
    const auto& state = static_cast<ucontext_t*>(context)->uc_mcontext->__ss;
    const auto pc = static_cast<uintptr_t>(__darwin_arm_thread_state64_get_pc(state));
    const auto lr = static_cast<uintptr_t>(__darwin_arm_thread_state64_get_lr(state));
    const auto sp = static_cast<uintptr_t>(__darwin_arm_thread_state64_get_sp(state));
    auto fp = static_cast<uintptr_t>(__darwin_arm_thread_state64_get_fp(state));
    const auto stack_top = reinterpret_cast<uintptr_t>(pthread_get_stackaddr_np(pthread_self()));

    Print("Signal %d (code %d) at %p, thread \"%s\", time %ld, stack used %ld of %ld\n", signal,
          info->si_code, info->si_addr, thread, static_cast<long>(std::time(nullptr)),
          static_cast<long>(stack_top - sp),
          static_cast<long>(pthread_get_stacksize_np(pthread_self())));
    PrintFrame(0, pc);
    PrintFrame(1, lr);
    for (int i = 2; i < 64 && fp >= sp && fp + 16 <= stack_top && fp % 8 == 0; ++i) {
        const auto* frame = reinterpret_cast<const uintptr_t*>(fp);
        if (frame[1] == 0) {
            break;
        }
        PrintFrame(i, frame[1]);
        if (frame[0] <= fp) {
            break;
        }
        fp = frame[0];
    }
    Print("\n");
    fsync(file);
    // Returning repeats the faulty instruction, or continues abort(), and ends the app with a normal
    // crash report because the default handlers are active again.
}

void OnTerminate() {
    if (const auto exception = std::current_exception()) {
        try {
            std::rethrow_exception(exception);
        } catch (const std::exception& e) {
            Print("Uncaught C++ exception: %s\n", e.what());
        } catch (...) {
            Print("Uncaught exception of another type\n");
        }
    }
    if (previous_terminate) {
        previous_terminate();
    }
    std::abort();
}

void OnException(NSException* exception) {
    Print("Uncaught Objective-C exception: %s: %s\n", exception.name.UTF8String,
          exception.reason.UTF8String);
    for (NSString* line in exception.callStackSymbols) {
        Print("  %s\n", line.UTF8String);
    }
    if (previous_exception_handler) {
        previous_exception_handler(exception);
    }
}

} // Anonymous namespace

void Install(const std::string& directory) {
    file = open((directory + "crash.txt").c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);

    // MoltenVK, Metal and the C++ runtime explain their errors here.
    const std::string messages = directory + "stderr.txt";
    std::rename(messages.c_str(), (directory + "stderr.old.txt").c_str());
    if (std::freopen(messages.c_str(), "w", stderr)) {
        std::setvbuf(stderr, nullptr, _IONBF, 0);
    }

    if (file < 0) {
        return;
    }
    previous_terminate = std::set_terminate(&OnTerminate);
    previous_exception_handler = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(&OnException);
    SetUpThread();
    for (const int number : Signals) {
        struct sigaction action {};
        action.sa_sigaction = &OnSignal;
        action.sa_flags = SA_SIGINFO | SA_ONSTACK;
        sigemptyset(&action.sa_mask);
        sigaction(number, &action, nullptr);
    }
}

void SetUpThread() {
    static thread_local char stack[SignalStackSize];
    stack_t description{};
    description.ss_sp = stack;
    description.ss_size = sizeof(stack);
    sigaltstack(&description, nullptr);
}

} // namespace CrashLog
