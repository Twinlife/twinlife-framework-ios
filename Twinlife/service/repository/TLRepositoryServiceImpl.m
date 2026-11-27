/*
 *  Copyright (c) 2014-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Shiyi Gu (Shiyi.Gu@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Leiqiang Zhong (Leiqiang.Zhong@twinlife-systems.com)
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import <CocoaLumberjack.h>

#import "TLRepositoryService.h"
#import "TLRepositoryServiceImpl.h"
#import "TLCryptoServiceImpl.h"
#import "TLTwincodeOutboundServiceImpl.h"
#import "TLAttributeNameValue.h"
#import "TLRepositoryServiceProvider.h"
#import "TLDataInputStream.h"
#import "TLBinaryEncoder.h"
#import "TLBinaryDecoder.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

#define REPOSITORY_SERVICE_VERSION @"3.3.1"

//
// Implementation: TLObjectWeight
//

@implementation TLObjectWeight : NSObject

- (nonnull instancetype)initWithScale:(double)scale points:(double)points {
    
    self = [super init];
    _scale = scale;
    _points = points;
    return self;
}

@end

//
// Implementation: TLObjectStatImpl
//

#undef LOG_TAG
#define LOG_TAG @"TLObjectStatImpl"

// Order in which the stats are serialized and de-serialized (for version 5).
// - same order as Android: the TLRepositoryServiceStatTypeVideoCallReceivedDuration counter is now persisted
//   and the call durations are stored after the call counters.
static const TLRepositoryServiceStatType OBJECT_STAT_SERIALIZE_5_ORDER_LIST[] = {
    TLRepositoryServiceStatTypeNbMessageSent,
    TLRepositoryServiceStatTypeNbFileSent,
    TLRepositoryServiceStatTypeNbImageSent,
    TLRepositoryServiceStatTypeNbVideoSent,
    TLRepositoryServiceStatTypeNbAudioSent,
    TLRepositoryServiceStatTypeNbGeolocationSent,
    TLRepositoryServiceStatTypeNbTwincodeSent,
    TLRepositoryServiceStatTypeNbPollSent,
    TLRepositoryServiceStatTypeNbContactShareSent,
    TLRepositoryServiceStatTypeNbMessageReceived,
    TLRepositoryServiceStatTypeNbFileReceived,
    TLRepositoryServiceStatTypeNbImageReceived,
    TLRepositoryServiceStatTypeNbVideoReceived,
    TLRepositoryServiceStatTypeNbAudioReceived,
    TLRepositoryServiceStatTypeNbGeolocationReceived,
    TLRepositoryServiceStatTypeNbTwincodeReceived,
    TLRepositoryServiceStatTypeNbPollReceived,
    TLRepositoryServiceStatTypeNbContactShareReceived,
    TLRepositoryServiceStatTypeNbAudioCallSent,
    TLRepositoryServiceStatTypeNbVideoCallSent,
    TLRepositoryServiceStatTypeNbAudioCallReceived,
    TLRepositoryServiceStatTypeNbVideoCallReceived,
    TLRepositoryServiceStatTypeNbAudioCallMissed,
    TLRepositoryServiceStatTypeNbVideoCallMissed,
    TLRepositoryServiceStatTypeAudioCallSentDuration,
    TLRepositoryServiceStatTypeAudioCallReceivedDuration,
    TLRepositoryServiceStatTypeVideoCallSentDuration,
    TLRepositoryServiceStatTypeVideoCallReceivedDuration
};
static const int OBJECT_STAT_SERIALIZE_5_COUNT = sizeof(OBJECT_STAT_SERIALIZE_5_ORDER_LIST) / sizeof(OBJECT_STAT_SERIALIZE_5_ORDER_LIST[0]);

// Order in which the stats are serialized and de-serialized (for version 4, read only).
// - new stats TLRepositoryServiceStatTypeNbPollSent, TLRepositoryServiceStatTypeNbContactShareSent,
//   TLRepositoryServiceStatTypeNbPollReceived, TLRepositoryServiceStatTypeNbContactShareReceived
// Note: the iOS version 4 was not using the same order as Android and did not persist
// TLRepositoryServiceStatTypeVideoCallReceivedDuration.
static const TLRepositoryServiceStatType OBJECT_STAT_SERIALIZE_4_ORDER_LIST[] = {
    TLRepositoryServiceStatTypeNbMessageSent,
    TLRepositoryServiceStatTypeNbFileSent,
    TLRepositoryServiceStatTypeNbImageSent,
    TLRepositoryServiceStatTypeNbVideoSent,
    TLRepositoryServiceStatTypeNbAudioSent,
    TLRepositoryServiceStatTypeNbGeolocationSent,
    TLRepositoryServiceStatTypeNbTwincodeSent,
    TLRepositoryServiceStatTypeNbPollSent,
    TLRepositoryServiceStatTypeNbContactShareSent,
    TLRepositoryServiceStatTypeNbMessageReceived,
    TLRepositoryServiceStatTypeNbFileReceived,
    TLRepositoryServiceStatTypeNbImageReceived,
    TLRepositoryServiceStatTypeNbVideoReceived,
    TLRepositoryServiceStatTypeNbAudioReceived,
    TLRepositoryServiceStatTypeNbGeolocationReceived,
    TLRepositoryServiceStatTypeNbTwincodeReceived,
    TLRepositoryServiceStatTypeNbPollReceived,
    TLRepositoryServiceStatTypeNbContactShareReceived,
    TLRepositoryServiceStatTypeNbAudioCallSent,
    TLRepositoryServiceStatTypeNbVideoCallSent,
    TLRepositoryServiceStatTypeNbAudioCallReceived,
    TLRepositoryServiceStatTypeNbVideoCallReceived,
    TLRepositoryServiceStatTypeNbAudioCallMissed,
    TLRepositoryServiceStatTypeNbVideoCallMissed,
    TLRepositoryServiceStatTypeAudioCallSentDuration,
    TLRepositoryServiceStatTypeVideoCallSentDuration,
    TLRepositoryServiceStatTypeAudioCallReceivedDuration
};
static const int OBJECT_STAT_SERIALIZE_4_COUNT = sizeof(OBJECT_STAT_SERIALIZE_4_ORDER_LIST) / sizeof(OBJECT_STAT_SERIALIZE_4_ORDER_LIST[0]);

// Order in which the stats are serialized and de-serialized (for version 3).
// - new stats TLRepositoryServiceStatTypeNbTwincodeSent and TLRepositoryServiceStatTypeNbTwincodeReceived
// Note: this is the correct and fix definition which is compatible with Android.
static const TLRepositoryServiceStatType OBJECT_STAT_SERIALIZE_3_FIXED_ORDER_LIST[] = {
    TLRepositoryServiceStatTypeNbMessageSent,
    TLRepositoryServiceStatTypeNbFileSent,
    TLRepositoryServiceStatTypeNbImageSent,
    TLRepositoryServiceStatTypeNbVideoSent,
    TLRepositoryServiceStatTypeNbAudioSent,
    TLRepositoryServiceStatTypeNbGeolocationSent,
    TLRepositoryServiceStatTypeNbTwincodeSent,
    TLRepositoryServiceStatTypeNbMessageReceived,
    TLRepositoryServiceStatTypeNbFileReceived,
    TLRepositoryServiceStatTypeNbImageReceived,
    TLRepositoryServiceStatTypeNbVideoReceived,
    TLRepositoryServiceStatTypeNbAudioReceived,
    TLRepositoryServiceStatTypeNbGeolocationReceived,
    TLRepositoryServiceStatTypeNbTwincodeReceived,
    TLRepositoryServiceStatTypeNbAudioCallSent,
    TLRepositoryServiceStatTypeNbVideoCallSent,
    TLRepositoryServiceStatTypeNbAudioCallReceived,
    TLRepositoryServiceStatTypeNbVideoCallReceived,
    TLRepositoryServiceStatTypeNbAudioCallMissed,
    TLRepositoryServiceStatTypeNbVideoCallMissed,
    TLRepositoryServiceStatTypeAudioCallSentDuration,
    TLRepositoryServiceStatTypeVideoCallSentDuration,
    TLRepositoryServiceStatTypeAudioCallReceivedDuration
};
static const int OBJECT_STAT_SERIALIZE_3_FIXED_COUNT = sizeof(OBJECT_STAT_SERIALIZE_3_FIXED_ORDER_LIST) / sizeof(OBJECT_STAT_SERIALIZE_3_FIXED_ORDER_LIST[0]);

// Note: the iOS schema 3 was incorrect because TLRepositoryServiceStatTypeNbTwincodeSent and TLRepositoryServiceStatTypeNbTwincodeReceived
// where not included.
#define OBJECT_STAT_SERIALIZE_3_ORDER_LIST    OBJECT_STAT_SERIALIZE_2_ORDER_LIST
#define OBJECT_STAT_SERIALIZE_3_COUNT         OBJECT_STAT_SERIALIZE_2_COUNT

// Order in which the stats are serialized and de-serialized (for version 2).
// - new stats TLRepositoryServiceStatTypeNbGeolocationSent and TLRepositoryServiceStatTypeNbGeolocationReceived
static const TLRepositoryServiceStatType OBJECT_STAT_SERIALIZE_2_ORDER_LIST[] = {
    TLRepositoryServiceStatTypeNbMessageSent,
    TLRepositoryServiceStatTypeNbFileSent,
    TLRepositoryServiceStatTypeNbImageSent,
    TLRepositoryServiceStatTypeNbVideoSent,
    TLRepositoryServiceStatTypeNbAudioSent,
    TLRepositoryServiceStatTypeNbGeolocationSent,
    TLRepositoryServiceStatTypeNbMessageReceived,
    TLRepositoryServiceStatTypeNbFileReceived,
    TLRepositoryServiceStatTypeNbImageReceived,
    TLRepositoryServiceStatTypeNbVideoReceived,
    TLRepositoryServiceStatTypeNbAudioReceived,
    TLRepositoryServiceStatTypeNbGeolocationReceived,
    TLRepositoryServiceStatTypeNbAudioCallSent,
    TLRepositoryServiceStatTypeNbVideoCallSent,
    TLRepositoryServiceStatTypeNbAudioCallReceived,
    TLRepositoryServiceStatTypeNbVideoCallReceived,
    TLRepositoryServiceStatTypeNbAudioCallMissed,
    TLRepositoryServiceStatTypeNbVideoCallMissed,
    TLRepositoryServiceStatTypeAudioCallSentDuration,
    TLRepositoryServiceStatTypeVideoCallSentDuration,
    TLRepositoryServiceStatTypeAudioCallReceivedDuration
};
static const int OBJECT_STAT_SERIALIZE_2_COUNT = sizeof(OBJECT_STAT_SERIALIZE_2_ORDER_LIST) / sizeof(OBJECT_STAT_SERIALIZE_2_ORDER_LIST[0]);

// Order in which the stats are serialized and de-serialized (for version 1).
static const TLRepositoryServiceStatType OBJECT_STAT_SERIALIZE_1_ORDER_LIST[] = {
    TLRepositoryServiceStatTypeNbMessageSent,
    TLRepositoryServiceStatTypeNbFileSent,
    TLRepositoryServiceStatTypeNbImageSent,
    TLRepositoryServiceStatTypeNbVideoSent,
    TLRepositoryServiceStatTypeNbAudioSent,
    TLRepositoryServiceStatTypeNbMessageReceived,
    TLRepositoryServiceStatTypeNbFileReceived,
    TLRepositoryServiceStatTypeNbImageReceived,
    TLRepositoryServiceStatTypeNbVideoReceived,
    TLRepositoryServiceStatTypeNbAudioReceived,
    TLRepositoryServiceStatTypeNbAudioCallSent,
    TLRepositoryServiceStatTypeNbVideoCallSent,
    TLRepositoryServiceStatTypeNbAudioCallReceived,
    TLRepositoryServiceStatTypeNbVideoCallReceived,
    TLRepositoryServiceStatTypeNbAudioCallMissed,
    TLRepositoryServiceStatTypeNbVideoCallMissed,
    TLRepositoryServiceStatTypeAudioCallSentDuration,
    TLRepositoryServiceStatTypeVideoCallSentDuration,
    TLRepositoryServiceStatTypeAudioCallReceivedDuration
};
static const int OBJECT_STAT_SERIALIZE_1_COUNT = sizeof(OBJECT_STAT_SERIALIZE_1_ORDER_LIST) / sizeof(OBJECT_STAT_SERIALIZE_1_ORDER_LIST[0]);

static const int OBJECT_STAT_SCHEMA_VERSION_5 = 5;
static const int OBJECT_STAT_SCHEMA_VERSION_4 = 4;
static const int OBJECT_STAT_SCHEMA_VERSION_3 = 3;
static const int OBJECT_STAT_SCHEMA_VERSION_2 = 2;
static const int OBJECT_STAT_SCHEMA_VERSION_1 = 1;
static NSUUID *OBJECT_STAT_SCHEMA_ID = nil;

#undef LOG_TAG
#define LOG_TAG @"TLStatReport"

//
// Implementation: TLStatReport
//

@implementation TLStatReport

- (nonnull instancetype)initWithStats:(nonnull NSArray<TLObjectStatReport *> *)stats objectCount:(int)objectCount certifiedCount:(int)certifiedCount invitationCodeCount:(int)invitationCodeCount {
    DDLogVerbose(@"%@ initWithStats: %@ objectCount: %d certifiedCount: %d invitationCodeCount: %d", LOG_TAG, stats, objectCount, certifiedCount, invitationCodeCount);

    self = [super init];
    if (self) {
        _stats = stats;
        _objectCount = objectCount;
        _certifiedCount = certifiedCount;
        _invitationCodeCount = invitationCodeCount;
    }
    return self;
}

@end

//
// Implementation: TLObjectStatReport
//

#undef LOG_TAG
#define LOG_TAG @"TLObjectStatReport"

@implementation TLObjectStatReport

- (nonnull instancetype)initWithId:(nonnull TLDatabaseIdentifier *)objectId {
    DDLogVerbose(@"%@ initWithId: %@", LOG_TAG, objectId);

    self = [super init];
    if (self) {
        _objectId = objectId;
        _statCounters = (int *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int));
    }
    return self;
}

- (void)dealloc {
    DDLogVerbose(@"%@ dealloc", LOG_TAG);

    free(_statCounters);
}

@end

//
// Implementation: TLObjectStatImpl
//

@implementation TLObjectStatImpl : NSObject

#undef LOG_TAG
#define LOG_TAG @"TLObjectStatImpl"

+ (void)initialize {
    
    OBJECT_STAT_SCHEMA_ID = [[NSUUID alloc] initWithUUIDString:@"859eee5f-8fb4-44a2-acf2-e14d3c12c160"];
}

- (nonnull instancetype)initWithId:(nonnull TLDatabaseIdentifier *)identifier {
    DDLogVerbose(@"%@ initWithId: %@", LOG_TAG, identifier);
    
    self = [super init];
    if (self) {
        _databaseId = identifier;
        _statCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
        _referenceCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
        _score = 0.0;
        _scale = 1.0;
        _points = 0.0;
    }
    return self;
}

- (nonnull instancetype)initWithId:(nonnull TLDatabaseIdentifier *)databaseId score:(double)score scale:(double)scale points:(double)points statCounters:(nonnull int64_t *)statCounters referenceCounters:(nonnull int64_t *)referenceCounters lastMessageDate:(int64_t)lastMessageDate {
    DDLogVerbose(@"%@ initWithId: %@ score: %f %f %f %lld", LOG_TAG, databaseId, score, scale, points, lastMessageDate);
    
    self = [super init];
    if (self) {
        _databaseId = databaseId;
        _score = score;
        _scale = scale;
        _points = points;
        _statCounters = statCounters;
        _referenceCounters = referenceCounters;
        _lastMessageDate = lastMessageDate;
    }
    return self;
}

- (void)dealloc {
    DDLogVerbose(@"%@ dealloc", LOG_TAG);
    
    free(_statCounters);
    free(_referenceCounters);
}

- (void)incrementWithStatType:(TLRepositoryServiceStatType)statType weights:(nullable NSArray<TLObjectWeight *> *)weights {
    DDLogVerbose(@"%@ incrementWithStatType: %d weights: %@", LOG_TAG, statType, weights);
    
    self.statCounters[statType]++;
    self.lastMessageDate = [[NSDate date] timeIntervalSince1970] * 1000;
    if (weights && statType < weights.count) {
        TLObjectWeight *w = weights[statType];
        if (w) {
            self.points = self.points + w.points;
            self.scale = self.scale * w.scale;
        }
    }
}

- (void)incrementWithStatType:(TLRepositoryServiceStatType)statType weights:(nullable NSArray<TLObjectWeight *> *)weights value:(long)value {
    DDLogVerbose(@"%@ incrementWithStatType: %d weights: %@ value: %ld", LOG_TAG, statType, weights, value);
    
    switch (statType) {
        case TLRepositoryServiceStatTypeAudioCallSentDuration:
            [self incrementWithStatType:TLRepositoryServiceStatTypeNbAudioCallSent weights:weights];
            self.statCounters[statType] += value;
            break;
            
        case TLRepositoryServiceStatTypeAudioCallReceivedDuration:
            [self incrementWithStatType:TLRepositoryServiceStatTypeNbAudioCallReceived weights:weights];
            self.statCounters[statType] += value;
            break;
            
        case TLRepositoryServiceStatTypeVideoCallSentDuration:
            [self incrementWithStatType:TLRepositoryServiceStatTypeNbVideoCallSent weights:weights];
            self.statCounters[statType] += value;
            break;
            
        case TLRepositoryServiceStatTypeVideoCallReceivedDuration:
            [self incrementWithStatType:TLRepositoryServiceStatTypeNbVideoCallReceived weights:weights];
            self.statCounters[statType] += value;
            break;
            
        default:
            // Refuse other stats.
            break;
    }
}

- (BOOL)updateScoreWithScale:(double)scale {
    DDLogVerbose(@"%@ updateScoreWithScale: %f", LOG_TAG, scale);
    
    double oldScore = self.score;
    self.score = self.score * scale + self.points;
    self.points = 0.0;
    self.scale = 1.0;
    return oldScore != self.score;
}

- (BOOL)needReport {
    DDLogVerbose(@"%@ needReport", LOG_TAG);
    
    for (int i = 0; i < TLRepositoryServiceStatTypeLast; i++) {
        if (self.statCounters[i] != self.referenceCounters[i]) {
            return YES;
        }
    }
    return NO;
}

- (nonnull TLObjectStatReport *)reportWithId:(nonnull TLDatabaseIdentifier *)objectId {
    DDLogVerbose(@"%@ reportWithId: %@", LOG_TAG, objectId);
    
    TLObjectStatReport *result = [[TLObjectStatReport alloc] initWithId:objectId];
    for (int i = 0; i < TLRepositoryServiceStatTypeLast; i++) {
        result.statCounters[i] = (int)(self.statCounters[i] - self.referenceCounters[i]);
    }
    return result;
}

- (BOOL)checkpoint {
    DDLogVerbose(@"%@ checkpoint", LOG_TAG);
    
    BOOL result = NO;
    for (int i = 0; i < TLRepositoryServiceStatTypeLast; i++) {
        if (self.statCounters[i] != self.referenceCounters[i]) {
            self.referenceCounters[i] = self.statCounters[i];
            result = YES;
        }
    }
    return result;
}

- (void)serialize:(nonnull TLBinaryEncoder *)encoder {
    DDLogVerbose(@"%@ serialize: %@", LOG_TAG, encoder);
    
    [encoder writeUUID:OBJECT_STAT_SCHEMA_ID];
    [encoder writeInt:OBJECT_STAT_SCHEMA_VERSION_5];
    [encoder writeDouble:self.score];
    [encoder writeDouble:self.scale];
    [encoder writeDouble:self.points];
    [encoder writeLong:self.lastMessageDate];
    
    for (int i = 0; i < OBJECT_STAT_SERIALIZE_5_COUNT; i++) {
        [encoder writeLong:self.statCounters[OBJECT_STAT_SERIALIZE_5_ORDER_LIST[i]]];
    }
    for (int i = 0; i < OBJECT_STAT_SERIALIZE_5_COUNT; i++) {
        [encoder writeLong:self.referenceCounters[OBJECT_STAT_SERIALIZE_5_ORDER_LIST[i]]];
    }
}

+ (nullable TLObjectStatImpl *)deserializeWithDatabaseId:(nonnull TLDatabaseIdentifier *)databaseId data:(nonnull NSData *)data {
    DDLogVerbose(@"%@ deserializeWithDatabaseId: %@", LOG_TAG, databaseId);

    // iOS was using an old encoding format that was different from Android, that old encoding produced bigger stats.
    // Starting with twinme 35.1 and Skred 25.1, we switched to the Android format but we have to be able to decode
    // the old format.  Try to decode schemaId with the new format, if we recognize, we can proceed with the new format.
    TLBinaryDecoder *decoder = [[TLBinaryDecoder alloc] initWithData:data];
    NSUUID *schemaId = nil;
    int schemaVersion = 0;
    @try {
        schemaId = [decoder readUUID];
        schemaVersion = [decoder readInt];
    } @catch (NSException *lException) {
        schemaId = nil;
    }
    if ([OBJECT_STAT_SCHEMA_ID isEqual:schemaId] && schemaVersion > 0 && schemaVersion <= OBJECT_STAT_SCHEMA_VERSION_5) {
        const TLRepositoryServiceStatType *orderList;
        int orderCount;
        if (schemaVersion == OBJECT_STAT_SCHEMA_VERSION_5) {
            orderList = OBJECT_STAT_SERIALIZE_5_ORDER_LIST;
            orderCount = OBJECT_STAT_SERIALIZE_5_COUNT;

        } else if (schemaVersion == OBJECT_STAT_SCHEMA_VERSION_4) {
            orderList = OBJECT_STAT_SERIALIZE_4_ORDER_LIST;
            orderCount = OBJECT_STAT_SERIALIZE_4_COUNT;

        } else if (schemaVersion == OBJECT_STAT_SCHEMA_VERSION_3) {
            // For this schema 3, use the fixed object stat list.
            orderList = OBJECT_STAT_SERIALIZE_3_FIXED_ORDER_LIST;
            orderCount = OBJECT_STAT_SERIALIZE_3_FIXED_COUNT;

        } else {
            // Drop and ignore very old stats.
            return nil;
        }

        int64_t *statCounters = nil;
        int64_t *referenceCounters = nil;
        @try {
            double score = [decoder readDouble];
            double scale = [decoder readDouble];
            double points = [decoder readDouble];
            int64_t lastMessageDate = [decoder readLong];

            // The counters are written with writeLong: read them with readLong to accept values above 32 bits.
            statCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
            referenceCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
            for (int i = 0; i < orderCount; i++) {
                statCounters[orderList[i]] = [decoder readLong];
            }
            for (int i = 0; i < orderCount; i++) {
                referenceCounters[orderList[i]] = [decoder readLong];
            }

            return [[TLObjectStatImpl alloc] initWithId:databaseId score:score scale:scale points:points statCounters:statCounters referenceCounters:referenceCounters lastMessageDate:lastMessageDate];
        } @catch (NSException *lException) {
            free(statCounters);
            free(referenceCounters);
            return nil;
        }
    }

    // Legacy stats using a format that is not compatible with Android! (this is only for version 1, 2 and 3).
    // Note that version 3 is also using the OBJECT_STAT_SERIALIZE_3_ORDER_LIST which is not correct if we
    // compare with Android.
    TLDataInputStream *dataInputStream = [[TLDataInputStream alloc] initWithData:data];
    schemaId = [dataInputStream readUUID];
    if (![OBJECT_STAT_SCHEMA_ID isEqual:schemaId]) {
        return nil;
    }
    schemaVersion = [dataInputStream readInt];
    if (schemaVersion == OBJECT_STAT_SCHEMA_VERSION_1) {
        double score = [dataInputStream readDouble];
        double scale = [dataInputStream readDouble];
        double points = [dataInputStream readDouble];
        int64_t lastMessageDate = [dataInputStream readInt64];

        int64_t *statCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
        int64_t *referenceCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
        for (int i = 0; i < OBJECT_STAT_SERIALIZE_1_COUNT; i++) {
            statCounters[OBJECT_STAT_SERIALIZE_1_ORDER_LIST[i]] = [dataInputStream readInt];
        }
        for (int i = 0; i < OBJECT_STAT_SERIALIZE_1_COUNT; i++) {
            referenceCounters[OBJECT_STAT_SERIALIZE_1_ORDER_LIST[i]] = [dataInputStream readInt];
        }

        if ([dataInputStream isCompleted]) {
            return [[TLObjectStatImpl alloc] initWithId:databaseId score:score scale:scale points:points statCounters:statCounters referenceCounters:referenceCounters lastMessageDate:lastMessageDate];
        } else {
            free(statCounters);
            free(referenceCounters);
            return nil;
        }
    }
    if (schemaVersion == OBJECT_STAT_SCHEMA_VERSION_2) {
        double score = [dataInputStream readDouble];
        double scale = [dataInputStream readDouble];
        double points = [dataInputStream readDouble];
        int64_t lastMessageDate = [dataInputStream readInt64];
        
        int64_t *statCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
        int64_t *referenceCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
        for (int i = 0; i < OBJECT_STAT_SERIALIZE_2_COUNT; i++) {
            statCounters[OBJECT_STAT_SERIALIZE_2_ORDER_LIST[i]] = [dataInputStream readInt];
        }
        for (int i = 0; i < OBJECT_STAT_SERIALIZE_2_COUNT; i++) {
            referenceCounters[OBJECT_STAT_SERIALIZE_2_ORDER_LIST[i]] = [dataInputStream readInt];
        }
        
        if ([dataInputStream isCompleted]) {
            return [[TLObjectStatImpl alloc] initWithId:databaseId score:score scale:scale points:points statCounters:statCounters referenceCounters:referenceCounters lastMessageDate:lastMessageDate];
        } else {
            free(statCounters);
            free(referenceCounters);
            return nil;
        }
    }
    if (schemaVersion != OBJECT_STAT_SCHEMA_VERSION_3) {
        return nil;
    }
    double score = [dataInputStream readDouble];
    double scale = [dataInputStream readDouble];
    double points = [dataInputStream readDouble];
    int64_t lastMessageDate = [dataInputStream readInt64];
    
    int64_t *statCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
    int64_t *referenceCounters = (int64_t *) calloc(TLRepositoryServiceStatTypeLast, sizeof(int64_t));
    for (int i = 0; i < OBJECT_STAT_SERIALIZE_3_COUNT; i++) {
        statCounters[OBJECT_STAT_SERIALIZE_3_ORDER_LIST[i]] = [dataInputStream readInt];
    }
    for (int i = 0; i < OBJECT_STAT_SERIALIZE_3_COUNT; i++) {
        referenceCounters[OBJECT_STAT_SERIALIZE_3_ORDER_LIST[i]] = [dataInputStream readInt];
    }
    
    if ([dataInputStream isCompleted]) {
        return [[TLObjectStatImpl alloc] initWithId:databaseId score:score scale:scale points:points statCounters:statCounters referenceCounters:referenceCounters lastMessageDate:lastMessageDate];
    } else {
        free(statCounters);
        free(referenceCounters);
        return nil;
    }
}

@end

//
// Implementation: TLObjectStatQueue
//

#undef LOG_TAG
#define LOG_TAG @"TLObjectStatQueue"

@implementation TLObjectStatQueue

- (nonnull instancetype)initWithObject:(nonnull id<TLRepositoryObject>)object statType:(TLRepositoryServiceStatType)statType value:(long)value {
    DDLogVerbose(@"%@ initWithObject: %@ statType: %d value: %ld", LOG_TAG, object, statType, value);
    
    self = [super init];
    _object = object;
    _kind = statType;
    _value = value;
    return self;
}

@end

//
// Implementation: TLFindResult
//
#undef LOG_TAG
#define LOG_TAG @"TLFindResult"

@implementation TLFindResult

- (nonnull instancetype)initWithErrorCode:(TLBaseServiceErrorCode)errorCode object:(nullable id<TLRepositoryObject>)object {
    
    self = [super init];
    if (self) {
        _errorCode = errorCode;
        _object = object;
    }
    return self;
}

+ (nonnull TLFindResult *)errorWithErrorCode:(TLBaseServiceErrorCode)errorCode {
    DDLogVerbose(@"%@ errorWithErrorCode: %d", LOG_TAG, errorCode);

    return [[TLFindResult alloc] initWithErrorCode:errorCode object:nil];
}

+ (nonnull TLFindResult *)initWithObject:(nonnull id<TLRepositoryObject>)object {

    return [[TLFindResult alloc] initWithErrorCode:TLBaseServiceErrorCodeSuccess object:object];
}

@end

//
// Implementation: TLRepositoryContent
//
#undef LOG_TAG
#define LOG_TAG @"TLRepositoryContent"

@interface TLRepositoryContent ()

@property int64_t currentModificationDate;
@property (nullable) NSArray<TLAttributeNameValue *> *currentAttributes;
@property (nullable) NSData *rawContent;

@end

@implementation TLRepositoryContent

- (nonnull instancetype)initWithSubject:(nonnull id<TLRepositoryObject>)subject id:(int64_t)id type:(int)type creationDate:(int64_t)creationDate expirationDate:(int64_t)expirationDate modificationDate:(int64_t)modificationDate descriptorId:(nullable TLDescriptorId *)descriptorId attributes:(nullable NSArray<TLAttributeNameValue *> *)attributes content:(nullable NSData *)content {
    DDLogVerbose(@"%@ initWithSubject: %@ id: %lld type: %d creationDate: %lld expirationDate: %lld modificationDate: %lld descriptorId: %@", LOG_TAG, subject, id, type, creationDate, expirationDate, modificationDate, descriptorId);

    self = [super init];
    if (self) {
        _id = id;
        _subject = subject;
        _type = type;
        _creationDate = creationDate;
        _expirationDate = expirationDate;
        _descriptorId = descriptorId;
        _currentModificationDate = modificationDate;
        _currentAttributes = attributes;
        _rawContent = content;
    }
    return self;
}

- (void)updateWithAttributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes modificationDate:(int64_t)modificationDate {
    DDLogVerbose(@"%@ updateWithAttributes: %@ modificationDate: %lld", LOG_TAG, attributes, modificationDate);

    @synchronized (self) {
        self.currentAttributes = attributes;
        self.currentModificationDate = modificationDate;
        self.rawContent = nil;
    }
}

- (void)updateWithContent:(nonnull NSData *)content modificationDate:(int64_t)modificationDate {
    DDLogVerbose(@"%@ updateWithContent: %lu bytes modificationDate: %lld", LOG_TAG, (unsigned long)content.length, modificationDate);

    @synchronized (self) {
        self.rawContent = content;
        self.currentModificationDate = modificationDate;
        self.currentAttributes = nil;
    }
}

- (int64_t)modificationDate {

    @synchronized (self) {
        return self.currentModificationDate;
    }
}

- (nullable NSArray<TLAttributeNameValue *> *)attributes {

    @synchronized (self) {
        return self.currentAttributes;
    }
}

- (nullable NSData *)content {

    @synchronized (self) {
        return self.rawContent;
    }
}

- (NSString *)description {

    return [NSString stringWithFormat:@"TLRepositoryContent[%lld subject=%@ type=%d creationDate=%lld expirationDate=%lld]", self.id, self.subject.objectId, self.type, self.creationDate, self.expirationDate];
}

@end

//
// Implementation: TLRepositoryServiceConfiguration
//

#undef LOG_TAG
#define LOG_TAG @"TLRepositoryServiceConfiguration"

@implementation TLRepositoryServiceConfiguration

- (nonnull instancetype)init {
    DDLogVerbose(@"%@ init", LOG_TAG);
    
    return [super initWithBaseServiceId:TLBaseServiceIdRepositoryService version:[TLRepositoryService VERSION] serviceOn:NO];
}

@end

//
// Interface: TLRepositoryService
//

/**
 * Implementation of the TLRepositoryService which creates and manages the repository objects only stored locally
 * in the database (same as Android, the objects are no longer stored on the server).
 */
@interface TLRepositoryService ()

@property (readonly, nonnull) TLRepositoryServiceProvider *serviceProvider;
@property (nullable) NSMutableArray<TLObjectStatQueue *> *statQueue;
@property (readonly, nonnull) NSMutableDictionary<NSUUID *, NSArray<TLObjectWeight *> *> *weights;
@property (readonly, nonnull) NSMutableDictionary<TLDatabaseIdentifier *, TLObjectStatImpl *> *objectStats;

@end

//
// Implementation: TLRepositoryService
//

#undef LOG_TAG
#define LOG_TAG @"TLRepositoryService"

@implementation TLRepositoryService

+ (nonnull NSString *)VERSION {
    
    return REPOSITORY_SERVICE_VERSION;
}

- (nonnull instancetype)initWithTwinlife:(nonnull TLTwinlife *)twinlife {
    DDLogVerbose(@"%@ initWithTwinlife: %@", LOG_TAG, twinlife);
    
    self = [super initWithTwinlife:twinlife];
    if (self) {
        _serviceProvider = [[TLRepositoryServiceProvider alloc] initWithObserver:self database:twinlife.databaseService];
        _objectFactories = @[];
        _weights = [[NSMutableDictionary alloc] init];
        _objectStats = [[NSMutableDictionary alloc] init];
    }
    return self;
}

#pragma mark - BaseServiceImpl

- (void)addDelegate:(nonnull id<TLBaseServiceDelegate>)delegate {
    
    if ([delegate conformsToProtocol:@protocol(TLRepositoryServiceDelegate)]) {
        [super addDelegate:delegate];
    }
}

- (void)configure:(nonnull TLBaseServiceConfiguration *)baseServiceConfiguration factories:(nonnull NSArray<id<TLRepositoryObjectFactory>> *)factories {
    DDLogVerbose(@"%@ configure: %@", LOG_TAG, baseServiceConfiguration);
    
    if (![baseServiceConfiguration isKindOfClass:[TLRepositoryServiceConfiguration class]]) {
        self.configured = NO;
        return;
    }
    TLRepositoryServiceConfiguration *repositoryServiceConfiguration = [[TLRepositoryServiceConfiguration alloc] init];
    repositoryServiceConfiguration.serviceOn = baseServiceConfiguration.isServiceOn;
    _objectFactories = factories;
    [self.serviceProvider configureWithFactories:factories];
    self.configured = YES;
    self.serviceConfiguration = repositoryServiceConfiguration;
    self.serviceOn = repositoryServiceConfiguration.isServiceOn;
}

- (void)onTwinlifeSuspend {
    DDLogVerbose(@"%@ onTwinlifeSuspend", LOG_TAG);
    
    // Clear the object stats cache because they could be changed while we are suspended.
    @synchronized (self) {
        [self.objectStats removeAllObjects];
    }
}

#pragma mark - TLRepositoryService

- (void)getObjectWithFactory:(nonnull id<TLRepositoryObjectFactory>)factory objectId:(nonnull NSUUID *)objectId withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> _Nullable object))block {
    DDLogVerbose(@"%@ getObjectWithFactory: %@ objectId: %@", LOG_TAG, factory, objectId);
    
    if (!self.serviceOn) {
        block(TLBaseServiceErrorCodeServiceUnavailable, nil);
        return;
    }

    NSUUID *schemaId = factory.schemaId;
    TLRepositoryObjectFactoryImpl *dbFactory = [self.serviceProvider factoryWithSchemaId:schemaId];
    if (!dbFactory) {
        block(TLBaseServiceErrorCodeBadRequest, nil);
        return;
    }

    id<TLRepositoryObject> object = [self.serviceProvider loadObjectWithFactory:dbFactory dbId:0 uuid:objectId];
    if (object) {
        block(TLBaseServiceErrorCodeSuccess, object);
        return;
    }

    if (factory.isLocal) {
        block(TLBaseServiceErrorCodeItemNotFound, nil);
        return;
    }

    // The objects are no longer stored on the server.
    block(TLBaseServiceErrorCodeFeatureNotImplemented, nil);
}

- (void)listObjectsWithFactory:(nonnull id<TLRepositoryObjectFactory>)factory filter:(nullable TLFilter *)filter withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, NSArray<id<TLRepositoryObject>> *_Nullable list))block {
    DDLogVerbose(@"%@ listObjectsWithFactory: %@ filter: %@", LOG_TAG, factory, filter);
    
    if (!self.serviceOn) {
        block(TLBaseServiceErrorCodeServiceUnavailable, nil);
        return;
    }

    NSUUID *schemaId = factory.schemaId;
    TLRepositoryObjectFactoryImpl *dbFactory = [self.serviceProvider factoryWithSchemaId:schemaId];
    if (!dbFactory) {
        block(TLBaseServiceErrorCodeBadRequest, nil);
        return;
    }

    NSArray<id<TLRepositoryObject>> *objects = [self.serviceProvider listObjectsWithFactory:dbFactory filter:filter];
    block(TLBaseServiceErrorCodeSuccess, objects);
}

- (nonnull TLFindResult *)findObjectWithInboundId:(BOOL)withInboundId uuid:(nonnull NSUUID *)uuid factories:(nonnull NSArray<id<TLRepositoryObjectFactory>>*)factories {
    DDLogVerbose(@"%@ findObjectWithInboundId: %d uuid: %@ factories: %@", LOG_TAG, withInboundId, uuid, factories);
    
    if (!self.serviceOn) {
        return [TLFindResult errorWithErrorCode:TLBaseServiceErrorCodeServiceUnavailable];
    }
    
    NSMutableArray<TLRepositoryObjectFactoryImpl *> *dbFactories = [[NSMutableArray alloc] initWithCapacity:factories.count];
    for (id<TLRepositoryObjectFactory> factory in factories) {
        TLRepositoryObjectFactoryImpl *dbFactory = [self.serviceProvider factoryWithSchemaId:factory.schemaId];
        if (!dbFactory) {
            return [TLFindResult errorWithErrorCode:TLBaseServiceErrorCodeBadRequest];
        }
        [dbFactories addObject:dbFactory];
    }
    
    id<TLRepositoryObject> object = [self.serviceProvider findObjectWithInboundId:withInboundId uuid:uuid factories:dbFactories];
    if (!object) {
        return [TLFindResult errorWithErrorCode:TLBaseServiceErrorCodeItemNotFound];
    }
    return [TLFindResult initWithObject:object];
}

- (nonnull TLFindResult *)findObjectWithSignature:(nonnull NSString *)signature factories:(nonnull NSArray<id<TLRepositoryObjectFactory>>*)factories {
    DDLogVerbose(@"%@ findObjectWithSignature: %@", LOG_TAG, signature);
    
    if (!self.serviceOn) {
        return [TLFindResult errorWithErrorCode:TLBaseServiceErrorCodeServiceUnavailable];
    }
    
    NSMutableArray<TLRepositoryObjectFactoryImpl *> *dbFactories = [[NSMutableArray alloc] initWithCapacity:factories.count];
    for (id<TLRepositoryObjectFactory> factory in factories) {
        TLRepositoryObjectFactoryImpl *dbFactory = [self.serviceProvider factoryWithSchemaId:factory.schemaId];
        if (!dbFactory) {
            return [TLFindResult errorWithErrorCode:TLBaseServiceErrorCodeBadRequest];
        }
        [dbFactories addObject:dbFactory];
    }
    
    TLVerifyAuthenticateResult *result = [[self.twinlife getCryptoService] verifyAuthenticateWithSignature:signature];
    if (result.errorCode != TLBaseServiceErrorCodeSuccess) {
        return [TLFindResult errorWithErrorCode:result.errorCode];
    }

    id<TLRepositoryObject> object = [self.serviceProvider findObjectWithInboundId:NO uuid:result.subjectId factories:dbFactories];
    if (!object) {
        return [TLFindResult errorWithErrorCode:TLBaseServiceErrorCodeItemNotFound];
    }
    return [TLFindResult initWithObject:object];
}

- (nullable id<TLRepositoryObject>)findObjectWithKey:(nonnull NSUUID *)key {
    DDLogVerbose(@"%@ findObjectWithKey: %@", LOG_TAG, key);
    
    if (!self.serviceOn) {
        return nil;
    }

    return [self.serviceProvider findObjectWithInboundId:YES uuid:key factories:[self.serviceProvider getFactories]];
}

- (nullable id<TLRepositoryObject>)findObjectWithObjectId:(nonnull NSUUID *)objectId {
    DDLogVerbose(@"%@ findObjectWithObjectId: %@", LOG_TAG, objectId);
    
    if (!self.serviceOn) {
        return nil;
    }

    return [self.serviceProvider findObjectWithInboundId:NO uuid:objectId factories:[self.serviceProvider getFactories]];
}


- (void)createObjectWithFactory:(nonnull id<TLRepositoryObjectFactory>)factory accessRights:(TLRepositoryServiceAccessRights)accessRights withInitializer:(nonnull void (^)(id<TLRepositoryObject> _Nonnull object))initializer withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> _Nullable object))block {
    DDLogVerbose(@"%@ createObjectWithFactory: %@", LOG_TAG, factory);
    
    if (!self.serviceOn) {
        block(TLBaseServiceErrorCodeServiceUnavailable, nil);
        return;
    }
    
    NSUUID *schemaId = factory.schemaId;
    TLRepositoryObjectFactoryImpl *dbFactory = [self.serviceProvider factoryWithSchemaId:schemaId];
    if (!dbFactory) {
        block(TLBaseServiceErrorCodeBadRequest, nil);
        return;
    }
    
    if (factory.isLocal) {
        id<TLRepositoryObject> object = nil;
        TLBaseServiceErrorCode errorCode = [self.serviceProvider createObjectWithFactory:dbFactory uuid:[NSUUID UUID] withInitializer:initializer object:&object];
        block(errorCode, object);
        return;
    }

    // The objects are no longer stored on the server.
    block(TLBaseServiceErrorCodeFeatureNotImplemented, nil);
}

- (BOOL)hasObjectsWithSchemaId:(nonnull NSUUID *)schemaId {
    DDLogVerbose(@"%@ hasObjectsWithSchemaId: %@", LOG_TAG, schemaId);
    
    if (!self.serviceOn) {
        return NO;
    }
    
    return [self.serviceProvider hasObjectsWithSchemaId:schemaId];
}

- (void)updateObjectWithObject:(nonnull id<TLRepositoryObject>)object localOnly:(BOOL)localOnly withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> _Nullable object))block {
    DDLogVerbose(@"%@: updateObjectWithObject: %@ localOnly: %d", LOG_TAG, object, localOnly);
    
    if (!self.serviceOn) {
        block(TLBaseServiceErrorCodeServiceUnavailable, nil);
        return;
    }

    // When the object is local only, update its instance now.
    TLDatabaseIdentifier *identifier = [object identifier];
    if ([identifier isLocal] || localOnly) {
        int64_t now = [[NSDate date] timeIntervalSince1970] * 1000;
        [self onUpdateObjectWithObject:object modificationDate:now complete:block];
        return;
    }

    // The objects are no longer stored on the server.
    block(TLBaseServiceErrorCodeFeatureNotImplemented, nil);
}

- (void)deleteObjectWithObject:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, NSUUID *_Nullable uuid))block {
    DDLogVerbose(@"%@: deleteObjectWithObject: %@", LOG_TAG, object);
    
    if (!self.serviceOn) {
        block(TLBaseServiceErrorCodeServiceUnavailable, nil);
        return;
    }
    
    // When the object is local only, delete its instance now.
    TLDatabaseIdentifier *identifier = [object identifier];
    if ([identifier isLocal]) {
        [self onDeleteObjectWithObject:object complete:block];
        return;
    }

    // The objects are no longer stored on the server.
    block(TLBaseServiceErrorCodeFeatureNotImplemented, nil);
}

- (nonnull NSArray<id<TLRepositoryObject>> *)getLocalObjectsWithSupportedSchemaIds:(nonnull NSArray<NSUUID *> *)supportedSchemaIds {
    DDLogVerbose(@"%@: getLocalObjects", LOG_TAG);

    if (!self.serviceOn) {
        return [NSArray array];
    }
    
    return [self.serviceProvider loadRepositoryObjectsWithSupportedSchemaIds: supportedSchemaIds];
}

- (nullable id<TLRepositoryObject>)restoreExistingObjectWithSchemaId:(nonnull NSUUID *)schemaId databaseId:(int64_t)databaseId objectId:(nonnull NSUUID *)objectId creationDate:(int64_t)creationDate modificationDate:(int64_t)modificationDate attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@: restoreExistingObjectWithSchemaId: %@ databaseId: %lld", LOG_TAG, schemaId, databaseId);

    TLRepositoryObjectFactoryImpl *factory = [self.serviceProvider factoryWithSchemaId:schemaId];
    
    if (!factory) {
        DDLogWarn(@"%@ No factory found for schemaId: %@", LOG_TAG, schemaId.UUIDString);
        return nil;
    }

    id<TLRepositoryObject> repositoryObject = [self.serviceProvider loadObjectWithFactory:factory dbId:databaseId uuid:objectId];
    
    if (!repositoryObject) {
        DDLogWarn(@"%@ Object not found for ID: %lld", LOG_TAG, databaseId);
        return nil;
    }
    
    NSString *name = [TLAttributeNameValue getStringAttributeWithName:@"name" list:attributes];
    NSString *description = [TLAttributeNameValue getStringAttributeWithName:@"description" list:attributes];
    
    [factory loadObjectWithObject:repositoryObject name:name description:description attributes:attributes modificationDate:modificationDate];
    
    TLBaseServiceErrorCode errorCode = [self.serviceProvider updateWithObject:repositoryObject modificationDate:modificationDate];
    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        DDLogWarn(@"%@ Cannot save restored object %@: %d", LOG_TAG, objectId, errorCode);
        return nil;
    }
    
    return repositoryObject;
}


- (nullable id<TLRepositoryObject>)restoreObjectWithSchemaId:(nonnull NSUUID *)schemaId databaseId:(int64_t)databaseId objectId:(nonnull NSUUID *)objectId creationDate:(int64_t)creationDate modificationDate:(int64_t)modificationDate attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@: restoreObjectWithSchemaId: %@ databaseId: %lld", LOG_TAG, schemaId, databaseId);

    TLRepositoryObjectFactoryImpl *factory = [self.serviceProvider factoryWithSchemaId:schemaId];
    
    if (!factory) {
        DDLogWarn(@"%@ No factory found for schemaId: %@", LOG_TAG, schemaId.UUIDString);
        return nil;
    }
    
    return [self.serviceProvider importObjectWithFactory:factory databaseId:[NSNumber numberWithLongLong:databaseId] uuid:objectId creationDate:creationDate attributes:attributes objectKey:nil];
}



- (void)syncObjectAfterRestoreWithTwinlifecontext:(nonnull TLTwinlifeContext *)twinlifeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, _Nullable id<TLRepositoryObject>))block {
    DDLogVerbose(@"%@: syncObjectAfterRestoreWithTwinlifecontext: %@", LOG_TAG, object);

    TLRepositoryObjectFactoryImpl *factory = [self.serviceProvider factoryWithSchemaId:object.identifier.schemaId];
    
    if (!factory) {
        DDLogWarn(@"%@ No factory found for schemaId: %@", LOG_TAG, object.identifier.schemaId.UUIDString);
        block(TLBaseServiceErrorCodeBadRequest, object);
        return;
    }
    
    [factory syncObjectWithTwinlifeContext:twinlifeContext object:object withBlock:block];
}

- (void)deleteObjectAfterRestoreWithTwinlifeContext:(nonnull TLTwinlifeContext *)twinlifeContext object:(nonnull id<TLRepositoryObject>)object withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, _Nullable id<TLRepositoryObject>))block {
    DDLogVerbose(@"%@: deleteObjectAfterRestoreWithTwinlifeContext: %@", LOG_TAG, object);

    TLRepositoryObjectFactoryImpl *factory = [self.serviceProvider factoryWithSchemaId:object.identifier.schemaId];
    
    if (!factory) {
        DDLogWarn(@"%@ No factory found for schemaId: %@", LOG_TAG, object.identifier.schemaId.UUIDString);
        block(TLBaseServiceErrorCodeBadRequest, object);
        return;
    }
    
    [factory deleteObjectWithTwinlifeContext:twinlifeContext object:object withBlock:block];

}

- (void)incrementStatWithObject:(nonnull id<TLRepositoryObject>)object statType:(TLRepositoryServiceStatType)statType {
    DDLogVerbose(@"%@: incrementStatWithObject: %@ statType: %d", LOG_TAG, object, statType);
    
    if (!self.serviceOn) {
        return;
    }

    TLObjectStatImpl *stats;
    TLDatabaseIdentifier *objectId = [object identifier];
    @synchronized(self) {
        // Stats are frozen, remember the new item in the queue (a negative value means a simple increment).
        if (self.statQueue) {
            [self.statQueue addObject:[[TLObjectStatQueue alloc] initWithObject:object statType:statType value:-1]];
            return;
        }
        stats = self.objectStats[objectId];
    }
    
    if (!stats) {
        stats = [self loadStatWithObject:object];
    }

    if (stats) {
        @synchronized(self) {
            [stats incrementWithStatType:statType weights:self.weights[objectId.schemaId]];
        }
        [self.serviceProvider updateObjectWithStat:stats];
    }
}

- (void)incrementStatWithObject:(nonnull id<TLRepositoryObject>)object statType:(TLRepositoryServiceStatType)statType value:(long)value {
    DDLogVerbose(@"%@: incrementStatWithObject: %@ statType: %d value: %ld", LOG_TAG, object, statType, value);
    
    if (!self.serviceOn) {
        return;
    }

    TLObjectStatImpl *stats;
    TLDatabaseIdentifier *objectId = [object identifier];
    @synchronized(self) {
        // Stats are frozen, remember the new item in the queue with its value.
        if (self.statQueue) {
            [self.statQueue addObject:[[TLObjectStatQueue alloc] initWithObject:object statType:statType value:value]];
            return;
        }
        stats = self.objectStats[objectId];
    }
    
    if (!stats) {
        stats = [self loadStatWithObject:object];
    }

    if (stats) {
        @synchronized(self) {
            [stats incrementWithStatType:statType weights:self.weights[objectId.schemaId] value:value];
        }
        [self.serviceProvider updateObjectWithStat:stats];
    }
}

- (void)updateStatsWithFactory:(nonnull id<TLRepositoryObjectFactory>)factory updateScore:(BOOL)updateScore withBlock:(nonnull void (^)(TLBaseServiceErrorCode errorCode, NSArray<id<TLRepositoryObject>> *_Nonnull objects))block {
    DDLogVerbose(@"%@: updateStatsWithFactory: %@ updateScore: %d", LOG_TAG, factory, updateScore);
    
    if (!self.serviceOn) {
        block(TLBaseServiceErrorCodeServiceUnavailable, [[NSMutableArray alloc] init]);
        return;
    }

    // Step 1: freeze the stats and collect the objects of the given schema with their corresponding computed scale factor.
    // NSMutableDictionary<NSUUID *, NSNumber *> *objectScales = [[NSMutableDictionary alloc] init];
    @synchronized(self) {
        if (!self.statQueue) {
            self.statQueue = [[NSMutableArray alloc] init];
        }
    }

    NSMutableArray<id<TLRepositoryObject>> *result = [[NSMutableArray alloc] initWithCapacity:0];
    /*for (TLObjectImpl *object1Impl in objectList) {

        // If there is no weights, the score value does not change (the accessTime could changed).
        if (self.weights[schemaId] && updateScore) {

            // Step 2: compute the scale to apply to this object (product of all scales excluding the current object).
            NSNumber *scale = objectScales[object1Impl.uuid];
            double newScale = scale.doubleValue;
            for (TLObjectImpl *object2Impl in objectList) {
                if (object1Impl != object2Impl) {
                    NSNumber *scale2 = objectScales[object2Impl.uuid];
                    newScale = newScale * scale2.doubleValue;
                }
            }

            // Step 3: update the score with the scale for the object and save the results.
            TLObjectStatImpl *objectStats = object1Impl.objectStats;
            if ([objectStats updateScoreWithScale:newScale]) {
                [self.serviceProvider updateObjectStatWithObjectId:object1Impl.uuid objectStats:objectStats];
            }
        }
        [result addObject:[[TLObject alloc] initWithObjectImpl:object1Impl]];
    }*/

    // Now take into account stats we have queued.
    [self flushQueueStats];

    block(TLBaseServiceErrorCodeSuccess, result);
}

- (nullable TLStatReport *)reportStatsWithSchemaId:(nonnull NSUUID *)schemaId {
    DDLogVerbose(@"%@: reportStatsWithSchemaId: %@", LOG_TAG, schemaId);
    
    if (!self.serviceOn) {
        return nil;
    }

    // Step 1: get the object stats from the database.
    NSDictionary<TLDatabaseIdentifier *, TLRepositoryStatInfo *> *stats = [self.serviceProvider loadStatsWithSchemaId:schemaId];

    // Step 2: freeze the stats and collect the objects that have stats since the last report.
    int count = 0;
    int certifiedCount = 0;
    int invitationCodeCount = 0;
    NSMutableArray<TLObjectStatReport *> *reports = [[NSMutableArray alloc] init];
    @synchronized(self) {
        // Freeze the stats and queue them.
        if (!self.statQueue) {
            self.statQueue = [[NSMutableArray alloc] init];
        }

        for (TLDatabaseIdentifier *objectId in stats) {
            TLObjectStatImpl *cachedStat = self.objectStats[objectId];
            TLRepositoryStatInfo *statInfo = stats[objectId];
            TLObjectStatImpl *objectStats = cachedStat == nil ? statInfo.stats : cachedStat;

            if (objectStats && [objectStats needReport]) {
                [reports addObject:[objectStats reportWithId:objectId]];
 
                // The stat is reported but it was not part of the cache,
                // add it so that the checkpointStats() will clear the counters correctly.
                if (!cachedStat) {
                    [self.objectStats setObject:objectStats forKey:objectId];
                }
            }
            if ((statInfo.peerTwincodeFlags & FLAG_CERTIFIED) != 0) {
                certifiedCount++;
            } else if ([TLTwincodeOutbound toTrustMethodWithFlags:statInfo.peerTwincodeFlags] == TLTrustMethodInvitationCode) {
                invitationCodeCount++;
            } else {
                count++;
            }
        }
    }

    return [[TLStatReport alloc] initWithStats:reports objectCount:count certifiedCount:certifiedCount invitationCodeCount:invitationCodeCount];
}

- (void)checkpointStats {
    DDLogVerbose(@"%@: checkpointStats", LOG_TAG);
    
    if (!self.serviceOn) {
        return;
    }

    // Step 1: make a new reference for every object and collect the objects that have new references.
    NSMutableArray<TLObjectStatImpl *> *updateStats = [[NSMutableArray alloc] init];
    @synchronized(self) {
        for (TLDatabaseIdentifier *objectId in self.objectStats) {
            TLObjectStatImpl *objectStat = self.objectStats[objectId];

            if (objectStat && [objectStat checkpoint]) {
                [updateStats addObject:objectStat];
            }
        }
    }

    // Step 2: update the objects that have new stat references.
    [self.serviceProvider updateWithStats:updateStats];

    // Now take into account stats we have queued.
    [self flushQueueStats];
}

- (void)setWeightTableWithSchemaId:(nonnull NSUUID *)schemaId weights:(nonnull NSArray<TLObjectWeight *> *)weights {
    DDLogVerbose(@"%@: setWeightTableWithSchemaId: %@ weights: %@", LOG_TAG, schemaId, weights);

    // Always allow to set the weight.
    @synchronized(self) {
        self.weights[schemaId] = weights;
    }
}

- (TLBaseServiceErrorCode)saveAttributesWithObject:(nonnull id<TLRepositoryObject>)object {
    DDLogVerbose(@"%@: saveAttributesWithObject: %@", LOG_TAG, object);

    if (!self.serviceOn) {
        return TLBaseServiceErrorCodeServiceUnavailable;
    }

    TLBaseServiceErrorCode result = [self.serviceProvider saveAttributesWithObject:object];
    if (result == TLBaseServiceErrorCodeSuccess) {
        for (id<TLBaseServiceDelegate> delegate in self.delegates) {
            if ([delegate respondsToSelector:@selector(onUpdateWithObject:)]) {
                dispatch_async([self.twinlife twinlifeQueue], ^{
                    [(id<TLRepositoryServiceDelegate>)delegate onUpdateWithObject:object];
                });
            }
        }
    }
    return result;
}

- (nonnull TLResult<TLRepositoryContent *> *)createContentWithObject:(nonnull id<TLRepositoryObject>)object type:(int)type attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes descriptorId:(nullable TLDescriptorId *)descriptorId expirationDate:(int64_t)expirationDate {
    DDLogVerbose(@"%@: createContentWithObject: %@ type: %d attributes: %@ descriptorId: %@ expirationDate: %lld", LOG_TAG, object, type, attributes, descriptorId, expirationDate);

    if (!self.serviceOn) {
        return [TLResult resultWithErrorCode:TLBaseServiceErrorCodeServiceUnavailable];
    }

    return [self.serviceProvider createContentWithSubject:object type:type attributes:attributes descriptorId:descriptorId expirationDate:expirationDate];
}

- (nonnull TLResult<TLRepositoryContent *> *)createContentWithObject:(nonnull id<TLRepositoryObject>)object type:(int)type data:(nonnull NSData *)data descriptorId:(nullable TLDescriptorId *)descriptorId expirationDate:(int64_t)expirationDate {
    DDLogVerbose(@"%@: createContentWithObject: %@ type: %d data: %lu bytes descriptorId: %@ expirationDate: %lld", LOG_TAG, object, type, (unsigned long)data.length, descriptorId, expirationDate);

    if (!self.serviceOn) {
        return [TLResult resultWithErrorCode:TLBaseServiceErrorCodeServiceUnavailable];
    }

    return [self.serviceProvider createContentWithSubject:object type:type data:data descriptorId:descriptorId expirationDate:expirationDate];
}

- (TLBaseServiceErrorCode)updateContentWithContent:(nonnull TLRepositoryContent *)content attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes {
    DDLogVerbose(@"%@: updateContentWithContent: %@ attributes: %@", LOG_TAG, content, attributes);

    if (!self.serviceOn) {
        return TLBaseServiceErrorCodeServiceUnavailable;
    }

    return [self.serviceProvider updateContentWithContent:content attributes:attributes];
}

- (TLBaseServiceErrorCode)updateContentWithContent:(nonnull TLRepositoryContent *)content data:(nonnull NSData *)data {
    DDLogVerbose(@"%@: updateContentWithContent: %@ data: %lu bytes", LOG_TAG, content, (unsigned long)data.length);

    if (!self.serviceOn) {
        return TLBaseServiceErrorCodeServiceUnavailable;
    }

    return [self.serviceProvider updateContentWithContent:content data:data];
}

- (TLBaseServiceErrorCode)deleteContentWithContent:(nonnull TLRepositoryContent *)content {
    DDLogVerbose(@"%@: deleteContentWithContent: %@", LOG_TAG, content);

    if (!self.serviceOn) {
        return TLBaseServiceErrorCodeServiceUnavailable;
    }

    return [self.serviceProvider deleteContentWithContent:content];
}

- (nonnull TLResult<TLRepositoryContent *> *)getContentWithSubject:(nonnull id<TLRepositoryObject>)subject contentId:(int64_t)contentId {
    DDLogVerbose(@"%@: getContentWithSubject: %@ contentId: %lld", LOG_TAG, subject, contentId);

    if (!self.serviceOn) {
        return [TLResult resultWithErrorCode:TLBaseServiceErrorCodeServiceUnavailable];
    }

    return [self.serviceProvider getContentWithSubject:subject contentId:contentId];
}

- (nonnull NSArray<TLRepositoryContent *> *)listContentsWithSubject:(nonnull id<TLRepositoryObject>)subject beforeTimestamp:(int64_t)beforeTimestamp maxCount:(int)maxCount {
    DDLogVerbose(@"%@: listContentsWithSubject: %@ beforeTimestamp: %lld maxCount: %d", LOG_TAG, subject, beforeTimestamp, maxCount);

    if (!self.serviceOn) {
        return [NSArray array];
    }

    return [self.serviceProvider listContentsWithSubject:subject beforeTimestamp:beforeTimestamp maxCount:maxCount];
}

- (void)notifyInvalidWithObject:(nonnull id<TLRepositoryObject>)object {
    DDLogVerbose(@"%@ notifyInvalidWithObject: %@", LOG_TAG, object);

    for (id<TLBaseServiceDelegate> delegate in self.delegates) {
        if ([delegate respondsToSelector:@selector(onInvalidObjectWithObject:)]) {
            dispatch_async([self.twinlife twinlifeQueue], ^{
                [(id<TLRepositoryServiceDelegate>)delegate onInvalidObjectWithObject:object];
            });
        }
    }
}

#pragma mark - Private methods

- (void)onDeleteObjectWithObject:(nonnull id<TLRepositoryObject>)object complete:(nonnull void (^)(TLBaseServiceErrorCode errorCode, NSUUID *_Nullable uuid))complete {
    DDLogVerbose(@"%@ onDeleteObjectWithObject: %@", LOG_TAG, object);
    
    TLBaseServiceErrorCode errorCode = [self.serviceProvider deleteObject:object];
    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        complete(errorCode, nil);
        return;
    }

    NSUUID *objectId = [object objectId];
    complete(TLBaseServiceErrorCodeSuccess, objectId);
    for (id<TLBaseServiceDelegate> delegate in self.delegates) {
        if ([delegate respondsToSelector:@selector(onDeleteObjectWithObjectId:)]) {
            dispatch_async([self.twinlife twinlifeQueue], ^{
                [(id<TLRepositoryServiceDelegate>)delegate onDeleteObjectWithObjectId:objectId];
            });
        }
    }
}

- (void)onUpdateObjectWithObject:(nonnull id<TLRepositoryObject>)object modificationDate:(int64_t)modificationDate complete:(nonnull void (^)(TLBaseServiceErrorCode errorCode, id<TLRepositoryObject> _Nullable object))complete {
    DDLogVerbose(@"%@ onUpdateObjectWithObject: %@ modificationDate: %lld", LOG_TAG, object, modificationDate);

    TLBaseServiceErrorCode errorCode = [self.serviceProvider updateWithObject:object modificationDate:modificationDate];
    if (errorCode != TLBaseServiceErrorCodeSuccess) {
        complete(errorCode, nil);
        return;
    }
    
    complete(TLBaseServiceErrorCodeSuccess, object);

    for (id<TLBaseServiceDelegate> delegate in self.delegates) {
        if ([delegate respondsToSelector:@selector(onUpdateWithObject:)]) {
            dispatch_async([self.twinlife twinlifeQueue], ^{
                [(id<TLRepositoryServiceDelegate>)delegate onUpdateWithObject:object];
            });
        }
    }
}

/// Load the object stats from the database and put them in the cache unless another thread did it first.
- (nullable TLObjectStatImpl *)loadStatWithObject:(nonnull id<TLRepositoryObject>)object {
    DDLogVerbose(@"%@ loadStatWithObject: %@", LOG_TAG, object);

    TLObjectStatImpl *stats = [self.serviceProvider loadStatWithObject:object];
    if (!stats) {
        return nil;
    }
    TLDatabaseIdentifier *objectId = [object identifier];
    @synchronized (self) {
        TLObjectStatImpl *lStats = self.objectStats[objectId];
        if (lStats) {
            return lStats;
        }
        [self.objectStats setObject:stats forKey:objectId];
    }
    return stats;
}

- (void)flushQueueStats {
    DDLogVerbose(@"%@ flushQueueStats", LOG_TAG);

    NSMutableArray<TLObjectStatQueue *> *queue;
    @synchronized (self) {
        queue = self.statQueue;
        self.statQueue = nil;
    }
    if (queue) {
        for (TLObjectStatQueue *item in queue) {
            if (item.value >= 0) {
                [self incrementStatWithObject:item.object statType:item.kind value:item.value];
            } else {
                [self incrementStatWithObject:item.object statType:item.kind];
            }
        }
    }
}

@end
