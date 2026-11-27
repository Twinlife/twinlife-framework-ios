/*
 *  Copyright (c) 2014-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Shiyi Gu (Shiyi.Gu@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Leiqiang Zhong (Leiqiang.Zhong@twinlife-systems.com)
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLRepositoryService.h"
#import "TLBaseServiceImpl.h"
#import "TLRepositoryServiceProvider.h"

@class TLBinaryEncoder;

//
// Interface: TLObjectStatImpl
//

@interface TLObjectStatImpl : NSObject

@property (readonly, nonnull) TLDatabaseIdentifier *databaseId;
@property double score;
@property double scale;
@property double points;
@property int64_t lastMessageDate;
@property (nonnull, readonly) int64_t *statCounters;
@property (nonnull, readonly) int64_t *referenceCounters;

- (nonnull instancetype)initWithId:(nonnull TLDatabaseIdentifier *)identifier;

- (nonnull instancetype)initWithId:(nonnull TLDatabaseIdentifier *)identifier score:(double)score scale:(double)scale points:(double)points statCounters:(nonnull int64_t *)statCounters referenceCounters:(nonnull int64_t *)referenceCounters lastMessageDate:(int64_t)lastMessageDate;

- (void)incrementWithStatType:(TLRepositoryServiceStatType)statType weights:(nullable NSArray<TLObjectWeight *> *)weights;

- (void)incrementWithStatType:(TLRepositoryServiceStatType)statType weights:(nullable NSArray<TLObjectWeight *> *)weights value:(long)value;

- (BOOL)updateScoreWithScale:(double)scale;

- (BOOL)needReport;

- (BOOL)checkpoint;

- (nonnull TLObjectStatReport *)reportWithId:(nonnull TLDatabaseIdentifier *)objectId;

- (void)serialize:(nonnull TLBinaryEncoder *)encoder;

+ (void)initialize;

+ (nullable TLObjectStatImpl *)deserializeWithDatabaseId:(nonnull TLDatabaseIdentifier *)databaseId data:(nonnull NSData *)data;

@end

//
// Interface: TLObjectStatQueue
//

/// A stat increment queued while the stats are frozen by a report or a checkpoint.
/// The value is negative for a simple increment and holds the value for an update.
@interface TLObjectStatQueue : NSObject

@property (nonnull, readonly) id<TLRepositoryObject> object;
@property (readonly) long value;
@property (readonly) TLRepositoryServiceStatType kind;

- (nonnull instancetype)initWithObject:(nonnull id<TLRepositoryObject>)object statType:(TLRepositoryServiceStatType)statType value:(long)value;

@end

//
// Interface: TLFindResult
//

@interface TLFindResult ()

- (nonnull instancetype)initWithErrorCode:(TLBaseServiceErrorCode)errorCode object:(nullable id<TLRepositoryObject>)object;

@end

//
// Interface: TLRepositoryContent
//

@interface TLRepositoryContent ()

- (nonnull instancetype)initWithSubject:(nonnull id<TLRepositoryObject>)subject id:(int64_t)id type:(int)type creationDate:(int64_t)creationDate expirationDate:(int64_t)expirationDate modificationDate:(int64_t)modificationDate descriptorId:(nullable TLDescriptorId *)descriptorId attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes content:(nullable NSData *)content;

/// Replace the content by the list of attributes.
- (void)updateWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate;

/// Replace the content by the raw content.
- (void)updateWithContent:(nonnull NSData *)content modificationDate:(int64_t)modificationDate;

@end

//
// Interface: TLRepositoryService
//
@interface TLRepositoryService ()<TLRepositoryServiceProviderObserver>

/// The repository object factories, to create another repository service provider
/// on a snapshot of the database.
@property (readonly, nonnull) NSArray<id<TLRepositoryObjectFactory>> *objectFactories;

- (void)configure:(nonnull TLBaseServiceConfiguration *)baseServiceConfiguration factories:(nonnull NSArray<id<TLRepositoryObjectFactory>> *)factories;

/// Find the repository object which is associated with the twincode inbound key.
- (nullable id<TLRepositoryObject>)findObjectWithKey:(nonnull NSUUID *)key;

- (nullable id<TLRepositoryObject>)findObjectWithObjectId:(nonnull NSUUID *)objectId;

- (void)syncObjectAfterRestoreWithTwinlifecontext:(nonnull TLTwinlifeContext *)twinlifeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, _Nullable id<TLRepositoryObject>))block;

- (void)deleteObjectAfterRestoreWithTwinlifeContext:(nonnull TLTwinlifeContext *)twinlifeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, _Nullable id<TLRepositoryObject>))block;

@end

