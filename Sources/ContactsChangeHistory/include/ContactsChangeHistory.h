#import <Contacts/Contacts.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^ContactsChangeHistoryEventBlock)(CNChangeHistoryEvent *event, BOOL *stop);

BOOL ContactsEnumerateChangeHistory(
    CNContactStore *store,
    CNChangeHistoryFetchRequest *request,
    NSData *_Nullable *_Nullable currentHistoryToken,
    NSError *_Nullable *_Nullable error,
    NS_NOESCAPE ContactsChangeHistoryEventBlock block);

NS_ASSUME_NONNULL_END
