#import "Helper.h"

@interface NSExtension : NSObject
+ (instancetype)extensionWithIdentifier:(NSString *)identifier error:(NSError **)error;
- (void)beginExtensionRequestWithInputItems:(NSArray *)items completion:(void (^)(NSUUID *request))completion;
- (void)setRequestCompletionBlock:(void (^)(NSUUID *request, NSArray *items))block;
- (void)setRequestCancellationBlock:(void (^)(NSUUID *request, NSError *error))block;
- (void)setRequestInterruptionBlock:(void (^)(NSUUID *request))block;
@end

void helper_ask(NSDictionary<NSString *, id> *given, void (^done)(NSDictionary<NSString *, id> *, NSString *)) {
    __block BOOL over = NO;
    NSObject *lock = [NSObject new];
    // the running helper is gone with this object, so the answer lets go of it
    __block NSExtension *extension = nil;
    void (^finish)(NSDictionary *, NSString *) = ^(NSDictionary *answer, NSString *problem) {
        @synchronized(lock) {
            if (over) return;
            over = YES;
        }
        extension = nil;
        done(answer, problem);
    };
    // the tool that signs the app changes its ids, so the helper's is read from the app and not written down
    NSURL *place = [NSBundle.mainBundle.builtInPlugInsURL URLByAppendingPathComponent:@"Helper.appex"];
    NSString *identifier = [NSBundle bundleWithURL:place].bundleIdentifier;
    if (!identifier) return finish(nil, @"no Helper.appex in the app");
    Class type = NSClassFromString(@"NSExtension");
    if (![type respondsToSelector:@selector(extensionWithIdentifier:error:)]) return finish(nil, @"no NSExtension in this iOS");
    NSError *error = nil;
    extension = [type extensionWithIdentifier:identifier error:&error];
    if (!extension) return finish(nil, [NSString stringWithFormat:@"%@: %@", identifier, error ?: @"not found"]);
    [extension setRequestCompletionBlock:^(NSUUID *request, NSArray *items) {
        NSExtensionItem *item = items.firstObject;
        finish(item.userInfo ?: @{}, nil);
    }];
    [extension setRequestCancellationBlock:^(NSUUID *request, NSError *why) { finish(nil, why.description ?: @"cancelled"); }];
    [extension setRequestInterruptionBlock:^(NSUUID *request) { finish(nil, @"the helper was closed"); }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.userInfo = given;
    [extension beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *request) {
        if (!request) finish(nil, @"iOS did not start the helper");
    }];
}
