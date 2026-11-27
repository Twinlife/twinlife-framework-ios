/*
 *  Copyright (c) 2015-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLDecoder.h"

//
// Interface: TLBinaryDecoder
//

@interface TLBinaryDecoder : NSObject <TLDecoder>

@property (readonly, nonnull) NSData *data;
@property (readonly) NSUInteger length;
@property NSUInteger read;

- (nonnull instancetype)initWithData:(nonnull NSData *)data;

- (nullable NSString *)readIP;

/// Returns YES if the next UUID was serialized with the non compact encoder (two variable length integers).
/// This is valid only for an RFC 4122 UUID: the low 64-bit part is written first and the variant bits make
/// it negative, it is always 10 bytes long, 9 bytes with the continuation bit followed by 0x01.
/// In the compact form, the 10th byte is the UUID version byte and it cannot be 0x01.
- (BOOL)isLegacyUUID;

/// Read a UUID serialized with the non compact encoder, even when the decoder is a compact decoder.
/// Before 2026/11, some contents stored in the database were serialized with the non compact encoder
/// and we must still accept them.
- (nonnull NSUUID *)readLegacyUUID;

@end
