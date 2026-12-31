// Copyright 2025 Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the misc/licenses/gplv2.txt file included.

#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#else
#import <Cocoa/Cocoa.h>
#endif
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

namespace AppleUtils {

#if TARGET_OS_IPHONE
float GetRefreshRate() {
    return static_cast<float>(UIScreen.mainScreen.maximumFramesPerSecond);
}
#else
float GetRefreshRate() { // TODO: How does this handle multi-monitor? -OS
    NSScreen* screen = [NSScreen mainScreen];
    if (screen) {
        NSDictionary* screenInfo = [screen deviceDescription];
        CGDirectDisplayID displayID =
            (CGDirectDisplayID)[screenInfo[@"NSScreenNumber"] unsignedIntValue];
        CGDisplayModeRef displayMode = CGDisplayCopyDisplayMode(displayID);
        if (displayMode) {
            CGFloat refreshRate = CGDisplayModeGetRefreshRate(displayMode);
            CFRelease(displayMode);
            return refreshRate;
        }
    }

    return 60; // Something went wrong, so just return a generic value
}
#endif

int IsLowPowerModeEnabled() {
    return (int)[NSProcessInfo processInfo].lowPowerModeEnabled;
}

} // namespace AppleUtils
