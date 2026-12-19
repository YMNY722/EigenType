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
    traits.app_name = "rime.zhici";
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
    return !strcmp(idBuffer, "zhici") || rime->select_schema(session, "zhici");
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

// A single short, read-only window around the insertion point. Some hosts
// expose only the marked range. Let those use the local composition history.
NSArray<NSString *> *ZCNearby(id client) {
    id<IMKTextInput> input = client;
    NSString *left = @"", *right = @"";
    @try {
        NSRange selection = [input selectedRange];
        if (selection.location == NSNotFound) return @[left, right];
        NSUInteger n = MIN(selection.location, 40);
        if (n) left = [input attributedSubstringFromRange:NSMakeRange(selection.location - n, n)].string ?: @"";
        NSInteger end = [input length];
        NSUInteger pos = NSMaxRange(selection);
        if (end > 0 && (NSUInteger)end > pos) {
            right = [input attributedSubstringFromRange:NSMakeRange(pos, MIN(16, end - pos))].string ?: @"";
        }
    } @catch (NSException *unavailable) { }
    return @[left, right];
}
