/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLOnListSubscriptionPlansIQ.h"
#import "TLAccountService.h"

#import "TLDecoder.h"
#import "TLEncoder.h"

/**
 * List Subscription Plans Response IQ.
 *
 * Schema version 1
 *  Date: 2026/09/08
 *
 * <pre>
 * {
 *  "schemaId":"cb01f871-5aa0-4639-92f6-8bb3995492d6",
 *  "schemaVersion":"1",
 *
 *  "type":"record",
 *  "name":"OnListSubscriptionsIQ",
 *  "namespace":"org.twinlife.schemas.account",
 *  "super":"org.twinlife.schemas.BinaryPacketIQ"
 *  "fields": [
 *     {"name":"subscriptionPlans", "type":"array",
 *      "items": {
 *          "type":"record",
 *          "name":"SubscriptionPlan",
 *          "fields": [
 *             {"name":"id", "type":"string"},
 *             {"name":"name", "type":"string"},
 *             {"name":"amount", "type":"long"},
 *             {"name":"amountUnit", "type":"long"},
 *             {"name":"noteClass", "type":"long"},
 *             {"name":"duration", "type":"long"}
 *          ]
 *      }}
 *  ]
 * }
 *
 * </pre>
 */

//
// Implementation: TLOnListSubscriptionPlansIQSerializer
//

@implementation TLOnListSubscriptionPlansIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion {

    return [super initWithSchema:schema schemaVersion:schemaVersion class:[TLOnListSubscriptionPlansIQ class]];
}

- (void)serializeWithSerializerFactory:(TLSerializerFactory *)serializerFactory encoder:(id<TLEncoder>)encoder object:(NSObject *)object {
    
    @throw [NSException exceptionWithName:@"TLEncoderException" reason:nil userInfo:nil];
}

- (NSObject *)deserializeWithSerializerFactory:(TLSerializerFactory *)serializerFactory decoder:(id<TLDecoder>)decoder {
    
    TLBinaryErrorPacketIQ *iq = (TLBinaryErrorPacketIQ *)[super deserializeWithSerializerFactory:serializerFactory decoder:decoder];

    int count = [decoder readLength:32];
    NSMutableArray<TLSubscriptionPlan *> *subscriptionPlans = [[NSMutableArray alloc] initWithCapacity:count];
    while (--count >= 0) {
        NSString *planId = [decoder readString];
        NSString *name = [decoder readString];
        int64_t amount = [decoder readLong];
        int64_t amountUnit = [decoder readLong];
        int64_t noteClass = [decoder readLong];
        int64_t duration = [decoder readLong];

        [subscriptionPlans addObject:[[TLSubscriptionPlan alloc] initWithName:name planId:planId amount:amount amountUnit:amountUnit noteClass:noteClass duration:duration]];
    }

    return [[TLOnListSubscriptionPlansIQ alloc] initWithSerializer:self iq:iq subscriptionPlans:subscriptionPlans];
}

@end

//
// Implementation: TLOnListSubscriptionPlansIQ
//

@implementation TLOnListSubscriptionPlansIQ

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer iq:(nonnull TLBinaryPacketIQ *)iq subscriptionPlans:(nonnull NSArray<TLSubscriptionPlan *> *)subscriptionPlans {

    self = [super initWithSerializer:serializer requestId:iq.requestId];
    
    if (self) {
        _subscriptionPlans = subscriptionPlans;
    }
    return self;
}

@end
