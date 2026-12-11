/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBinaryPacketIQ.h"

@class TLSessionTarget;

//
// Interface: TLSessionPrepareIQSerializer
//

@interface TLSessionPrepareIQSerializer : TLBinaryPacketIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion;

@end

//
// Interface: TLSessionPrepareIQ
//

@interface TLSessionPrepareIQ : TLBinaryPacketIQ

/// The session targets to check: the twincode outbound of the device and the peer twincode outbound.
@property (readonly, nonnull) NSArray<TLSessionTarget *> *targets;

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer requestId:(int64_t)requestId targets:(nonnull NSArray<TLSessionTarget *> *)targets;

@end
