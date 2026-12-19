#import "ABProfileStore.h"

static NSString *const kABPresetsKey = @"ABConsolePresetsV2";
static NSString *const kABActivePresetKey = @"ABConsoleActivePresetIdV2";
static NSString *const kABDisplayModeKey = @"ABConsoleDisplayModeV2";
static NSString *const kABSummonGestureKey = @"ABConsoleSummonGestureV2";
static NSString *const kABAFKReduceFPSKey = @"ABConsoleAFKReduceFPSV2";
static NSString *const kABDockOnRightKey = @"ABConsoleDockOnRightV2";
static NSString *const kABDockYRatioKey = @"ABConsoleDockYRatioV2";
static NSString *const kABMigratedEdgeDockKey = @"ABConsoleMigratedEdgeDockDefaultV2";

static NSInteger ABNormalizeTargetFPS(NSInteger fps) {
    if (fps == 60 || fps == 90 || fps == 120) return fps;
    return 0;
}

static double ABClampDockYRatio(double ratio) {
    if (!(ratio == ratio)) return 0.38; // NaN guard
    if (ratio < 0.04) return 0.04;
    if (ratio > 0.92) return 0.92;
    return ratio;
}

static NSString *ABSanitizePresetName(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return @"";
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length > 24) {
        NSRange seq = [trimmed rangeOfComposedCharacterSequenceAtIndex:24];
        NSUInteger cut = (seq.location > 0) ? seq.location : NSMaxRange(seq);
        trimmed = [[trimmed substringToIndex:cut]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    return trimmed;
}

@implementation ABRuntimePreset

- (id)copyWithZone:(NSZone *)zone {
    ABRuntimePreset *copy = [[[self class] allocWithZone:zone] init];
    copy.presetId = self.presetId;
    copy.name = self.name;
    copy.builtIn = self.builtIn;
    copy.targetFPS = self.targetFPS;
    copy.thermalThrottle = self.thermalThrottle;
    copy.showFPSBadge = self.showFPSBadge;
    copy.hideHomeIndicator = self.hideHomeIndicator;
    copy.mixBackgroundAudio = self.mixBackgroundAudio;
    copy.muteGameAudio = self.muteGameAudio;
    copy.keepScreenAwake = self.keepScreenAwake;
    return copy;
}

- (NSDictionary *)toDictionary {
    return @{
        @"presetId": self.presetId ?: @"",
        @"name": self.name ?: @"",
        @"builtIn": @(self.builtIn),
        @"targetFPS": @(ABNormalizeTargetFPS(self.targetFPS)),
        @"thermalThrottle": @(self.thermalThrottle),
        @"showFPSBadge": @(self.showFPSBadge),
        @"hideHomeIndicator": @(self.hideHomeIndicator),
        @"mixBackgroundAudio": @(self.mixBackgroundAudio),
        @"muteGameAudio": @(self.muteGameAudio),
        @"keepScreenAwake": @(self.keepScreenAwake),
    };
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *pid = [dict[@"presetId"] isKindOfClass:NSString.class] ? dict[@"presetId"] : nil;
    NSString *name = ABSanitizePresetName(dict[@"name"]);
    if (!pid.length || !name.length) return nil;

    ABRuntimePreset *p = [ABRuntimePreset new];
    p.presetId = pid;
    p.name = name;
    p.builtIn = [dict[@"builtIn"] respondsToSelector:@selector(boolValue)] ? [dict[@"builtIn"] boolValue] : NO;
    p.targetFPS = [dict[@"targetFPS"] respondsToSelector:@selector(integerValue)]
        ? ABNormalizeTargetFPS([dict[@"targetFPS"] integerValue]) : 0;
    p.thermalThrottle = [dict[@"thermalThrottle"] respondsToSelector:@selector(boolValue)]
        ? [dict[@"thermalThrottle"] boolValue] : YES;
    p.showFPSBadge = [dict[@"showFPSBadge"] respondsToSelector:@selector(boolValue)]
        ? [dict[@"showFPSBadge"] boolValue] : NO;
    p.hideHomeIndicator = [dict[@"hideHomeIndicator"] respondsToSelector:@selector(boolValue)]
        ? [dict[@"hideHomeIndicator"] boolValue] : YES;
    p.mixBackgroundAudio = [dict[@"mixBackgroundAudio"] respondsToSelector:@selector(boolValue)]
        ? [dict[@"mixBackgroundAudio"] boolValue] : YES;
    p.muteGameAudio = [dict[@"muteGameAudio"] respondsToSelector:@selector(boolValue)]
        ? [dict[@"muteGameAudio"] boolValue] : NO;
    p.keepScreenAwake = [dict[@"keepScreenAwake"] respondsToSelector:@selector(boolValue)]
        ? [dict[@"keepScreenAwake"] boolValue] : NO;
    return p;
}

+ (NSArray<ABRuntimePreset *> *)defaultBuiltInPresets {
    ABRuntimePreset *daily = [ABRuntimePreset new];
    daily.presetId = @"builtin.daily";
    daily.name = @"日常省电";
    daily.builtIn = YES;
    daily.targetFPS = 0;
    daily.thermalThrottle = YES;
    daily.showFPSBadge = NO;
    daily.hideHomeIndicator = YES;
    daily.mixBackgroundAudio = YES;
    daily.muteGameAudio = NO;
    daily.keepScreenAwake = NO;

    ABRuntimePreset *highFps = [ABRuntimePreset new];
    highFps.presetId = @"builtin.highfps";
    highFps.name = @"高难高刷";
    highFps.builtIn = YES;
    highFps.targetFPS = 120;
    highFps.thermalThrottle = YES;
    highFps.showFPSBadge = YES;
    highFps.hideHomeIndicator = YES;
    highFps.mixBackgroundAudio = YES;
    highFps.muteGameAudio = NO;
    highFps.keepScreenAwake = YES;

    ABRuntimePreset *afk = [ABRuntimePreset new];
    afk.presetId = @"builtin.afk";
    afk.name = @"挂机摸鱼";
    afk.builtIn = YES;
    afk.targetFPS = 0;
    afk.thermalThrottle = YES;
    afk.showFPSBadge = NO;
    afk.hideHomeIndicator = YES;
    afk.mixBackgroundAudio = YES;
    afk.muteGameAudio = YES;
    afk.keepScreenAwake = YES;

    return @[daily, highFps, afk];
}

@end

@interface ABProfileStore ()
@property(nonatomic, strong) NSUserDefaults *defaults;
@property(nonatomic, strong) NSMutableArray<ABRuntimePreset *> *mutablePresets;
@property(nonatomic, copy, readwrite) NSString *activePresetId;
@end

@implementation ABProfileStore

+ (instancetype)sharedStore {
    static ABProfileStore *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ABProfileStore alloc] initWithUserDefaults:NSUserDefaults.standardUserDefaults];
    });
    return instance;
}

- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _defaults = defaults ?: NSUserDefaults.standardUserDefaults;
    _mutablePresets = [NSMutableArray array];
    [self loadFromDefaults];
    return self;
}

- (void)loadFromDefaults {
    [self.mutablePresets removeAllObjects];
    NSData *raw = [self.defaults dataForKey:kABPresetsKey];
    if (raw.length > 0) {
        id parsed = [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil];
        if ([parsed isKindOfClass:NSArray.class]) {
            NSMutableSet<NSString *> *seen = [NSMutableSet set];
            for (id item in (NSArray *)parsed) {
                ABRuntimePreset *preset = [ABRuntimePreset fromDictionary:item];
                if (preset && ![seen containsObject:preset.presetId]) {
                    [seen addObject:preset.presetId];
                    [self.mutablePresets addObject:preset];
                }
            }
        }
    }
    if (self.mutablePresets.count == 0) {
        [self.mutablePresets addObjectsFromArray:[ABRuntimePreset defaultBuiltInPresets]];
    }

    NSString *savedActive = [self.defaults stringForKey:kABActivePresetKey];
    if (savedActive.length && [self presetForId:savedActive] != nil) {
        _activePresetId = [savedActive copy];
    } else {
        _activePresetId = [self.mutablePresets.firstObject.presetId copy];
    }

    NSInteger savedMode = [self.defaults objectForKey:kABDisplayModeKey] != nil
        ? [self.defaults integerForKey:kABDisplayModeKey]
        : (NSInteger)ABOverlayDisplayModeEdgeDock;
    if (savedMode < ABOverlayDisplayModeStartupOnly || savedMode > ABOverlayDisplayModeHidden) {
        savedMode = ABOverlayDisplayModeEdgeDock;
    }
    _displayMode = (ABOverlayDisplayMode)savedMode;

    NSInteger savedGesture = [self.defaults objectForKey:kABSummonGestureKey] != nil
        ? [self.defaults integerForKey:kABSummonGestureKey]
        : (NSInteger)ABSummonGestureTopCenterTripleTap;
    if (savedGesture < ABSummonGestureTopCenterTripleTap || savedGesture > ABSummonGestureThreeFingerOnly) {
        savedGesture = ABSummonGestureTopCenterTripleTap;
    }
    _summonGestureMode = (ABSummonGestureMode)savedGesture;

    if ([self.defaults objectForKey:kABAFKReduceFPSKey] != nil) {
        _afkReduceFPS = [self.defaults boolForKey:kABAFKReduceFPSKey];
    } else {
        _afkReduceFPS = YES;
    }

    if ([self.defaults objectForKey:kABDockOnRightKey] != nil) {
        _dockOnRight = [self.defaults boolForKey:kABDockOnRightKey];
    } else {
        _dockOnRight = YES;
    }

    if ([self.defaults objectForKey:kABDockYRatioKey] != nil) {
        _dockYRatio = ABClampDockYRatio([self.defaults doubleForKey:kABDockYRatioKey]);
    } else {
        _dockYRatio = 0.38;
    }

    // One-time migration from pre-r9 test builds whose default was StartupOnly + top-corner 0.08.
    if (![self.defaults boolForKey:kABMigratedEdgeDockKey]) {
        if ([self.defaults objectForKey:kABDisplayModeKey] != nil &&
            _displayMode == ABOverlayDisplayModeStartupOnly) {
            _displayMode = ABOverlayDisplayModeEdgeDock;
            [self.defaults setInteger:(NSInteger)_displayMode forKey:kABDisplayModeKey];
        }
        if ([self.defaults objectForKey:kABDockYRatioKey] != nil && fabs(_dockYRatio - 0.08) < 0.01) {
            _dockYRatio = 0.38;
            [self.defaults setDouble:_dockYRatio forKey:kABDockYRatioKey];
        }
        [self.defaults setBool:YES forKey:kABMigratedEdgeDockKey];
    }
}

- (void)persistPresets {
    NSMutableArray<NSDictionary *> *arr = [NSMutableArray arrayWithCapacity:self.mutablePresets.count];
    for (ABRuntimePreset *p in self.mutablePresets) {
        [arr addObject:[p toDictionary]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    if (data) {
        [self.defaults setObject:data forKey:kABPresetsKey];
    }
    [self.defaults setObject:self.activePresetId forKey:kABActivePresetKey];
}

- (nullable ABRuntimePreset *)presetForId:(NSString *)presetId {
    for (ABRuntimePreset *p in self.mutablePresets) {
        if ([p.presetId isEqualToString:presetId]) return p;
    }
    return nil;
}

- (NSArray<ABRuntimePreset *> *)presets {
    NSMutableArray<ABRuntimePreset *> *copies = [NSMutableArray arrayWithCapacity:self.mutablePresets.count];
    for (ABRuntimePreset *p in self.mutablePresets) {
        [copies addObject:[p copy]];
    }
    return copies;
}

- (ABRuntimePreset *)activePreset {
    ABRuntimePreset *found = [self presetForId:self.activePresetId] ?: self.mutablePresets.firstObject;
    return [found copy];
}

- (BOOL)selectPresetWithId:(NSString *)presetId {
    if (![self presetForId:presetId]) return NO;
    self.activePresetId = presetId;
    [self.defaults setObject:self.activePresetId forKey:kABActivePresetKey];
    return YES;
}

- (void)updateActivePresetWithBlock:(void (^)(ABRuntimePreset *preset))block {
    if (!block) return;
    ABRuntimePreset *target = [self presetForId:self.activePresetId] ?: self.mutablePresets.firstObject;
    if (!target) return;
    block(target);
    target.targetFPS = ABNormalizeTargetFPS(target.targetFPS);
    [self persistPresets];
}

- (NSString *)nextDefaultCustomPresetName {
    NSMutableSet<NSString *> *usedNames = [NSMutableSet set];
    for (ABRuntimePreset *p in self.mutablePresets) {
        [usedNames addObject:p.name];
    }
    for (NSUInteger idx = 1; idx < 100; ++idx) {
        NSString *candidate = [NSString stringWithFormat:@"配置 %lu", (unsigned long)idx];
        if (![usedNames containsObject:candidate]) return candidate;
    }
    return @"自定义配置";
}

- (ABRuntimePreset *)createCustomPresetFromActiveWithName:(nullable NSString *)name {
    ABRuntimePreset *base = [self activePreset];
    ABRuntimePreset *created = [base copy];
    created.presetId = [@"custom." stringByAppendingString:NSUUID.UUID.UUIDString.lowercaseString];
    created.builtIn = NO;
    NSString *cleaned = ABSanitizePresetName(name ?: @"");
    created.name = cleaned.length > 0 ? cleaned : [self nextDefaultCustomPresetName];
    [self.mutablePresets addObject:created];
    self.activePresetId = created.presetId;
    [self persistPresets];
    return [created copy];
}

- (BOOL)renamePresetWithId:(NSString *)presetId toName:(NSString *)newName {
    ABRuntimePreset *target = [self presetForId:presetId];
    if (!target) return NO;
    NSString *cleaned = ABSanitizePresetName(newName);
    if (!cleaned.length) return NO;
    target.name = cleaned;
    [self persistPresets];
    return YES;
}

- (BOOL)deletePresetWithId:(NSString *)presetId {
    ABRuntimePreset *target = [self presetForId:presetId];
    if (!target || target.builtIn || self.mutablePresets.count <= 1) return NO;
    [self.mutablePresets removeObject:target];
    if ([self.activePresetId isEqualToString:presetId]) {
        self.activePresetId = self.mutablePresets.firstObject.presetId;
    }
    [self persistPresets];
    return YES;
}

- (void)setDisplayMode:(ABOverlayDisplayMode)displayMode {
    if (displayMode < ABOverlayDisplayModeStartupOnly || displayMode > ABOverlayDisplayModeHidden) {
        displayMode = ABOverlayDisplayModeEdgeDock;
    }
    _displayMode = displayMode;
    [self.defaults setInteger:(NSInteger)displayMode forKey:kABDisplayModeKey];
}

- (void)setSummonGestureMode:(ABSummonGestureMode)summonGestureMode {
    if (summonGestureMode < ABSummonGestureTopCenterTripleTap || summonGestureMode > ABSummonGestureThreeFingerOnly) {
        summonGestureMode = ABSummonGestureTopCenterTripleTap;
    }
    _summonGestureMode = summonGestureMode;
    [self.defaults setInteger:(NSInteger)summonGestureMode forKey:kABSummonGestureKey];
}

- (void)setAfkReduceFPS:(BOOL)afkReduceFPS {
    _afkReduceFPS = afkReduceFPS;
    [self.defaults setBool:afkReduceFPS forKey:kABAFKReduceFPSKey];
}

- (void)setDockOnRight:(BOOL)onRight yRatio:(double)yRatio {
    _dockOnRight = onRight;
    _dockYRatio = ABClampDockYRatio(yRatio);
    [self.defaults setBool:_dockOnRight forKey:kABDockOnRightKey];
    [self.defaults setDouble:_dockYRatio forKey:kABDockYRatioKey];
}

- (void)resetDockPosition {
    [self setDockOnRight:YES yRatio:0.38];
}

@end
