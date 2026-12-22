#import "Bridge.h"
#import <InputMethodKit/InputMethodKit.h>
#include <rime_api.h>

// Rime is a stateless spelling decoder here. Only the active query is kept.
// Personalization is handled once in the local, user-visible lexicon.
static RimeApi *rime;
static RimeSessionId session;
static NSString *current;
bool ZCStart(NSString *resources, NSString *state) {
    rime = rime_get_api();
    RIME_STRUCT(RimeTraits, traits);
    traits.app_name = "rime.eigentype";
    traits.distribution_name = "EigenType";
    traits.distribution_code_name = "EigenType";
    traits.distribution_version = "1.0";
    traits.shared_data_dir = resources.fileSystemRepresentation;
    traits.user_data_dir = state.fileSystemRepresentation;
    traits.log_dir = "";
    traits.min_log_level = 2;
    rime->setup(&traits);
    rime->initialize(&traits);
    session = rime->create_session();
    char idBuffer[80] = {0};
    if (!session) return false;
    rime->get_current_schema(session, idBuffer, sizeof(idBuffer));
    return !strcmp(idBuffer, "eigentype") || rime->select_schema(session, "eigentype");
}
void ZCReset(void) {
    if (session) rime->clear_composition(session);
    current = nil;
}
static void prepare(NSString *code) {
    if (![current isEqualToString:code]) {
        ZCReset();
        rime->set_input(session, code.UTF8String);
        current = [code copy];
    }
}
NSArray<NSString *> *ZCChoices(NSString *code, int start, int limit) {
    if (!session || !code.length) return @[];
    prepare(code);
    NSMutableArray *result = [NSMutableArray array];
    RimeCandidateListIterator it = {0};
    if (rime->candidate_list_from_index(session, &it, start)) {
        while (result.count < limit && rime->candidate_list_next(&it)) {
            if (it.candidate.text)
                [result addObject:@(it.candidate.text)];
        }
        rime->candidate_list_end(&it);
    }
    return result;
}
NSInteger ZCConsumed(NSString *code, int index) {
    prepare(code);
    RIME_STRUCT(RimeCandidatePreview, pv);
    NSInteger count = code.length;
    if (rime->highlight_candidate(session, index) && rime->get_candidate_preview(session, &pv)) {
        if (pv.text_after_selection) count -= strlen(pv.text_after_selection);
        rime->free_candidate_preview(&pv);
    }
    return count;
}
NSString *ZCPreedit(void) {
    RIME_STRUCT(RimeContext, context);
    NSString *text = @"";
    if (session && rime->get_context(session, &context)) {
        if (context.composition.preedit) text = @(context.composition.preedit);
        rime->free_context(&context);
    }
    return text;
}
void ZCStop(void) {
    if (session) rime->destroy_session(session);
    session = 0;
    if (rime) rime->finalize();
    rime = NULL;
}

// IMK clients vary in the ranges they can expose. A failed read on one
// side must not discard useful text on the other side.
static NSString *readSlice(id<IMKTextInput> input, NSRange range) {
    if (!range.length) return @"";
    @try {
        NSString *text = [input attributedSubstringFromRange:range].string;
        return text.length <= range.length ? text : nil;
    } @catch (NSException *unavailable) { return nil; }
}

bool ZCMatchesText(id client, NSRange range, NSString *expected) {
    return [readSlice(client,range) isEqualToString:expected];
}

NSArray<NSString *> *ZCNearby(id client, NSRange selection) {
    if (selection.location == NSNotFound || selection.length == NSNotFound) return @[@"",@""];
    id<IMKTextInput> input = client;
    NSUInteger start = selection.location, end = NSMaxRange(selection);
    NSUInteger n = MIN(start, 40);
    NSString *left = readSlice(input, NSMakeRange(start-n,n));
    if (!left.length && n > 8) left = readSlice(input, NSMakeRange(start-8,8));

    NSInteger length = NSNotFound;
    @try { length = [input length]; } @catch (NSException *unavailable) {}
    BOOL known = length != NSNotFound && length >= 0 && (NSUInteger)length >= end;
    NSUInteger count = known ? MIN(16, (NSUInteger)length-end) : 16;
    NSString *right = readSlice(input, NSMakeRange(end,count));
    if (!right.length && count > 2) right = readSlice(input, NSMakeRange(end,2));
    if (!right.length && count > 1) right = readSlice(input, NSMakeRange(end,1));
    return @[left ?: @"", right ?: @""];
}
