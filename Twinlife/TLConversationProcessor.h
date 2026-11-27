/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

@class TLDatabaseIdentifier;
@class TLConversationImpl;
@class TLConversationConnection;
@class TLConversationServiceOperation;
@class TLDescriptor;
@class TLDescriptorId;
@class TLConversationServiceOperation;
@protocol TLConversation;

typedef void (^TLPeerConnectionBinaryPacketListener) (TLConversationConnection * _Nonnull, TLBinaryPacketIQ * _Nonnull iq);

/**
 * Conversation module that allows to extends the conversation framework.
 * The `TLConversationProcessor` gives access to specific methods to extend the conversation service by
 * adding specific dedicated descriptors and operations.
 */
@protocol TLConversationProcessor <NSObject>

/// Proceed with adding a list of operations associated with different conversations.
/// The operations are saved in a single SQL transaction for a serious performance improvement.
/// The operations are then given to the conversation scheduler.
- (void)addOperationsWithMap:(nonnull NSMapTable<TLConversationImpl *, NSObject *> *)pendingOperations;

/// Remove the operation and schedule the next execution if necessary for the associated conversation.
- (void)finishOperation:(nullable TLConversationServiceOperation *)operation connection:(nonnull TLConversationConnection *)connection;

/// Get the operation with the given request ID or nil if the operation was not found.
- (nullable TLConversationServiceOperation *)getOperationWithConversation:(nonnull TLConversationImpl *)conversation requestId:(int64_t)requestId;

/// Get the list of peer conversations to which a descriptor must be sent: for a group, when a `sendTo`
/// twincode is given keep only the conversation that matches the group member.
- (nonnull NSMutableArray<TLConversationImpl *> *)getConversations:(nonnull id<TLConversation>)conversation sendTo:(nullable NSUUID *)sendTo;

/// Create a new descriptor for the conversation.  The create block is called with the
/// assigned descriptor id, the conversation id and the new sequence id.  It must create the final
/// descriptor instance and populate it with values.  The block is called within a database
/// transaction.
- (nullable TLDescriptor *)createDescriptorWithConversation:(nonnull id<TLConversation>)conversation createBlock:(nonnull TLDescriptor * _Nullable (^)(int64_t descriptorId, int64_t conversationId, int64_t sequenceId))block;

/// Save the descriptor timestamps and notify the conversation service delegates about the update.
- (void)updateWithDescriptor:(nonnull TLDescriptor *)descriptor conversation:(nonnull TLConversationImpl *)conversationImpl;

/// Notify the conversation service delegates that the push operation of the descriptor was queued.
- (void)notifyPushDescriptorWithRequestId:(int64_t)requestId conversation:(nonnull id<TLConversation>)conversation descriptor:(nonnull TLDescriptor *)descriptor;

/// Save the descriptor received from the peer and notify the conversation service delegates if it is a new one.
- (void)popWithDescriptor:(nonnull TLDescriptor *)descriptor connection:(nonnull TLConversationConnection *)connection;

/// Get the device state that must be reported to the peer when we acknowledge a descriptor.
- (int)getDeviceStateWithConnection:(nonnull TLConversationConnection *)connection;

- (void)addPacketListener:(nonnull TLBinaryPacketIQSerializer *)serializer listener:(nonnull TLPeerConnectionBinaryPacketListener)listener;

@end

/**
 * Factory called by the conversation service when it loads an operation.  If the factory recognizes the
 * operation code, it must create the `Operation` instance with the given parameters.  The `OperationFactory`
 * must be implemented by the `TwinlifeModule` if it provides its own operations.
 */
@protocol TLConversationObjectFactory <NSObject>

- (nullable TLConversationServiceOperation *)createOperationWithCode:(int)code operationId:(int64_t)operationId conversationId:(nonnull TLDatabaseIdentifier *)conversationId creationDate:(int64_t)creationDate descriptorId:(int64_t)descriptorId content:(nullable NSData *)content;

- (nullable TLDescriptor *)createDescriptorWithCode:(int)code descriptorId:(nonnull TLDescriptorId *)descriptorId conversationId:(int64_t)conversationId sendTo:(nullable NSUUID *)sendTo replyTo:(nullable TLDescriptorId *)replyTo creationDate:(int64_t)creationDate sendDate:(int64_t)sendDate receiveDate:(int64_t)receiveDate readDate:(int64_t)readDate updateDate:(int64_t)updateDate peerDeleteDate:(int64_t)peerDeleteDate deleteDate:(int64_t)deleteDate expireTimeout:(int64_t)expireTimeout flags:(int)flags content:(nonnull NSString*)content value:(int64_t)value;

@end
