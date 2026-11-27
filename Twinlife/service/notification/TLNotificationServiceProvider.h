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

#import "TLDatabaseServiceProvider.h"
#import "TLNotificationService.h"

//
// Interface: TLNotificationServiceProvider
//

@class TLFilter;
@class TLNotification;
@class TLNotificationServiceNotificationStat;
@class TLNotificationService;

@protocol TLNotificationServiceNotification;

//
// Protocol: TLNotificationServiceProviderObserver
//

/// The observer notified by the notification service provider.
@protocol TLNotificationServiceProviderObserver <TLDatabaseServiceObserver>

/// The notifications were deleted from the database.
- (void)notifyCanceledWithList:(nonnull NSArray<NSUUID *> *)list;

@end

@interface TLNotificationServiceProvider : TLDatabaseServiceProvider <TLDatabaseObjectFactory, TLNotificationsCleaner>

- (nonnull instancetype)initWithObserver:(nonnull id<TLNotificationServiceProviderObserver>)observer database:(nonnull TLDatabaseService *)database;

- (nonnull NSMutableArray<TLNotification *> *)listNotificationsWithFilter:(nonnull TLFilter *)filter maxDescriptors:(int)maxDescriptors;

- (nonnull NSMutableArray<TLNotification *> *)loadPendingNotifications:(nonnull id<TLRepositoryObject>)subject;

- (nullable TLNotification *)loadNotification:(nonnull NSUUID *)notificationId;

- (nonnull NSMutableDictionary<NSUUID *, TLNotificationServiceNotificationStat *> *)getNotificationStats;

- (nullable TLNotification *)createNotificationWithType:(TLNotificationType)type notificationId:(nonnull NSUUID *)notificationId subject:(nonnull id<TLRepositoryObject>)subject descriptorId:(nullable TLDescriptorId *)descriptorId annotatingUser:(nullable TLTwincodeOutbound *)annotatingUser annotation:(nullable TLDescriptorAnnotation *)annotation;

- (void)acknowledgeWithNotification:(nonnull TLNotification *)notification;

- (void)deleteWithSubject:(nonnull id<TLRepositoryObject>)subject;

@end
