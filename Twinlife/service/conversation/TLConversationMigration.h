/*
 *  Copyright (c) 2023-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLDatabaseService.h"

@class TLSerializerFactory;
@class TLConversationFactory;

//
// Interface: TLConversationMigration
//

@interface TLConversationMigration : NSObject

- (nonnull instancetype)initWithSerializerFactory:(nonnull TLSerializerFactory *)serializerFactory database:(nonnull TLDatabaseService *)database conversationFactory:(nonnull TLConversationFactory *)conversationFactory;

- (void)upgradeWithTransaction:(nonnull TLTransaction *)transaction oldVersion:(int)oldVersion newVersion:(int)newVersion;

@end
