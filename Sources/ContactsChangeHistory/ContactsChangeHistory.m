#import "ContactsChangeHistory.h"

BOOL ContactsEnumerateChangeHistory(
    CNContactStore *store,
    CNChangeHistoryFetchRequest *request,
    NSData *_Nullable *_Nullable currentHistoryToken,
    NSError *_Nullable *_Nullable error,
    NS_NOESCAPE ContactsChangeHistoryEventBlock block)
{
    @try {
        NSError *fetchError = nil;
        CNFetchResult<NSEnumerator<CNChangeHistoryEvent *> *> *result =
            [store enumeratorForChangeHistoryFetchRequest:request error:&fetchError];
        if (result == nil) {
            if (error != NULL) { *error = fetchError; }
            return NO;
        }
        if (currentHistoryToken != NULL) { *currentHistoryToken = result.currentHistoryToken; }
        BOOL stop = NO;
        for (CNChangeHistoryEvent *event in result.value) {
            block(event, &stop);
            if (stop) { break; }
        }
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"ContactsChangeHistory" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: exception.reason ?: exception.name}];
        }
        return NO;
    }
}
