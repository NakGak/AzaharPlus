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
@property(nonatomic) uint64_t titleID;
/// 48x48 pixels with 4 bytes each: red, green, blue and an unused one.
@property(nonatomic, copy, nullable) NSData* icon;
/// The versions of the installed update and add-on content, or nil.
@property(nonatomic, copy, nullable) NSString* updateVersion;
@property(nonatomic, copy, nullable) NSString* addOnVersion;
@end

typedef NS_ENUM(NSInteger, AZTitleKind) {
    AZTitleKindUnknown,
    AZTitleKindGame,
    AZTitleKindUpdate,
    AZTitleKindAddOn,
};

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
/// In percent, or 0 for as fast as possible. Rooms always run at 100.
@property(nonatomic) NSInteger speed;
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

/// A request of the emulated system to enter text. The game waits until it is answered.
@interface AZKeyboardRequest : NSObject
@property(nonatomic, copy) NSString* hint;
@property(nonatomic, copy) NSArray<NSString*>* buttons;
@property(nonatomic) BOOL multiline;
/// Returns nil if the text was accepted, and otherwise the reason. The last button confirms.
- (nullable NSString*)submitText:(NSString*)text
                          button:(NSInteger)button NS_SWIFT_NAME(submit(_:button:));
@end

/// Methods that return a string return nil on success and otherwise a message for the user.
@interface AZCore : NSObject
/// Must be called once before anything else. The emulator keeps all of its data in this directory.
+ (void)setUpWithDirectory:(NSString*)directory
                    korean:(BOOL)korean NS_SWIFT_NAME(setUp(directory:korean:));
+ (nullable AZGameInfo*)infoForGameAtPath:(NSString*)path NS_SWIFT_NAME(gameInfo(path:));

/// Returns the files of the games that were installed from CIA files.
+ (NSArray<NSString*>*)installedGames NS_SWIFT_NAME(installedGames());
+ (AZTitleKind)kindOfCIAAtPath:(NSString*)path NS_SWIFT_NAME(kindOfCIA(path:));
/// Blocks until the installation has ended, so it must not be called on the main thread. The
/// progress goes from 0 to 1.
+ (nullable NSString*)installCIAAtPath:(NSString*)path
                              progress:(void (^)(double progress))progress
    NS_SWIFT_NAME(installCIA(path:progress:));
/// Removes a game, or the update or add-on content of a game, from the emulated SD card.
+ (nullable NSString*)uninstall:(AZTitleKind)kind
                         ofGame:(uint64_t)titleID NS_SWIFT_NAME(uninstall(_:ofGame:));

+ (void)applySettings:(AZSettings*)settings NS_SWIFT_NAME(applySettings(_:));

/// The handler is called on the main thread.
+ (void)setKeyboardHandler:(void (^)(AZKeyboardRequest* request))handler
    NS_SWIFT_NAME(setKeyboardHandler(_:));

/// Starts the emulation thread. "stopped" is called on the main thread when it has ended.
+ (void)startGameAtPath:(NSString*)path
                  layer:(CAMetalLayer*)layer
                  width:(NSInteger)width
                 height:(NSInteger)height
                stopped:(void (^)(NSString* _Nullable error))stopped
    NS_SWIFT_NAME(startGame(path:layer:width:height:stopped:));
+ (void)resizeToWidth:(NSInteger)width
               height:(NSInteger)height NS_SWIFT_NAME(resize(width:height:));
+ (void)setPaused:(BOOL)paused NS_SWIFT_NAME(setPaused(_:));
/// The directory with the save data of a game. It exists once the game has created it.
+ (NSString*)saveDirectoryOfGame:(uint64_t)titleID NS_SWIFT_NAME(saveDirectory(ofGame:));

/// Blocks until the emulation thread has ended.
+ (void)stop;

/// The speed in percent and the frames per second of the last second, or 0 if no game is running.
+ (double)currentSpeed NS_SWIFT_NAME(currentSpeed());
+ (double)currentFrameRate NS_SWIFT_NAME(currentFrameRate());
/// The speed the game is limited to in percent, or 0 if it isn't limited.
+ (double)speedLimit NS_SWIFT_NAME(speedLimit());
/// The time in ms a frame of the console (1/60 s) took on average, split by what it was used for.
+ (double)processorTime NS_SWIFT_NAME(processorTime());
+ (double)graphicsTime NS_SWIFT_NAME(graphicsTime());
+ (double)displayTime NS_SWIFT_NAME(displayTime());

/// The number is a value of Settings::NativeButton.
+ (void)setButton:(NSInteger)button pressed:(BOOL)pressed NS_SWIFT_NAME(setButton(_:pressed:));
+ (void)setCirclePadX:(float)x y:(float)y NS_SWIFT_NAME(setCirclePad(x:y:));
+ (void)touchAtX:(NSInteger)x y:(NSInteger)y NS_SWIFT_NAME(touchAt(x:y:));
+ (void)releaseTouch;
/// 0: above each other, 1: side by side, 2: a large upper screen with the lower one next to it.
+ (void)setScreenLayout:(NSInteger)layout NS_SWIFT_NAME(setScreenLayout(_:));
+ (void)swapScreens;

+ (NSArray<AZStateInfo*>*)states;
+ (nullable NSString*)saveState:(NSInteger)slot NS_SWIFT_NAME(saveState(_:));
+ (nullable NSString*)loadState:(NSInteger)slot NS_SWIFT_NAME(loadState(_:));

+ (AZRoomConfig*)roomConfig;
/// These block until the server has answered.
+ (nullable NSString*)joinRoom:(AZRoomConfig*)config NS_SWIFT_NAME(joinRoom(_:));
+ (nullable NSString*)createRoom:(AZRoomConfig*)config
                            name:(NSString*)name
                      maxMembers:(NSInteger)maxMembers
    NS_SWIFT_NAME(createRoom(_:name:maxMembers:));
+ (void)leaveRoom;
+ (void)sendChat:(NSString*)message NS_SWIFT_NAME(sendChat(_:));
+ (AZRoomStatus*)roomStatus;
@end

NS_ASSUME_NONNULL_END
