/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBinaryErrorPacketIQ.h"

@class TLSubscriptionPlan;

//
// Interface: TLOnListSubscriptionPlansIQSerializer
//

@interface TLOnListSubscriptionPlansIQSerializer : TLBinaryPacketIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion;

@end

//
// Interface: TLOnListSubscriptionPlansIQ
//

@interface TLOnListSubscriptionPlansIQ : TLBinaryErrorPacketIQ

@property (readonly, nonnull) NSArray<TLSubscriptionPlan *> *subscriptionPlans;

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer iq:(nonnull TLBinaryPacketIQ *)iq subscriptionPlans:(nonnull NSArray<TLSubscriptionPlan *> *)subscriptionPlans;

@end
