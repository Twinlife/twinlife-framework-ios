/*
 *  Copyright (c) 2020-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import <MobileCoreServices/MobileCoreServices.h>
#include <CommonCrypto/CommonDigest.h>

#import "TLImageServiceImpl.h"
#import "TLImageServiceProvider.h"
#import "TLCreateImageIQ.h"
#import "TLCopyImageIQ.h"
#import "TLGetImageIQ.h"
#import "TLPutImageIQ.h"
#import "TLDeleteImageIQ.h"
#import "TLOnCreateImageIQ.h"
#import "TLOnCopyImageIQ.h"
#import "TLOnDeleteImageIQ.h"
#import "TLOnGetImageIQ.h"
#import "TLOnPutImageIQ.h"
#import "TLBinaryErrorPacketIQ.h"
#import "TLConversationService.h"

#define COPY_IMAGE_SCHEMA_ID       @"6c2a932e-3dc6-47f2-b253-6975818d3a3c"
#define CREATE_IMAGE_SCHEMA_ID     @"ea6b4372-3c7d-4ce8-92d8-87a589906a01"
#define DELETE_IMAGE_SCHEMA_ID     @"22a99e04-6485-4808-9f08-4e421e2e5241"
#define GET_IMAGE_SCHEMA_ID        @"3a9ca7c4-6153-426d-b716-d81fd625293c"
#define PUT_IMAGE_SCHEMA_ID        @"6e0db5e2-318a-4a78-8162-ad88c6ae4b07"

#define ON_COPY_IMAGE_SCHEMA_ID    @"9fe6e706-2442-455b-8c7e-384d371560c1"
#define ON_CREATE_IMAGE_SCHEMA_ID  @"dfb67bd7-2e6a-4fd0-b05d-b34b916ea6cf"
#define ON_DELETE_IMAGE_SCHEMA_ID  @"9e2f9bb9-b614-4674-b3a6-0474aefa961f"
#define ON_GET_IMAGE_SCHEMA_ID     @"9ec1280e-a298-4c8b-b0fd-35383f7b5424"
#define ON_PUT_IMAGE_SCHEMA_ID     @"f48fa894-a200-4aa8-a7d4-22ea21cfd008"

#define DEFAULT_CHUNK_SIZE (32768) // Be conservative and use a default < 64K.

#define MAX_IMAGE_SIZE     (4*1024*1024) // 4Mb PNG/JPG file max
#define IMAGE_JPEG_QUALITY 0.9

// Delay (in seconds) before retrying an upload after a server error and maximum number of
// consecutive errors after which the upload is suspended until the next sign in.
#define UPLOAD_RETRY_DELAY (30.0)
#define MAX_UPLOAD_ERRORS  3

// Send 2 PutImageIQ and queue the others until we get a response and then proceed with sending more.
// - if the value is too big, this delays the execution of other operations (creation and update of twincode),
// - if the value is too small (min is 1), sending the image will take more time.
// 2 seems to give a good balance between the two.
#define MAX_SEND_IMAGE_IQ  2

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

#define IMAGE_SERVICE_VERSION @"2.0.4"

static TLBinaryPacketIQSerializer *IQ_COPY_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_CREATE_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_DELETE_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_GET_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_PUT_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_ON_COPY_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_ON_CREATE_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_ON_DELETE_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_ON_GET_IMAGE_SERIALIZER = nil;
static TLBinaryPacketIQSerializer *IQ_ON_PUT_IMAGE_SERIALIZER = nil;

//
// Interface: TLImageJob
//
@interface TLImageJob : NSObject <TLJob>

@property (weak, readonly) TLImageService *service;

- (nonnull instancetype)initWithService:(nonnull TLImageService *)service;

@end

//
// Interface: TLImageService ()
//

@class TLImageServiceProvider;

@interface TLImageService ()

@property (readonly, nonnull) TLImageJob *imageJob;
@property (readonly, nonnull) TLImageServiceProvider *serviceProvider;
@property (readonly, nonnull) NSMutableDictionary<NSNumber *, TLImagePendingRequest *> *pendingRequests;
@property (readonly, nonnull) TLSerializerFactory *serializerFactory;
@property (readonly) int64_t maxImageSize;
@property BOOL checkUpload;
@property (weak, nullable) TLJobId *uploadJob;
@property int64_t uploadChunkSize;
@property int uploadErrorCount;
@property (nullable) TLUploadImagePendingRequest *uploadRequest;

/// Cache for the thumbnail and cache for large images.  The NSCache is thread safe.
@property (readonly, nonnull) NSCache<TLImageId *, UIImage *> *thumbnailCache;
@property (readonly, nonnull) NSCache<TLImageId *, UIImage *> *imageCache;

+ (void)initialize;

- (void)backgroundUpload;
- (void)scheduleUploadRetry;
- (BOOL)uploadImageWithInfo:(nonnull TLUploadInfo *)uploadInfo path:(nonnull NSString *)path kind:(TLImageServiceKind)kind serverChunkSize:(int64_t)serverChunkSize;
- (void)failGetImageWithRequestId:(nonnull NSNumber *)requestId request:(nonnull TLGetImagePendingRequest *)request removed:(BOOL)removed errorCode:(TLBaseServiceErrorCode)errorCode;
- (void)deleteLocalImageWithRequest:(nonnull TLDeleteImagePendingRequest *)request;
- (void)deleteTemporaryFilesWithNormalPath:(nullable NSString *)normalPath largePath:(nullable NSString *)largePath;

@end

//
// Interface: TLImageControlPoint ()
//

@implementation TLImageAssertPoint

TL_CREATE_ASSERT_POINT(COPY_IMAGE, 200)
TL_CREATE_ASSERT_POINT(READ_IMAGE, 201)

@end

//
// Implementation: TLImageJob
//

#undef LOG_TAG
#define LOG_TAG @"TLImageJob"

@implementation TLImageJob

- (nonnull instancetype)initWithService:(nonnull TLImageService *)service {

    self = [super init];
    if (self) {
        _service = service;
    }

    return self;
}

- (void)runJob {
    DDLogVerbose(@"%@ runJob", LOG_TAG);

    [self.service backgroundUpload];
}

@end

//
// Implementation: TLImageId
//

#undef LOG_TAG
#define LOG_TAG @"TLImageId"

@implementation TLImageId

+ (nullable instancetype)fromString:(nonnull NSString *)string {
    if(![string hasPrefix:@"IMG-"] || string.length == 4) {
        return nil;
    }
    
    NSString *localId = [string substringFromIndex:@"IMG-".length];
    
    return [[TLImageId alloc] initWithLocalId:localId.longLongValue];
}

- (nonnull instancetype)initWithLocalId:(int64_t)localId {
    
    self = [super init];
    if (self) {
        _localId = localId;
    }
    return self;
}

- (BOOL)isEqual:(id)object {
    
    if (self == object) {
        return YES;
    }
    
    // Accept a TLExportedImageId
    if (![object isKindOfClass:[TLImageId class]]) {
        return NO;
    }
    
    TLImageId *item = (TLImageId *)object;
    
    return self.localId == item.localId;
}

- (NSUInteger)hash {
    
    return (NSUInteger)(self.localId ^ (self.localId >> 32));
}

- (id)copyWithZone:(NSZone *)zone {
    
    return self;
}

- (NSString *)description {
    
    return [NSString stringWithFormat:@"IMG-%lld", self.localId];
}

@end

//
// Implementation: TLExportedImageId
//

#undef LOG_TAG
#define LOG_TAG @"TLExportedImageId"

@implementation TLExportedImageId

- (nonnull instancetype)initWithPublicId:(nonnull NSUUID *)publicId localId:(int64_t)localId {

    self = [super initWithLocalId:localId];
    if (self) {
        _publicId = publicId;
    }
    return self;
}

@end

//
// Implementation: TLImageServiceConfiguration
//

#undef LOG_TAG
#define LOG_TAG @"TLImageServiceConfiguration"

@implementation TLImageServiceConfiguration

- (nonnull instancetype)init {
    DDLogVerbose(@"%@ init", LOG_TAG);
    
    return [super initWithBaseServiceId:TLBaseServiceIdImageService version:[TLImageService VERSION] serviceOn:NO];
}

@end

//
// Implementation: TLImagePendingRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLImagePendingRequest"

@implementation TLImagePendingRequest

@end

//
// Implementation: TLGetImagePendingRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLGetImagePendingRequest"

@implementation TLGetImagePendingRequest

-(nonnull instancetype)initWithImageId:(nonnull TLImageId *)imageId publicId:(nonnull NSUUID *)publicId kind:(TLImageServiceKind)kind withBlock:(nonnull TLImageConsumer)block {
    
    self = [super init];
    if (self) {
        _imageId = imageId;
        _publicId = publicId;
        _kind = kind;
        _imageConsumer = block;
        _nextRequest = nil;
    }
    return self;
}

- (void)dispatchWithErrorCode:(TLBaseServiceErrorCode)errorCode image:(nullable UIImage *)image {
    
    TLGetImagePendingRequest *request = self;
    do {
        if (request.imageConsumer) {
            request.imageConsumer(errorCode, image);
        }
        request = request.nextRequest;
    } while (request != nil);
}

@end

//
// Implementation: TLUploadImagePendingRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLUploadImagePendingRequest"

@implementation TLUploadImagePendingRequest

-(nonnull instancetype)initWithImageId:(nonnull TLImageId *)imageId kind:(TLImageServiceKind)kind totalLength:(int64_t)totalLength {
    
    self = [super init];
    if (self) {
        _imageId = imageId;
        _kind = kind;
        _totalLength = totalLength;
        _sendCount = 0;
        _queue = [[NSMutableArray alloc] initWithCapacity:32];
    }
    return self;
}

@end

//
// Implementation: TLCreateImagePendingRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLCreateImagePendingRequest"

@implementation TLCreateImagePendingRequest

-(nonnull instancetype)initWithPath:(nullable NSString *)path imageLargePath:(nullable NSString *)imageLargePath imageData:(nonnull NSData *)imageData thumbnailSha:(nullable NSData *)thumbnailSha imageSha:(nullable NSData *)imageSha imageLargeSha:(nullable NSData *)imageLargeSha total1Length:(int64_t)total1Length total2Length:(int64_t)total2Length withBlock:(nonnull TLImageExportedIdConsumer)block {
    
    self = [super init];
    if (self) {
        _imagePath = path;
        _imageLargePath = imageLargePath;
        _imageData = imageData;
        _total1Length = total1Length;
        _total2Length = total2Length;
        _imageIdConsumer = block;
        unsigned long length = thumbnailSha.length;
        if (imageSha) {
            length += imageSha.length + (imageLargeSha ? imageLargeSha.length : 0);
        }
        NSMutableData *sha = [[NSMutableData alloc] initWithCapacity:length];
        [sha appendData:thumbnailSha];
        if (imageSha) {
            [sha appendData:imageSha];
            if (imageLargeSha) {
                [sha appendData:imageLargeSha];
            }
        }
        _imageShas = sha;
    }
    return self;
}

@end

//
// Implementation: TLCopyImagePendingRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLCopyImagePendingRequest"

@implementation TLCopyImagePendingRequest

-(nonnull instancetype)initWithImageId:(nonnull TLImageId *)imageId withBlock:(nonnull TLImageExportedIdConsumer)block {
    
    self = [super init];
    if (self) {
        _imageId = imageId;
        _imageIdConsumer = block;
    }
    return self;
}

@end

//
// Implementation: TLDeleteImagePendingRequest
//

#undef LOG_TAG
#define LOG_TAG @"TLDeleteImagePendingRequest"

@implementation TLDeleteImagePendingRequest

-(nonnull instancetype)initWithImageId:(nonnull TLImageId *)imageId publicId:(nonnull NSUUID *)publicId withBlock:(nonnull TLImageIdConsumer)block {
    
    self = [super init];
    if (self) {
        _imageId = imageId;
        _publicId = publicId;
        _imageIdConsumer = block;
    }
    return self;
}

@end

//
// Implementation: TLImageService
//

#undef LOG_TAG
#define LOG_TAG @"TLImageService"

@implementation TLImageService

+ (void)initialize {
    
    IQ_COPY_IMAGE_SERIALIZER = [[TLCopyImageIQSerializer alloc] initWithSchema:COPY_IMAGE_SCHEMA_ID schemaVersion:2];
    IQ_CREATE_IMAGE_SERIALIZER = [[TLCreateImageIQSerializer alloc] initWithSchema:CREATE_IMAGE_SCHEMA_ID schemaVersion:2];
    IQ_DELETE_IMAGE_SERIALIZER = [[TLDeleteImageIQSerializer alloc] initWithSchema:DELETE_IMAGE_SCHEMA_ID schemaVersion:1];
    IQ_GET_IMAGE_SERIALIZER = [[TLGetImageIQSerializer alloc] initWithSchema:GET_IMAGE_SCHEMA_ID schemaVersion:1];
    IQ_PUT_IMAGE_SERIALIZER = [[TLPutImageIQSerializer alloc] initWithSchema:PUT_IMAGE_SCHEMA_ID schemaVersion:1];
    
    IQ_ON_COPY_IMAGE_SERIALIZER = [[TLOnCopyImageIQSerializer alloc] initWithSchema:ON_COPY_IMAGE_SCHEMA_ID schemaVersion:1];
    IQ_ON_CREATE_IMAGE_SERIALIZER = [[TLOnCreateImageIQSerializer alloc] initWithSchema:ON_CREATE_IMAGE_SCHEMA_ID schemaVersion:1];
    IQ_ON_DELETE_IMAGE_SERIALIZER = [[TLOnDeleteImageIQSerializer alloc] initWithSchema:ON_DELETE_IMAGE_SCHEMA_ID schemaVersion:1];
    IQ_ON_GET_IMAGE_SERIALIZER = [[TLOnGetImageIQSerializer alloc] initWithSchema:ON_GET_IMAGE_SCHEMA_ID schemaVersion:1];
    IQ_ON_PUT_IMAGE_SERIALIZER = [[TLOnPutImageIQSerializer alloc] initWithSchema:ON_PUT_IMAGE_SCHEMA_ID schemaVersion:1];
}

+ (nonnull NSString *)VERSION {
    
    return IMAGE_SERVICE_VERSION;
}

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife {
    DDLogVerbose(@"%@ initWithTwinlife: %@", LOG_TAG, twinlife);
    
    self = [super initWithTwinlife:twinlife];
    
    _serviceProvider = [[TLImageServiceProvider alloc] initWithObserver:self database:twinlife.databaseService];
    _pendingRequests = [[NSMutableDictionary alloc] init];
    _thumbnailCache = [[NSCache alloc] init];
    _imageCache = [[NSCache alloc] init];
    _serializerFactory = self.twinlife.serializerFactory;
    _maxImageSize = MAX_IMAGE_SIZE;
    _uploadChunkSize = DEFAULT_CHUNK_SIZE;
    _checkUpload = YES;
    _imageJob = [[TLImageJob alloc] initWithService:self];
    
    // Register the binary IQ handlers for the responses.
    [twinlife addPacketListener:IQ_ON_GET_IMAGE_SERIALIZER listener:^(TLBinaryPacketIQ * iq) {
        [self onGetImageWithIQ:iq];
    }];
    [twinlife addPacketListener:IQ_ON_CREATE_IMAGE_SERIALIZER listener:^(TLBinaryPacketIQ * iq) {
        [self onCreateImageWithIQ:iq];
    }];
    [twinlife addPacketListener:IQ_ON_COPY_IMAGE_SERIALIZER listener:^(TLBinaryPacketIQ * iq) {
        [self onCopyImageWithIQ:iq];
    }];
    [twinlife addPacketListener:IQ_ON_DELETE_IMAGE_SERIALIZER listener:^(TLBinaryPacketIQ * iq) {
        [self onDeleteImageWithIQ:iq];
    }];
    [twinlife addPacketListener:IQ_ON_PUT_IMAGE_SERIALIZER listener:^(TLBinaryPacketIQ * iq) {
        [self onPutImageWithIQ:iq];
    }];
    
    return self;
}

#pragma mark - BaseServiceImpl

- (void)addDelegate:(nonnull id<TLBaseServiceDelegate>)delegate {
    
}

- (void)configure:(nonnull TLBaseServiceConfiguration *)baseServiceConfiguration {
    DDLogVerbose(@"%@ configure: %@", LOG_TAG, baseServiceConfiguration);
    
    TLImageServiceConfiguration* imageServiceConfiguration = [[TLImageServiceConfiguration alloc] init];
    if ([baseServiceConfiguration isKindOfClass:[TLImageServiceConfiguration class]]) {
        TLImageServiceConfiguration* serviceConfiguration = (TLImageServiceConfiguration *) baseServiceConfiguration;
        imageServiceConfiguration.serviceOn = serviceConfiguration.isServiceOn;
    }
    self.configured = YES;
    self.serviceConfiguration = imageServiceConfiguration;
    self.serviceOn = imageServiceConfiguration.isServiceOn;
}

- (void)onSignIn {
    DDLogVerbose(@"%@ onSignIn", LOG_TAG);
    
    [super onSignIn];
    
    @synchronized (self) {
        self.uploadErrorCount = 0;
        if (self.checkUpload) {
            if (self.uploadJob) {
                [self.uploadJob cancel];
            }
            
            self.uploadJob = [[self.twinlife getJobService] scheduleWithJob:self.imageJob];
        }
    }
}

- (void)onSignOut {
    DDLogVerbose(@"%@ onSignOut", LOG_TAG);
    
    [super onSignOut];

    if (self.uploadJob) {
        [self.uploadJob cancel];
        self.uploadJob = nil;
    }
}

- (void)onTwinlifeSuspend {
    DDLogVerbose(@"%@ onTwinlifeSuspend", LOG_TAG);
    
    // We can safely delete objects in the cache.
    @synchronized (self) {
        [self.thumbnailCache removeAllObjects];
        [self.imageCache removeAllObjects];
    }
}

#pragma mark - TLImageService

- (nullable UIImage *)getCachedImageIfPresentWithImageId:(nonnull TLImageId *)imageId kind:(TLImageServiceKind)kind {
    DDLogVerbose(@"%@ getCachedImageIfPresentWithImageId: %@ kind: %d", LOG_TAG, imageId, kind);

    if (kind == TLImageServiceKindThumbnail) {
        // Look at the cache first if the image was already loaded.
        return [self.thumbnailCache objectForKey:imageId];

    } else {
        // Look at the cache first if the image was already loaded.
        return [self.imageCache objectForKey:imageId];
    }
}

- (nullable UIImage *)getCachedImageWithImageId:(nonnull TLImageId *)imageId kind:(TLImageServiceKind)kind {
    DDLogVerbose(@"%@ getCachedImageWithImageId: %@ kind: %d", LOG_TAG, imageId, kind);
    
    if (kind == TLImageServiceKindThumbnail) {
        // Look at the cache first if the image was already loaded.
        UIImage *image = [self.thumbnailCache objectForKey:imageId];
        if (image) {
            return image;
        }
        
        // Look in the database if the image was already loaded.
        TLImageInfo *info = [self.serviceProvider loadImageWithImageId:imageId];
        if (info && info.data) {
            image = [UIImage imageWithData:info.data];
            if (image) {
                [self.thumbnailCache setObject:image forKey:imageId];
                return image;
            }
        }
        return nil;
        
    } else {
        // Look at the cache first if the image was already loaded.
        UIImage *image = [self.imageCache objectForKey:imageId];
        if (image) {
            return image;
        }
        
        // Look in the database if the image is known.
        TLImageInfo *info = [self.serviceProvider loadImageWithImageId:imageId];
        if (!info || info.status == TLImageStatusTypeMissing) {
            return nil;
        }
        
        NSUUID *uuid = info.copiedImageId ? info.copiedImageId : info.publicId;
        if (!uuid) {
            return nil;
        }
        NSString *path;
        NSFileManager *fileManager = [NSFileManager defaultManager];
        if (info.status == TLImageStatusTypeLocale) {
            path = [self getLocalImagePathWithImageId:uuid];
        } else {
            path = [self getCachedImagePathWithImageId:uuid kind:kind];
            // If the large image does not exist, try to look for the normal image size.
            if (kind == TLImageServiceKindLarge && ![fileManager fileExistsAtPath:path]) {
                path = [self getCachedImagePathWithImageId:uuid kind:TLImageServiceKindNormal];
            }
        }
        if (![fileManager fileExistsAtPath:path]) {
            return nil;
        }
        
        image = [UIImage imageWithContentsOfFile:path];
        if (image) {
            [self.imageCache setObject:image forKey:imageId];
        }
        return image;
    }
}

- (void)getImageWithImageId:(nonnull TLImageId *)imageId kind:(TLImageServiceKind) kind withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, UIImage *_Nullable image))block {
    DDLogVerbose(@"%@ getImageWithImageId: %@ kind: %d", LOG_TAG, imageId, kind);
    
    if (kind == TLImageServiceKindThumbnail) {
        // Look at the cache first if the image was already loaded.
        UIImage *image = [self.thumbnailCache objectForKey:imageId];
        if (image) {
            block(TLBaseServiceErrorCodeSuccess, image);
            return;
        }
        
        // Look in the database if the image was already loaded.
        TLImageInfo *info = [self.serviceProvider loadImageWithImageId:imageId];
        if (info && info.data) {
            image = [UIImage imageWithData:info.data];
            if (image) {
                [self.thumbnailCache setObject:image forKey:imageId];
                block(TLBaseServiceErrorCodeSuccess, image);
                return;
            }
            block(TLBaseServiceErrorCodeNoStorageSpace, image);
            return;
        }
        // The server already told us that this image does not exist.
        if (!info || !info.publicId || info.status == TLImageStatusTypeMissing) {
            block(TLBaseServiceErrorCodeItemNotFound, nil);
            return;
        }
        
        // Get the thumbnail from the server.
        int64_t requestId = [TLTwinlife newRequestId];
        TLGetImageIQ *iq = [[TLGetImageIQ alloc] initWithSerializer:IQ_GET_IMAGE_SERIALIZER requestId:requestId imageId:info.publicId kind:kind];
        
        TLGetImagePendingRequest *pendingRequest = [[TLGetImagePendingRequest alloc] initWithImageId:imageId publicId:info.publicId kind:kind withBlock:block];
        @synchronized (self) {
            // Look for the pending requests and if we are already asking for this same image
            // don't make a new request to the server but keep it in the chain.
            for (NSNumber* key in self.pendingRequests) {
                TLImagePendingRequest *request = self.pendingRequests[key];
                if ([request isKindOfClass:[TLGetImagePendingRequest class]]) {
                    TLGetImagePendingRequest *imageRequest = (TLGetImagePendingRequest *)request;
                    if (imageRequest.kind == kind && [imageRequest.imageId isEqual:imageId]) {
                        pendingRequest.nextRequest = imageRequest.nextRequest;
                        imageRequest.nextRequest = pendingRequest;
                        return;
                    }
                }
            }
            self.pendingRequests[[NSNumber numberWithLongLong:requestId]] = pendingRequest;
        }
        [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
        
    } else {
        // Look at the cache first if the image was already loaded.
        UIImage *image = [self.imageCache objectForKey:imageId];
        if (image) {
            block(TLBaseServiceErrorCodeSuccess, image);
            return;
        }
        
        // Look in the database if the image is known or we known it is missing.
        TLImageInfo *info = [self.serviceProvider loadImageWithImageId:imageId];
        if (!info || !info.publicId || info.status == TLImageStatusTypeMissing) {
            block(TLBaseServiceErrorCodeItemNotFound, nil);
            return;
        }

        NSString *path;
        NSFileManager *fileManager = [NSFileManager defaultManager];
        NSUUID *uuid = info.copiedImageId ? info.copiedImageId : info.publicId;
        if (info.status == TLImageStatusTypeLocale) {
            path = [self getLocalImagePathWithImageId:uuid];
            if (![fileManager fileExistsAtPath:path]) {
                // Old versions were saving local images in the Cache, check if the local image
                // was present in the cache and move it to the new location.
                NSString *oldPath = [self getCachedImagePathWithImageId:info.publicId kind:TLImageServiceKindNormal];
                if (![fileManager fileExistsAtPath:oldPath]) {
                    block(TLBaseServiceErrorCodeItemNotFound, nil);
                    return;
                }

                NSError *error;
                NSString *dirPath = [path stringByDeletingLastPathComponent];
                if (![fileManager fileExistsAtPath:dirPath]) {
                    [fileManager createDirectoryAtPath:dirPath withIntermediateDirectories:YES attributes:nil error:&error];
                }
                [fileManager moveItemAtPath:oldPath toPath:path error:&error];
                if (error) {
                    block(TLBaseServiceErrorCodeItemNotFound, nil);
                    return;
                }
            }
            image = [UIImage imageWithContentsOfFile:path];
            if (image) {
                [self.imageCache setObject:image forKey:imageId];
                block(TLBaseServiceErrorCodeSuccess, image);
                return;
            }
            block(TLBaseServiceErrorCodeItemNotFound, image);
            return;
        }
        path = [self getCachedImagePathWithImageId:uuid kind:kind];
        // If the large image does not exist, try to look for the normal image size.
        if (kind == TLImageServiceKindLarge && ![fileManager fileExistsAtPath:path]) {
            path = [self getCachedImagePathWithImageId:uuid kind:TLImageServiceKindNormal];
        }
        if ([fileManager fileExistsAtPath:path]) {
            image = [UIImage imageWithContentsOfFile:path];
            if (image) {
                [self.imageCache setObject:image forKey:imageId];
                block(TLBaseServiceErrorCodeSuccess, image);
                return;
            }
        }
        
        // Get the image from the server.
        int64_t requestId = [TLTwinlife newRequestId];
        TLGetImageIQ *iq = [[TLGetImageIQ alloc] initWithSerializer:IQ_GET_IMAGE_SERIALIZER requestId:requestId imageId:info.publicId kind:kind];
        
        TLGetImagePendingRequest *pendingRequest = [[TLGetImagePendingRequest alloc] initWithImageId:imageId publicId:info.publicId kind:kind withBlock:block];
        @synchronized (self) {
            // Look for the pending requests and if we are already asking for this same image
            // don't make a new request to the server but keep it in the chain.
            for (NSNumber* key in self.pendingRequests) {
                TLImagePendingRequest *request = self.pendingRequests[key];
                if ([request isKindOfClass:[TLGetImagePendingRequest class]]) {
                    TLGetImagePendingRequest *imageRequest = (TLGetImagePendingRequest *)request;
                    if (imageRequest.kind == kind && [imageRequest.imageId isEqual:imageId]) {
                        pendingRequest.nextRequest = imageRequest.nextRequest;
                        imageRequest.nextRequest = pendingRequest;
                        return;
                    }
                }
            }
            self.pendingRequests[[NSNumber numberWithLongLong:requestId]] = pendingRequest;
        }
        [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
    }
}

- (nullable TLImageInfo *)getImageInfoWithImageId:(nonnull TLImageId *)imageId {
    return [self.serviceProvider loadImageWithImageId:imageId];
}

- (nullable NSData *)readLocalImageDataWithImageId:(nonnull NSUUID *)imageId {
    DDLogVerbose(@"%@ readLocalImageDataWithImageId: %@", LOG_TAG, imageId);

    return [NSData dataWithContentsOfFile:[self getCachedImagePathWithImageId:imageId kind:TLImageServiceKindNormal]];
}

- (void)createImageWithImage:(nullable UIImage *)image thumbnail:(nonnull UIImage *)thumbnail withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLExportedImageId *_Nullable imageId))block {
    DDLogVerbose(@"%@ createImageWithImage: %@ thumbnail: %@", LOG_TAG, image, thumbnail);
    
    NSData *imageSha = nil;
    NSData *imageLargeSha = nil;
    NSString *normalFile = nil;
    NSString *largeFile = nil;
    int64_t total1Length = 0;
    int64_t total2Length = 0;
    
    if (image) {
        // Save the original image to a file with a reduction to 1280x1280 if necessary.
        normalFile = [self getCachedImagePathWithImageId:[NSUUID UUID] kind:TLImageServiceKindNormal];
        BOOL scaled = [self copyImageWithImage:image destinationPath:normalFile maxWidth:TL_NORMAL_IMAGE_WIDTH maxHeight:TL_NORMAL_IMAGE_HEIGHT sha256:&imageSha length:&total1Length];
        if (!imageSha) {
            // The image could not be saved: make sure there is no temporary file.
            [self deleteTemporaryFilesWithNormalPath:normalFile largePath:nil];
            normalFile = nil;
            total1Length = 0;

        } else if (scaled) {
            // Image is larger, save the original to another file.
            largeFile = [self getCachedImagePathWithImageId:[NSUUID UUID] kind:TLImageServiceKindLarge];
            [self copyImageWithImage:image destinationPath:largeFile maxWidth:TL_LARGE_IMAGE_WIDTH maxHeight:TL_LARGE_IMAGE_HEIGHT sha256:&imageLargeSha length:&total2Length];
            if (!imageLargeSha) {
                [self deleteTemporaryFilesWithNormalPath:nil largePath:largeFile];
                largeFile = nil;
                total2Length = 0;
            }
        }
    }
    
    // Get the image thumbnail content.
    NSData *thumbnailData = [self getImageDataWithImage:thumbnail];
    NSData *thumbnailSha = thumbnailData ? [self computeSHA256:thumbnailData] : nil;
    if (!thumbnailSha) {
        // Delete the temporary image files when the creation failed.
        [self deleteTemporaryFilesWithNormalPath:normalFile largePath:largeFile];
        block(TLBaseServiceErrorCodeNoStorageSpace, nil);
        return;
    }
    
    // Create the image on the server.
    int64_t requestId = [TLTwinlife newRequestId];
    TLCreateImageIQ *iq = [[TLCreateImageIQ alloc] initWithSerializer:IQ_CREATE_IMAGE_SERIALIZER requestId:requestId thumbnailSha:thumbnailSha imageSha:imageSha imageLargeSha:imageLargeSha thumbnail:thumbnailData];
    
    TLImagePendingRequest *pendingRequest = [[TLCreateImagePendingRequest alloc] initWithPath:normalFile imageLargePath:largeFile imageData:thumbnailData thumbnailSha:thumbnailSha imageSha:imageSha imageLargeSha:imageLargeSha total1Length:total1Length total2Length:total2Length withBlock:block];
    @synchronized (self) {
        self.pendingRequests[[NSNumber numberWithLongLong:requestId]] = pendingRequest;
    }
    [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
}

- (void)createLocalImageWithImage:(nullable UIImage *)image thumbnail:(nonnull UIImage *)thumbnail withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLExportedImageId *_Nullable imageId))block {
    DDLogVerbose(@"%@ createLocalImageWithImage: %@ thumbnail: %@", LOG_TAG, image, thumbnail);
    
    NSData *imageData = [self getImageDataWithImage:thumbnail];
    NSData *imageSha = [NSData data];
    TLExportedImageId *imageId = [self.serviceProvider createImageWithImageId:[NSUUID UUID] locale:YES thumbnail:imageData imageShas:imageSha remain1Size:0 remain2Size:0];
    if (!imageId) {
        block(TLBaseServiceErrorCodeNoStorageSpace, nil);
    } else {
        if (image) {
            int64_t length;
            NSString *path = [self getLocalImagePathWithImageId:imageId.publicId];
            NSFileManager *fileManager = [NSFileManager defaultManager];
            NSString *dirPath = [path stringByDeletingLastPathComponent];
            if (![fileManager fileExistsAtPath:dirPath]) {
                [fileManager createDirectoryAtPath:dirPath withIntermediateDirectories:YES attributes:nil error:nil];
            }
            [self copyImageWithImage:image destinationPath:path maxWidth:TL_LOCAL_IMAGE_WIDTH maxHeight:TL_LOCAL_IMAGE_HEIGHT sha256:&imageSha length:&length];
        }
        block(TLBaseServiceErrorCodeSuccess, imageId);
    }
}

- (nullable TLExportedImageId *)restoreLocalImageWithImageId:(nonnull NSUUID *)imageId locale:(BOOL)locale image:(nullable UIImage *)image thumbnail:(nonnull UIImage *)thumbnail {
    DDLogVerbose(@"%@ restoreLocalImageWithImageId: %@ image:%@ thumbnail: %@", LOG_TAG, imageId.UUIDString, image, thumbnail);

    NSData *imageData = [self getImageDataWithImage:thumbnail];
    NSData *imageSha = [NSData data];

    TLExportedImageId *exportedImageId = [self.serviceProvider createImageWithImageId:imageId locale:locale thumbnail:imageData imageShas:imageSha remain1Size:0 remain2Size:0];

    if (exportedImageId && image) {
        int64_t length;
        NSString *path = [self getRestoredImagePathWithImageId:exportedImageId.publicId locale:locale];
        NSFileManager *fileManager = [NSFileManager defaultManager];
        NSString *dirPath = [path stringByDeletingLastPathComponent];
        if (![fileManager fileExistsAtPath:dirPath]) {
            [fileManager createDirectoryAtPath:dirPath withIntermediateDirectories:YES attributes:nil error:nil];
        }
        [self copyImageWithImage:image destinationPath:path maxWidth:TL_LOCAL_IMAGE_WIDTH maxHeight:TL_LOCAL_IMAGE_HEIGHT sha256:&imageSha length:&length];
    }
        
    return exportedImageId;
}

- (TLBaseServiceErrorCode)commitRestoredImages {
    DDLogVerbose(@"%@ commitRestoredImages", LOG_TAG);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSError *error;
    
    NSString *srcPath = [TLTwinlife getAppGroupPath:fileManager path:@"RestoredPictures"];
    NSString *destPath = [TLTwinlife getAppGroupPath:fileManager path:@"Pictures"];

    if ([fileManager fileExistsAtPath:srcPath]) {
        
        if ([fileManager fileExistsAtPath:destPath]) {
            [fileManager removeItemAtPath:destPath error:&error];
            
            if (error) {
                DDLogError(@"%@ image directory %@ exists and couldn't be removed: %@", LOG_TAG, destPath, error.userInfo);
                return TLBaseServiceErrorCodeLibraryError;
            }
        }
        
        [fileManager moveItemAtPath:srcPath toPath:destPath error:&error];
        
        if (error) {
            DDLogError(@"%@ couldn't move restored image directory %@ to %@: %@", LOG_TAG, srcPath, destPath, error.userInfo);
            return TLBaseServiceErrorCodeNoStorageSpace;
        }
    }
    
    
    srcPath = [TLTwinlife getAppGroupPath:fileManager path:@"RestoredCache"];
    
    if ([fileManager fileExistsAtPath:srcPath]) {
        NSArray *list = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *cacheDirectory = [list objectAtIndex:0];

        
        NSArray<NSString *> *images = [fileManager contentsOfDirectoryAtPath:srcPath error:&error];
        
        if (error) {
            DDLogError(@"%@ couldn't list files in %@: %@", LOG_TAG, srcPath, error.userInfo);
            return TLBaseServiceErrorCodeLibraryError;
        }
        
        for (NSString *image in images) {
            NSString *sourcePath = [srcPath stringByAppendingPathComponent:image];
            NSString *destinationPath = [cacheDirectory stringByAppendingPathComponent:image];

            if ([fileManager fileExistsAtPath:destinationPath]) {
                // Images are immutable => it's the same image, ignore it.
                continue;
            }

            [fileManager moveItemAtPath:sourcePath toPath:destinationPath error:&error];
            if (error) {
                DDLogError(@"%@ couldn't move file %@ to %@: %@", LOG_TAG, sourcePath, destinationPath, error.userInfo);
                return TLBaseServiceErrorCodeLibraryError;
            }
        }
        
        [fileManager removeItemAtPath:srcPath error:&error];
        if (error) {
            DDLogError(@"%@ couldn't delete temp directory %@: %@", LOG_TAG, srcPath, error.userInfo);
            return TLBaseServiceErrorCodeLibraryError;
        }
    }
    
    return TLBaseServiceErrorCodeSuccess;
}

- (TLBaseServiceErrorCode)deleteRestoredImages {
    DDLogVerbose(@"%@ deleteRestoredImages", LOG_TAG);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];

    NSString *imagesPath = [TLTwinlife getAppGroupPath:fileManager path:@"RestoredPictures"];

    if ([fileManager fileExistsAtPath:imagesPath]) {
        NSError *error;
        [fileManager removeItemAtPath:imagesPath error:&error];
        
        if (error) {
            DDLogError(@"%@ couldn't remove restored images %@: %@", LOG_TAG, imagesPath, error.userInfo);
            return TLBaseServiceErrorCodeLibraryError;
        }
    }
    
    return TLBaseServiceErrorCodeSuccess;
}

- (void)copyImageWithImageId:(nonnull TLImageId *)imageId withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLExportedImageId *_Nullable imageId))block {
    DDLogVerbose(@"%@ copyImageWithImageId: %@", LOG_TAG, imageId);
    
    // We must know the original image Id (it can be different than imageId).
    TLImageInfo *info = [self.serviceProvider loadImageWithImageId:imageId];
    if (!info || !info.publicId) {
        block(TLBaseServiceErrorCodeItemNotFound, nil);
        return;
    }

    // This is a local image and the server does not know it, create an image with the bitmap.
    if (info.status == TLImageStatusTypeLocale) {
        NSData *thumbnailSha = info.data ? [self computeSHA256:info.data] : nil;
        if (!thumbnailSha) {
            block(TLBaseServiceErrorCodeItemNotFound, nil);
            return;
        }
        int64_t requestId = [TLTwinlife newRequestId];
            
        TLCreateImageIQ *iq = [[TLCreateImageIQ alloc] initWithSerializer:IQ_CREATE_IMAGE_SERIALIZER requestId:requestId thumbnailSha:thumbnailSha imageSha:nil imageLargeSha:nil thumbnail:info.data];
            
        TLImagePendingRequest *pendingRequest = [[TLCreateImagePendingRequest alloc] initWithPath:nil imageLargePath:nil imageData:info.data thumbnailSha:thumbnailSha imageSha:nil imageLargeSha:nil total1Length:0 total2Length:0 withBlock:block];
        @synchronized (self) {
            self.pendingRequests[[NSNumber numberWithLongLong:requestId]] = pendingRequest;
        }
        [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
        return;
    }
    
    // Now we can ask the server to copy the specified image Id.
    int64_t requestId = [TLTwinlife newRequestId];
    TLCopyImageIQ *iq = [[TLCopyImageIQ alloc] initWithSerializer:IQ_COPY_IMAGE_SERIALIZER requestId:requestId imageId:info.publicId];
    
    TLImagePendingRequest *pendingRequest = [[TLCopyImagePendingRequest alloc] initWithImageId:imageId withBlock:block];
    @synchronized (self) {
        self.pendingRequests[[NSNumber numberWithLongLong:requestId]] = pendingRequest;
    }
    [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
}

- (void)deleteImageWithImageId:(nonnull TLImageId *)imageId withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, TLImageId *_Nullable imageId))block {
    DDLogVerbose(@"%@ deleteImageWithImageId: %@", LOG_TAG, imageId);
    
    // Remove local images from the database.
    TLImageDeleteInfo *info = [self.serviceProvider deleteImageWithImageId:imageId localOnly:YES];
    if (!info) {
        block(TLBaseServiceErrorCodeItemNotFound, nil);
        return;
    }

    if (info.status == TLImageDeleteStatusTypeNone) {
        // We must keep the image data because a copy exist.
        [self.thumbnailCache removeObjectForKey:imageId];
        [self.imageCache removeObjectForKey:imageId];
        
        block(TLBaseServiceErrorCodeSuccess, imageId);
        return;
    }
    
    if (info.status == TLImageDeleteStatusTypeLocal) {
        // No copy exist, we can remove the image.
        [self removeCachedImagePathWithImageId:info.publicId];

        NSString *path = [self getLocalImagePathWithImageId:info.publicId];
        NSFileManager *fileManager = [NSFileManager defaultManager];
        [fileManager removeItemAtPath:path error:nil];

        [self.thumbnailCache removeObjectForKey:imageId];
        [self.imageCache removeObjectForKey:imageId];
        
        block(TLBaseServiceErrorCodeSuccess, imageId);
        return;
    }
    
    // Invalidate the image on the server.
    int64_t requestId = [TLTwinlife newRequestId];
    TLDeleteImageIQ *iq = [[TLDeleteImageIQ alloc] initWithSerializer:IQ_DELETE_IMAGE_SERIALIZER requestId:requestId imageId:info.publicId];
    
    TLImagePendingRequest *pendingRequest = [[TLDeleteImagePendingRequest alloc] initWithImageId:imageId publicId:info.publicId withBlock:block];
    @synchronized (self) {
        self.pendingRequests[[NSNumber numberWithLongLong:requestId]] = pendingRequest;
    }
    [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
}

- (void)evictImageWithImageId:(nonnull TLImageId *)imageId {
    DDLogVerbose(@"%@ evictImageWithImageId: %@", LOG_TAG, imageId);
    
    // Remove local images from the database.
    NSUUID *publicId = [self.serviceProvider evictImageWithImageId:imageId];
    if (publicId) {
        [self removeCachedImagePathWithImageId:publicId];
    }

    [self.thumbnailCache removeObjectForKey:imageId];
    [self.imageCache removeObjectForKey:imageId];
}

- (nonnull NSMutableDictionary<TLImageId *, TLImageId *> *)listCopiedImages {
    DDLogVerbose(@"%@ listCopiedImages", LOG_TAG);

    return [self.serviceProvider listCopiedImages];
}

- (nonnull NSArray<TLImageId *> *)listLocalImages {
    DDLogVerbose(@"%@ listLocalImages", LOG_TAG);

    return [self.serviceProvider listLocalImages];
}

- (nullable TLExportedImageId *)publicWithImageId:(nonnull TLImageId *)imageId {
    DDLogVerbose(@"%@ publicWithImageId: %@", LOG_TAG, imageId);

    return [self.serviceProvider publicWithImageId:imageId];
}

- (nullable TLExportedImageId *)imageWithPublicId:(nonnull NSUUID *)publicId {
    DDLogVerbose(@"%@ imageWithPublicId: %@", LOG_TAG, publicId);

    return [self.serviceProvider imageWithPublicId:publicId];
}

#pragma mark - TLImageService upcalls

- (void)notifyDeletedWithImageId:(nonnull TLImageId *)imageId publicId:(nonnull NSUUID *)publicId {
    DDLogVerbose(@"%@ notifyDeletedWithImageId: %@ publicId: %@", LOG_TAG, imageId, publicId);

    dispatch_async([self.twinlife twinlifeQueue], ^{
        [self removeCachedImagePathWithImageId:publicId];

        // Cleanup the cache.
        [self.thumbnailCache removeObjectForKey:imageId];
        [self.imageCache removeObjectForKey:imageId];
    });
}

#pragma mark - TLImageService upload

- (void)moveFileWithPath:(nonnull NSString *)path sourcePath:(nonnull NSString *)sourcePath {
    DDLogVerbose(@"%@ moveFileWithPath: %@ sourcePath: %@", LOG_TAG, path, sourcePath);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSError *error = nil;
    
    if (![fileManager fileExistsAtPath:sourcePath]) {
        return;
    }
    
    // Replace the destination if it exists and remove the temporary file when the move fails.
    if ([fileManager fileExistsAtPath:path]) {
        [fileManager removeItemAtPath:path error:nil];
    }
    if (![fileManager moveItemAtPath:sourcePath toPath:path error:&error]) {
        DDLogError(@"%@ moveFileWithPath: cannot move image %@ to %@: %@", LOG_TAG, sourcePath, path, error);
        [fileManager removeItemAtPath:sourcePath error:nil];
    }
}

- (void)deleteTemporaryFilesWithNormalPath:(nullable NSString *)normalPath largePath:(nullable NSString *)largePath {
    DDLogVerbose(@"%@ deleteTemporaryFilesWithNormalPath: %@ largePath: %@", LOG_TAG, normalPath, largePath);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (normalPath) {
        [fileManager removeItemAtPath:normalPath error:nil];
    }
    if (largePath) {
        [fileManager removeItemAtPath:largePath error:nil];
    }
}

/// Upload the image file in chunks: at most MAX_SEND_IMAGE_IQ chunks are in flight, the others are
/// queued and sent when a chunk is acknowledged (see onPutImageWithIQ:).  Returns YES when the upload
/// was started (or another upload is already active) and NO when nothing could be uploaded.
- (BOOL)uploadImageWithInfo:(nonnull TLUploadInfo *)uploadInfo path:(nonnull NSString *)path kind:(TLImageServiceKind)kind serverChunkSize:(int64_t)serverChunkSize {
    DDLogVerbose(@"%@ uploadImageWithInfo: %@ path: %@ kind: %d chunkSize: %lld", LOG_TAG, uploadInfo, path, kind, serverChunkSize);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    int64_t length = [[[fileManager attributesOfItemAtPath:path error:nil] objectForKey:NSFileSize] longLongValue];
    if (length <= 0) {
        // The file is empty or was removed: there is nothing to upload.
        [self.serviceProvider saveRemainUploadSizeWithImageId:uploadInfo.imageId kind:kind remainSize:0];
        return NO;
    }
    
    int64_t remainSize = [self.serviceProvider getUploadRemainSizeWithImageId:uploadInfo.imageId kind:kind];
    
    // Register the upload request before reading the file so that a single upload is active.
    int64_t requestId = [TLTwinlife newRequestId];
    NSNumber *lRequestId = [NSNumber numberWithLongLong:requestId];
    TLUploadImagePendingRequest *uploadRequest = [[TLUploadImagePendingRequest alloc] initWithImageId:uploadInfo.imageId kind:kind totalLength:length];
    @synchronized (self) {
        if (self.uploadRequest) {
            return YES;
        }
        self.pendingRequests[lRequestId] = uploadRequest;
        self.uploadRequest = uploadRequest;
    }
    
    BOOL sent = NO;
    NSFileHandle *fileHandle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (fileHandle) {
        // Send the image in chunks, we don't wait for server to acknowledge the upload.
        int64_t chunkSize = [self computeChunkSize:length serverChunkSize:serverChunkSize];
        int64_t offset;
        if (remainSize <= 0 || remainSize >= length) {
            offset = 0;
        } else {
            offset = length - remainSize;
            [fileHandle seekToFileOffset:(unsigned long long)offset];
        }
        while (offset < length) {
            int64_t size = length - offset;
            if (size > chunkSize) {
                size = chunkSize;
            }
            
            NSData *data = [fileHandle readDataOfLength:(NSUInteger)size];
            if (data.length == 0) {
                break;
            }
            TLPutImageIQ *iq = [[TLPutImageIQ alloc] initWithSerializer:IQ_PUT_IMAGE_SERIALIZER requestId:requestId imageId:uploadInfo.imageId.publicId kind:kind offset:offset totalSize:length imageData:data];
            BOOL queued;
            @synchronized (self) {
                queued = uploadRequest.sendCount >= MAX_SEND_IMAGE_IQ;
                if (queued) {
                    [uploadRequest.queue addObject:iq];
                } else {
                    uploadRequest.sendCount++;
                }
            }
            if (!queued) {
                [self sendBinaryIQ:iq factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
            }
            sent = YES;
            offset += data.length;
        }
        [fileHandle closeFile];
    }
    if (sent) {
        return YES;
    }
    
    // Release the upload so that it can be retried later.
    DDLogError(@"%@ uploadImageWithInfo: cannot read image %@", LOG_TAG, path);
    @synchronized (self) {
        [self.pendingRequests removeObjectForKey:lRequestId];
        if (self.uploadRequest == uploadRequest) {
            self.uploadRequest = nil;
        }
    }
    return NO;
}

#pragma mark - TLImageService

- (void)onGetImageWithIQ:(nonnull TLBinaryPacketIQ *)iq {
    DDLogVerbose(@"%@ onGetImageWithIQ: %@", LOG_TAG, iq);
    
    if (![iq isKindOfClass:[TLOnGetImageIQ class]]) {
        return;
    }
    
    [self receivedBinaryIQ:iq];
    
    // We can receive the image in several chunks, the last one contains the image signature
    // and the pending request is removed only when we get it.
    TLOnGetImageIQ *onGetImageIQ = (TLOnGetImageIQ *)iq;
    NSNumber *lRequestId = [NSNumber numberWithLongLong:iq.requestId];
    BOOL lastChunk = onGetImageIQ.imageSha != nil;
    TLGetImagePendingRequest *request;
    @synchronized (self) {
        TLImagePendingRequest *pendingRequest = self.pendingRequests[lRequestId];
        if (![pendingRequest isKindOfClass:[TLGetImagePendingRequest class]]) {
            return;
        }
        request = (TLGetImagePendingRequest *)pendingRequest;
        if (lastChunk) {
            [self.pendingRequests removeObjectForKey:lRequestId];
        }
    }

    // Don't accept an image that is too big for us and verify the chunk is within the image.
    int64_t totalSize = onGetImageIQ.totalSize;
    NSData *chunk = onGetImageIQ.imageData;
    if (totalSize <= 0 || totalSize > self.maxImageSize || onGetImageIQ.offset < 0 || onGetImageIQ.offset + (int64_t)chunk.length > totalSize) {
        [self failGetImageWithRequestId:lRequestId request:request removed:lastChunk errorCode:TLBaseServiceErrorCodeNoStorageSpace];
        return;
    }
    
    NSData *imageData;
    if (!request.imageReceived && lastChunk) {
        // Only one chunk.
        imageData = chunk;

    } else {
        if (!request.imageReceived) {
            // We received the first chunk, allocate the data buffer.
            request.imageReceived = [[NSMutableData alloc] initWithLength:(NSUInteger)totalSize];

        } else if (request.imageReceived.length != (NSUInteger)totalSize) {
            [self failGetImageWithRequestId:lRequestId request:request removed:lastChunk errorCode:TLBaseServiceErrorCodeNoStorageSpace];
            return;
        }
        [request.imageReceived replaceBytesInRange:NSMakeRange((NSUInteger)onGetImageIQ.offset, chunk.length) withBytes:chunk.bytes];
        if (!lastChunk) {
            // Restart timer for next chunk.
            [self packetTimeout:iq.requestId timeout:DEFAULT_REQUEST_TIMEOUT isBinary:YES];
            return;
        }
        imageData = request.imageReceived;
    }
    
    // Check the image signature.
    NSData *sha256 = [self computeSHA256:imageData];
    if (!sha256 || ![onGetImageIQ.imageSha isEqualToData:sha256]) {
        [request dispatchWithErrorCode:TLBaseServiceErrorCodeNoStorageSpace image:nil];
        return;
    }
    
    // Save the image either in the database or in the cache directory.
    UIImage *image;
    if (request.kind == TLImageServiceKindThumbnail) {
        BOOL updated = [self.serviceProvider importImageWithImageId:request.imageId status:TLImageStatusTypeRemote thumbnail:imageData imageSha:onGetImageIQ.imageSha];
        image = [UIImage imageWithData:imageData];
        if (!image || !updated) {
            [request dispatchWithErrorCode:TLBaseServiceErrorCodeNoStorageSpace image:nil];
            return;
        }
        [self.thumbnailCache setObject:image forKey:request.imageId];

    } else {
        NSError *error;
        NSString *path = [self getCachedImagePathWithImageId:request.publicId kind:request.kind];
        NSURL *url = [NSURL fileURLWithPath:path];
        
        // Use atomic writing because getImageWithImageId() may try to access the file.
        // Use NSDataWritingFileProtectionComplete to protect the file and allow its access only
        // when the user has unlocked the device.  It can't be accessed if we run in background!
        if (![imageData writeToURL:url options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:&error]) {
            DDLogError(@"%@ onGetImageWithIQ: cannot save image %@: %@", LOG_TAG, path, error);
            [request dispatchWithErrorCode:TLBaseServiceErrorCodeNoStorageSpace image:nil];
            return;
        }
        
        image = [UIImage imageWithData:imageData];
        if (!image) {
            [request dispatchWithErrorCode:TLBaseServiceErrorCodeNoStorageSpace image:nil];
            return;
        }
        [self.imageCache setObject:image forKey:request.imageId];
    }

    [request dispatchWithErrorCode:TLBaseServiceErrorCodeSuccess image:image];
}

- (void)onCreateImageWithIQ:(nonnull TLBinaryPacketIQ *)iq {
    DDLogVerbose(@"%@ onCreateImageWithIQ: %@", LOG_TAG, iq);
    
    if (![iq isKindOfClass:[TLOnCreateImageIQ class]]) {
        return;
    }
    
    [self receivedBinaryIQ:iq];
    
    // Get the pending request or terminate.
    TLOnCreateImageIQ *onCreateImageIQ = (TLOnCreateImageIQ *)iq;
    NSNumber *lRequestId = [NSNumber numberWithLongLong:iq.requestId];
    TLImagePendingRequest *request;
    @synchronized (self) {
        request = self.pendingRequests[lRequestId];
        [self.pendingRequests removeObjectForKey:lRequestId];
    }
    if (![request isKindOfClass:[TLCreateImagePendingRequest class]]) {
        return;
    }
    
    TLCreateImagePendingRequest *pendingRequest = (TLCreateImagePendingRequest *)request;
    TLExportedImageId *imageId = [self.serviceProvider createImageWithImageId:onCreateImageIQ.imageId locale:NO thumbnail:pendingRequest.imageData imageShas:pendingRequest.imageShas remain1Size:pendingRequest.total1Length remain2Size:pendingRequest.total2Length];
    if (!imageId) {
        // Delete the temporary image files when the creation failed.
        [self deleteTemporaryFilesWithNormalPath:pendingRequest.imagePath largePath:pendingRequest.imageLargePath];
        pendingRequest.imageIdConsumer(TLBaseServiceErrorCodeNoStorageSpace, nil);
        return;
    }
    
    BOOL needUpload = NO;
    
    // Save the normal image to the cache.
    if (pendingRequest.imagePath) {
        NSString *targetPath = [self getCachedImagePathWithImageId:onCreateImageIQ.imageId kind:TLImageServiceKindNormal];
        [self moveFileWithPath:targetPath sourcePath:pendingRequest.imagePath];
        needUpload = YES;
    }
    
    // Save the large image to the cache.
    if (pendingRequest.imageLargePath) {
        NSString *targetPath = [self getCachedImagePathWithImageId:onCreateImageIQ.imageId kind:TLImageServiceKindLarge];
        [self moveFileWithPath:targetPath sourcePath:pendingRequest.imageLargePath];
        needUpload = YES;
    }
    
    if (needUpload) {
        @synchronized (self) {
            self.uploadChunkSize = onCreateImageIQ.chunkSize;
        }
        [self backgroundUpload];
    }
    pendingRequest.imageIdConsumer(TLBaseServiceErrorCodeSuccess, imageId);
}

- (void)onCopyImageWithIQ:(nonnull TLBinaryPacketIQ *)iq {
    DDLogVerbose(@"%@ onCopyImageWithIQ: %@", LOG_TAG, iq);
    
    if (![iq isKindOfClass:[TLOnCopyImageIQ class]]) {
        return;
    }
    
    [self receivedBinaryIQ:iq];
    
    // Get the pending request or terminate.
    TLOnCopyImageIQ *onCopyImageIQ = (TLOnCopyImageIQ *)iq;
    NSNumber *lRequestId = [NSNumber numberWithLongLong:iq.requestId];
    TLImagePendingRequest *request;
    @synchronized (self) {
        request = self.pendingRequests[lRequestId];
        [self.pendingRequests removeObjectForKey:lRequestId];
    }
    if (![request isKindOfClass:[TLCopyImagePendingRequest class]]) {
        return;
    }
    
    TLCopyImagePendingRequest *pendingRequest = (TLCopyImagePendingRequest *)request;
    TLExportedImageId *imageId = [self.serviceProvider copyImageWithImageId:onCopyImageIQ.imageId copiedFromImageId:pendingRequest.imageId];
    pendingRequest.imageIdConsumer(imageId ? TLBaseServiceErrorCodeSuccess : TLBaseServiceErrorCodeNoStorageSpace, imageId);
}

- (void)onDeleteImageWithIQ:(nonnull TLBinaryPacketIQ *)iq {
    DDLogVerbose(@"%@ onDeleteImageWithIQ: %@", LOG_TAG, iq);
    
    if (![iq isKindOfClass:[TLOnDeleteImageIQ class]]) {
        return;
    }
    
    [self receivedBinaryIQ:iq];
    
    // Get the pending request or terminate.
    NSNumber *lRequestId = [NSNumber numberWithLongLong:iq.requestId];
    TLImagePendingRequest *request;
    @synchronized (self) {
        request = self.pendingRequests[lRequestId];
        [self.pendingRequests removeObjectForKey:lRequestId];
    }
    if (![request isKindOfClass:[TLDeleteImagePendingRequest class]]) {
        return;
    }
    
    [self deleteLocalImageWithRequest:(TLDeleteImagePendingRequest *)request];
}

- (void)deleteLocalImageWithRequest:(nonnull TLDeleteImagePendingRequest *)request {
    DDLogVerbose(@"%@ deleteLocalImageWithRequest: %@", LOG_TAG, request.imageId);
    
    // Remove from the database.
    TLImageDeleteInfo *info = [self.serviceProvider deleteImageWithImageId:request.imageId localOnly:NO];
    if (info && info.status == TLImageDeleteStatusTypeLocalRemote) {
        [self removeCachedImagePathWithImageId:request.publicId];
    }
    
    // Cleanup the cache.
    [self.thumbnailCache removeObjectForKey:request.imageId];
    [self.imageCache removeObjectForKey:request.imageId];
    
    request.imageIdConsumer(TLBaseServiceErrorCodeSuccess, request.imageId);
}

- (void)onPutImageWithIQ:(nonnull TLBinaryPacketIQ *)iq {
    DDLogVerbose(@"%@ onPutImageWithIQ: %@", LOG_TAG, iq);
    
    if (![iq isKindOfClass:[TLOnPutImageIQ class]]) {
        return;
    }
    
    [self receivedBinaryIQ:iq];
    
    TLOnPutImageIQ *onPutImageIQ = (TLOnPutImageIQ *)iq;
    NSNumber *lRequestId = [NSNumber numberWithLongLong:iq.requestId];
    BOOL incomplete = onPutImageIQ.status == TLPutImageStatusTypeIncomplete;
    
    // Get the pending request or terminate: the request is identified by its id so that a late
    // response for an aborted upload does not alter the current upload.
    TLUploadImagePendingRequest *uploadRequest;
    TLPutImageIQ *nextIQ = nil;
    BOOL inFlight = NO;
    BOOL aborted = NO;
    @synchronized (self) {
        TLImagePendingRequest *request = self.pendingRequests[lRequestId];
        if (![request isKindOfClass:[TLUploadImagePendingRequest class]]) {
            return;
        }
        uploadRequest = (TLUploadImagePendingRequest *)request;
        if (!incomplete) {
            [self.pendingRequests removeObjectForKey:lRequestId];

        } else if (uploadRequest.queue.count > 0) {
            // Send the next chunk: the number of chunks in flight does not change.
            nextIQ = uploadRequest.queue.firstObject;
            [uploadRequest.queue removeObjectAtIndex:0];

        } else {
            uploadRequest.sendCount--;
            inFlight = uploadRequest.sendCount > 0;
            if (!inFlight) {
                // Every chunk was acknowledged but the server did not report the completion.
                aborted = YES;
                [self.pendingRequests removeObjectForKey:lRequestId];
            }
        }
        if ((!incomplete || aborted) && self.uploadRequest == uploadRequest) {
            self.uploadRequest = nil;
        }
    }
    
    // Record what remains for the upload so that we can recover a partial upload.
    if (onPutImageIQ.status == TLPutImageStatusTypeError || aborted) {
        [self.serviceProvider saveRemainUploadSizeWithImageId:uploadRequest.imageId kind:uploadRequest.kind remainSize:uploadRequest.totalLength];
    } else {
        [self.serviceProvider saveRemainUploadSizeWithImageId:uploadRequest.imageId kind:uploadRequest.kind remainSize:uploadRequest.totalLength - onPutImageIQ.offset];
    }
    
    if (nextIQ) {
        [self sendBinaryIQ:nextIQ factory:self.serializerFactory timeout:DEFAULT_REQUEST_TIMEOUT];
        
    } else if (inFlight) {
        // Restart the timer for the chunks still in flight (receivedBinaryIQ: has removed it).
        [self packetTimeout:iq.requestId timeout:DEFAULT_REQUEST_TIMEOUT isBinary:YES];
        
    } else if (onPutImageIQ.status == TLPutImageStatusTypeComplete) {
        @synchronized (self) {
            self.uploadErrorCount = 0;
        }
        [self backgroundUpload];
        
    } else {
        [self scheduleUploadRetry];
    }
}

- (void)onErrorWithErrorPacket:(nonnull TLBinaryErrorPacketIQ *)errorPacketIQ {
    DDLogVerbose(@"%@ onErrorWithErrorPacket: %@", LOG_TAG, errorPacketIQ);

    int64_t requestId = errorPacketIQ.requestId;
    TLBaseServiceErrorCode errorCode = errorPacketIQ.errorCode;
    NSNumber *lRequestId = [NSNumber numberWithLongLong:requestId];
    TLImagePendingRequest *request;
    BOOL uploadFailed;

    [self receivedBinaryIQ:errorPacketIQ];
    @synchronized (self) {
        request = self.pendingRequests[lRequestId];
        if (!request) {
            return;
        }

        [self.pendingRequests removeObjectForKey:lRequestId];
        uploadFailed = request == self.uploadRequest;
        if (uploadFailed) {
            self.uploadRequest = nil;
        }
    }
    if ([request isKindOfClass:[TLGetImagePendingRequest class]]) {
        TLGetImagePendingRequest *imagePendingRequest = (TLGetImagePendingRequest *)request;
        if (errorCode == TLBaseServiceErrorCodeItemNotFound) {
            // Remember that the server does not have this image to avoid asking it again.
            [self.serviceProvider setRemoteImageStatusWithImageId:imagePendingRequest.imageId status:TLImageStatusTypeMissing];
        }
        [imagePendingRequest dispatchWithErrorCode:errorCode image:nil];

    } else if ([request isKindOfClass:[TLCreateImagePendingRequest class]]) {
        TLCreateImagePendingRequest *createPendingRequest = (TLCreateImagePendingRequest *)request;
        [self deleteTemporaryFilesWithNormalPath:createPendingRequest.imagePath largePath:createPendingRequest.imageLargePath];
        createPendingRequest.imageIdConsumer(errorCode, nil);

    } else if ([request isKindOfClass:[TLCopyImagePendingRequest class]]) {
        ((TLCopyImagePendingRequest *) request).imageIdConsumer(errorCode, nil);
            
    } else if ([request isKindOfClass:[TLDeleteImagePendingRequest class]]) {
        TLDeleteImagePendingRequest *deletePendingRequest = (TLDeleteImagePendingRequest *)request;
        if (errorCode == TLBaseServiceErrorCodeItemNotFound) {
            // The server does not know the image: remove it locally as if it was deleted.
            [self deleteLocalImageWithRequest:deletePendingRequest];
        } else {
            deletePendingRequest.imageIdConsumer(errorCode, nil);
        }

    } else if (uploadFailed && errorCode != TLBaseServiceErrorCodeTwinlifeOffline) {
        // The upload is retried when we are connected again, otherwise retry later.
        [self scheduleUploadRetry];
    }
}

/// Upload the next image that must be sent to the server.  Only one image is uploaded at a time,
/// the next upload is started when the current one completes (see onPutImageWithIQ:).
- (void)backgroundUpload {
    DDLogVerbose(@"%@ backgroundUpload", LOG_TAG);
    
    int64_t chunkSize;
    @synchronized (self) {
        self.uploadJob = nil;
        chunkSize = self.uploadChunkSize;
    }
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    int64_t lastImageId = 0;
    while (YES) {
        TLUploadInfo *uploadInfo = [self.serviceProvider nextUpload];
        @synchronized (self) {
            self.checkUpload = uploadInfo != nil;
            if (!uploadInfo || self.uploadRequest) {
                return;
            }
        }
        
        // Protect against an image that cannot be fixed in the database and would loop forever.
        if (uploadInfo.imageId.localId == lastImageId) {
            return;
        }
        lastImageId = uploadInfo.imageId.localId;
        
        if (uploadInfo.remainNormalImage > 0) {
            NSString *targetPath = [self getCachedImagePathWithImageId:uploadInfo.imageId.publicId kind:TLImageServiceKindNormal];
            if ([fileManager fileExistsAtPath:targetPath]) {
                if ([self uploadImageWithInfo:uploadInfo path:targetPath kind:TLImageServiceKindNormal serverChunkSize:chunkSize]) {
                    return;
                }
            } else {
                [self.serviceProvider saveRemainUploadSizeWithImageId:uploadInfo.imageId kind:TLImageServiceKindNormal remainSize:0];
            }
        }
        
        if (uploadInfo.remainLargeImage > 0) {
            NSString *targetPath = [self getCachedImagePathWithImageId:uploadInfo.imageId.publicId kind:TLImageServiceKindLarge];
            if ([fileManager fileExistsAtPath:targetPath]) {
                if ([self uploadImageWithInfo:uploadInfo path:targetPath kind:TLImageServiceKindLarge serverChunkSize:chunkSize]) {
                    return;
                }
            } else {
                [self.serviceProvider saveRemainUploadSizeWithImageId:uploadInfo.imageId kind:TLImageServiceKindLarge remainSize:0];
            }
        }
        
        // Nothing could be uploaded for this image, look at the next one.
    }
}

/// Retry the upload after a server error: the retry is delayed and suspended after
/// MAX_UPLOAD_ERRORS consecutive errors until the next sign in.
- (void)scheduleUploadRetry {
    DDLogVerbose(@"%@ scheduleUploadRetry", LOG_TAG);
    
    @synchronized (self) {
        self.uploadErrorCount++;
        if (self.uploadErrorCount > MAX_UPLOAD_ERRORS) {
            return;
        }
        if (self.uploadJob) {
            [self.uploadJob cancel];
        }
        self.uploadJob = [[self.twinlife getJobService] scheduleWithJob:self.imageJob delay:UPLOAD_RETRY_DELAY priority:TLJobPriorityUpdate];
    }
}

/// Report the get image error to the consumers and release the pending request (unless it was already removed).
- (void)failGetImageWithRequestId:(nonnull NSNumber *)requestId request:(nonnull TLGetImagePendingRequest *)request removed:(BOOL)removed errorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ failGetImageWithRequestId: %@ errorCode: %d", LOG_TAG, requestId, errorCode);
    
    if (!removed) {
        @synchronized (self) {
            [self.pendingRequests removeObjectForKey:requestId];
        }
    }
    [request dispatchWithErrorCode:errorCode image:nil];
}

- (NSData *)computeSHA256:(NSData *)data {
    
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    
    if (CC_SHA256([data bytes], (int) [data length], hash)) {
        NSData *sha256 = [NSData dataWithBytes:hash length:CC_SHA256_DIGEST_LENGTH];
        return sha256;
    }
    
    return nil;
}

- (nullable NSData *)computeSHA256WithPath:(nonnull NSString *)path {
    
    NSFileHandle *fileHandle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fileHandle) {
        return nil;
    }
    
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    while (YES) {
        NSData *data = [fileHandle readDataOfLength:DEFAULT_CHUNK_SIZE];
        if (!data || [data length] == 0) {
            break;
        }
        CC_SHA256_Update(&ctx, [data bytes], (int)[data length]);
    }
    
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(hash, &ctx);
    [fileHandle closeFile];
    
    NSData *sha256 = [NSData dataWithBytes:hash length:CC_SHA256_DIGEST_LENGTH];
    return sha256;
}

- (int64_t)computeChunkSize:(int64_t)total serverChunkSize:(int64_t)serverChunkSize {
    
    // Todo: look at the session to choose a specific chunk for this device/network connection.
    if (serverChunkSize <= 0) {
        serverChunkSize = DEFAULT_CHUNK_SIZE;
    }
    if (total <= 0) {
        return serverChunkSize;
    }
    
    int64_t defaultChunkCount = (total + serverChunkSize - 1) / serverChunkSize;
    
    // Make each chunk the same size but aligned on 4 bytes upper boundary.
    int64_t chunkSize = 1 + total / (4 * defaultChunkCount);
    return 4 * chunkSize;
}

- (nonnull NSString *)getCachedImagePathWithImageId:(nonnull NSUUID *)imageId kind:(TLImageServiceKind)kind {
    DDLogVerbose(@"%@ getCachedImagePathWithImageId: %@ kind: %d", LOG_TAG, imageId, kind);
    
    NSArray *list = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    
    NSString *cacheDirectory = [list objectAtIndex:0];
    NSString *basename;
    switch (kind) {
        case TLImageServiceKindNormal:
            basename = [NSString stringWithFormat:@"%@-normal.png", imageId.UUIDString];
            break;
            
        case TLImageServiceKindThumbnail:
            basename = [NSString stringWithFormat:@"%@-thumb.png", imageId.UUIDString];
            break;
            
        case TLImageServiceKindLarge:
            basename = [NSString stringWithFormat:@"%@-large.png", imageId.UUIDString];
            break;
    }
    
    return [cacheDirectory stringByAppendingPathComponent:basename];
}

- (nonnull NSString *)getLocalImagePathWithImageId:(nonnull NSUUID *)imageId {
    DDLogVerbose(@"%@ getLocalImagePathWithImageId: %@", LOG_TAG, imageId);
    
    // Note: we must use the same format as on Android: UUID in lower case with .img extension.
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *dirPath = [TLTwinlife getAppGroupPath:fileManager path:@"Pictures"];
    return [dirPath stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.img", [imageId toString]]];
}

- (nonnull NSString *)getRestoredImagePathWithImageId:(nonnull NSUUID *)imageId locale:(BOOL)locale {
    DDLogVerbose(@"%@ getRestoredImagePathWithImageId: %@", LOG_TAG, imageId);
    NSFileManager *fileManager = [NSFileManager defaultManager];

    if (locale){
        // Note: we must use the same format as on Android: UUID in lower case with .img extension.
        NSString *dirPath = [TLTwinlife getAppGroupPath:fileManager path:@"RestoredPictures"];
        return [dirPath stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.img", [imageId toString]]];
    } else {
        NSString *dirPath = [TLTwinlife getAppGroupPath:fileManager path:@"RestoredCache"];
        NSString *basename = [NSString stringWithFormat:@"%@-normal.png", imageId.UUIDString];
        
        return [dirPath stringByAppendingPathComponent:basename];
    }
}

- (void)removeCachedImagePathWithImageId:(nonnull NSUUID *)imageId {
    DDLogVerbose(@"%@ removeCachedImagePathWithImageId: %@", LOG_TAG, imageId);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSError *error;
    NSString *path;
    
    path = [self getCachedImagePathWithImageId:imageId kind:TLImageServiceKindNormal];
    [fileManager removeItemAtPath:path error:&error];
    
    path = [self getCachedImagePathWithImageId:imageId kind:TLImageServiceKindLarge];
    [fileManager removeItemAtPath:path error:&error];
}

- (nullable NSData *)getImageDataWithImage:(nonnull UIImage *)image {
    DDLogVerbose(@"%@ getImageDataWithImage: %@", LOG_TAG, image);
    
    CGImageAlphaInfo alpha = CGImageGetAlphaInfo(image.CGImage);
    if (alpha == kCGImageAlphaFirst || alpha == kCGImageAlphaLast || alpha == kCGImageAlphaPremultipliedFirst || alpha == kCGImageAlphaPremultipliedLast) {
        NSData *data = UIImagePNGRepresentation(image);
        if (data && data.length < self.maxImageSize) {
            // Return the PNG image if it meets the size constraint.
            return data;
        }
        
        // Fallback to JPEG (dropping the transparency).
    }
    return UIImageJPEGRepresentation(image, IMAGE_JPEG_QUALITY);
}

- (BOOL)copyImageWithImage:(nonnull UIImage *)image destinationPath:(nonnull NSString *)destinationPath maxWidth:(int)maxWidth maxHeight:(int)maxHeight sha256:(NSData **)sha256 length:(int64_t *)length {
    
    int width = image.size.width;
    int height = image.size.height;
    BOOL scaled = (width > maxWidth || height > maxHeight);
    NSData *data;
    
    if (scaled) {
        CGSize size = [image size];
        CGSize targetSize = CGSizeMake(maxWidth, maxHeight);
        CGFloat targetWidth = targetSize.width;
        CGFloat targetHeight = targetSize.height;
        CGFloat scaledWidth = targetWidth;
        CGFloat scaledHeight = targetHeight;
        CGPoint thumbnailPoint = CGPointMake(0., 0.);
        
        if (!CGSizeEqualToSize(size, targetSize)) {
            CGFloat width = image.size.width;
            CGFloat height = image.size.height;
            CGFloat widthFactor = targetWidth / width;
            CGFloat heightFactor = targetHeight / height;
            CGFloat scaleFactor = MAX(widthFactor, heightFactor);
            scaledWidth = width * scaleFactor;
            scaledHeight = height * scaleFactor;
            if (widthFactor > heightFactor) {
                thumbnailPoint.y = (targetHeight - scaledHeight) * 0.5;
            } else {
                if (widthFactor < heightFactor) {
                    thumbnailPoint.x = (targetWidth - scaledWidth) * 0.5;
                }
            }
        }
        
        UIGraphicsBeginImageContextWithOptions(targetSize, NO, 1.); // crop
        
        CGRect thumbnailRect = CGRectZero;
        thumbnailRect.origin = thumbnailPoint;
        thumbnailRect.size.width  = scaledWidth;
        thumbnailRect.size.height = scaledHeight;
        
        [image drawInRect:thumbnailRect];
        
        image = UIGraphicsGetImageFromCurrentImageContext();
        
        UIGraphicsEndImageContext();
        
        // Force JPEG because for some reason, the image uses kCGImageAlphaPremultipliedFirst.
        data = UIImageJPEGRepresentation(image, IMAGE_JPEG_QUALITY);
        if (!image) {
            [self.twinlife assertionWithAssertPoint:[TLImageAssertPoint READ_IMAGE], [TLAssertValue initWithLength:data.length], nil];
        }
    } else {
        data = [self getImageDataWithImage:image];
    }
    
    // Verify there is some image data.
    if (!data) {
        [self.twinlife assertionWithAssertPoint:[TLImageAssertPoint COPY_IMAGE], [TLAssertValue initWithLength:data.length], nil];

        *sha256 = nil;
        *length = 0;
        return NO;
    }
    
    // Verify it does not exceed the maximum.
    if (data.length > self.maxImageSize) {
        [self.twinlife assertionWithAssertPoint:[TLImageAssertPoint COPY_IMAGE], [TLAssertValue initWithLength:data.length], nil];
        
        *sha256 = nil;
        *length = 0;
        return NO;
    }
    
    NSURL *url = [NSURL fileURLWithPath:destinationPath];
    NSError *error;
    
    // Save the image
    if (![data writeToURL:url options:NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:&error])  {
        
        DDLogError(@"%@: Cannot save image: %@", LOG_TAG, error);
        
        *sha256 = nil;
        return NO;
    }
    *sha256 = [self computeSHA256:data];
    *length = data.length;
    return scaled;
}

@end
