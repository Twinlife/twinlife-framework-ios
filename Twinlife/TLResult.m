/*
 *  Copyright (c) 2026 twinlife SA.
 *
 *  All Rights Reserved.
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLResult.h"

@implementation TLResult

- (nonnull instancetype)initWithErrorCode:(TLBaseServiceErrorCode)errorCode {
    return [self initWithErrorCode:errorCode value:nil];
}

- (nonnull instancetype)initWithValue:(nonnull id)value {
    return [self initWithErrorCode:TLBaseServiceErrorCodeSuccess value:value];
}

- (nonnull instancetype)initWithErrorCode:(TLBaseServiceErrorCode)errorCode value:(nullable id)value {
    self = [super init];
    if (self) {
        _errorCode = errorCode;
        _value = value;
    }
    return self;
}

+ (nonnull TLResult *)resultWithErrorCode:(TLBaseServiceErrorCode)errorCode {
    return [[TLResult alloc] initWithErrorCode:errorCode];
}

+ (nonnull TLResult *)resultWithValue:(nonnull id)value {
    return [[TLResult alloc] initWithValue:value];
}

@end
