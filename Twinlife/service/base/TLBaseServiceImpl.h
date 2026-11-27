/*
 *  Copyright (c) 2014-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Shiyi Gu (Shiyi.Gu@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Leiqiang Zhong (Leiqiang.Zhong@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#include <stdatomic.h>

#import "TLBaseService.h"
#import "TLTwinlifeImpl.h"
#import "TLJobService.h"
#import "TLDatabaseService.h"

// TBD duplicate information
static NSString * _Nonnull SERVICE_NAMES[] = {
    @"account.twinlife",
    @"connectivity.twinlife",
    @"conversation.twinlife",
    @"management.twinlife",
    @"notification.twinlife",
    @"peer-connection.twinlife",
    @"repository.twinlife",
    @"factory.twincode.twinlife",
    @"inbound.twincode.twinlife",
    @"outbound.twincode.twinlife",
    @"image.twinlife",
    @"callservice.twinlife",
    @"cryptoservice.twinlife",
    @"backupservice.twinlife",
    @"secureroster.twinlife"
};

#define TL_BASE_SERVICE_IMPL_MAX_FRAME_SIZE 921600 // HD=1280x720
#define TL_BASE_SERVICE_IMPL_MAX_FRAME_RATE 30

@interface TLRequestInfo : NSObject

@property (readonly) int64_t requestId;
@property (readonly) BOOL isBinary;

- (nonnull instancetype)initWithRequestId:(int64_t)requestId isBinary:(BOOL)isBinary;

@end

//
// Interface: TLBaseService ()
//

@class FMDatabaseQueue;
@class TLAttributeNameValue;
@class TLDataInputStream;
@class TLServerConnection;
@class TLConfiguration;

@interface TLBaseService ()<TLJob, TLDatabaseServiceObserver>

@property (nonnull) TLTwinlife *twinlife;

@property (nonnull) TLBaseServiceConfiguration *serviceConfiguration;

@property (getter=isConfigured) BOOL configured;
@property (getter=isServiceOn) BOOL serviceOn;
@property BOOL signIn;
@property BOOL online;

@property (nonnull) NSSet<id<TLBaseServiceDelegate>> *delegates;
@property (nullable) TLServerConnection *serverStream;

@property atomic_int databaseFullCount;
@property atomic_int databaseErrorCount;
@property uint64_t lastDatabaseErrorTime;

@property atomic_int sendCount;
@property atomic_int sendErrorCount;
@property atomic_int sendDisconnectedCount;
@property atomic_int sendTimeoutCount;
@property (readonly, nonnull) TLJobService *jobService;
@property (nullable) TLJobId *scheduleJobId;
@property (nullable) NSDate *nextDeadline;
@property (nonnull) NSMutableSet<TLRequestInfo *> *pendingRequestIdList;

- (void)timeoutWithRequestIds:(nonnull NSSet<TLRequestInfo *> *)requestIds;

+ (nullable TLAttributeNameValue *)deserializeWithDataInputStream:(nonnull TLDataInputStream *)dataInputStream;

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife;

- (void)configure:(nonnull TLBaseServiceConfiguration *)baseServiceConfiguration;

- (BOOL)activate:(nonnull TLServerConnection *)stream;

- (void)onCreate;

- (void)onConfigure;

- (void)onUpdateConfigurationWithConfiguration:(nonnull TLConfiguration *)configuration;

- (void)onDestroy;

- (void)onConnect;

- (void)onDisconnect;

- (void)onSignIn;

- (void)onSignInErrorWithErrorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onSignOut;

- (void)onTwinlifeReady;

- (void)onTwinlifeSuspend;

- (void)onTwinlifeResume;

- (void)onTwinlifeOnline;

- (void)onErrorWithRequestId:(int64_t)requestId errorCode:(TLBaseServiceErrorCode)errorCode errorParameter:(nullable NSString *)errorParameter;

- (nonnull TLServiceStats *)getDatabaseStatsWithServiceStats:(nonnull TLServiceStats *)stats;

@end
