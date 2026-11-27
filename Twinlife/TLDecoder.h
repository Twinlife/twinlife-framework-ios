/*
 *  Copyright (c) 2015-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

@class TLAttributeNameValue;

// P2P data blocks don't exceed 256k and websocket messages should follow that limit too.
// The backup may save image content as a single data block, allow the maximum image size (4Mb).
#define TL_MAX_STRING_LENGTH   (256 * 1024)
#define TL_MAX_DATA_LENGTH     (4 * 1024 * 1024) // 4Mb PNG/JPG file max;
#define TL_MAX_ATTRIBUTE_COUNT (128)

//
// Protocol: TLDecoder
//

@protocol TLDecoder <NSObject>

- (BOOL)readBoolean;

- (int32_t)readInt;

/// Read an integer and verify it is in the range [0..max].
/// Raise a TLDecoderException if the length is out of bounds.
- (int32_t)readLength:(int32_t)max;

- (int64_t)readLong;

- (nonnull NSUUID *)readUUID;

- (nullable NSUUID *)readOptionalUUID;

- (float)readFloat;

- (double)readDouble;

- (int32_t)readEnum;

- (nonnull NSString *)readString;

- (nullable NSString *)readOptionalString;

- (nonnull NSData *)readData;

- (nullable NSData *)readOptionalData;

- (void)readFixedWithData:(nonnull NSData *)data start:(int)start length:(int)length;

- (nullable NSMutableArray<TLAttributeNameValue *> *)readAttributes;

@end
