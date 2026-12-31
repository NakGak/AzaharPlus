// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

// The interface between the Swift screens and the emulator. Plain Objective-C, so that Swift can
// import it without seeing any C++.

#pragma once

#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZGameInfo : NSObject
@property(nonatomic, copy) NSString* title;
@property(nonatomic, copy) NSString* publisher;
@end

@interface AZStateInfo : NSObject
@property(nonatomic) NSInteger slot;
@property(nonatomic, copy) NSDate* date;
@end

@interface AZSettings : NSObject
@property(nonatomic) NSInteger resolution;
@property(nonatomic) NSInteger language;
@property(nonatomic) NSInteger region;
@property(nonatomic) BOOL new3DS;
@property(nonatomic) BOOL asyncShaders;
@property(nonatomic) BOOL frameLimit;
@property(nonatomic) float volume;
@end

@interface AZRoomConfig : NSObject
@property(nonatomic, copy) NSString* address;
@property(nonatomic) NSInteger port;
@property(nonatomic, copy) NSString* nickname;
@property(nonatomic, copy) NSString* password;
@end

@interface AZRoomStatus : NSObject
@property(nonatomic) BOOL connected;
@property(nonatomic) BOOL hosting;
@property(nonatomic, copy) NSString* name;
@property(nonatomic) NSInteger slots;
@property(nonatomic, copy) NSArray<NSString*>* nicknames;
@property(nonatomic, copy) NSArray<NSString*>* games;
@property(nonatomic, copy) NSArray<NSString*>* chat;
@end

/// Methods that return a string return nil on success and otherwise a message for the user.
@interface AZCore : NSObject
/// Must be called once before anything else. The emulator keeps all of its data in this directory.
+ (void)setUpWithDirectory:(NSString*)directory korean:(BOOL)korean;
+ (nullable AZGameInfo*)infoForGameAtPath:(NSString*)path;
+ (void)applySettings:(AZSettings*)settings;

/// Starts the emulation thread. "stopped" is called on the main thread when it has ended.
+ (void)startGameAtPath:(NSString*)path
                  layer:(CAMetalLayer*)layer
                  width:(NSInteger)width
                 height:(NSInteger)height
                stopped:(void (^)(NSString* _Nullable error))stopped;
+ (void)resizeToWidth:(NSInteger)width height:(NSInteger)height;
+ (void)setPaused:(BOOL)paused;
/// Blocks until the emulation thread has ended.
+ (void)stop;

/// The number is a value of Settings::NativeButton.
+ (void)setButton:(NSInteger)button pressed:(BOOL)pressed;
+ (void)setCirclePadX:(float)x y:(float)y;
+ (void)touchAtX:(NSInteger)x y:(NSInteger)y NS_SWIFT_NAME(touchAt(x:y:));
+ (void)releaseTouch;
+ (void)swapScreens;

+ (NSArray<AZStateInfo*>*)states;
+ (nullable NSString*)saveState:(NSInteger)slot;
+ (nullable NSString*)loadState:(NSInteger)slot;

+ (AZRoomConfig*)roomConfig;
/// These block until the server has answered.
+ (nullable NSString*)joinRoom:(AZRoomConfig*)config;
+ (nullable NSString*)createRoom:(AZRoomConfig*)config
                            name:(NSString*)name
                      maxMembers:(NSInteger)maxMembers;
+ (void)leaveRoom;
+ (void)sendChat:(NSString*)message;
+ (AZRoomStatus*)roomStatus;
@end

NS_ASSUME_NONNULL_END
