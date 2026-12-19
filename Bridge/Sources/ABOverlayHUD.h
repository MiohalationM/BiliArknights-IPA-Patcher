// Draggable edge-snapping floating trigger and 2-tab dark tactical console UI.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol ABOverlayHUDDelegate <NSObject>
- (BOOL)overlayHUDPrepareBridge;
- (nullable NSString *)overlayHUDLastNote;
- (void)overlayHUDSelectChannel:(BOOL)bili;
- (void)overlayHUDTriggerQuickAccountSwitch;
- (NSString *)overlayHUDBuildSanitizedDiagnostics;
@end

@interface ABOverlayHUD : NSObject
@property(nonatomic, weak, nullable) id<ABOverlayHUDDelegate> delegate;
@property(nonatomic, readonly) BOOL consoleOpen;

- (void)attachToWindow:(UIWindow *)window;
- (void)syncStateNow;
- (void)closeConsoleAnimated:(BOOL)animated;
- (void)showToast:(NSString *)text;
@end

NS_ASSUME_NONNULL_END
