#import <Foundation/Foundation.h>

/// Starts our helper, a second process inside this app (Helper/), hands it `given` and passes on what it answers.
/// iOS offers apps no public way to start an extension of their own without a share sheet, so this uses the class behind it.
/// `done` gets the answer, or nil and why; on any thread, once.
void helper_ask(NSDictionary<NSString *, id> *_Nonnull given, void (^_Nonnull done)(NSDictionary<NSString *, id> *_Nullable answer, NSString *_Nullable problem));
