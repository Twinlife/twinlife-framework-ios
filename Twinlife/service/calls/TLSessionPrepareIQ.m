/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLSessionPrepareIQ.h"
#import "TLPeerCallService.h"

#import "TLDecoder.h"
#import "TLEncoder.h"

/**
 * Session Prepare request IQ.
 *
 * Before creating the WebRTC sessions, the device asks the server whether a WebRTC connection
 * can be made to the peer for each pair of twincodes (twincode outbound, peer twincode outbound).
 *
 * Schema version 1
 * <pre>
 * {
 *  "schemaId":"28bb4e40-598e-4e63-8857-1bf365df9f69",
 *  "schemaVersion":"1",
 *
 *  "type":"record",
 *  "name":"SessionPrepareIQ",
 *  "namespace":"org.twinlife.schemas.calls",
 *  "super":"org.twinlife.schemas.BinaryPacketIQ"
 *  "fields": [
 *     {"name":"count", "type":"int"},
 *     [{"name":"twincodeOutboundId", "type":"uuid"},
 *      {"name":"peerTwincodeOutboundId", "type":"uuid"}
 *     ]
 *  ]
 * }
 *
 * </pre>
 */

//
// Implementation: TLSessionPrepareIQSerializer
//

@implementation TLSessionPrepareIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion {

    return [super initWithSchema:schema schemaVersion:schemaVersion class:[TLSessionPrepareIQ class]];
}

- (void)serializeWithSerializerFactory:(nonnull TLSerializerFactory *)serializerFactory encoder:(nonnull id<TLEncoder>)encoder object:(nonnull NSObject *)object {

    [super serializeWithSerializerFactory:serializerFactory encoder:encoder object:object];

    TLSessionPrepareIQ *sessionPrepareIQ = (TLSessionPrepareIQ *)object;
    [encoder writeInt:(int32_t)sessionPrepareIQ.targets.count];
    for (TLSessionTarget *target in sessionPrepareIQ.targets) {
        [encoder writeUUID:target.twincodeOutboundId];
        [encoder writeUUID:target.peerTwincodeOutboundId];
    }
}

- (nullable NSObject *)deserializeWithSerializerFactory:(nonnull TLSerializerFactory *)serializerFactory decoder:(nonnull id<TLDecoder>)decoder {

    @throw [NSException exceptionWithName:@"TLDecoderException" reason:nil userInfo:nil];
}

@end

//
// Implementation: TLSessionPrepareIQ
//

@implementation TLSessionPrepareIQ

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer requestId:(int64_t)requestId targets:(nonnull NSArray<TLSessionTarget *> *)targets {

    self = [super initWithSerializer:serializer requestId:requestId];

    if (self) {
        _targets = [targets copy];
    }
    return self;
}

- (void)appendTo:(nonnull NSMutableString *)string {

    [super appendTo:string];

    [string appendString:@" targets=["];
    for (TLSessionTarget *target in self.targets) {
        [string appendFormat:@"%@:%@ ", target.twincodeOutboundId, target.peerTwincodeOutboundId];
    }
    [string appendString:@"]"];
}

- (nonnull NSString *)description {

    NSMutableString *string = [NSMutableString stringWithCapacity:1024];
    [string appendString:@"TLSessionPrepareIQ:"];
    [self appendTo:string];
    return string;
}

@end
