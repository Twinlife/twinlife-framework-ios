/*
 *  Copyright (c) 2020-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLDatabaseServiceProvider.h"
#import "TLImageService.h"

@class TLImageInfo;

typedef enum {
    TLImageStatusTypeLocale,             // Image is locale and not stored on the server (ex: Space settings).
    TLImageStatusTypeOwner,              // Image is created by us.
    TLImageStatusTypeDeleted,            // Image is created by us and was deleted.
    TLImageStatusTypeRemote,             // Image is remote and available.
    TLImageStatusTypeMissing,            // Image is remote but was not found.
    TLImageStatusTypeNeedFetch,          // Image must be queried from the server.
    TLImageStatusTypeInvalid             // Used by TLImageHandler when an invalid status type is extracted from a backup file.
} TLImageStatusType;

typedef enum {
    TLImageDeleteStatusTypeNone,         // No action to perform.
    TLImageDeleteStatusTypeRemote,       // Image must be deleted remotely.
    TLImageDeleteStatusTypeLocal,        // Image must be deleted locally.
    TLImageDeleteStatusTypeLocalRemote   // Image must be deleted locally and remotely.
} TLImageDeleteStatusType;

//
// Interface: TLImageInfo
//

@interface TLImageInfo : NSObject

@property (readonly, nullable) NSUUID *publicId;
@property (readonly, nullable) NSData *data;
@property (readonly) TLImageStatusType status;
@property (readonly, nullable) NSUUID *copiedImageId;

- (nonnull instancetype)initWithData:(nullable NSData *)data publicId:(nullable NSUUID *)publicId status:(TLImageStatusType)status copiedImageId:(nullable NSUUID *)copiedImageId;

@end

//
// Interface: TLUploadInfo
//

@interface TLUploadInfo : NSObject

@property (nonnull, readonly) TLExportedImageId *imageId;
@property (readonly) long remainNormalImage;
@property (readonly) long remainLargeImage;

- (nonnull instancetype)initWithImageId:(nullable TLExportedImageId *)imageId remainNormalImage:(long)remainNormalImage remainLargeImage:(long)remainLargeImage;

@end

//
// Interface: TLImageDeleteInfo
//

@interface TLImageDeleteInfo : NSObject

@property (nonnull, readonly) NSUUID *publicId;
@property (readonly) TLImageDeleteStatusType status;

- (nonnull instancetype)initWithImageId:(nonnull NSUUID *)imageId status:(TLImageDeleteStatusType)status;

@end

//
// Protocol: TLImageServiceProviderObserver
//

/// The observer notified by the image service provider.
@protocol TLImageServiceProviderObserver <TLDatabaseServiceObserver>

/// The image was deleted from the database.
- (void)notifyDeletedWithImageId:(nonnull TLImageId *)imageId publicId:(nonnull NSUUID *)publicId;

@end

//
// Interface: TLImageServiceProvider
//

@interface TLImageServiceProvider : TLDatabaseServiceProvider <TLImagesCleaner>

- (nonnull instancetype)initWithObserver:(nonnull id<TLImageServiceProviderObserver>)observer database:(nonnull TLDatabaseService *)database;

/// Store in the database a new image with the given imageId and thumbnail data.
- (nullable TLExportedImageId *)createImageWithImageId:(nonnull NSUUID *)imageId locale:(BOOL)locale thumbnail:(nonnull NSData *)thumbnail imageShas:(nonnull NSData *)imageShas remain1Size:(int64_t)remain1Size remain2Size:(int64_t)remain2Size;

/// Save the thumbnail of an image downloaded from the server.  The image status is updated
/// only when the image is a remote image: an image we own or a local image keeps its status
/// so that it is still deleted on the server when it is removed.  Returns YES if the image was updated.
- (BOOL)importImageWithImageId:(nonnull TLImageId *)imageId status:(TLImageStatusType)status thumbnail:(nonnull NSData *)thumbnail imageSha:(nonnull NSData *)imageSha;

/// Update the status of a remote image (for example to mark it as missing on the server).
/// Images we own and local images are not modified.
- (void)setRemoteImageStatusWithImageId:(nonnull TLImageId *)imageId status:(TLImageStatusType)status;

/// Store in the database a copy of the image after we received the new imageId from the server.
- (nullable TLExportedImageId *)copyImageWithImageId:(nonnull NSUUID *)imageId copiedFromImageId:(nonnull TLImageId *)copiedFromImageId;

/// Load the image information as well as its thumbnail data.
- (nullable TLImageInfo *)loadImageWithImageId:(nonnull TLImageId *)imageId;

/// Save the remain size for the upload so that we can recover a partial upload.
- (void)saveRemainUploadSizeWithImageId:(nonnull TLImageId *)imageId kind:(TLImageServiceKind)kind remainSize:(int64_t)remainSize;

/// Get the upload remain size to finish the upload when it was broken.
- (int64_t)getUploadRemainSizeWithImageId:(nonnull TLImageId *)imageId kind:(TLImageServiceKind)kind;

/// Delete the image from the database.
- (nullable TLImageDeleteInfo *)deleteImageWithImageId:(nonnull TLImageId *)imageId localOnly:(BOOL)localOnly;

/// Delete the remote image from the database.  Images we own and local images are not removed.
/// Return the public image id when the image was removed and its cached files can be deleted.
/// Return nil if the remote imageId was not found, or, this image must not be evicted.
- (nullable NSUUID *)evictImageWithImageId:(nonnull TLImageId *)imageId;

/// Get the information for the next image to be uploaded.
- (nullable TLUploadInfo *)nextUpload;

- (nonnull NSMutableDictionary<TLImageId *, TLImageId *> *)listCopiedImages;

- (nonnull NSArray<TLImageId *> *)listLocalImages;

- (nullable TLExportedImageId *)imageWithPublicId:(nonnull NSUUID *)publicId;

@end
