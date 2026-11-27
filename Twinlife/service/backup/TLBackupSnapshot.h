/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

@class TLTwinlife;
@class TLTwincodeOutbound;
@class TLTwincodeInbound;
@class TLRawKeyInfo;
@class TLImageId;
@class TLImageInfo;
@protocol TLRepositoryObject;

//
// Interface: TLBackupSnapshot
//

/// A snapshot of the database used to produce a backup.
///
/// The snapshot is a copy of the database which is opened with its own database service and its own
/// service providers: the backup reads a consistent state and it never uses the database nor the
/// objects of the running services.  A snapshot must be used from a single thread and it must be closed.
@interface TLBackupSnapshot : NSObject

/// Create a snapshot of the database and open it.
/// Returns nil if the snapshot cannot be created or opened.
+ (nullable TLBackupSnapshot *)createWithTwinlife:(nonnull TLTwinlife *)twinlife;

/// Delete the snapshot files which could remain after an interrupted backup.
+ (void)deleteFilesWithTwinlife:(nonnull TLTwinlife *)twinlife;

- (nonnull NSArray<TLTwincodeOutbound *> *)getTwincodeOutbounds;

- (nonnull NSArray<TLTwincodeInbound *> *)getTwincodeInbounds;

- (nonnull NSArray<id<TLRepositoryObject>> *)getObjectsWithSupportedSchemaIds:(nonnull NSArray<NSUUID *> *)supportedSchemaIds;

- (nullable TLRawKeyInfo *)getRawKeyInfoWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound;

- (nonnull NSArray<TLImageId *> *)getImageIds;

- (nullable TLImageInfo *)getImageInfoWithImageId:(nonnull TLImageId *)imageId;

/// Get the data of the image.  The image files are not part of the snapshot and the image
/// can be missing if it was removed after the snapshot.
- (nullable NSData *)getImageDataWithImageInfo:(nonnull TLImageInfo *)imageInfo;

/// Check if a database error was raised while reading the snapshot.
/// Returns YES if some content could not be read.
- (BOOL)hasError;

/// Close the snapshot database and delete its files.
- (void)close;

@end
