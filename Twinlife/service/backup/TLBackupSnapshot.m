/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <FMDatabaseQueue.h>

#import "TLBackupSnapshot.h"
#import "TLTwinlifeImpl.h"
#import "TLDatabaseService.h"
#import "TLManagementServiceImpl.h"
#import "TLCryptoServiceImpl.h"
#import "TLCryptoServiceProvider.h"
#import "TLImageServiceImpl.h"
#import "TLImageServiceProvider.h"
#import "TLRepositoryServiceImpl.h"
#import "TLRepositoryServiceProvider.h"
#import "TLTwincodeInboundServiceProvider.h"
#import "TLTwincodeOutboundServiceProvider.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

#define SNAPSHOT_NAME @"backup-snapshot-5.sqlcipher"

//
// Interface: TLBackupSnapshotObserver
//

/// The observer used by snapshot service providers: handle errors, exceptions and assertions.
@interface TLBackupSnapshotObserver : NSObject <TLRepositoryServiceProviderObserver, TLImageServiceProviderObserver>

@property (nonatomic, readonly, nonnull) TLTwinlife *twinlife;
@property BOOL error;

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife;

@end

//
// Implementation: TLBackupSnapshotObserver
//

#undef LOG_TAG
#define LOG_TAG @"TLBackupSnapshotObserver"

@implementation TLBackupSnapshotObserver

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife {
    DDLogVerbose(@"%@ initWithTwinlife: %@", LOG_TAG, twinlife);

    self = [super init];
    if (self) {
        _twinlife = twinlife;
        _error = NO;
    }
    return self;
}

- (TLBaseServiceErrorCode)onDatabaseErrorWithError:(nonnull NSError *)error line:(int)line {
    DDLogError(@"%@ Database snapshot error: %@ line: %d", LOG_TAG, error, line);

    self.error = YES;
    return TLBaseServiceErrorCodeDatabaseError;
}

- (TLBaseServiceErrorCode)onDatabaseErrorWithCode:(TLBaseServiceErrorCode)errorCode {
    DDLogError(@"%@ Database snapshot error: %d", LOG_TAG, errorCode);

    self.error = YES;
    return errorCode;
}

- (void)assertionWithAssertPoint:(nonnull TLAssertPoint *)assertPoint, ... NS_REQUIRES_NIL_TERMINATION {
    DDLogVerbose(@"%@ assertionWithAssertPoint: %@", LOG_TAG, assertPoint);

    va_list args;
    va_start(args, assertPoint);
    [self.twinlife.managementService assertionWithAssertPoint:assertPoint exception:nil vaList:args];
    va_end(args);
}

- (void)exceptionWithAssertPoint:(nonnull TLAssertPoint *)assertPoint exception:(nonnull NSException *)exception, ... NS_REQUIRES_NIL_TERMINATION {
    DDLogVerbose(@"%@ exceptionWithAssertPoint: %@ exception: %@", LOG_TAG, assertPoint, exception);

    va_list args;
    va_start(args, exception);
    [self.twinlife.managementService assertionWithAssertPoint:assertPoint exception:exception vaList:args];
    va_end(args);
}

- (void)notifyInvalidWithObject:(nonnull id<TLRepositoryObject>)object {
    DDLogVerbose(@"%@ notifyInvalidWithObject: %@", LOG_TAG, object);

    // Ignore the invalid object: it is not saved in the backup and the service
    // will handle it when it loads the object from the main database.
}

- (void)notifyDeletedWithImageId:(nonnull TLImageId *)imageId publicId:(nonnull NSUUID *)publicId {
    DDLogVerbose(@"%@ notifyDeletedWithImageId: %@ publicId: %@", LOG_TAG, imageId, publicId);

}

@end

//
// Interface: TLBackupSnapshot ()
//

@interface TLBackupSnapshot ()

@property (nonatomic, readonly, nonnull) TLTwinlife *twinlife;
@property (nonatomic, readonly, nonnull) FMDatabaseQueue *databaseQueue;
@property (nonatomic, readonly, nonnull) TLBackupSnapshotObserver *observer;
@property (nonatomic, readonly, nonnull) TLDatabaseService *databaseService;
@property (nonatomic, readonly, nonnull) TLTwincodeOutboundServiceProvider *twincodeOutboundServiceProvider;
@property (nonatomic, readonly, nonnull) TLTwincodeInboundServiceProvider *twincodeInboundServiceProvider;
@property (nonatomic, readonly, nonnull) TLCryptoServiceProvider *cryptoServiceProvider;
@property (nonatomic, readonly, nonnull) TLImageServiceProvider *imageServiceProvider;
@property (nonatomic, readonly, nonnull) TLRepositoryServiceProvider *repositoryServiceProvider;

+ (nullable NSString *)getSnapshotPathWithTwinlife:(nonnull TLTwinlife *)twinlife;

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife databaseQueue:(nonnull FMDatabaseQueue *)databaseQueue;

@end

//
// Implementation: TLBackupSnapshot
//

#undef LOG_TAG
#define LOG_TAG @"TLBackupSnapshot"

@implementation TLBackupSnapshot

+ (nullable TLBackupSnapshot *)createWithTwinlife:(nonnull TLTwinlife *)twinlife {
    DDLogVerbose(@"%@ createWithTwinlife: %@", LOG_TAG, twinlife);

    [TLBackupSnapshot deleteFilesWithTwinlife:twinlife];
    @try {
        NSString *snapshotPath = [TLBackupSnapshot getSnapshotPathWithTwinlife:twinlife];
        if (!snapshotPath || ![twinlife snapshotDatabaseWithPath:snapshotPath]) {
            DDLogError(@"%@ Cannot create the database snapshot", LOG_TAG);
            return nil;
        }

        FMDatabaseQueue *databaseQueue = [twinlife openDatabaseSnapshotWithPath:snapshotPath];
        if (!databaseQueue) {
            DDLogError(@"%@ Cannot open the database snapshot", LOG_TAG);
            [TLBackupSnapshot deleteFilesWithTwinlife:twinlife];
            return nil;
        }

        return [[TLBackupSnapshot alloc] initWithTwinlife:twinlife databaseQueue:databaseQueue];

    } @catch (NSException *exception) {
        DDLogError(@"%@ Cannot create the database snapshot: %@", LOG_TAG, exception);
        [TLBackupSnapshot deleteFilesWithTwinlife:twinlife];
        return nil;
    }
}

+ (void)deleteFilesWithTwinlife:(nonnull TLTwinlife *)twinlife {
    DDLogVerbose(@"%@ deleteFilesWithTwinlife: %@", LOG_TAG, twinlife);

    NSString *snapshotPath = [TLBackupSnapshot getSnapshotPathWithTwinlife:twinlife];
    if (!snapshotPath) {
        return;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    [fileManager removeItemAtPath:snapshotPath error:nil];
    [fileManager removeItemAtPath:[snapshotPath stringByAppendingString:@".tmp"] error:nil];
}

+ (nullable NSString *)getSnapshotPathWithTwinlife:(nonnull TLTwinlife *)twinlife {

    // The main database is not opened.
    NSString *databasePath = twinlife.databasePath;
    if (!databasePath) {
        return nil;
    }

    return [[databasePath stringByDeletingLastPathComponent] stringByAppendingPathComponent:SNAPSHOT_NAME];
}

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife databaseQueue:(nonnull FMDatabaseQueue *)databaseQueue {
    DDLogVerbose(@"%@ initWithTwinlife: %@ databaseQueue: %@", LOG_TAG, twinlife, databaseQueue);

    self = [super init];
    if (self) {
        _twinlife = twinlife;
        _databaseQueue = databaseQueue;

        // The service providers register themselves in the snapshot database service.  The twincode
        // outbound provider must be the first: it is used to load the twincode inbound and the objects.
        _observer = [[TLBackupSnapshotObserver alloc] initWithTwinlife:twinlife];
        _databaseService = [[TLDatabaseService alloc] initWithTwinlife:twinlife];
        _twincodeOutboundServiceProvider = [[TLTwincodeOutboundServiceProvider alloc] initWithObserver:_observer database:_databaseService];
        _twincodeInboundServiceProvider = [[TLTwincodeInboundServiceProvider alloc] initWithObserver:_observer database:_databaseService];
        _cryptoServiceProvider = [[TLCryptoServiceProvider alloc] initWithObserver:_observer database:_databaseService];
        _imageServiceProvider = [[TLImageServiceProvider alloc] initWithObserver:_observer database:_databaseService];
        _repositoryServiceProvider = [[TLRepositoryServiceProvider alloc] initWithObserver:_observer database:_databaseService];
        [_repositoryServiceProvider configureWithFactories:[twinlife getRepositoryService].objectFactories];
        [_databaseService onOpenSnapshotWithDatabaseQueue:databaseQueue];
    }
    return self;
}

- (nonnull NSArray<TLTwincodeOutbound *> *)getTwincodeOutbounds {

    return [self.twincodeOutboundServiceProvider loadTwincodes];
}

- (nonnull NSArray<TLTwincodeInbound *> *)getTwincodeInbounds {

    return [self.twincodeInboundServiceProvider loadTwincodes];
}

- (nonnull NSArray<id<TLRepositoryObject>> *)getObjectsWithSupportedSchemaIds:(nonnull NSArray<NSUUID *> *)supportedSchemaIds {

    return [self.repositoryServiceProvider loadRepositoryObjectsWithSupportedSchemaIds:supportedSchemaIds];
}

- (nullable TLRawKeyInfo *)getRawKeyInfoWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound {

    return [self.cryptoServiceProvider loadRawTwincodeKeyWithTwincode:twincodeOutbound];
}

- (nonnull NSArray<TLImageId *> *)getImageIds {

    return [self.imageServiceProvider listLocalImages];
}

- (nullable TLImageInfo *)getImageInfoWithImageId:(nonnull TLImageId *)imageId {

    return [self.imageServiceProvider loadImageWithImageId:imageId];
}

- (nullable NSData *)getImageDataWithImageInfo:(nonnull TLImageInfo *)imageInfo {

    return imageInfo.publicId ? [[self.twinlife getImageService] readLocalImageDataWithImageId:imageInfo.publicId] : nil;
}

- (BOOL)hasError {

    return self.observer.error;
}

- (void)close {
    DDLogVerbose(@"%@ close", LOG_TAG);

    [self.databaseService onCloseDatabase];
    [self.databaseQueue close];
    [TLBackupSnapshot deleteFilesWithTwinlife:self.twinlife];
}

@end
