/*
 *  Copyright (c) 2015-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Shiyi Gu (Shiyi.Gu@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

typedef enum {
    NOT_USED,
    TWINCODE_FACTORY,
    TWINCODE_INBOUND,
    TWINCODE_OUTBOUND,
    TWINCODE_SWITCH
} TLTwincodeFacet;

#define TL_TWINCODE_NAME         @"name"
#define TL_TWINCODE_DESCRIPTION  @"description"
#define TL_TWINCODE_AVATAR_ID    @"avatarId"
#define TL_TWINCODE_CAPABILITIES @"capabilities"
#define TL_ROSTER_ID             @"rosterId"

// Maximum number of twincodes to refresh at once.
#define TL_TWINCODE_MAX_REFRESH_TWINCODES 20
#define TL_TWINCODE_MAX_TWINCODES         (256 * 1024)
#define TL_TWINCODE_MAX_ATTRIBUTE_COUNT   64 // Must be <= TL_MAX_ATTRIBUTE_COUNT

typedef NS_ENUM(NSUInteger, TLTrustMethod) {
    TLTrustMethodNone,              // No public key or not trusted.
    TLTrustMethodOwner,             // We are owner of the public key.
    TLTrustMethodQrCode,            // Public key was received by scanning a QR-code
    TLTrustMethodLink,              // Public key was received from an external link and the application was launched to handle it.
    TLTrustMethodVideo,             // Public key was validated with the authenticate video protocol.
    TLTrustMethodAuto,              // Public key received through P2P data channel from the P2P exchange public key protocol.
    TLTrustMethodPeer,              // Public key was received through P2P data channel
    TLTrustMethodInvitationCode,    // Public key was received from the server while adding the contact using a temporary invitation code.
};

//
// TLTwincode
//

@class TLAttributeNameValue;

@interface TLTwincode : NSObject

@property (nonnull, readonly) NSUUID *uuid;

- (nullable id)getAttributeWithName:(nonnull NSString *)name;

- (nonnull NSArray<TLAttributeNameValue *> *)getAttributes;

- (BOOL)hasAttributeWithName:(nonnull NSString *)name;

- (TLTwincodeFacet)getFacet;

- (BOOL)isTwincodeFactory;

- (BOOL)isTwincodeInbound;

- (BOOL)isTwincodeOutbound;

- (BOOL)isTwincodeSwitch;

+ (nonnull NSUUID *)NOT_DEFINED;

@end
