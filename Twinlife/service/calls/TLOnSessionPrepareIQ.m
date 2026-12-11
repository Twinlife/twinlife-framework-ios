/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLOnSessionPrepareIQ.h"
#import "TLPeerCallService.h"

#import "TLDecoder.h"
#import "TLEncoder.h"

/**
 * Session Prepare response IQ.
 *
 * For each peer twincode outbound of the request, the server gives a priority:
 * - a negative value indicates that the peer twincode is not valid,
 * - zero indicates that the peer device is not connected and that it cannot be awakened,
 * - a positive value indicates that a WebRTC connection can be opened: the device must
 *   start with the peer twincode that has the highest priority.
 *
 * Schema version 1
 * <pre>
 * {
 *  "schemaId":"9b13c5cb-077f-4d99-a402-fac8751d78c9",
 *  "schemaVersion":"1",
 *
 *  "type":"record",
 *  "name":"OnSessionPrepareIQ",
 *  "namespace":"org.twinlife.schemas.calls",
 *  "super":"org.twinlife.schemas.BinaryPacketIQ"
 *  "fields": [
 *     {"name":"count", "type":"int"},
 *     [{"name":"priority", "type":"int"},
 *      {"name":"peerTwincodeOutboundId", "type":"uuid"}
 *     ]
 *  ]
 * }
 *
 * </pre>
 */

//
// Implementation: TLOnSessionPrepareIQSerializer
//

@implementation TLOnSessionPrepareIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion {

    return [super initWithSchema:schema schemaVersion:schemaVersion class:[TLOnSessionPrepareIQ class]];
}

- (void)serializeWithSerializerFactory:(nonnull TLSerializerFactory *)serializerFactory encoder:(nonnull id<TLEncoder>)encoder object:(nonnull NSObject *)object {

    @throw [NSException exceptionWithName:@"TLEncoderException" reason:nil userInfo:nil];
}

- (nullable NSObject *)deserializeWithSerializerFactory:(nonnull TLSerializerFactory *)serializerFactory decoder:(nonnull id<TLDecoder>)decoder {

    TLBinaryPacketIQ *iq = (TLBinaryPacketIQ *)[super deserializeWithSerializerFactory:serializerFactory decoder:decoder];

    NSMutableArray<TLSessionPriority *> *priorities = [[NSMutableArray alloc] init];
    int count = [decoder readInt];
    for (int i = 0; i < count; i++) {
        int priority = [decoder readInt];
        NSUUID *peerTwincodeOutboundId = [decoder readUUID];
        [priorities addObject:[[TLSessionPriority alloc] initWithPeerTwincodeOutboundId:peerTwincodeOutboundId priority:priority]];
    }

    return [[TLOnSessionPrepareIQ alloc] initWithSerializer:self requestId:iq.requestId priorities:priorities];
}

@end

//
// Implementation: TLOnSessionPrepareIQ
//

@implementation TLOnSessionPrepareIQ

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer requestId:(int64_t)requestId priorities:(nonnull NSArray<TLSessionPriority *> *)priorities {

    self = [super initWithSerializer:serializer requestId:requestId];

    if (self) {
        _priorities = [priorities copy];
    }
    return self;
}

- (void)appendTo:(nonnull NSMutableString *)string {

    [super appendTo:string];

    [string appendString:@" priorities=["];
    for (TLSessionPriority *priority in self.priorities) {
        [string appendFormat:@"%d:%@ ", priority.priority, priority.peerTwincodeOutboundId];
    }
    [string appendString:@"]"];
}

- (nonnull NSString *)description {

    NSMutableString *string = [NSMutableString stringWithCapacity:1024];
    [string appendString:@"TLOnSessionPrepareIQ:"];
    [self appendTo:string];
    return string;
}

@end
