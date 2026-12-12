#import <AVFoundation/AVFoundation.h>
#import "RateScan.h"

/** Updates are delivered on the main queue. A nil date denotes a live or incomplete scan. */
typedef void (^IPScanUpdate)(NSArray<NSDictionary *> *rows, BOOL busy, BOOL active,
                            NSString *status, NSDate *date);

/** Serializes AVAudioSession changes. Call public methods from the main thread only. */
@interface AudioDeviceManager : NSObject
/** Start a silent survey for the current route, optionally ignoring its saved result. */
- (void)inspect:(BOOL)manual update:(IPScanUpdate)update;
/** Invalidate callbacks and release the session on backgrounding or interruption. */
- (void)suspend;
/** Stable key for comparison across notifications from the same physical endpoint. */
+ (NSString *)currentKey;
@end
