// Runtime interface documented by CapyBar 0.10. See ThirdPartyNotices.txt.
#import "ShelfSession.h"
#import <dlfcn.h>
#import <objc/runtime.h>

@protocol SDMenuConfiguration
- (instancetype)initWithAllowedSystemItems:(NSArray<NSNumber *> *)items
                  allowedBundleIdentifiers:(NSArray<NSString *> *)apps;
@end
@protocol SDVisibilityToken
- (void)activateWithConfiguration:(id)configuration completionHandler:(void (^)(NSError *error))callback;
- (void)invalidate;
@end

static BOOL matches(Class type, SEL name, const char *signature) {
    Method method = type ? class_getInstanceMethod(type, name) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(signature, actual) == 0;
}

@implementation SDShelfSession {
    id<SDVisibilityToken> _request;
}

+ (BOOL)supported {
    static dispatch_once_t once;
    static BOOL ok;
    dispatch_once(&once, ^{
        NSOperatingSystemVersion system = NSProcessInfo.processInfo.operatingSystemVersion;
        if (system.majorVersion != 27 || system.minorVersion > 3) return;
        if (!dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore",
                    RTLD_LOCAL | RTLD_NOW)) return;
        Class config = NSClassFromString(@"MBAssessmentModeConfiguration");
        Class token = NSClassFromString(@"MBAssessmentModeAssertion");
        ok = matches(config, @selector(initWithAllowedSystemItems:allowedBundleIdentifiers:), "@32@0:8@16@24")
            && matches(token, @selector(init), "@16@0:8")
            && matches(token, @selector(activateWithConfiguration:completionHandler:), "v32@0:8@16@?24")
            && matches(token, @selector(invalidate), "v16@0:8");
    });
    return ok;
}

- (BOOL)beginWithVisibleApps:(NSArray<NSString *> *)identifiers completion:(void (^)(BOOL))completion {
    if (![SDShelfSession supported] || _request || !identifiers.count) return NO;
    // Preserve all system items, including indicators added after this build.
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:256];
    for (int i = 0; i < 256; ++i) [items addObject:@(i)];
    id<SDMenuConfiguration> config = [(id<SDMenuConfiguration>)[NSClassFromString(@"MBAssessmentModeConfiguration") alloc]
        initWithAllowedSystemItems:[items copy] allowedBundleIdentifiers:[identifiers copy]];
    if (!config) return NO;
    _request = [[NSClassFromString(@"MBAssessmentModeAssertion") alloc] init];
    if (!_request) return NO;
    [_request activateWithConfiguration:config completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error == nil); });
    }];
    return YES;
}

- (void)end {
    [_request invalidate];
    _request = nil;
}
- (void)dealloc { [self end]; }

@end
