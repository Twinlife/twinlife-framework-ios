/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBinaryErrorPacketIQ.h"
#import "TLAccountService.h"

//
// Interface: TLListSubscriptionPlansIQSerializer
//

@interface TLListSubscriptionPlansIQSerializer : TLBinaryPacketIQSerializer

- (nonnull instancetype)initWithSchema:(nonnull NSString *)schema schemaVersion:(int)schemaVersion;

@end

//
// Interface: TLListSubscriptionPlansIQ
//

@interface TLListSubscriptionPlansIQ : TLBinaryErrorPacketIQ

@property (readonly) TLMerchantIdentificationType merchant;
@property (readonly) int64_t noteClass;

- (nonnull instancetype)initWithSerializer:(nonnull TLBinaryPacketIQSerializer *)serializer requestId:(int64_t)requestId merchant:(TLMerchantIdentificationType)merchant noteClass:(int64_t)noteClass;

@end
