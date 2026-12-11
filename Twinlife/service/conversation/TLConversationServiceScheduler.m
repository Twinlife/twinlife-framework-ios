/*
 *  Copyright (c) 2019-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <stdlib.h>
#import <libkern/OSAtomic.h>

#import <CocoaLumberjack.h>

#import "TLQueue.h"
#import "TLConversationServiceImpl.h"
#import "TLConversationServiceScheduler.h"
#import "TLJobServiceImpl.h"

#import "TLTwinlifeImpl.h"
#import "TLConversationServiceIQ.h"
#import "TLConversationServiceProvider.h"
#import "TLGroupConversationImpl.h"
#import "TLPushFileOperation.h"
#import "TLPushObjectOperation.h"
#import "TLPushTwincodeOperation.h"
#import "TLPushGeolocationOperation.h"
#import "TLGroupOperation.h"
#import "TLConversationConnection.h"
#import "TLPeerCallServiceImpl.h"

#if 0
// static const int ddLogLevel = DDLogLevelVerbose;
static const int ddLogLevel = DDLogLevelInfo;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

// Limit the number of P2P conversation that can be opened at a time.
// If we are running in foreground, a higher limit is used.
static const int MAX_ACTIVE_CONVERSATIONS = 12;
static const int MAX_FOREGROUND_ACTIVE_CONVERSATIONS = 12;
static const int MAX_BACKGROUND_ACTIVE_CONVERSATIONS = 8;
static const int64_t DELAY_AFTER_ONLINE = 500; // ms to wait after we get online to schedule operations
static const int64_t DELAY_BEFORE_SCHEDULE = 500; // ms to wait after scheduling again some operations
static const int64_t MAX_FOREGROUND_IDLE_TIME = 120 * 1000; // ms
static const int64_t MAX_BACKGROUND_IDLE_TIME = 5 * 1000; // ms
static const NSTimeInterval IDLE_FOREGROUND_FIRST_CHECK_DELAY = 10.0; // First check on idle P2P connection after 10s.
static const NSTimeInterval IDLE_BACKGROUND_FIRST_CHECK_DELAY = 1.0; // First check on idle P2P connection after 1s.
static const NSTimeInterval IDLE_FOREGROUND_CHECK_DELAY = 5.0; // Then, other check for idle P2P connection each 5s.
static const NSTimeInterval IDLE_BACKGROUND_CHECK_DELAY = 1.0; // Then, other check for idle P2P connection each 1s.
static const NSTimeInterval RETRY_IMMEDIATELY_DELAY = 0.5; // Time to wait before retrying a P2P connection.
static const int64_t RESCHEDULE_DELAY = 100; // ms to wait before running the scheduler when a conversation cannot start.
static const int64_t SCHEDULE_SPREAD_DELAY = 50; // ms between two outgoing P2P connection creations.
static const double TIME_INFINITY = 1.0e10; // A very long time in ms.
static const int64_t EXPIRATION_DELAY = 14 * 24 * 3600 * 1000; // ms (14 days)

// Maximum number of conversations that are checked by a single session-prepare request.
static const int MAX_SESSION_PREPARE_CONVERSATIONS = 64;
static const int64_t SESSION_PREPARE_RETRY_DELAY = 10 * 1000; // ms to wait after a session-prepare timeout

// Special priority returned by the server when the peer twincode has expired.
static const int PRIORITY_REVOKED = -2;
//
// Interface: TLConversationOperationQueue
//

@interface TLConversationOperationQueue : TLQueue

@property (readonly, nonnull) TLDatabaseIdentifier *conversationId;
@property (nullable) TLConversationImpl *conversationImpl;
@property NSDate *deadline;

- (nonnull instancetype) initWithConversation:(nonnull TLConversationImpl *)conversation;

- (nonnull instancetype) initWithConversationId:(nonnull TLDatabaseIdentifier *)conversationId;

- (void)removeOperationsWithList:(nonnull NSMutableArray<NSNumber *> *)list;

@end

//
// Interface: TLSessionCandidate
//

/// A conversation whose peer can be reached with the priority given by the session-prepare.
@interface TLSessionCandidate : NSObject

@property (readonly) int priority;
@property (readonly, nonnull) TLConversationImpl *conversationImpl;

- (nonnull instancetype)initWithPriority:(int)priority conversation:(nonnull TLConversationImpl *)conversation;

@end

//
// Interface: TLConversationServiceScheduler
//

@interface TLConversationServiceScheduler ()<TLJob, TLBackgroundJobObserver>

@property (readonly, nonnull) TLTwinlife *twinlife;
@property (readonly, nonnull) TLJobService *jobService;
@property (readonly, nonnull) TLPeerCallService *peerCallService;
@property (readonly, nonnull) TLConversationService *conversationService;
@property (readonly, nonnull) NSMutableArray<TLConversationOperationQueue*> *activeOperations;
@property (readonly, nonnull) NSMutableArray<TLConversationConnection*> *activeConnections;
@property (readonly, nonnull) TLQueue *waitingOperations;
@property (readonly, nonnull) NSMutableDictionary<TLDatabaseIdentifier*, TLConversationOperationQueue*> *conversationId2Operations;
@property (readonly, nonnull) TLConversationServiceProvider *serviceProvider;
@property (readonly, nonnull) dispatch_queue_t executorQueue;
@property (nullable) NSMutableDictionary<TLDatabaseIdentifier*, NSMutableArray<TLConversationServiceOperation *>*> *deferredOperations;
@property (nullable) TLJobId *scheduleJobId;
@property (nullable) NSDate *nextIdleCheckTime;
/// The scheduler must not create outgoing P2P connections before that time (ms).  When it is in
/// the future, a call to scheduleOperations is planned at that time.
@property int64_t nextScheduleTime;
@property int currentLimit;
/// The operation queues for which a session-prepare request is in progress (nil if there is none).
@property (nullable) NSArray<TLConversationOperationQueue *> *preparingOperations;

/// Called when the application goes in background.
- (void)onEnterBackground;

/// Schedule the operations to be executed once we are online.
- (void)scheduleOperations;

- (void)prepareOperationsWithList:(nonnull NSArray<TLConversationOperationQueue *> *)list;

@end

//
// Implementation: TLConversationOperationQueue
//

#undef LOG_TAG
#define LOG_TAG @"TLConversationOperationQueue"

@implementation TLConversationOperationQueue

- (nonnull instancetype) initWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ initWithConversation: %@", LOG_TAG, conversation.identifier);

    self = [super initWithComparator:^NSComparisonResult(id<NSObject> obj1, id<NSObject> obj2) {
        TLConversationServiceOperation *operation1 = (TLConversationServiceOperation *)obj1;
        TLConversationServiceOperation *operation2 = (TLConversationServiceOperation *)obj2;
        
        return [operation1 compareWithOperation:operation2];
    }];
    if (self) {
        _conversationId = conversation.identifier;
        _conversationImpl = conversation;
    }
    return self;
}

- (nonnull instancetype) initWithConversationId:(nonnull TLDatabaseIdentifier *)conversationId {
    DDLogVerbose(@"%@ initWithConversationId: %@", LOG_TAG, conversationId);
    
    self = [super initWithComparator:^NSComparisonResult(id<NSObject> obj1, id<NSObject> obj2) {
        TLConversationServiceOperation *operation1 = (TLConversationServiceOperation *)obj1;
        TLConversationServiceOperation *operation2 = (TLConversationServiceOperation *)obj2;
        
        return [operation1 compareWithOperation:operation2];
    }];
    if (self) {
        _conversationId = conversationId;
    }
    return self;
}

- (NSComparisonResult)compareWithOperationQueue:(nonnull TLConversationOperationQueue *)queue {

    // If there is a deadline, sort on it.
    if (self.deadline && queue.deadline) {
        NSComparisonResult result = [self.deadline compare:queue.deadline];
        if (result != NSOrderedSame) {
            return result;
        }
    } else if (queue.deadline) {
        return NSOrderedAscending;
    } else if (self.deadline) {
        return NSOrderedDescending;
    }

    if (self.queue.count == 0) {
        // Two empty queues are ordered on their conversation id to keep the comparison consistent.
        return queue.queue.count == 0 ? [self compareIdentifierWithOperationQueue:queue] : NSOrderedDescending;
    }
    if (queue.queue.count == 0) {
        return NSOrderedAscending;
    }

    // Look at the first operation.
    TLConversationServiceOperation *operation1 = self.queue[0];
    TLConversationServiceOperation *operation2 = queue.queue[0];
    if (operation1.timestamp != operation2.timestamp) {
        return operation1.timestamp < operation2.timestamp ? NSOrderedAscending : NSOrderedDescending;
    }
    if (self.queue.count != queue.queue.count) {
        return self.queue.count < queue.queue.count ? NSOrderedAscending : NSOrderedDescending;
    }
    return [self compareIdentifierWithOperationQueue:queue];
}

- (NSComparisonResult)compareIdentifierWithOperationQueue:(nonnull TLConversationOperationQueue *)queue {

    long identifier1 = self.conversationId.identifier;
    long identifier2 = queue.conversationId.identifier;
    if (identifier1 == identifier2) {
        return NSOrderedSame;
    }
    return identifier1 < identifier2 ? NSOrderedAscending : NSOrderedDescending;
}

- (void)removeOperationsWithList:(nonnull NSMutableArray<NSNumber *> *)list {
    DDLogVerbose(@"%@ removeOperationsWithList: %@", LOG_TAG, list);

    if (self.queue.count == 0) {

        return;
    }

    // Collect the operations to remove: the list and the queue must not be modified while we iterate on them.
    NSMutableArray<TLConversationServiceOperation *> *toRemove = nil;
    for (TLConversationServiceOperation *operation in self.queue) {
        NSUInteger pos = [list indexOfObject:@(operation.id)];
        if (pos != NSNotFound) {
            [list removeObjectAtIndex:pos];
            if (!toRemove) {
                toRemove = [[NSMutableArray alloc] init];
            }
            [toRemove addObject:operation];
        }
    }
    if (toRemove) {
        [self.queue removeObjectsInArray:toRemove];
    }
}

@end

//
// Implementation: TLSessionCandidate
//

#undef LOG_TAG
#define LOG_TAG @"TLSessionCandidate"

@implementation TLSessionCandidate

- (nonnull instancetype)initWithPriority:(int)priority conversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ initWithPriority: %d conversation: %@", LOG_TAG, priority, conversation.identifier);

    self = [super init];
    if (self) {
        _priority = priority;
        _conversationImpl = conversation;
    }
    return self;
}

@end

//
// Implementation: TLConversationServiceScheduler
//

#undef LOG_TAG
#define LOG_TAG @"TLConversationServiceScheduler"

@implementation TLConversationServiceScheduler

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife conversationService:(nonnull TLConversationService *)conversationService serviceProvider:(nonnull TLConversationServiceProvider *)serviceProvider executorQueue:(nonnull dispatch_queue_t)executorQueue {
    DDLogVerbose(@"%@ initWithTwinlife: %@ conversationService: %@ serviceProvider: %@", LOG_TAG, twinlife, conversationService, serviceProvider);

    self = [super init];
    if (self) {
        _twinlife = twinlife;
        _jobService = [twinlife getJobService];
        _jobService.backgroundJobObserver = self;
        _peerCallService = [twinlife getPeerCallService];
        _conversationId2Operations = [[NSMutableDictionary alloc] init];
        _conversationService = conversationService;
        _activeOperations = [[NSMutableArray alloc] initWithCapacity:MAX_ACTIVE_CONVERSATIONS];
        _activeConnections = [[NSMutableArray alloc] initWithCapacity:MAX_ACTIVE_CONVERSATIONS];
        _serviceProvider = serviceProvider;
        _nextScheduleTime = 0;
        _currentLimit = 0;
        _waitingOperations = [[TLQueue alloc] initWithComparator:^NSComparisonResult(id<NSObject> obj1, id<NSObject> obj2) {
            TLConversationOperationQueue *queue1 = (TLConversationOperationQueue *)obj1;
            TLConversationOperationQueue *queue2 = (TLConversationOperationQueue *)obj2;
            
            return [queue1 compareWithOperationQueue:queue2];
        }];
        _executorQueue = executorQueue;
    }
    return self;
}

#pragma mark - Initialization methods

- (void)loadOperations {
    DDLogVerbose(@"%@ loadOperations", LOG_TAG);
    
    dispatch_async(self.executorQueue, ^{
        [self loadOperationsInternal];
    });
}

- (void)loadOperationsInternal {
    DDLogVerbose(@"%@ loadOperationsInternal", LOG_TAG);

    NSMutableDictionary<TLDatabaseIdentifier *, NSMutableArray<TLConversationServiceOperation *> *> *operations = [self.serviceProvider loadOperations];
    NSMutableArray<TLConversationServiceOperation *> *expiredOperations = nil;
    NSMutableArray<TLConversationOperationQueue *> *toUpdateList = nil;
    int64_t now = [[NSDate date] timeIntervalSince1970] * 1000;
    int64_t expireDeadline = now - EXPIRATION_DELAY;
    BOOL hasOperations = NO;
    @synchronized(self) {
        // Step 1: remove the conversations which have no operations
        // (we must use allKeys due to the removeObject being called while we iterate).
        for (TLDatabaseIdentifier *conversationId in [self.conversationId2Operations allKeys]) {
            if (!operations[conversationId]) {
                TLConversationOperationQueue *lOperations = self.conversationId2Operations[conversationId];
                [self.conversationId2Operations removeObjectForKey:conversationId];
                if (lOperations) {
                    [self.activeOperations removeObject:lOperations];
                    [self.waitingOperations removeObject:lOperations];
                }
            }
        }

        // Step 2: remove the operations which have been processed and add the new ones.
        for (TLDatabaseIdentifier *conversationId in operations) {
            NSMutableArray<TLConversationServiceOperation *> *list = operations[conversationId];

            TLConversationOperationQueue *lOperations = self.conversationId2Operations[conversationId];
            BOOL created = !lOperations;
            if (created) {
                lOperations = [[TLConversationOperationQueue alloc] initWithConversationId:conversationId];
            } else {
                // The waiting list is sorted on the queue content: take the queue out before modifying it
                // (it is put back by prepareOperationsWithList: unless it is active).
                [self.waitingOperations removeObject:lOperations];
                [lOperations removeAllObjects];
            }

            for (TLConversationServiceOperation *operation in list) {
                
                // If the operation is queued for a very long time, update the associated descriptor and drop it.
                if (operation.timestamp < expireDeadline) {
                    if (!expiredOperations) {
                        expiredOperations = [[NSMutableArray alloc] init];
                    }
                    [expiredOperations addObject:operation];
                    continue;
                }
                
                [lOperations addObject:operation allowDuplicate:NO];
                hasOperations = YES;
            }

            // Collect the waiting operations when all the operation queues are known and initialized (for the comparison).
            if (lOperations.count > 0) {
                if (created) {
                    self.conversationId2Operations[conversationId] = lOperations;
                }
                if (!toUpdateList) {
                    toUpdateList = [[NSMutableArray alloc] init];
                }
                [toUpdateList addObject:lOperations];

            } else if (!created) {
                // All the operations of the conversation have expired: forget the queue.
                [self.conversationId2Operations removeObjectForKey:conversationId];
                [self.activeOperations removeObject:lOperations];
            }
        }
    }
    
    DDLogInfo(@"%@ loadOperationsInternal loaded %lu conversations", LOG_TAG, (unsigned long)operations.count);

    // If we have at least one operation, load the conversations so that we know the group and their members.
    if (toUpdateList) {
        [self prepareOperationsWithList:toUpdateList];
    }

    // If we are online, prepare and schedule the operations.
    if (hasOperations && [self.conversationService isTwinlifeOnline]) {
        [self scheduleOperations];
    }

    if (expiredOperations) {
        DDLogInfo(@"%@ loadOperationsInternal found %lu expired operations", LOG_TAG, (unsigned long)expiredOperations.count);

        [self expireWithOperations:expiredOperations];
    }
}

- (void)expireOperationWithOperation:(nonnull TLConversationServiceOperation *)operation descriptor:(nonnull TLDescriptor *)descriptor {
    DDLogVerbose(@"%@ expireOperationWithOperation: %@ descriptor: %@", LOG_TAG, operation, descriptor);

    // Mark the descriptor to show that the send operation failed.
    if (descriptor.sentTimestamp == 0) {
        id<TLConversation> conversation = [self.conversationService getConversationWithId:operation.conversationId];

        descriptor.sentTimestamp = -1;
        descriptor.readTimestamp = -1;
        descriptor.receivedTimestamp = -1;
        [self.serviceProvider updateDescriptorTimestamps:descriptor];

        if (conversation) {
            [self.serviceProvider setAnnotationWithDescriptor:descriptor peerTwincodeOutbound:[conversation peerTwincodeOutbound] type:TLDescriptorAnnotationTypeError value:[TLConversationService fromErrorCode:TLBaseServiceErrorCodeExpired]];
        }
    }
}

- (void)expireWithOperations:(nonnull NSMutableArray<TLConversationServiceOperation *> *)operations {
    DDLogVerbose(@"%@ expireWithOperations: %@", LOG_TAG, operations);

    for (TLConversationServiceOperation *operation in operations) {
        int64_t descriptorId = operation.descriptor;
        if (descriptorId != 0) {
            TLDescriptor *descriptor = [self.serviceProvider loadDescriptorWithId:descriptorId];
            if (descriptor && [operation expireWithDescriptor:descriptor]) {
                [self expireOperationWithOperation:operation descriptor:descriptor];
            }
        }

        [self.serviceProvider deleteOperationWithOperationId:operation.id];
    }
}

- (void)prepareOperationsWithList:(nonnull NSArray<TLConversationOperationQueue *> *)list {
    DDLogInfo(@"%@ prepareOperationsWithList prepare %lu operation queues", LOG_TAG, (unsigned long)list.count);
    
    int64_t now = [[NSDate date] timeIntervalSince1970] * 1000;
    NSMutableArray<TLConversationServiceOperation *> *toDelete = nil;

    // Find the conversation object and prepare it to start scheduling its operations.
    for (TLConversationOperationQueue *operations in list) {
        id<TLConversation> conversation = operations.conversationImpl;
        if (!conversation) {
            conversation = [self.conversationService getConversationWithId:operations.conversationId];
        }
        if (conversation && [conversation isKindOfClass:[TLConversationImpl class]]) {
            TLConversationImpl *conversationImpl = (TLConversationImpl *)conversation;

            // Compute a deadline to execute the operations based on:
            // - the last retry time,
            // - the last delay position that was configured and saved in the database
            int64_t deadline;
            if (conversationImpl.lastRetryTime > 0 && conversationImpl.lastConnectTime <= conversationImpl.lastRetryTime) {
                deadline = conversationImpl.lastRetryTime + conversationImpl.delay + 10 * conversationImpl.delayPos;
            } else {
                deadline = now;
            }
            NSDate *deadlineDate = [[NSDate alloc] initWithTimeIntervalSince1970:deadline / 1000.0];
            DDLogInfo(@"%@ deadline for %@: %@", LOG_TAG, conversationImpl.databaseId, deadlineDate);

            @synchronized(self) {
                // The waiting list is sorted on the deadline: take the queue out before changing it.
                [self.waitingOperations removeObject:operations];
                operations.conversationImpl = conversationImpl;
                operations.deadline = deadlineDate;

                // Put the operation queue in the waiting list unless it is active (a P2P connection is running).
                if (![self.activeOperations containsObject:operations]) {
                    [self.waitingOperations addObject:operations allowDuplicate:NO];
                }
            }
            // Reset the retry delay to make sure we are trying to connect again.
            //[conversationImpl resetDelay];

        } else {
            // The conversation does not exist: forget the queue and collect its operations while holding the lock.
            @synchronized(self) {
                [self.conversationId2Operations removeObjectForKey:operations.conversationId];
                [self.activeOperations removeObject:operations];
                [self.waitingOperations removeObject:operations];
                if (operations.count > 0) {
                    if (!toDelete) {
                        toDelete = [[NSMutableArray alloc] init];
                    }
                    [toDelete addObjectsFromArray:operations.queue];
                }
            }
        }
    }

    if (toDelete) {
        for (TLConversationServiceOperation *operation in toDelete) {
            [self.serviceProvider deleteOperationWithOperationId:operation.id];
        }
    }
}

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@: onTwinlifeOnline", LOG_TAG);

    // Invalidate a possible job that was created in the past.  If it is still enabled, the runJob()
    // could be executed immediately when that job has expired and because we are also online,
    // this would execute `scheduleOperations()` and we could try to start creating outgoing P2P
    // connections before the DELAY_AFTER_ONLINE below (we want to accept first incoming P2P).
    [self updateScheduleJobWithJobId:nil];

    // A session-prepare that was sent on the previous connection will not be answered.
    @synchronized(self) {
        self.preparingOperations = nil;
    }

    // A twinlife::conversation::synchronize was asked in the past but it didn't complete.
    // do it immediately because we have the connection to Twinlife server and this may not
    // be the case if the P2P connection reaches the timeout.
    NSMutableArray<TLConversationImpl *> *toSynchronize = nil;
    @synchronized(self) {
        for (TLConversationOperationQueue *operations in self.waitingOperations.queue) {
            TLConversationImpl *conversationImpl = operations.conversationImpl;
            if (conversationImpl && conversationImpl.needSynchronize) {
                if (!toSynchronize) {
                    toSynchronize = [[NSMutableArray alloc] init];
                }
                [toSynchronize addObject:conversationImpl];
            }
        }
    }
    if (toSynchronize) {
        for (TLConversationImpl *conversationImpl in toSynchronize) {
            [self.conversationService askConversationSynchronizeWithConversation:conversationImpl];
        }
    }

    if ([self.jobService isForeground]) {
        [self scheduleOperations];
    } else {
        @synchronized(self) {
            [self deferScheduleWithNow:[[NSDate date] timeIntervalSince1970] * 1000 delay:DELAY_AFTER_ONLINE extend:YES];
        }

        // When we are in background and get the connection, there is a great chance that we are
        // awaken due to a push and we can receive an incoming P2P connection.
        // It's best to process them before trying to create outgoing P2P connections.  The goal is
        // to reduce the possible BUSY termination that occurs when the 2 devices open a P2P
        // connection at the same time.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, DELAY_AFTER_ONLINE * NSEC_PER_MSEC), self.executorQueue, ^{
            [self scheduleOperations];
        });
    }
}

- (void)onTwinlifeSuspend {
    DDLogVerbose(@"%@: onTwinlifeSuspend", LOG_TAG);

    @synchronized(self) {
        [self.activeOperations removeAllObjects];
        [self.waitingOperations removeAllObjects];
        [self.activeConnections removeAllObjects];
        [self.conversationId2Operations removeAllObjects];
        self.nextScheduleTime = 0;
        self.preparingOperations = nil;
    }
}

#pragma mark - JobService

- (void)onEnterBackground {
    DDLogVerbose(@"%@ onEnterBackground", LOG_TAG);

    BOOL schedule = NO;
    @synchronized (self) {
        if (!self.deferredOperations) {
            return;
        }

        // Move the deferrable operations to their final operation queue.
        for (TLDatabaseIdentifier *conversationId in self.deferredOperations) {
            NSMutableArray<TLConversationServiceOperation *> *deferredList = self.deferredOperations[conversationId];
            id<TLConversation> conversation = [self.conversationService getConversationWithId:conversationId];
            if (!conversation || !deferredList || ![conversation isKindOfClass:[TLConversationImpl class]]) {
                continue;
            }

            TLConversationImpl *conversationImpl = (TLConversationImpl *)conversation;
            TLConversationConnection *connection = conversationImpl.connection;
            BOOL isActive = connection && [self.activeConnections containsObject:connection];
            TLConversationOperationQueue *operations = self.conversationId2Operations[conversationId];
            if (!operations) {
                operations = [[TLConversationOperationQueue alloc] initWithConversation:conversationImpl];
                self.conversationId2Operations[conversationId] = operations;

            } else {
                // Temporarily remove the operations from the waiting list because adding an item may re-order the list.
                if (!isActive) {
                    [self.waitingOperations removeObject:operations];
                }
            }
            for (TLConversationServiceOperation *operation in deferredList) {
                [operations addObject:operation allowDuplicate:NO];
            }
            if (!isActive) {
                [self.waitingOperations addObject:operations allowDuplicate:NO];
            }
            schedule = schedule || isActive || self.activeOperations.count < MAX_BACKGROUND_ACTIVE_CONVERSATIONS;
        }

        self.deferredOperations = nil;
    }

    if (schedule) {
        [self scheduleOperations];
    }
}

#pragma mark - Scheduler methods

- (int)getActiveConversationsLimit {

    int limit = [self.jobService isForeground] ? MAX_FOREGROUND_ACTIVE_CONVERSATIONS : MAX_BACKGROUND_ACTIVE_CONVERSATIONS;

    if (limit != self.currentLimit) {
        DDLogInfo(@"%@ getActiveConversationsLimit set to %d", LOG_TAG, limit);

        self.currentLimit = limit;
    }
    return limit;
}

- (void)scheduleOperationsWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ scheduleOperationsWithConversation: %@", LOG_TAG, conversation.identifier);

    BOOL canExecute;
    BOOL needReschedule = NO;
    int limit = [self getActiveConversationsLimit];
    TLConversationOperationQueue *operations;
    @synchronized(self) {
        operations = self.conversationId2Operations[conversation.identifier];

        if (!operations || operations.count == 0) {
            return;
        }
        canExecute = conversation.connection != nil;
        if (!canExecute && [conversation hasPeer] && [self.twinlife isTwinlifeOnline]) {
            NSDate *now = [NSDate date];
            canExecute = ((self.activeOperations.count < limit)
                          && (!operations.deadline || [now compare:operations.deadline] != NSOrderedAscending));

            // Check if we must trigger the scheduler for other pending operations.
            if (!canExecute && self.enable && self.waitingOperations.count > 0) {
                needReschedule = [self deferScheduleWithNow:[now timeIntervalSince1970] * 1000 delay:RESCHEDULE_DELAY extend:NO];
            }
        }
    }
    if (canExecute) {
        DDLogInfo(@"%@ scheduleOperationsWithConversation: %@ execute %lu operations", LOG_TAG, conversation.identifier, (unsigned long)operations.count);

        [self.conversationService executeOperationWithConversation:conversation];

    } else if (needReschedule) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, RESCHEDULE_DELAY * NSEC_PER_MSEC), self.executorQueue, ^{
            [self scheduleOperations];
        });
    }
}

- (void)scheduleJobWithDelay:(NSTimeInterval)delay {
    DDLogVerbose(@"%@ scheduleJobWithDelay: %f", LOG_TAG, delay);

    if (delay != TIME_INFINITY) {
        [self updateScheduleJobWithJobId:[self.jobService scheduleWithJob:self delay:delay priority:TLJobPriorityMessage]];
    } else {
        [self updateScheduleJobWithJobId:nil];
    }
}

/// Install the job that runs the scheduler and cancel the previous job.  The scheduleOperations is called from
/// several threads: the job id is protected by the scheduler lock but the job service is called outside of that lock.
- (void)updateScheduleJobWithJobId:(nullable TLJobId *)jobId {
    DDLogVerbose(@"%@ updateScheduleJobWithJobId: %@", LOG_TAG, jobId);

    TLJobId *previousJobId;
    @synchronized(self) {
        previousJobId = self.scheduleJobId;
        self.scheduleJobId = jobId;
    }
    if (previousJobId) {
        [previousJobId cancel];
    }
}

- (void)scheduleOperations {
    DDLogVerbose(@"%@ scheduleOperations", LOG_TAG);

    NSTimeInterval nextDelay = TIME_INFINITY;
    NSDate *now = [NSDate date];

    // If the scheduler is disabled, we only have to handle a job for IDLE detection.
    // Likewise if we are disconnected, we must handle P2P close.
    // In these cases, we don't schedule operations.
    if (!self.enable || ![self.twinlife isTwinlifeOnline]) {
        @synchronized(self) {
            if (self.nextIdleCheckTime) {
                nextDelay = [self.nextIdleCheckTime timeIntervalSinceDate:now];
            }
        }
        [self scheduleJobWithDelay:nextDelay];
        return;
    }

    int limit = [self getActiveConversationsLimit];
    int scheduled = 0;
    int active;
    int pending;
    NSMutableArray<TLConversationOperationQueue *> *prepareList = nil;
    NSMutableArray<TLSessionTarget *> *targets = nil;

    // Look at the pending operations and get the closest deadline.
    NSDate *deadline = nil;
    NSTimeInterval idleDelay = TIME_INFINITY;
    @synchronized(self) {
        // Outgoing P2P connections must not be created before the next schedule time.
        NSDate *nextScheduleDate = [[NSDate alloc] initWithTimeIntervalSince1970:self.nextScheduleTime / 1000.0];
        BOOL isDeferred = [now compare:nextScheduleDate] == NSOrderedAscending;

        active = (int) self.activeOperations.count;
        pending = (int) self.waitingOperations.count;

        if (active > 0) {
            for (TLConversationOperationQueue *operations in self.activeOperations) {
                TLConversationServiceOperation *firstOperation = [operations firstObject];
                if (firstOperation && operations.conversationImpl && [firstOperation canExecuteWithConversation:operations.conversationImpl]) {
                    [self.conversationService executeFirstOperationWithConversation:operations.conversationImpl operation:firstOperation];
                }
            }
        }

        // Look at the waiting conversations when we can create P2P connections and there is no
        // session-prepare in progress (the scheduler is called again when we get the response).
        BOOL canPrepare = !isDeferred && !self.preparingOperations;
        int position = 0;
        while (canPrepare && active + scheduled < limit && position < pending) {
            TLConversationOperationQueue *operations = (TLConversationOperationQueue *)self.waitingOperations.queue[position];
            position++;
            if (!operations || !operations.conversationImpl) {
                continue;
            }

            TLConversationImpl *conversationImpl = operations.conversationImpl;
            if (![conversationImpl hasPeer]) {
                continue;
            }

            if (conversationImpl.connection) {
                // A P2P connection exists for the conversation: no need to ask the server.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, scheduled * SCHEDULE_SPREAD_DELAY * NSEC_PER_MSEC), self.executorQueue, ^{
                    [self.conversationService executeOperationWithConversation:conversationImpl];
                });
                scheduled++;
                continue;
            }

            if (operations.deadline && [now compare:operations.deadline] == NSOrderedAscending) {
                deadline = operations.deadline;
                break;
            }

            // A P2P connection is required: ask the server whether the peer can be reached.
            // We can check more conversations than the limit: it is enforced when we get the response.
            if (!prepareList) {
                prepareList = [[NSMutableArray alloc] init];
                targets = [[NSMutableArray alloc] init];
            } else if (prepareList.count >= MAX_SESSION_PREPARE_CONVERSATIONS) {
                break;
            }
            [prepareList addObject:operations];
            [targets addObject:[[TLSessionTarget alloc] initWithTwincodeOutboundId:conversationImpl.twincodeOutboundId peerTwincodeOutboundId:conversationImpl.peerTwincodeOutboundId]];
        }
        if (prepareList) {
            self.preparingOperations = prepareList;
        }

        // We were called too early: make sure the scheduler runs again at the next schedule time.
        if (isDeferred && pending > 0 && (!deadline || [nextScheduleDate compare:deadline] == NSOrderedAscending)) {
            deadline = nextScheduleDate;
        }

        if (self.nextIdleCheckTime) {
            idleDelay = [self.nextIdleCheckTime timeIntervalSinceDate:now];
        }
        if (deadline) {
            nextDelay = [deadline timeIntervalSinceDate:now];
        }
        if (idleDelay < nextDelay) {
            nextDelay = idleDelay;
        }
    }

    [self scheduleJobWithDelay:nextDelay];

    DDLogInfo(@"%@ scheduleOperations active=%d scheduled=%d preparing=%lu pending=%d limit=%d deadline=%@ nextDelay=%f", LOG_TAG, active, scheduled, (unsigned long)prepareList.count, pending - scheduled, limit, deadline, nextDelay);

    // Ask the server the priority of the peers before creating the P2P connections.
    if (prepareList) {
        [self.peerCallService sessionPrepareWithTargets:targets withBlock:^(TLBaseServiceErrorCode errorCode, NSArray<TLSessionPriority *> *priorities) {
            [self onSessionPrepareWithOperations:prepareList errorCode:errorCode priorities:priorities];
        }];
    }
}

/// Response received from the server after the session-prepare: create the P2P connections for the
/// conversations whose peer has a positive priority, starting with the highest priority and without
/// exceeding the limit of active P2P connections.  The conversations whose peer cannot be awakened are
/// put back in the waiting queue with a new deadline and the peer is asked to synchronize.
/// The conversations whose peer twincode is not valid are deleted as for a REVOKED termination.
///
/// @param preparingOperations the operation queues that were checked by the session-prepare.
/// @param errorCode the error code returned by the server.
/// @param priorities the list of peer twincodes with their priority.
- (void)onSessionPrepareWithOperations:(nonnull NSArray<TLConversationOperationQueue *> *)preparingOperations errorCode:(TLBaseServiceErrorCode)errorCode priorities:(nullable NSArray<TLSessionPriority *> *)priorities {
    DDLogVerbose(@"%@ onSessionPrepareWithOperations: %lu errorCode: %d priorities: %@", LOG_TAG, (unsigned long)preparingOperations.count, errorCode, priorities);

    int limit = [self getActiveConversationsLimit];
    int64_t now = [[NSDate date] timeIntervalSince1970] * 1000;
    NSMutableArray<TLConversationImpl *> *startList = [[NSMutableArray alloc] init];
    NSMutableArray<TLConversationImpl *> *revokedList = nil;
    NSMutableArray<TLConversationImpl *> *synchronizeList = nil;
    int unreachable = 0;
    int64_t delay;
    BOOL needReschedule = NO;
    @synchronized(self) {
        // Ignore the response of an old request (re-connection or sign out in the middle).
        if (self.preparingOperations != preparingOperations) {

            return;
        }
        self.preparingOperations = nil;

        // We are disconnected: ignore and wait for the re-connection to schedule the operations again.
        // If we are still connected, the request has timed out and we must try again later.
        if (errorCode == TLBaseServiceErrorCodeTwinlifeOffline) {
            if ([self.twinlife isTwinlifeOnline]) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, SESSION_PREPARE_RETRY_DELAY * NSEC_PER_MSEC), self.executorQueue, ^{
                    [self scheduleOperations];
                });
            }

            return;
        }

        // Keep the highest priority for each peer twincode.  If the server failed to handle the request,
        // there is no priority and we proceed as if every peer can be reached.
        NSMutableDictionary<NSUUID *, NSNumber *> *peerPriorities = nil;
        if (errorCode == TLBaseServiceErrorCodeSuccess && priorities) {
            peerPriorities = [[NSMutableDictionary alloc] init];
            for (TLSessionPriority *priority in priorities) {
                NSNumber *current = peerPriorities[priority.peerTwincodeOutboundId];
                if (!current || current.intValue < priority.priority) {
                    peerPriorities[priority.peerTwincodeOutboundId] = @(priority.priority);
                }
            }
        }

        NSMutableArray<TLSessionCandidate *> *candidates = [[NSMutableArray alloc] init];
        for (TLConversationOperationQueue *operations in preparingOperations) {
            TLConversationImpl *conversationImpl = operations.conversationImpl;

            // The conversation was removed or it became active while we were waiting for the server.
            if (!conversationImpl || ![self.waitingOperations containsObject:operations]) {
                continue;
            }

            int priority;
            if (!peerPriorities) {
                priority = 1;
            } else {
                NSNumber *value = peerPriorities[conversationImpl.peerTwincodeOutboundId];
                priority = value ? value.intValue : 0;
            }
            if (priority > 0) {
                [candidates addObject:[[TLSessionCandidate alloc] initWithPriority:priority conversation:conversationImpl]];
                continue;
            }

            // The peer twincode is not valid: the conversation is deleted as for a REVOKED termination.
            if (priority == PRIORITY_REVOKED) {
                if (!revokedList) {
                    revokedList = [[NSMutableArray alloc] init];
                }
                [revokedList addObject:conversationImpl];
                continue;
            }

            // The peer is not connected and it cannot be awakened: don't create the P2P connection and try
            // again later with the highest retry delay as for a GONE termination.
            // The list must be removed from the waiting queue to change its deadline.
            [self.waitingOperations removeObject:operations];
            [conversationImpl nextDelayWithTerminateReason:TLPeerConnectionServiceTerminateReasonNoWakeup];
            operations.deadline = [[NSDate alloc] initWithTimeIntervalSince1970:(now + conversationImpl.delay) / 1000.0];
            [self.waitingOperations addObject:operations allowDuplicate:NO];
            unreachable++;

            // Ask the peer to synchronize as we do when the P2P connection is closed, unless the
            // first operation is already a synchronize (see closeWithConnection).
            id<NSObject> firstObject = [operations firstObject];
            if ([firstObject isKindOfClass:[TLConversationServiceOperation class]]) {
                TLConversationServiceOperation *firstOperation = (TLConversationServiceOperation *)firstObject;
                if (firstOperation.type != TLConversationServiceOperationTypeSynchronizeConversation) {
                    if (!synchronizeList) {
                        synchronizeList = [[NSMutableArray alloc] init];
                    }
                    [synchronizeList addObject:conversationImpl];
                }
            }
        }

        // Highest priority first (the sort is stable: the waiting order is kept for a same priority).
        [candidates sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(TLSessionCandidate *c1, TLSessionCandidate *c2) {
            if (c1.priority == c2.priority) {
                return NSOrderedSame;
            }
            return c1.priority > c2.priority ? NSOrderedAscending : NSOrderedDescending;
        }];

        // Do not create more P2P connections than the limit: the remaining conversations stay in the
        // waiting queue and they are scheduled again when a P2P connection is closed.
        int active = (int)self.activeOperations.count;
        for (TLSessionCandidate *candidate in candidates) {
            if (active + (int)startList.count >= limit) {
                break;
            }
            [startList addObject:candidate.conversationImpl];
        }

        // A P2P connection was closed while we were waiting for the server: the outgoing P2P
        // connections must not be created before the next schedule time.
        delay = now < self.nextScheduleTime ? self.nextScheduleTime - now : 0;

        // Run the scheduler again once the P2P connections are started to setup the job for the new
        // deadlines or to check the next waiting conversations when the limit is not reached.
        if ((startList.count > 0 || unreachable > 0 || active < limit) && self.waitingOperations.count > 0) {
            int64_t scheduleDelay = delay + (int64_t)startList.count * SCHEDULE_SPREAD_DELAY + DELAY_BEFORE_SCHEDULE;
            needReschedule = [self deferScheduleWithNow:now delay:scheduleDelay extend:YES];
        }
    }

    DDLogInfo(@"%@ onSessionPrepare errorCode=%d prepared=%lu start=%lu unreachable=%d revoked=%lu limit=%d", LOG_TAG, errorCode, (unsigned long)preparingOperations.count, (unsigned long)startList.count, unreachable, (unsigned long)revokedList.count, limit);

    // Delete the revoked conversations and ask the peers that cannot be awakened to synchronize
    // (from the conversation executor to release the thread that received the response).
    if (revokedList) {
        for (TLConversationImpl *conversationImpl in revokedList) {
            dispatch_async(self.executorQueue, ^{
                [self.conversationService revokeConversation:conversationImpl];
            });
        }
    }
    if (synchronizeList) {
        for (TLConversationImpl *conversationImpl in synchronizeList) {
            dispatch_async(self.executorQueue, ^{
                [self.conversationService askConversationSynchronizeWithConversation:conversationImpl];
            });
        }
    }

    for (TLConversationImpl *conversationImpl in startList) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), self.executorQueue, ^{
            [self.conversationService executeOperationWithConversation:conversationImpl];
        });
        delay += SCHEDULE_SPREAD_DELAY;
    }
    if (needReschedule) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (delay + DELAY_BEFORE_SCHEDULE) * NSEC_PER_MSEC), self.executorQueue, ^{
            [self scheduleOperations];
        });
    }
}

/// Set the next schedule time before which the scheduler must not create outgoing P2P connections.
/// This method must be called with the scheduler lock.  When it returns YES, the caller must
/// call scheduleOperations after the given delay.
///
/// @param now the current time in ms.
/// @param delay the delay in ms to wait before the scheduler can create outgoing P2P connections.
/// @param extend when YES, a next schedule time which is in the future is moved if it is before
///               the new delay.  When NO, it is kept since the scheduler will already be called.
/// @return YES if the next schedule time was changed.
- (BOOL)deferScheduleWithNow:(int64_t)now delay:(int64_t)delay extend:(BOOL)extend {
    DDLogVerbose(@"%@ deferScheduleWithNow: %lld delay: %lld extend: %d", LOG_TAG, now, delay, extend);

    int64_t time = now + delay;
    if (now < self.nextScheduleTime && (!extend || time <= self.nextScheduleTime)) {

        return NO;
    }
    self.nextScheduleTime = time;
    return YES;
}

- (void)runJob {
    DDLogVerbose(@"%@ runJob", LOG_TAG);
    
    // The job is running: forget it so that scheduleOperations does not cancel it.
    @synchronized(self) {
        self.scheduleJobId = nil;
    }
    [self processIdleConnections];
    [self scheduleOperations];
}

- (nullable TLConversationServiceOperation *)getOperationWithConversation:(nonnull TLConversationImpl *)conversation requestId:(int64_t)requestId {
    DDLogVerbose(@"%@ getOperationWithConversation: %@ requestId: %lld", LOG_TAG, conversation.identifier, requestId);
    
    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversation.identifier];
        if (operations) {
            for (TLConversationServiceOperation *operation in operations.queue) {
                if (operation.requestId == requestId) {
                    DDLogInfo(@"%@ getOperationWithConversation: %@ requestId: %lld operationType=%d", LOG_TAG, conversation.identifier, requestId, operation.type);
                    return operation;
                }
            }
        }
    }
    DDLogInfo(@"%@ getOperationWithConversation: %@ requestId: %lld operation not found", LOG_TAG, conversation.identifier, requestId);
    return nil;
}

- (nullable TLConversationServiceOperation *)getFirstOperationWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ getFirstOperationWithConversation: %@", LOG_TAG, conversation.identifier);

    TLConversationServiceOperation *operation;
    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversation.identifier];
        if (!operations || operations.count == 0) {
            return nil;
        }
        operation = operations.queue[0];
    }

    // TBD - add timestamp
    if (operation.requestId != TLConversationServiceOperation.NO_REQUEST_ID) {
        return nil;
    }

    DDLogInfo(@"%@ getFirstOperationWithConversationId: %@ operationType=%d", LOG_TAG, conversation.identifier, operation.type);

    return operation;
}

- (nullable TLConversationServiceOperation *)getFirstActiveOperationWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ getFirstActiveOperationWithConversation: %@", LOG_TAG, conversation.identifier);

    TLConversationServiceOperation *operation;
    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversation.identifier];
        if (!operations || operations.count == 0) {
            return nil;
        }
        operation = operations.queue[0];
    }

    if (operation.requestId == TLConversationServiceOperation.NO_REQUEST_ID) {
        return nil;
    }

    DDLogInfo(@"%@ getFirstActiveOperationWithConversation: %@ operationType=%d", LOG_TAG, conversation.identifier, operation.type);

    return operation;
}

- (nullable TLNotificationContent *)prepareNotificationWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ prepareNotificationWithConversation: %@", LOG_TAG, conversation.identifier);
    
    TLPeerConnectionServiceNotificationOperation operation = TLPeerConnectionServiceNotificationOperationNotDefined;
    TLPeerConnectionServiceNotificationPriority priority = TLPeerConnectionServiceNotificationPriorityNotDefined;
    TLNotificationContent* notification = [[TLNotificationContent alloc] initWithPriority:priority operation:operation timeToLive:0];
    
    TLConversationOperationQueue *operations;
    @synchronized(self) {
        operations = self.conversationId2Operations[conversation.identifier];
        if (!operations) {
            DDLogInfo(@"%@ prepareNotificationWithConversation: %@ no operation", LOG_TAG, conversation.identifier);
            return nil;
        }

        // Move the operations from the waiting list to the active list.
        [self.waitingOperations removeObject:operations];
        if (operations.count == 0) {
            DDLogInfo(@"%@ prepareNotificationWithConversation: %@ empty operation list", LOG_TAG, conversation.identifier);

            [self.conversationId2Operations removeObjectForKey:conversation.identifier];
            [self.activeOperations removeObject:operations];
            return nil;
        }

        if (![self.activeOperations containsObject:operations]) {
            operations.deadline = nil;
            [self.activeOperations addObject:operations];
        }

        for (TLConversationServiceOperation *operation in operations.queue) {
            switch (operation.type) {
                case TLConversationServiceOperationTypePushObject:
                    notification.operation = TLPeerConnectionServiceNotificationOperationPushMessage;
                    notification.priority = TLPeerConnectionServiceNotificationPriorityHigh;
                    break;
                        
                case TLConversationServiceOperationTypePushFile: {
                    notification.priority = TLPeerConnectionServiceNotificationPriorityHigh;
                    if (notification.operation == TLPeerConnectionServiceNotificationOperationPushMessage || ![operation isKindOfClass:[TLPushFileOperation class]]) {
                        break;
                    }
                    notification.operation = TLPeerConnectionServiceNotificationOperationPushFile;
                    TLPushFileOperation *pushFileOperation = (TLPushFileOperation *)operation;
                    TLFileDescriptor *fileDescriptor = pushFileOperation.fileDescriptor;
                    if (!fileDescriptor) {
                        TLDescriptor *descriptor = [self.serviceProvider loadDescriptorWithId:pushFileOperation.descriptor];
                        if (descriptor) {
                            switch ([descriptor getType]) {
                                case TLDescriptorTypeImageDescriptor:
                                    notification.operation = TLPeerConnectionServiceNotificationOperationPushImage;
                                    break;
                                        
                                case TLDescriptorTypeAudioDescriptor:
                                    notification.operation = TLPeerConnectionServiceNotificationOperationPushAudio;
                                    break;
                                        
                                case TLDescriptorTypeVideoDescriptor:
                                    notification.operation = TLPeerConnectionServiceNotificationOperationPushVideo;
                                    break;
                                        
                                case TLDescriptorTypeNamedFileDescriptor:
                                    notification.operation = TLPeerConnectionServiceNotificationOperationPushFile;
                                    break;
                                        
                                default:
                                    break;
                            }
                        }
                    }
                    break;
                }
                        
                default:
                    break;
            }
            if (notification.operation == TLPeerConnectionServiceNotificationOperationPushMessage) {
                break;
            }
        }
    }
    if (notification.operation == TLPeerConnectionServiceNotificationOperationNotDefined) {
        notification.priority = TLPeerConnectionServiceNotificationPriorityLow;
    }

    DDLogInfo(@"%@ prepareNotificationWithConversation: %@ operation.count=%d", LOG_TAG, conversation.identifier, (int)operations.count);
    return notification;
}

- (nullable TLConversationServiceOperation *)startOperationsWithConnection:(nonnull TLConversationConnection *)connection state:(TLConversationState)state {
    DDLogVerbose(@"%@ startOperationsWithConnection: %@ state: %d", LOG_TAG, connection.conversation.uuid, state);

    BOOL needScheduleUpdate = NO;
    TLConversationImpl *conversationImpl = connection.conversation;
    TLDatabaseIdentifier *conversationId = conversationImpl.identifier;
    TLConversationServiceOperation *operation = nil;
    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversationId];

        // Operations for the conversation are now active: move them from waiting to active list.
        if (operations) {
            if (![self.activeOperations containsObject:operations]) {
                [self.activeOperations addObject:operations];
            }
            [self.waitingOperations removeObject:operations];
            operations.deadline = nil;
        }

        // Keep track of opened conversations even if they have no operations.
        if (state == TLConversationStateOpen) {
            if (self.deferredOperations) {
                NSMutableArray<TLConversationServiceOperation *> *deferredList = [self.deferredOperations objectForKey:conversationId];
                if (deferredList) {
                    // We have some deferred operations, move them to the active list of operations.
                    [self.deferredOperations removeObjectForKey:conversationId];
                    if (self.deferredOperations.count == 0) {
                        self.deferredOperations = nil;
                    }
                    if (!operations) {
                        operations = [[TLConversationOperationQueue alloc] initWithConversation:conversationImpl];
                        self.conversationId2Operations[conversationId] = operations;
                    }
                    for (TLConversationServiceOperation *deferredOperation in deferredList) {
                        [operations addObject:deferredOperation allowDuplicate:NO];
                    }
                }
            }
            if (![self.activeConnections containsObject:connection]) {
                [self.activeConnections addObject:connection];
            }
            [connection touch];

            // Get first operation
            if (operations && operations.count > 0) {
                operation = operations.queue[0];

                if (operation.requestId != TLConversationServiceOperation.NO_REQUEST_ID) {
                    operation = nil;
                }
            }
        }

        // P2P connection is opened, setup the IDLE timer for the first opened connection.
        if (state == TLConversationStateOpen && !self.nextIdleCheckTime) {
            BOOL isForeground = [self.jobService isForeground];
            NSDate *now = [NSDate date];
            self.nextIdleCheckTime = [[NSDate alloc] initWithTimeInterval:isForeground ? IDLE_FOREGROUND_FIRST_CHECK_DELAY : IDLE_BACKGROUND_FIRST_CHECK_DELAY sinceDate:now];
            needScheduleUpdate = [self deferScheduleWithNow:[now timeIntervalSince1970] * 1000 delay:DELAY_BEFORE_SCHEDULE extend:YES];
        }
    }
    if (needScheduleUpdate) {
        DDLogVerbose(@"%@ startIdleTimer for: %@", LOG_TAG, conversationImpl.uuid);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, DELAY_BEFORE_SCHEDULE * NSEC_PER_MSEC), self.executorQueue, ^{
            [self scheduleOperations];
        });
    }
    if (state == TLConversationStateOpen) {
        DDLogInfo(@"%@ startOperationsWithConnection: %@ operation: %@", LOG_TAG, conversationId, operation);

        [conversationImpl resetDelay];
    }
    return operation;
}

- (BOOL)closeWithConnection:(nonnull TLConversationConnection *)connection retryImmediately:(BOOL)retryImmediately {
    DDLogVerbose(@"%@ closeWithConnection: %@ next delay: %lld retryImmediately: %d", LOG_TAG, connection.conversation.identifier, connection.conversation.delay, retryImmediately);
    
    BOOL synchronizePeerNotification = NO;
    BOOL needReschedule = NO;
    TLConversationOperationQueue *operations;
    TLConversationImpl *conversation = connection.conversation;
    @synchronized(self) {
        if (![self.activeConnections containsObject:connection]) {
            DDLogInfo(@"%@ closeWithConnection: %@ was not active", LOG_TAG, conversation.identifier);
        }
        [self.activeConnections removeObject:connection];

        operations = self.conversationId2Operations[conversation.identifier];
        if (operations) {
            [self.activeOperations removeObject:operations];
            [self.waitingOperations removeObject:operations];

            for (TLConversationServiceOperation *operation in operations.queue) {
                [operation updateWithRequestId:TLConversationServiceOperation.NO_REQUEST_ID];
            }
            if (operations.count > 0) {
                TLConversationServiceOperation *operation = operations.queue[0];
                synchronizePeerNotification = !retryImmediately && operation.type != TLConversationServiceOperationTypeSynchronizeConversation;
                NSTimeInterval delay = retryImmediately ? RETRY_IMMEDIATELY_DELAY : conversation.delay / 1000.0;

                // Put back the operations in the waiting queue with a new deadline.
                operations.deadline = [[NSDate alloc] initWithTimeIntervalSinceNow:delay];
                [self.waitingOperations addObject:operations allowDuplicate:NO];
            } else {
                [self.conversationId2Operations removeObjectForKey:conversation.identifier];
                operations = nil;
            }
        }

        // The scheduler must wait before creating other outgoing P2P connections and it must then
        // be triggered for the other pending operations.
        needReschedule = [self deferScheduleWithNow:[[NSDate date] timeIntervalSince1970] * 1000 delay:DELAY_BEFORE_SCHEDULE extend:YES] && self.enable;

        // No active connection, clear immediately the idle check time to avoid a spurious schedule
        // created by scheduleOperations for the IDLE detection check.
        if (self.activeConnections.count == 0) {
            self.nextIdleCheckTime = nil;
        }
    }
    DDLogInfo(@"%@ closeWithConnection: %@ pending operations: %d needReschedule: %d delay: %lld", LOG_TAG, conversation.identifier, operations ? (int)operations.count : 0, needReschedule, conversation.delay);

    if (needReschedule) {
        DDLogInfo(@"%@ closeWithConnection: %@ start scheduler in %lld ms", LOG_TAG, conversation.identifier, DELAY_BEFORE_SCHEDULE);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, DELAY_BEFORE_SCHEDULE * NSEC_PER_MSEC), self.executorQueue, ^{
            [self scheduleOperations];
        });
    }

    return synchronizePeerNotification;
}

- (void)processIdleConnections {
    DDLogVerbose(@"%@ processIdleConnections", LOG_TAG);
    
    // Use a longer idle time if we are in foreground.
    BOOL isForeground = [self.jobService isForeground];
    int64_t idleDelay = isForeground ? MAX_FOREGROUND_IDLE_TIME : MAX_BACKGROUND_IDLE_TIME;
    
    // Upon completion, holds a list of P2P connections that must be closed.
    NSMutableArray<TLConversationConnection *> *toClose = nil;
    BOOL hasActive = NO;
    @synchronized(self) {
        // Look at active conversations to check if the conversation is idle.
        for (TLConversationConnection *connection in self.activeConnections) {

            // If there are pending operations, give move time for the idle delay and data transfer.
            TLConversationOperationQueue *operations = self.conversationId2Operations[connection.conversation.identifier];
            int64_t checkDelay = !connection.isTransferingFile && (!operations || operations.count == 0) ? idleDelay : 2 * idleDelay;

            // Give 5s more if the peer has some pending operations.
            int deviceState = connection.peerDeviceState;
            if ((deviceState & DEVICE_STATE_HAS_OPERATIONS) != 0) {
                checkDelay += MAX_BACKGROUND_IDLE_TIME;
            }

            if ([connection idleTime] > checkDelay) {
                if (!toClose) {
                    toClose = [[NSMutableArray alloc] init];
                }
                [toClose addObject:connection];
            } else {
                hasActive = YES;
            }
        }

        // Check in 5 seconds if the situation has changed (foreground and idle state).
        if (hasActive) {
            self.nextIdleCheckTime = [[NSDate alloc] initWithTimeIntervalSinceNow:isForeground ? IDLE_FOREGROUND_CHECK_DELAY : IDLE_BACKGROUND_CHECK_DELAY];
        } else {
            self.nextIdleCheckTime = nil;
        }
    }
    
    // Close the P2P conversation which are idle.
    if (toClose) {
        DDLogInfo(@"%@ processIdleConnections closing %d P2P conversation after %lld ms", LOG_TAG, (int)toClose.count, idleDelay);

        for (TLConversationConnection *connection in toClose) {
            [self.conversationService closeWithConnection:connection terminateReason:TLPeerConnectionServiceTerminateReasonSuccess];
        }
    }
    
    if (!hasActive) {
        DDLogInfo(@"%@ processIdleConnections stopping because there is no active operations", LOG_TAG);
    }
}

#pragma mark - Operation methods

- (void)addOperations:(nonnull NSMapTable<TLConversationImpl *, NSObject *> *)operations {
    DDLogVerbose(@"%@ addOperations: %@", LOG_TAG, operations);

    for (TLConversationImpl *conversation in operations) {
        NSObject *item = [operations objectForKey:conversation];
        if ([item isKindOfClass:[TLConversationServiceOperation class]]) {
            [self addOperation:(TLConversationServiceOperation *)item conversation:conversation delay:0.0];
        } else {
            NSArray<TLConversationServiceOperation *> *list = (NSArray *)item;
            for (TLConversationServiceOperation *operation in list) {
                [self addOperation:operation conversation:conversation delay:0.0];
            }
        }
    }
}

- (void)addOperation:(nonnull TLConversationServiceOperation *)operation conversation:(nonnull TLConversationImpl*)conversation delay:(NSTimeInterval)delay {
    DDLogVerbose(@"%@ addOperation: %@ conversation: %@ delay: %f", LOG_TAG, operation, conversation.identifier, delay);
    
    BOOL schedule = NO;
    BOOL canExecute = NO;
    TLConversationOperationQueue *operations;
    TLDatabaseIdentifier *identifier = [conversation identifier];
    NSDate *now = [NSDate date];
    int limit = [self getActiveConversationsLimit];
    @synchronized(self) {
        BOOL isActive;
        operations = self.conversationId2Operations[identifier];
        if (!operations) {
            operations = [[TLConversationOperationQueue alloc] initWithConversation:conversation];
            self.conversationId2Operations[conversation.identifier] = operations;
            
            // If we are connected, we can proceed with execution of this first operation.
            canExecute = [operation canExecuteWithConversation:conversation];
            isActive = NO;
            
        } else {
            isActive = ![self.waitingOperations containsObject:operations];
            if (isActive) {
                // We can execute if we are connected and this is a first operation.
                canExecute = operations.count == 0 && [operation canExecuteWithConversation:conversation];
                
            } else {
                canExecute = NO;
                
                // Temporarily remove the operations from the waiting list because adding an item may re-order the list.
                [self.waitingOperations removeObject:operations];
            }
        }

        // When a delay is defined, we don't want to trigger an execution of the operations for that conversation immediately,
        // and we have to wait that delay before trying to connect.  This is used when a SYNCHRONIZE operation is added when we
        // received a conversation::synchronize invocation.  We may also receive after that invocation an incoming P2P
        // for the same conversation and if we try to execute the SYNCHRONIZE, we will create an outgoing P2P before
        // trying to accept the incoming P2P: it will be rejected with BUSY.  There is no way to be aware whether such
        // incoming P2P is pending or not and the small delay is here to avoid that.
        if (delay > 0 && (!operations.deadline || [operations.deadline compare:now] != NSOrderedDescending)) {
            operations.deadline = [NSDate dateWithTimeInterval:delay sinceDate:now];
        }
        [operations addObject:operation allowDuplicate:NO];
        if (!isActive) {
            [self.waitingOperations addObject:operations allowDuplicate:NO];
        }
        schedule = isActive || self.activeOperations.count < limit;
    }
    if (canExecute) {
        [self.conversationService executeFirstOperationWithConversation:conversation operation:operation];

    } else if (schedule) {
        DDLogInfo(@"%@ addOperation: %d in conversation: %@ count: %lu", LOG_TAG, operation.type, conversation.identifier, (unsigned long)operations.count);

        [self scheduleOperationsWithConversation:conversation];
    }
}

- (void)addDeferrableOperation:(nonnull TLConversationServiceOperation *)operation conversation:(nonnull TLConversationImpl*)conversation {
    DDLogVerbose(@"%@ addDeferrableOperation: %@ conversation: %@", LOG_TAG, operation, conversation.identifier);
    
    // If the conversation is opened, add the operation immediately.
    if ([conversation isOpened]) {
        [self addOperation:operation conversation:conversation delay:0.0];
        return;
    }

    TLDatabaseIdentifier *identifier = conversation.identifier;
    @synchronized(self) {
        if (!self.deferredOperations) {
            self.deferredOperations = [[NSMutableDictionary alloc] init];
        }

        NSMutableArray<TLConversationServiceOperation *> *operations = self.deferredOperations[identifier];
        if (!operations) {
            operations = [[NSMutableArray alloc] init];
            [self.deferredOperations setObject:operations forKey:identifier];
        }
        [operations addObject:operation];
    }
}

- (void)removeOperation:(nonnull TLConversationServiceOperation *)operation {
    DDLogVerbose(@"%@ removeOperation: %@", LOG_TAG, operation);

    [self.serviceProvider deleteOperationWithOperationId:operation.id];

    TLDatabaseIdentifier *conversationId = operation.conversationId;
    TLConversationOperationQueue *operations;
    @synchronized(self) {
        operations = self.conversationId2Operations[conversationId];
        if (operations) {
            // We must remove the list of operations from the waiting queue when we modify it.
            BOOL removed = [self.waitingOperations containsObject:operations];
            if (removed) {
                [self.waitingOperations removeObject:operations];
            }
            [operations removeObject:operation];

            // Remove the list of operations when it becomes empty and it is in the waiting queue.
            if (operations.count == 0 && ![self.activeOperations containsObject:operations]) {
                [self.conversationId2Operations removeObjectForKey:conversationId];
            } else if (removed) {
                [self.waitingOperations addObject:operations allowDuplicate:NO];
            }
        }
    }
}

- (void)resetOperation:(nonnull TLConversationServiceOperation *)operation connection:(nonnull TLConversationConnection *)connection {
    DDLogVerbose(@"%@ resetOperation: %@ connection: %@", LOG_TAG, operation, connection.conversation.identifier);

    TLConversationImpl *conversation = connection.conversation;
    BOOL canExecute;
    @synchronized(self) {
        [operation updateWithRequestId:TLConversationServiceOperation.NO_REQUEST_ID];

        TLConversationOperationQueue *operations = self.conversationId2Operations[conversation.identifier];
        canExecute = operations && operations.count > 0 && operations.queue[0] == operation && [operation canExecuteWithConversation:conversation];
    }

    if (canExecute) {
        [self.conversationService executeFirstOperationWithConversation:conversation operation:operation];
    }
}

- (void)finishOperation:(nullable TLConversationServiceOperation *)operation connection:(nonnull TLConversationConnection*)connection {
    DDLogVerbose(@"%@ finishOperation: %@", LOG_TAG, operation);
    
    if (operation) {
        [self.serviceProvider deleteOperationWithOperationId:operation.id];
    }
    
    TLConversationImpl *conversation = connection.conversation;
    TLDatabaseIdentifier *conversationId = conversation.identifier;
    TLConversationServiceOperation *nextOperation = nil;
    BOOL canExecute;
    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversationId];
        if (operations) {
            // We must remove the list of operations from the waiting queue when we modify it.
            BOOL removed = [self.waitingOperations containsObject:operations];
            [self.waitingOperations removeObject:operations];
            if (operation) {
                [operations removeObject:operation];
            }
            if (operations.count == 0) {

                // Remove the list of operations when it becomes empty and it is in the waiting queue.
                if (![self.activeOperations containsObject:operations]) {
                    [self.conversationId2Operations removeObjectForKey:conversationId];
                }
                operations = nil;
            } else {
                nextOperation = operations.queue[0];
                if (nextOperation && removed) {
                    [self.waitingOperations addObject:operations allowDuplicate:NO];
                }
            }
        }
        canExecute = nextOperation && [nextOperation canExecuteWithConversation:conversation];
    }
    if (canExecute) {
        [self.conversationService executeNextOperationWithConnection:connection operation:nextOperation];

    } else {
        int deviceState = connection.peerDeviceState;

        // The device state is not valid: we use the default idle detection mechanism.
        if ((deviceState & DEVICE_STATE_VALID) == 0) {
            return;
        }

        // The peer has some operations: keep the P2P connection opened.
        if ((deviceState & (DEVICE_STATE_HAS_OPERATIONS|DEVICE_STATE_SYNCHRONIZE_KEYS)) != 0) {
            return;
        }

        // We and the peer are in foreground: keep the P2P connection opened.
        if ((deviceState & DEVICE_STATE_FOREGROUND) != 0 && [self.jobService isForeground]) {
            return;
        }

        // We can terminate the P2P since there is no operation on both sides.
        [self.conversationService closeWithConnection:connection terminateReason:TLPeerConnectionServiceTerminateReasonSuccess];
    }
}

- (void)finishInvokeOperation:(nullable TLConversationServiceOperation *)operation conversation:(nonnull TLConversationImpl*)conversation {
    DDLogVerbose(@"%@ finishInvokeOperation: %@ conversation: %@", LOG_TAG, operation, conversation.identifier);

    if (operation) {
        [self.serviceProvider deleteOperationWithOperationId:operation.id];
    }
    
    TLDatabaseIdentifier *conversationId = conversation.identifier;
    TLConversationOperationQueue *operations;
    TLConversationServiceOperation *nextOperation = nil;
    @synchronized(self) {
        operations = self.conversationId2Operations[conversationId];
        if (operations) {
            // We must remove the list of operations from the waiting queue when we modify it.
            BOOL removed = [self.waitingOperations containsObject:operations];
            [self.waitingOperations removeObject:operations];
            if (operation) {
                [operations removeObject:operation];
            }
            if (operations.count == 0) {

                // Remove the list of operations when it becomes empty and it is in the waiting queue.
                if (![self.activeOperations containsObject:operations]) {
                    [self.conversationId2Operations removeObjectForKey:conversationId];
                }
                operations = nil;
            } else {
                nextOperation = operations.queue[0];
                if (nextOperation && removed) {
                    [self.waitingOperations addObject:operations allowDuplicate:NO];
                }
            }
        }
    }
    if (nextOperation && [nextOperation canExecuteWithConversation:conversation]) {
        [self.conversationService executeFirstOperationWithConversation:conversation operation:nextOperation];
    } else if (operations) {
        // The next operation needs a P2P connection: let the scheduler check the limit and the deadline.
        [self scheduleOperationsWithConversation:conversation];
    }
}

- (BOOL)hasOperationsWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ hasOperationsWithConversation: %@", LOG_TAG, conversation.identifier);

    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversation.identifier];

        return operations != nil && operations.count > 0;
    }
}

- (void)deleteConversationWithConversation:(nonnull TLConversationImpl *)conversation {
    DDLogVerbose(@"%@ deleteConversationWithConversation: %@", LOG_TAG, conversation.identifier);

    [self removeOperationsWithConversation:conversation deletedOperations:nil];

    TLConversationConnection *connection = conversation.connection;
    if (connection) {
        @synchronized(self) {
            [self.activeConnections removeObject:connection];
        }
    }
}

- (void)removeOperationsWithConversation:(nonnull TLConversationImpl *)conversation deletedOperations:(nullable NSMutableArray<NSNumber *> *)deletedOperations {
    DDLogVerbose(@"%@ removeOperationsWithConversation: %@ deletedOperations: %@", LOG_TAG, conversation.identifier, deletedOperations);

    @synchronized(self) {
        TLConversationOperationQueue *operations = self.conversationId2Operations[conversation.identifier];
        if (operations) {
            if (deletedOperations) {
                // The waiting queue is sorted on the first operation: take the queue out before modifying it.
                BOOL removed = [self.waitingOperations containsObject:operations];
                if (removed) {
                    [self.waitingOperations removeObject:operations];
                }
                [operations removeOperationsWithList:deletedOperations];
                if (operations.count == 0) {
                    [self.conversationId2Operations removeObjectForKey:conversation.identifier];
                    [self.activeOperations removeObject:operations];
                } else if (removed) {
                    [self.waitingOperations addObject:operations allowDuplicate:NO];
                }
            } else {
                [self.conversationId2Operations removeObjectForKey:conversation.identifier];
                [self.activeOperations removeObject:operations];
                [self.waitingOperations removeObject:operations];
            }
        }
        if (!deletedOperations && self.deferredOperations) {
            [self.deferredOperations removeObjectForKey:conversation.identifier];
            if (self.deferredOperations.count == 0) {
                self.deferredOperations = nil;
            }
        }
    }
}

- (void)removeAllOperations {
    DDLogInfo(@"%@ removeAllOperations", LOG_TAG);

    @synchronized(self) {
        [self.activeConnections removeAllObjects];
        [self.activeOperations removeAllObjects];
        [self.waitingOperations removeAllObjects];
        [self.conversationId2Operations removeAllObjects];
        self.deferredOperations = nil;
        self.nextIdleCheckTime = nil;
        self.nextScheduleTime = 0;
        self.preparingOperations = nil;
    }
    [self updateScheduleJobWithJobId:nil];
}

@end
