/*
 *  Copyright (c) 2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */


/**
 * Module that allows to extend the twinlife framework.  Design principles:
 * - minimize the exposition of internal data structures and operations,
 * - allow the module to access the database so that it can create its own
 *   database tables and when we migrate from one device to another the module
 *   specific tables are also migrated,
 * - allow to receive and send specific IQs to the signaling server, only the inherited
 *   class are allowed to make such interaction.
 * Several methods are protected to reduce the exposition.
 */

@class TLServerConnection;
@class TLDatabaseService;
@class TLTwinlife;
@class TLBinaryPacketIQ;
@class TLBinaryErrorPacketIQ;
@protocol TLConversationProcessor;

//
// TLTwinlifeModule
//

@interface TLTwinlifeModule : NSObject

@property (nonnull, readonly) NSString *name;
@property (nonnull, readonly) NSString *version;

- (nonnull instancetype)initWithName:(nonnull NSString *)name version:(nonnull NSString *)version;

- (void)initializeWithTwinlife:(nonnull TLTwinlife *)twinlife database:(nonnull TLDatabaseService *)database  __attribute__((objc_requires_super));

- (void)onTwinlifeReady __attribute__((objc_requires_super));

- (void)onTwinlifeOnline __attribute__((objc_requires_super));

- (void)onTwinlifeOffline __attribute__((objc_requires_super));

- (void)onTwinlifeResume __attribute__((objc_requires_super));

- (void)onTwinlifeSuspend __attribute__((objc_requires_super));

/// Get the conversation processor that allows the module to extend the conversation service
/// with its own descriptors and operations (available after the module initialization).
- (nullable id<TLConversationProcessor>)conversationProcessor;

/// Send binary IQ with a timeout.
- (void)sendBinaryIQ:(nonnull TLBinaryPacketIQ *)iq timeout:(NSTimeInterval)timeout;

/// Send a response binary IQ to acknowledge an IQ received from the server.
- (void)sendResponseIQ:(nonnull TLBinaryPacketIQ *)iq;

/// Setup a timeout for the given request Id.
- (void)packetTimeout:(int64_t)requestId timeout:(NSTimeInterval)timeout;

/// Acknowledge the recept of the response IQ associated with a sendIQ message.
- (void)receivedBinaryIQ:(nonnull TLBinaryPacketIQ *)iq;

- (void)onErrorWithErrorPacket:(nonnull TLBinaryErrorPacketIQ *)errorPacketIQ;

#ifdef TWINLIFE_VERSION
// Internal method
- (BOOL)activate:(nonnull TLServerConnection *)stream;
#endif

@end
