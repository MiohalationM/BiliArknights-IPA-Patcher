// Persistent custom runtime presets and floating console preferences (pure Foundation).
#import <Foundation/Foundation.h>
#import "ABPolicy.h"

NS_ASSUME_NONNULL_BEGIN

@interface ABRuntimePreset : NSObject <NSCopying>
@property(nonatomic, copy) NSString *presetId;
@property(nonatomic, copy) NSString *name;
@property(nonatomic) BOOL builtIn;
@property(nonatomic) NSInteger targetFPS;       // 0 = game default, 60, 90, 120
@property(nonatomic) BOOL thermalThrottle;
@property(nonatomic) BOOL showFPSBadge;
@property(nonatomic) BOOL hideHomeIndicator;
@property(nonatomic) BOOL mixBackgroundAudio;
@property(nonatomic) BOOL muteGameAudio;
@property(nonatomic) BOOL keepScreenAwake;

- (NSDictionary *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;
+ (NSArray<ABRuntimePreset *> *)defaultBuiltInPresets;
@end

@interface ABProfileStore : NSObject
@property(nonatomic, readonly) NSArray<ABRuntimePreset *> *presets;
@property(nonatomic, copy, readonly) NSString *activePresetId;
@property(nonatomic, readonly) ABRuntimePreset *activePreset;
@property(nonatomic) ABOverlayDisplayMode displayMode;
@property(nonatomic) ABSummonGestureMode summonGestureMode;
@property(nonatomic) BOOL afkReduceFPS;
@property(nonatomic) BOOL dockOnRight;
@property(nonatomic) double dockYRatio;

+ (instancetype)sharedStore;
- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (BOOL)selectPresetWithId:(NSString *)presetId;
- (void)updateActivePresetWithBlock:(void (^)(ABRuntimePreset *preset))block;
- (ABRuntimePreset *)createCustomPresetFromActiveWithName:(nullable NSString *)name;
- (BOOL)renamePresetWithId:(NSString *)presetId toName:(NSString *)newName;
- (BOOL)deletePresetWithId:(NSString *)presetId;
- (void)resetDockPosition;
- (void)setDockOnRight:(BOOL)onRight yRatio:(double)yRatio;
@end

NS_ASSUME_NONNULL_END
