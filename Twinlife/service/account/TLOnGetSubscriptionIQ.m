/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLOnGetSubscriptionIQ.h"
#import "TLAccountService.h"

#import "TLDecoder.h"
#import "TLEncoder.h"

/**
 * Get Subscription Response IQ.
 *
 * The merchant, the plan and the dates are only sent by the server when the account has
 * a subscription: the subscription is null when the status is NONE.
 *
 * Schema version 1
 *  Date: 2026/09/08
 *
 * <pre>
 * {
 *  "schemaId":"6c2a0b6a-ba7e-4afc-a257-44025deef5fd",
 *  "schemaVersion":"1",
 *
 *  "type":"record",
 *  "name":"OnGetSubscriptionIQ",
 *  "namespace":"org.twinlife.schemas.account",
 *  "super":"org.twinlife.schemas.BinaryPacketIQ"
 *  "fields": [
 *     {"name":"status", "type":"enum"},
 *     { // if ACTIVE, CANCELED, EXPIRED
 *       {"name":"features", "type":"string"},
 *       {"name":"merchantId", "type":"enum"},
 *       {"name":"planId", "type":"string"},
 *       {"name":"planName", "type":"string"},
 *       {"name":"amount", "type":"long"},
 *       {"name":"amountUnit", "type":"long"},
 *       {"name":"noteClass", "type":"long"},
 *       {"name":"validationToken", "type":"string"},
 *       {"name":"duration", "type":"long"},
 *       {"name":"validationDate", "type":"long"},
 *       {"name":"expirationDate", "type":"long"},
 *       {"name":"terminationDate", "type":"long"}
 *    }
 *  ]
 * }
 * </pre>
 */

//
// Implementation: TTLOnGetSubscriptionIQSerializer
//

@implementation TLOnGetSubscriptionIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion {

    return [super initWithSchema:schema schemaVersion:schemaVersion class:[TLOnGetSubscriptionIQ class]];
}

- (void)serializeWithSerializerFactory:(TLSerializerFactory *)serializerFactory encoder:(id<TLEncoder>)encoder object:(NSObject *)object {
    
    @throw [NSException exceptionWithName:@"TLEncoderException" reason:nil userInfo:nil];
}

- (NSObject *)deserializeWithSerializerFactory:(TLSerializerFactory *)serializerFactory decoder:(id<TLDecoder>)decoder {
    
    TLBinaryErrorPacketIQ *iq = (TLBinaryErrorPacketIQ *)[super deserializeWithSerializerFactory:serializerFactory decoder:decoder];

    TLSubscriptionStatus status;
    int intStatus = [decoder readEnum];
    switch (intStatus) {
        case 0:
            status = TLSubscriptionStatusNone;
            break;

        case 1:
            status = TLSubscriptionStatusPending;
            break;

        case 2:
            status = TLSubscriptionStatusActive;
            break;

        case 3:
            status = TLSubscriptionStatusActiveAutoRenew;
            break;

        case 4:
            status = TLSubscriptionStatusCanceled;
            break;

        case 5:
            status = TLSubscriptionStatusExpired;
            break;

        default:
            @throw [NSException exceptionWithName:@"TLDecoderException" reason:nil userInfo:nil];
    }

    if (status == TLSubscriptionStatusNone) {

        return [[TLOnGetSubscriptionIQ alloc] initWithSerializer:self iq:iq subscription:nil];
    }

    NSString *features = [decoder readString];

    intStatus = [decoder readEnum];
    TLMerchantIdentificationType merchantId;
    switch (intStatus) {
        case 1:
        case 4:
            merchantId = TLMerchantIdentificationTypeApple;
            break;

        case 2:
            merchantId = TLMerchantIdentificationTypeExternal;
            break;

        case 3:
            merchantId = TLMerchantIdentificationTypeGoogle;
            break;

        case 5:
            merchantId = TLMerchantIdentificationTypeHuawei;
            break;

        case 6:
            merchantId = TLMerchantIdentificationTypeKreds;
            break;

        default:
            @throw [NSException exceptionWithName:@"TLDecoderException" reason:nil userInfo:nil];
    }

    NSString *planId = [decoder readString];
    NSString *planName = [decoder readString];
    int64_t amount = [decoder readLong];
    int64_t amountUnit = [decoder readLong];
    int64_t noteClass = [decoder readLong];
    NSString *purchaseToken = [decoder readString];
    int64_t duration = [decoder readLong];
    int64_t validationDate = [decoder readLong];
    int64_t expirationDate = [decoder readLong];
    int64_t terminationDate = [decoder readLong];

    TLSubscriptionPlan *subscriptionPlan = [[TLSubscriptionPlan alloc] initWithName:planName planId:planId amount:amount amountUnit:amountUnit noteClass:noteClass duration:duration];
    TLSubscription *subscription = [[TLSubscription alloc] initWithFeatures:features merchant:merchantId status:status plan:subscriptionPlan purchaseToken:purchaseToken validationDate:validationDate expirationDate:expirationDate terminationDate:terminationDate];

    return [[TLOnGetSubscriptionIQ alloc] initWithSerializer:self iq:iq subscription:subscription];
}

@end

//
// Implementation: TLOnGetSubscriptionIQ
//

@implementation TLOnGetSubscriptionIQ

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer iq:(nonnull TLBinaryPacketIQ *)iq subscription:(nullable TLSubscription *)subscription {

    self = [super initWithSerializer:serializer requestId:iq.requestId];
    if (self) {
        _subscription = subscription;
    }
    return self;
}

@end
