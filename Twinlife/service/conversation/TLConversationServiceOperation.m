/*
 *  Copyright (c) 2016-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLConversationServiceOperation.h"
#import "TLConversationService.h"

#import "TLConversationImpl.h"
#import "TLConversationServiceImpl.h"
#import "TLConversationConnection.h"

//
// Implementation: TLConversationServiceOperation
//

@implementation TLConversationServiceOperation

+ (int64_t)NO_REQUEST_ID {
    
    return OPERATION_NO_REQUEST_ID;
}

- (instancetype)initWithConversation:(nonnull TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type descriptor:(nullable TLDescriptor *)descriptor {
    
    self = [super init];
    if (self) {
        _id = 0;
        _type = type;
        _descriptor = descriptor ? descriptor.descriptorId.id : 0;
        _conversationId = conversation.identifier;
        _timestamp = [[NSDate date] timeIntervalSince1970] * 1000;
        _requestId = OPERATION_NO_REQUEST_ID;
    }
    return self;
}

- (instancetype)initWithConversationId:(nonnull TLDatabaseIdentifier *)conversationId type:(TLConversationServiceOperationType)type descriptor:(nullable TLDescriptor *)descriptor {
    
    self = [super init];
    if (self) {
        _id = 0;
        _type = type;
        _descriptor = descriptor ? descriptor.descriptorId.id : 0;
        _conversationId = conversationId;
        _timestamp = [[NSDate date] timeIntervalSince1970] * 1000;
        _requestId = OPERATION_NO_REQUEST_ID;
    }
    return self;
}

- (nonnull instancetype)initWithConversation:(nonnull TLConversationImpl *)conversation type:(TLConversationServiceOperationType)type descriptorId:(int64_t)descriptorId {
    
    self = [super init];
    if (self) {
        _id = 0;
        _type = type;
        _descriptor = descriptorId;
        _conversationId = conversation.identifier;
        _timestamp = [[NSDate date] timeIntervalSince1970] * 1000;
        _requestId = OPERATION_NO_REQUEST_ID;
    }
    return self;
}

- (nonnull instancetype)initWithId:(int64_t)id type:(TLConversationServiceOperationType)type conversationId:(nonnull TLDatabaseIdentifier *)conversationId creationDate:(int64_t)creationDate descriptorId:(int64_t)descriptorId {

    self = [super init];
    if (self) {
        _id = id;
        _conversationId = conversationId;
        _type = type;
        _timestamp = creationDate;
        _descriptor = descriptorId;
        _requestId = OPERATION_NO_REQUEST_ID;
    }
    return self;
}

- (TLConversationServiceOperationRank)getRank {

    switch (self.type) {
        case TLConversationServiceOperationTypeInvokeJoinGroup:
        case TLConversationServiceOperationTypeInvokeLeaveGroup:
        case TLConversationServiceOperationTypeInvokeAddMember:
        case TLConversationServiceOperationTypeInvokeRosterRemove:
            return TLConversationServiceOperationRankInvoke;

        case TLConversationServiceOperationTypeSynchronizeConversation:
            return TLConversationServiceOperationRankSynchronize;

        case TLConversationServiceOperationTypePushFile:
            return TLConversationServiceOperationRankFiles;

        default:
            return TLConversationServiceOperationRankMessages;
    }
}

- (int)operationCode {

    // Use a fix mapping to make sure we don't rely on the Enum order.
    switch (self.type) {
        case TLConversationServiceOperationTypeResetConversation:
            return 0;
        case TLConversationServiceOperationTypeSynchronizeConversation:
            return 1;
        case TLConversationServiceOperationTypePushObject:
            return 2;
        case TLConversationServiceOperationTypePushTransientObject:
            return 3;
        case TLConversationServiceOperationTypePushFile:
            return 4;
        case TLConversationServiceOperationTypeUpdateDescriptorTimestamp:
            return 5;
        case TLConversationServiceOperationTypeInviteGroup:
            return 6;
        case TLConversationServiceOperationTypeWithdrawInviteGroup:
            return 7;
        case TLConversationServiceOperationTypeJoinGroup:
            return 8;
        case TLConversationServiceOperationTypeLeaveGroup:
            return 9;
        case TLConversationServiceOperationTypeUpdateGroupMember:
            return 10;
        case TLConversationServiceOperationTypePushGeolocation:
            return 11;
        case TLConversationServiceOperationTypePushTwincode:
            return 12;
        case TLConversationServiceOperationTypePushCommand:
            return 13;
        case TLConversationServiceOperationTypeUpdateAnnotations:
            return 14;
        case TLConversationServiceOperationTypeInvokeJoinGroup: // Added 2024-09-09
            return 15;
        case TLConversationServiceOperationTypeInvokeLeaveGroup:
            return 16;
        case TLConversationServiceOperationTypeInvokeAddMember:
            return 17;
        case TLConversationServiceOperationTypeUpdateObject: // Added 2025-05-21
            return 18;
        case TLConversationServiceOperationTypePushPoll:
            return 19;
        case TLConversationServiceOperationTypeInvokeRosterRemove: // Added 2026-04-09
            return 20;
        case TLConversationServiceOperationTypePushContactShare: // Added 2026-07-10
            return 21;
        case TLConversationServiceOperationTypeAnswerContactShare: // Added 2026-07-10
            return 22;
        case TLConversationServiceOperationTypePluginOperation: // Added 2026-10-06
            return 23;
    }
    return 0;
}

- (NSComparisonResult)compareWithOperation:(nonnull TLConversationServiceOperation *)operation {

    // Order the operations according to their rank: invoke first, then synchronize, messages and files.
    TLConversationServiceOperationRank rank1 = [self getRank];
    TLConversationServiceOperationRank rank2 = [operation getRank];
    if (rank1 != rank2) {
        return rank1 < rank2 ? NSOrderedAscending : NSOrderedDescending;
    }

    // Order by operation id when ranks are identical.
    if (self.id == operation.id) {
        return NSOrderedSame;
    }
    return self.id < operation.id ? NSOrderedAscending : NSOrderedDescending;
}

- (void)updateWithRequestId:(int64_t)requestId {
    
    self.requestId = requestId;
}

- (nullable NSData *)serialize {
    
    return nil;
}

- (BOOL)canExecuteWithConversation:(nonnull TLConversationImpl *)conversation {
    
    return self.requestId == OPERATION_NO_REQUEST_ID
    && (self.type >= TLConversationServiceOperationTypeInvokeJoinGroup
        || [conversation isOpened]);
}

- (BOOL)isInvokeTwincode {
    
    return self.type >= TLConversationServiceOperationTypeInvokeJoinGroup;
}

- (TLBaseServiceErrorCode)executeWithConnection:(nonnull TLConversationConnection *)connection {
    
    return TLBaseServiceErrorCodeSuccess;
}

- (TLBaseServiceErrorCode)executeInvokeWithConversation:(nonnull TLConversationImpl *)conversationImpl conversationService:(nonnull TLConversationService *)conversationService {
    
    return TLBaseServiceErrorCodeSuccess;
}

- (BOOL)expireWithDescriptor:(nonnull TLDescriptor *)descriptor {

    return NO;
}

- (void)appendTo:(NSMutableString*)string {
    
    [string appendFormat:@" id:             %lld\n", self.id];
    [string appendFormat:@" type:           %u\n", self.type];
    [string appendFormat:@" conversationId: %@\n", self.conversationId];
    [string appendFormat:@" timestamp:      %lld\n", self.timestamp];
    [string appendFormat:@" requestId:      %lld\n", self.requestId];
    [string appendFormat:@" descriptor:     %lld\n", self.descriptor];
}

- (NSString *)description {
    
    NSMutableString* string = [NSMutableString stringWithCapacity:1024];
    [string appendString:@"TLConversationServiceOperation\n"];
    [self appendTo:string];
    return string;
}

@end
