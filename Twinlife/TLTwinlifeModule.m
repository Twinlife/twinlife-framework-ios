/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */


#import <CocoaLumberjack.h>
#import "TLTwinlifeModule.h"
#import "TLTwinlifeImpl.h"
#import "TLBinaryPacketIQ.h"
#import "TLBinaryErrorPacketIQ.h"
#import "TLJobService.h"
#import "TLConversationServiceImpl.h"

#if 0
// static const int ddLogLevel = DDLogLevelVerbose;
static const int ddLogLevel = DDLogLevelInfo;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

//
// TLTwinlifeModule
//

@interface TLTwinlifeModule ()<TLJob>

@property (nullable) TLTwinlife *twinlife;
@property (nullable) TLServerConnection *serverStream;
@property (nullable) NSMutableSet<NSNumber *> *pendingRequestIdList;
@property (nullable) TLJobService *jobService;
@property (nullable) TLJobId *scheduleJobId;
@property (nullable) NSDate *nextDeadline;
@property BOOL signIn;

@end

//
// TLTwinlifeModule
//

#undef LOG_TAG
#define LOG_TAG @"TLTwinlifeModule"

@implementation TLTwinlifeModule

- (nonnull instancetype)initWithName:(nonnull NSString *)name version:(nonnull NSString *)version {
    DDLogVerbose(@"%@ initWithName: %@ version: %@", LOG_TAG, name, version);
    
    self = [super init];
    if (self) {
        _name = name;
        _version = version;
        _pendingRequestIdList = nil;
    }
    return self;
}

- (void)initializeWithTwinlife:(nonnull TLTwinlife *)twinlife database:(nonnull TLDatabaseService *)database {
    DDLogVerbose(@"%@ initializeWithTwinlife: %@ database: %@", LOG_TAG, twinlife, database);
    
    self.twinlife = twinlife;
    self.jobService = twinlife.jobService;
}

- (void)onTwinlifeReady {
    DDLogVerbose(@"%@ onTwinlifeReady", LOG_TAG);
    
}

- (void)onTwinlifeOnline {
    DDLogVerbose(@"%@ onTwinlifeOnline", LOG_TAG);

    self.signIn = YES;
}

- (void)onTwinlifeOffline {
    DDLogVerbose(@"%@ onTwinlifeOffline", LOG_TAG);

    self.signIn = NO;
}

- (void)onTwinlifeSuspend {
    DDLogVerbose(@"%@ onTwinlifeSuspend", LOG_TAG);
    
}

- (void)onTwinlifeResume {
    DDLogVerbose(@"%@ onTwinlifeResume", LOG_TAG);
    
}

- (nullable id<TLConversationProcessor>)conversationProcessor {
    DDLogVerbose(@"%@ conversationProcessor", LOG_TAG);

    return [self.twinlife getConversationService];
}

- (BOOL)activate:(nonnull TLServerConnection *)stream {
    DDLogVerbose(@"%@ activate: %@", LOG_TAG, stream);
    
    self.serverStream = stream;
    return NO;
}

- (void)sendBinaryIQ:(nonnull TLBinaryPacketIQ *)iq timeout:(NSTimeInterval)timeout {
    DDLogVerbose(@"%@ sendBinaryIQ: %@ timeout: %f", LOG_TAG, iq, timeout);

    if (self.signIn) {
        [self packetTimeout:iq.requestId timeout:timeout];
        NSData *data = [iq serializeCompactWithSerializerFactory:self.twinlife.serializerFactory];
        if ([self.serverStream sendWithData:data]) {
            // atomic_fetch_add(&_sendCount, 1);
            return;
        }

        // packetTimeout must be called before sendWithData but it can fail and we must now clean the request list.
        [self receivedBinaryIQ:iq];
    }

    // Failed miserably...
    // atomic_fetch_add(&_sendDisconnectedCount, 1);
        
    [self onErrorWithErrorPacket:[[TLBinaryErrorPacketIQ alloc] initWithSerializer:[TLTwinlife IQ_ON_ERROR_SERIALIZER] requestId:iq.requestId errorCode:TLBaseServiceErrorCodeTwinlifeOffline]];
}

- (void)sendResponseIQ:(nonnull TLBinaryPacketIQ *)iq {
    DDLogVerbose(@"%@ sendResponseIQ: %@", LOG_TAG, iq);

    if (self.signIn) {
        NSData *data = [iq serializeCompactWithSerializerFactory:self.twinlife.serializerFactory];
        if ([self.serverStream sendWithData:data]) {
            //atomic_fetch_add(&_sendCount, 1);
        } else {
            //atomic_fetch_add(&_sendDisconnectedCount, 1);
        }
    } else {
        //atomic_fetch_add(&_sendDisconnectedCount, 1);
    }
}

- (void)packetTimeout:(int64_t)requestId timeout:(NSTimeInterval)timeout {

    NSDate *deadline = [[NSDate alloc] initWithTimeIntervalSinceNow:timeout + TIMEOUT_CHECK_DELAY];
    @synchronized (self) {
        [self.pendingRequestIdList addObject:[NSNumber numberWithLongLong:requestId]];
        self.nextDeadline = deadline;
        if (!self.scheduleJobId) {
            self.scheduleJobId = [self.jobService scheduleWithJob:self deadline:deadline priority:TLJobPriorityMessage];
        }
    }
}

- (void)receivedBinaryIQ:(nonnull TLBinaryPacketIQ *)iq {
    
    @synchronized (self) {
        [self.pendingRequestIdList removeObject:[NSNumber numberWithLongLong:iq.requestId]];
        if (self.pendingRequestIdList.count == 0 && self.scheduleJobId) {
            [self.scheduleJobId cancel];
            self.scheduleJobId = nil;
        }
    }
}

- (void)runJob {
    DDLogVerbose(@"%@ runJob", LOG_TAG);

    NSDate *now = [NSDate date];
    NSSet<NSNumber *> *timeoutRequestIds = nil;
    @synchronized (self) {
        self.scheduleJobId = nil;
        if ([self.nextDeadline compare:now] <= NSOrderedSame) {
            if (self.pendingRequestIdList.count > 0) {
                timeoutRequestIds = self.pendingRequestIdList;
                self.pendingRequestIdList = [[NSMutableSet alloc] init];
            }
        } else {
            self.scheduleJobId = [self.jobService scheduleWithJob:self deadline:self.nextDeadline priority:TLJobPriorityMessage];
        }
    }

    // We have some requestIds for the timeout.
    if (timeoutRequestIds) {
        [self timeoutWithRequestIds:timeoutRequestIds];
    }
}

- (void)timeoutWithRequestIds:(nonnull NSSet<NSNumber *> *)requestIds {
    DDLogVerbose(@"%@ timeoutWithRequestIds", LOG_TAG);

    for (NSNumber *requestId in requestIds) {
       //  atomic_fetch_add(&_sendTimeoutCount, 1);

        [self onErrorWithErrorPacket:[[TLBinaryErrorPacketIQ alloc] initWithSerializer:[TLTwinlife IQ_ON_ERROR_SERIALIZER] requestId:requestId.longLongValue errorCode:TLBaseServiceErrorCodeTwinlifeOffline]];
    }
}

- (void)onErrorWithErrorPacket:(nonnull TLBinaryErrorPacketIQ *)errorPacketIQ {
    DDLogVerbose(@"%@ onErrorWithErrorPacket: %@", LOG_TAG, errorPacketIQ);
    
}

@end
