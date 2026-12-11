/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBinaryPacketIQ.h"

@class TLSessionPriority;

//
// Interface: TLOnSessionPrepareIQSerializer
//

@interface TLOnSessionPrepareIQSerializer : TLBinaryPacketIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion;

@end

//
// Interface: TLOnSessionPrepareIQ
//

@interface TLOnSessionPrepareIQ : TLBinaryPacketIQ

/// The priority of each peer twincode outbound.
@property (readonly, nonnull) NSArray<TLSessionPriority *> *priorities;

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer requestId:(int64_t)requestId priorities:(nonnull NSArray<TLSessionPriority *> *)priorities;

@end
