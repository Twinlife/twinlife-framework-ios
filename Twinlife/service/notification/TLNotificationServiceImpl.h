/*
 *  Copyright (c) 2017-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Chedi Baccari (Chedi.Baccari@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLNotificationService.h"
#import "TLBaseServiceImpl.h"
#import "TLNotificationServiceProvider.h"

//
// Interface: TLNotification ()
//

@interface TLNotification ()

@property (readonly, nonnull) TLDatabaseIdentifier *databaseId;
@property int flags;

- (nonnull instancetype)initWithIdentifier:(nonnull TLDatabaseIdentifier *)identifier notificationType:(TLNotificationType)notificationType uuid:(nonnull NSUUID *)uuid subject:(nonnull id<TLRepositoryObject>)subject creationDate:(int64_t)creationDate descriptorId:(nullable TLDescriptorId *)descriptorId flags:(int)flags userTwincode:(nullable TLTwincodeOutbound *)userTwincode annotationType:(TLDescriptorAnnotationType)annotationType annotationValue:(int)annotationValue;

@end

//
// Interface: TLNotificationService ()
//

@interface TLNotificationService ()<TLNotificationServiceProviderObserver>

@property (readonly, nonnull) TLNotificationServiceProvider *serviceProvider;

@end
