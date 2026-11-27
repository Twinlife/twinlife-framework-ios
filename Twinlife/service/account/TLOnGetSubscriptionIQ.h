/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBinaryErrorPacketIQ.h"

@class TLSubscription;

//
// Interface: TLOnGetSubscriptionIQSerializer
//

@interface TLOnGetSubscriptionIQSerializer : TLBinaryPacketIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion;

@end

//
// Interface: TLOnGetSubscriptionIQ
//

@interface TLOnGetSubscriptionIQ : TLBinaryErrorPacketIQ

@property (readonly, nullable) TLSubscription *subscription;

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer iq:(nonnull TLBinaryPacketIQ *)iq subscription:(nullable TLSubscription *)subscription;

@end
