/*
 *  Copyright (c) 2018-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import <CocoaLumberjack.h>

#import "TLGroupOperation.h"

#import "TLBinaryCompactDecoder.h"
#import "TLBinaryCompactEncoder.h"
#import "TLConversationService.h"

#if 0
static const int ddLogLevel = DDLogLevelVerbose;
#else
static const int ddLogLevel = DDLogLevelWarning;
#endif

#undef LOG_TAG
#define LOG_TAG @"TLGroupOperation"

#define SERIALIZER_BUFFER_DEFAULT_SIZE 128

// Position of the last byte of the first UUID 64-bit part in the old (non compact) serialization.
#define OLD_FORM_UUID_MARKER_LENGTH 10

/*
 * <pre>
 * Schema version 2
 *  Date: 2024/09/09
 * {
 *  "schemaId":"493e6d32-a023-455a-9952-c76162c319c9",
 *  "schemaVersion":"2",
 *
 *  "type":"record",
 *  "name":"GroupOperation",
 *  "namespace":"org.twinlife.schemas.conversation",
 *  "fields":
 *  [
 *   {"name":"groupTwincodeId", "type":"UUID"}
 *   {"name":"memberTwincodeId", "type":"UUID"}
 *   {"name":"permissions", "type":"long"}
 *   {"name":"publicKey", "type":"String"}
 *   {"name":"signedOffTwincodeId", "type":[null, "UUID"]}
 *   {"name":"signature", "type":"String"}
 *  ]
 * }
 * </pre>
 *
 * Schema version 1
 *
 * {
 *  "schemaId":"493e6d32-a023-455a-9952-c76162c319c9",
 *  "schemaVersion":"1",
 *
 *  "type":"record",
 *  "name":"GroupOperation",
 *  "namespace":"org.twinlife.schemas.conversation",
 *  "fields":
 *  [
 *   {"name":"groupTwincodeId", "type":"UUID"}
 *   {"name":"memberTwincodeId", "type":"UUID"}
 *   {"name":"permissions", "type":"long"}
 *  ]
 * }
 *
 * </pre>
 */

static NSUUID *GROUP_OPERATION_SCHEMA_ID = nil;

//
// Implementation: TLGroupOperationContent
//

@implementation TLGroupOperationContent

- (nonnull instancetype)initWithGroupTwincodeId:(nonnull NSUUID *)groupTwincodeId memberTwincodeId:(nonnull NSUUID *)memberTwincodeId permissions:(int64_t)permissions publicKey:(nullable NSString *)publicKey signedOffTwincodeId:(nullable NSUUID *)signedOffTwincodeId signature:(nullable NSString *)signature {
    DDLogVerbose(@"%@ initWithGroupTwincodeId: %@ memberTwincodeId: %@ permissions: %lld publicKey: %@ signedOffTwincodeId: %@ signature: %@", LOG_TAG, groupTwincodeId, memberTwincodeId, permissions, publicKey, signedOffTwincodeId, signature);

    self = [super init];
    if (self) {
        _groupTwincodeId = groupTwincodeId;
        _memberTwincodeId = memberTwincodeId;
        _permissions = permissions;
        _publicKey = publicKey;
        _signedOffTwincodeId = signedOffTwincodeId;
        _signature = signature;
    }
    return self;
}

@end

//
// Implementation: TLGroupOperation
//

@implementation TLGroupOperation

+ (void)initialize {
    
    GROUP_OPERATION_SCHEMA_ID = [[NSUUID alloc] initWithUUIDString:@"493e6d32-a023-455a-9952-c76162c319c9"];
}

+ (NSUUID *)SCHEMA_ID {
    
    return GROUP_OPERATION_SCHEMA_ID;
}

+ (int)SCHEMA_VERSION {
    
    return GROUP_OPERATION_SCHEMA_VERSION_1;
}

+ (nullable NSData *)serializeOperation:(nullable NSUUID *)groupTwincodeId memberTwincodeId:(nullable NSUUID *)memberTwincodeId permissions:(int64_t)permissions publicKey:(nullable NSString *)publicKey signedOffTwincodeId:(nullable NSUUID *)signedOffTwincodeId signature:(nullable NSString *)signature {
    
    if (!groupTwincodeId || !memberTwincodeId) {
        return nil;
    }

    // Use the compact encoder as on Android: the operation can be migrated between Android and iOS.
    NSMutableData *content = [[NSMutableData alloc] initWithCapacity:SERIALIZER_BUFFER_DEFAULT_SIZE];
    TLBinaryEncoder *encoder = [[TLBinaryCompactEncoder alloc] initWithData:content];

    [encoder writeInt:publicKey ? GROUP_OPERATION_SCHEMA_VERSION_2 : GROUP_OPERATION_SCHEMA_VERSION_1];
    [encoder writeUUID:groupTwincodeId];
    [encoder writeUUID:memberTwincodeId];
    [encoder writeLong:permissions];
    if (publicKey) {
        [encoder writeString:publicKey];
        [encoder writeOptionalUUID:signedOffTwincodeId];
        [encoder writeOptionalString:signature];
    }
    return content;
}

+ (nullable TLGroupOperationContent *)deserializeOperation:(nullable NSData *)content {
    DDLogVerbose(@"%@ deserializeOperation: %@", LOG_TAG, content);

    if (!content) {
        return nil;
    }

    // Before 2026/11, the content was serialized with the non compact encoder and we must still accept it.
    // The two forms only differ by the UUID encoding and one form can sometimes be decoded as the other
    // without error, so we first look at the group twincode which follows the schema version:
    // - old form: the UUID low 64-bit part is written first as a variable length integer.  The variant bits
    //   of an RFC 4122 UUID make it negative: it is always 10 bytes long, 9 bytes with the continuation
    //   bit followed by 0x01,
    // - compact form: the 10th byte is the UUID version byte and it cannot be 0x01.
    // The detected form is tried first and the other form is used when the content is not recognized.
    BOOL oldForm = NO;
    if (content.length > OLD_FORM_UUID_MARKER_LENGTH) {
        const uint8_t *bytes = (const uint8_t *)content.bytes;

        oldForm = bytes[OLD_FORM_UUID_MARKER_LENGTH] == 0x01;
        for (int i = 1; oldForm && i < OLD_FORM_UUID_MARKER_LENGTH; i++) {
            oldForm = (bytes[i] & 0x80) != 0;
        }
    }

    TLGroupOperationContent *result;
    if (oldForm) {
        result = [TLGroupOperation deserializeWithDecoder:[[TLBinaryDecoder alloc] initWithData:content]];
        if (!result) {
            result = [TLGroupOperation deserializeWithDecoder:[[TLBinaryCompactDecoder alloc] initWithData:content]];
        }
    } else {
        result = [TLGroupOperation deserializeWithDecoder:[[TLBinaryCompactDecoder alloc] initWithData:content]];
        if (!result) {
            result = [TLGroupOperation deserializeWithDecoder:[[TLBinaryDecoder alloc] initWithData:content]];
        }
    }
    return result;
}

/// Deserialize the operation content with the given decoder and return nil if the content is not valid for that decoder.
/// The content is accepted only when the schema version is known and the decoder has consumed every byte.
+ (nullable TLGroupOperationContent *)deserializeWithDecoder:(nonnull TLBinaryDecoder *)decoder {
    DDLogVerbose(@"%@ deserializeWithDecoder: %@", LOG_TAG, decoder);

    @try {
        int schemaVersion = [decoder readInt];
        if (schemaVersion != GROUP_OPERATION_SCHEMA_VERSION_1 && schemaVersion != GROUP_OPERATION_SCHEMA_VERSION_2) {
            return nil;
        }

        NSUUID *groupTwincodeId = [decoder readUUID];
        NSUUID *memberTwincodeId = [decoder readUUID];
        int64_t permissions = [decoder readLong];
        NSString *publicKey = nil;
        NSUUID *signedOffTwincodeId = nil;
        NSString *signature = nil;
        if (schemaVersion == GROUP_OPERATION_SCHEMA_VERSION_2) {
            publicKey = [decoder readString];
            signedOffTwincodeId = [decoder readOptionalUUID];
            signature = [decoder readOptionalString];
        }
        if (decoder.read != decoder.length || !groupTwincodeId || !memberTwincodeId) {
            return nil;
        }
        return [[TLGroupOperationContent alloc] initWithGroupTwincodeId:groupTwincodeId memberTwincodeId:memberTwincodeId permissions:permissions publicKey:publicKey signedOffTwincodeId:signedOffTwincodeId signature:signature];

    } @catch (NSException *exception) {
        return nil;
    }
}

- (instancetype)initWithConversation:(TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type invitationDescriptor:(TLInvitationDescriptor *)invitationDescriptor {
    
    self = [super initWithConversation:conversation type:type descriptor:invitationDescriptor];
    
    if (self) {
        _groupTwincodeId = invitationDescriptor.groupTwincodeId;
        _memberTwincodeId = invitationDescriptor.memberTwincodeId;
    }
    return self;
}

- (instancetype)initWithConversation:(TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type invitationDescriptor:(TLInvitationDescriptor *)invitationDescriptor groupTwincodeId:(NSUUID *)groupTwincodeId memberTwincodeId:(NSUUID *)memberTwincodeId {
    
    self = [super initWithConversation:conversation type:type descriptor:invitationDescriptor];
    
    if (self) {
        _groupTwincodeId = groupTwincodeId;
        _memberTwincodeId = memberTwincodeId;
    }
    return self;
}

- (instancetype)initWithConversation:(TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type groupTwincodeId:(NSUUID *)groupTwincodeId memberTwincodeId:(NSUUID *)memberTwincodeId {
    
    self = [super initWithConversation:conversation type:type descriptor:nil];
    
    if(self) {
        _groupTwincodeId = groupTwincodeId;
        _memberTwincodeId = memberTwincodeId;
    }
    return self;
}

- (nonnull instancetype)initWithId:(int64_t)id type:(TLConversationServiceOperationType)type conversationId:(nonnull TLDatabaseIdentifier *)conversationId creationDate:(int64_t)creationDate descriptorId:(int64_t)descriptorId groupTwincodeId:(NSUUID *)groupTwincodeId memberTwincodeId:(NSUUID *)memberTwincodeId {
    
    self = [super initWithId:id type:type conversationId:conversationId creationDate:creationDate descriptorId:descriptorId];
    if (self) {
        _groupTwincodeId = groupTwincodeId;
        _memberTwincodeId = memberTwincodeId;
    }
    return self;
}

- (NSString *)description {
    
    NSMutableString* string = [NSMutableString stringWithCapacity:1024];
    [string appendString:@"TLGroupOperation\n"];
    [self appendTo:string];
    return string;
}

@end
