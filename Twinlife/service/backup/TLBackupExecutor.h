/*
 *  Copyright (c) 2025 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLBackupServiceImpl.h"
#import "TLTwinlife.h"

@interface TLBackupExecutor : NSObject

- (nonnull instancetype)initWithBackupService:(nonnull TLBackupService *)backupService twinlife:(nonnull TLTwinlife *)twinlife password:(nonnull NSData *)password supportedSchemaIds:(nonnull NSArray<NSUUID *> *)supportedSchemaIds;

- (void)startBackup;

/// Delete the backup files left in the temporary directory by previous backups.  The file is not deleted
/// when the success screen is closed because an application the file was shared with may still have
/// to read it, so the cleanup happens at the next backup and at the next application start.
+ (void)deleteBackupFiles;

@end
