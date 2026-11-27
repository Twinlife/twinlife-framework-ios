/*
 *  Copyright (c) 2018-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLConversationServiceOperation.h"

#define GROUP_OPERATION_SCHEMA_VERSION_1 1
#define GROUP_OPERATION_SCHEMA_VERSION_2 2

@class TLInvitationDescriptor;
@class TLDescriptorId;
@class TLDatabaseIdentifier;

//
// Interface: TLGroupOperationContent
//

/// The specific part of a group operation as it is serialized in the database by serializeOperation.
@interface TLGroupOperationContent : NSObject

@property (readonly, nonnull) NSUUID *groupTwincodeId;
@property (readonly, nonnull) NSUUID *memberTwincodeId;
@property (readonly) int64_t permissions;
@property (readonly, nullable) NSString *publicKey;
@property (readonly, nullable) NSUUID *signedOffTwincodeId;
@property (readonly, nullable) NSString *signature;

@end

//
// Interface: TLGroupOperation
//

@interface TLGroupOperation : TLConversationServiceOperation

@property (readonly, nullable) NSUUID *memberTwincodeId;
@property (readonly, nullable) NSUUID *groupTwincodeId;

+ (nonnull NSUUID *)SCHEMA_ID;

+ (int)SCHEMA_VERSION;

/// Serialize the specific part of the operation (used for the V20 migration).
+ (nullable NSData *)serializeOperation:(nullable NSUUID *)groupTwincodeId memberTwincodeId:(nullable NSUUID *)memberTwincodeId permissions:(int64_t)permissions publicKey:(nullable NSString *)publicKey signedOffTwincodeId:(nullable NSUUID *)signedOffTwincodeId signature:(nullable NSString *)signature;

/// Deserialize the specific part of the operation that was serialized by serializeOperation.
/// The content is serialized with the compact encoder (as on Android) but older versions used the non compact
/// encoder: the form is detected from the content and the other form is used when it is not recognized.
/// @return the operation content or nil if the content is missing or invalid.
+ (nullable TLGroupOperationContent *)deserializeOperation:(nullable NSData *)content;

- (nonnull instancetype)initWithConversation:(nonnull TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type invitationDescriptor:(nonnull TLInvitationDescriptor *)invitationDescriptor;

- (nonnull instancetype)initWithConversation:(nonnull TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type invitationDescriptor:(nullable TLInvitationDescriptor *)invitationDescriptor groupTwincodeId:(nullable NSUUID *)groupTwincodeId memberTwincodeId:(nullable NSUUID *)memberTwincodeId;

- (nonnull instancetype)initWithConversation:(nonnull TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type groupTwincodeId:(nullable NSUUID *)groupTwincodeId memberTwincodeId:(nullable NSUUID *)memberTwincodeId;

- (nonnull instancetype)initWithId:(int64_t)id type:(TLConversationServiceOperationType)type conversationId:(nonnull TLDatabaseIdentifier *)conversationId creationDate:(int64_t)creationDate descriptorId:(int64_t)descriptorId groupTwincodeId:(nullable NSUUID *)groupTwincodeId memberTwincodeId:(nullable NSUUID *)memberTwincodeId;

@end
