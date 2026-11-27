/*
 *  Copyright (c) 2015-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Leiqiang Zhong (Leiqiang.Zhong@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLDatabaseServiceProvider.h"
#import "TLResult.h"

@class TLRepositoryService;
@class TLRepositoryObjectFactoryImpl;
@class TLObjectStatImpl;
@class TLRepositoryContent;
@class TLDescriptorId;
@protocol RepositoryObject;

//
// Interface: TLRepositoryStatInfo
//

@interface TLRepositoryStatInfo : NSObject

@property (readonly, nonnull) TLObjectStatImpl *stats;
@property (readonly) int peerTwincodeFlags;

- (nonnull instancetype)initWithObjectStats:(nonnull TLObjectStatImpl *)stats peerTwincodeFlags:(int)peerTwincodeFlags;

@end

//
// Interface: TLRepositoryServiceProvider
//

@interface TLRepositoryObjectFactoryImpl : NSObject <TLDatabaseObjectFactory, TLRepositoryImportService>

@end

//
// Protocol: TLRepositoryServiceProviderObserver
//

/// The observer notified by the repository service provider.
@protocol TLRepositoryServiceProviderObserver <TLDatabaseServiceObserver>

/// The repository object loaded from the database is not valid.
- (void)notifyInvalidWithObject:(nonnull id<TLRepositoryObject>)object;

@end

//
// Interface: TLRepositoryServiceProvider
//

@interface TLRepositoryServiceProvider : TLDatabaseServiceProvider <TLRepositoryObjectLoader>

- (nonnull instancetype)initWithObserver:(nonnull id<TLRepositoryServiceProviderObserver>)observer database:(nonnull TLDatabaseService *)database;

- (void)configureWithFactories:(nonnull NSArray<id<TLRepositoryObjectFactory>> *)factories;

/// Get the repository object factory to create objects with the given schema.
- (nullable TLRepositoryObjectFactoryImpl *)factoryWithSchemaId:(nonnull NSUUID *)schemaId;

/// Get the list of factories that have been registered during creation.
- (nonnull NSArray<TLRepositoryObjectFactoryImpl *> *)getFactories;

/// Load from the database the repository object with the given uuid and factory.
/// The factory is used to know the object schema and create instance of that object
/// to load it from the database.
- (nullable id<TLRepositoryObject>)loadObjectWithFactory:(nonnull TLRepositoryObjectFactoryImpl *)factory dbId:(long)dbId uuid:(nullable NSUUID *)uuid;

/// List the objects with the given factory.  The factory is used to know the schema Id of the objects to load
/// and to create instances when they are loaded from the database.
- (nonnull NSArray<id<TLRepositoryObject>> *)listObjectsWithFactory:(nonnull TLRepositoryObjectFactoryImpl *)factory filter:(nullable TLFilter *)filter;

/// Find the object with either the objectId or the twincode inbound id of the object.
/// Only one object must be found and its schema must be from one of the factories.
- (nullable id<TLRepositoryObject>)findObjectWithInboundId:(BOOL)withInboundId uuid:(nonnull NSUUID *)uuid factories:(nonnull NSArray<TLRepositoryObjectFactoryImpl *> *)factories;

/// Create and insert a new repository object in the database.
/// @return SUCCESS and the object instance, or the database error code.
- (TLBaseServiceErrorCode)createObjectWithFactory:(nonnull TLRepositoryObjectFactoryImpl *)factory uuid:(nonnull NSUUID *)uuid withInitializer:(nonnull void (^)(id<TLRepositoryObject> _Nonnull object))initializer object:(id<TLRepositoryObject> _Nullable __strong * _Nonnull)object;

- (nullable id<TLRepositoryObject>)importObjectWithFactory:(nonnull TLRepositoryObjectFactoryImpl *)factory uuid:(nonnull NSUUID *)uuid creationDate:(int64_t)creationDate attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes objectKey:(nullable NSUUID *)objectKey;

- (nullable id<TLRepositoryObject>)importObjectWithFactory:(nonnull TLRepositoryObjectFactoryImpl *)factory databaseId:(nullable NSNumber *)databaseId uuid:(nonnull NSUUID *)uuid creationDate:(int64_t)creationDate attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes objectKey:(nullable NSUUID *)objectKey;

/// Save the repository object in the database.  A twincode or owner reference which is nil is cleared.
/// @return SUCCESS or the database error code.
- (TLBaseServiceErrorCode)updateWithObject:(nonnull id<TLRepositoryObject>)object modificationDate:(int64_t)modificationDate;

- (BOOL)hasObjectsWithSchemaId:(nonnull NSUUID *)schemaId;

/// Load the object stat for the given object.
- (nullable TLObjectStatImpl *)loadStatWithObject:(nonnull id<TLRepositoryObject>)object;

/// Load the object stats for every object of the given schema.
- (nonnull NSMutableDictionary<TLDatabaseIdentifier *, TLRepositoryStatInfo *> *)loadStatsWithSchemaId:(nonnull NSUUID *)schemaId;

- (void)updateObjectWithStat:(nonnull TLObjectStatImpl *)stats;

- (void)updateWithStats:(nonnull NSArray<TLObjectStatImpl *> *)stats;

- (TLBaseServiceErrorCode)saveAttributesWithObject:(nonnull id<TLRepositoryObject>)object;

/// Delete the repository object, its conversations and its contents.
/// @return SUCCESS or the database error code.
- (TLBaseServiceErrorCode)deleteObject:(nonnull id<TLRepositoryObject>)object;

/// Create a content represented by a list of attributes for the repository object.
- (nonnull TLResult<TLRepositoryContent *> *)createContentWithSubject:(nonnull id<TLRepositoryObject>)subject type:(int)type attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes descriptorId:(nullable TLDescriptorId *)descriptorId expirationDate:(int64_t)expirationDate;

/// Create a content represented by a raw content for the repository object.
- (nonnull TLResult<TLRepositoryContent *> *)createContentWithSubject:(nonnull id<TLRepositoryObject>)subject type:(int)type data:(nonnull NSData *)data descriptorId:(nullable TLDescriptorId *)descriptorId expirationDate:(int64_t)expirationDate;

/// Update the repository content with a new list of attributes.
- (TLBaseServiceErrorCode)updateContentWithContent:(nonnull TLRepositoryContent *)content attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes;

/// Update the repository content with a new raw content.
- (TLBaseServiceErrorCode)updateContentWithContent:(nonnull TLRepositoryContent *)content data:(nonnull NSData *)data;

/// Delete the repository content.
- (TLBaseServiceErrorCode)deleteContentWithContent:(nonnull TLRepositoryContent *)content;

/// Get the content of the subject from its database identifier.
- (nonnull TLResult<TLRepositoryContent *> *)getContentWithSubject:(nonnull id<TLRepositoryObject>)subject contentId:(int64_t)contentId;

/// Get the list of contents for a repository subject created before the given timestamp (when > 0)
/// and which have not expired, ordered by descending creation date.
- (nonnull NSArray<TLRepositoryContent *> *)listContentsWithSubject:(nonnull id<TLRepositoryObject>)subject beforeTimestamp:(int64_t)beforeTimestamp maxCount:(int)maxCount;

- (nonnull NSArray<id<TLRepositoryObject>> *)loadRepositoryObjectsWithSupportedSchemaIds:(nonnull NSArray<NSUUID *> *)supportedSchemaIds;

/// Deserialize the XML content of a repository object.
- (nonnull NSArray<TLAttributeNameValue *> *)deserializeWithContent:(nonnull NSString *)content;

@end
