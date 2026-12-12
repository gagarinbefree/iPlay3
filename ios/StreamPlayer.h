#import <Foundation/Foundation.h>
#include "MusicShare.h"

/** Single-track player. Control on the main thread. The supplied queue owns all SMB access. */
@interface StreamPlayer : NSObject
/** Start a single stream. The caller keeps the SMB session alive until the work finishes. */
- (void)play:(NSString *)path session:(struct smb2_context *)session queue:(dispatch_queue_t)queue
      update:(void (^)(NSString *message, BOOL finished))update;
- (void)setPaused:(BOOL)paused;
- (void)stop;
@end
