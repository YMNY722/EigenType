#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
bool ZCStart(NSString *resources, NSString *state);
NSArray<NSString *> *ZCChoices(NSString *code, int start, int limit);
NSInteger ZCConsumed(NSString *code, int index);
NSString *ZCPreedit(void);
void ZCReset(void);
void ZCStop(void);
NSArray<NSString *> *ZCNearby(id client, NSRange selection);
bool ZCMatchesText(id client, NSRange range, NSString *expected);
NS_ASSUME_NONNULL_END
