#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A temporary visibility request. Only available on compatible builds of macOS 27.
@interface SDShelfSession : NSObject
+ (BOOL)supported;
- (BOOL)beginWithVisibleApps:(NSArray<NSString *> *)identifiers
                completion:(void (^)(BOOL accepted))completion;
- (void)end;
@end

NS_ASSUME_NONNULL_END
