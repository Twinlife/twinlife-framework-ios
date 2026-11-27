/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLListSubscriptionPlansIQ.h"

#import "TLDecoder.h"
#import "TLEncoder.h"

/**
 * List Subscription Plans Request IQ.
 *
 * Schema version 1
 *  Date: 2026/09/08
 *
 * <pre>
 * {
 *  "schemaId":"acef0821-541e-4bd1-b0a9-4b4a2d3415c0",
 *  "schemaVersion":"1",
 *
 *  "type":"record",
 *  "name":"ListSubscriptionsIQ",
 *  "namespace":"org.twinlife.schemas.account",
 *  "super":"org.twinlife.schemas.BinaryPacketIQ"
 *  "fields": [
 *     {"name":"merchantId", "type":"enum"},
 *     {"name":"noteClass", "type":"long"}
 *  ]
 * }
 * </pre>
 */

//
// Implementation: TLListSubscriptionPlansIQSerializer
//

@implementation TLListSubscriptionPlansIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion {

    return [super initWithSchema:schema schemaVersion:schemaVersion class:[TLListSubscriptionPlansIQ class]];
}

- (void)serializeWithSerializerFactory:(TLSerializerFactory *)serializerFactory encoder:(id<TLEncoder>)encoder object:(NSObject *)object {
    
    [super serializeWithSerializerFactory:serializerFactory encoder:encoder object:object];
    
    TLListSubscriptionPlansIQ *listSubscriontsIQ = (TLListSubscriptionPlansIQ *)object;
    switch (listSubscriontsIQ.merchant) {
        case TLMerchantIdentificationTypeApple:
            [encoder writeEnum:4];
            break;

        case TLMerchantIdentificationTypeExternal:
            [encoder writeEnum:2];
            break;

        case TLMerchantIdentificationTypeKreds:
            [encoder writeEnum:6];
            break;

        default:
            @throw [NSException exceptionWithName:@"TLEncoderException" reason:nil userInfo:nil];
    }
    [encoder writeLong:listSubscriontsIQ.noteClass];
}

- (NSObject *)deserializeWithSerializerFactory:(TLSerializerFactory *)serializerFactory decoder:(id<TLDecoder>)decoder {

    @throw [NSException exceptionWithName:@"TLDecoderException" reason:nil userInfo:nil];
}

@end

//
// Implementation: TLListSubscriptionPlansIQ
//

@implementation TLListSubscriptionPlansIQ

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer requestId:(int64_t)requestId merchant:(TLMerchantIdentificationType)merchant noteClass:(int64_t)noteClass {

    self = [super initWithSerializer:serializer requestId:requestId];
    
    if (self) {
        _merchant = merchant;
        _noteClass = noteClass;
    }
    return self;
}

@end
