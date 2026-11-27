/*
 *  Copyright (c) 2026 twinlife SA.
 *
 *  All Rights Reserved.
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBaseService.h"

/**
 * A result object that holds either a value or an error code.
 */
@interface TLResult<T> : NSObject

@property (readonly) TLBaseServiceErrorCode errorCode;
@property (readonly, nullable) T value;

- (nonnull instancetype)initWithErrorCode:(TLBaseServiceErrorCode)errorCode;

- (nonnull instancetype)initWithValue:(nonnull T)value;

- (nonnull instancetype)initWithErrorCode:(TLBaseServiceErrorCode)errorCode value:(nullable T)value;

+ (nonnull TLResult<T> *)resultWithErrorCode:(TLBaseServiceErrorCode)errorCode;

+ (nonnull TLResult<T> *)resultWithValue:(nonnull T)value;

@end
