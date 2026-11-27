/*
 *  Copyright (c) 2014-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Shiyi Gu (Shiyi.Gu@twinlife-systems.com)
 *   Christian Jacquemot (Christian.Jacquemot@twinlife-systems.com)
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 *   Romain Kolb (romain.kolb@skyrock.com)
 */

#import "TLBaseService.h"

@class TLAccountServiceSecuredConfiguration;

typedef enum {
    TLAccountServiceAuthenticationAuthorityUnregistered, // Account is not registered yet.
    TLAccountServiceAuthenticationAuthorityDevice,       // Using the device account model.
    TLAccountServiceAuthenticationAuthorityTwinlife,     // Using the user+password model (not used anymore/legacy).
    TLAccountServiceAuthenticationAuthorityDisabled,     // Account is disabled.
} TLAccountServiceAuthenticationAuthority;

typedef enum {
    // Feature is subscribed through Apple store.
    TLMerchantIdentificationTypeApple,

    // Feature is subscribe through Google store.
    TLMerchantIdentificationTypeGoogle,

    // Feature is subscribe through Huawei store.
    TLMerchantIdentificationTypeHuawei,

    // Feature is subscribe with an externa site.
    TLMerchantIdentificationTypeExternal,

    // Purchase is made by using some Kreds.
    TLMerchantIdentificationTypeKreds
} TLMerchantIdentificationType;

typedef NS_ENUM(NSUInteger, TLSubscriptionStatus) {
    TLSubscriptionStatusNone,
    TLSubscriptionStatusPending,
    TLSubscriptionStatusActive,
    TLSubscriptionStatusActiveAutoRenew,
    TLSubscriptionStatusCanceled,
    TLSubscriptionStatusExpired
};

//
// Interface: TLSubscriptionPlan
//

@interface TLSubscriptionPlan : NSObject

@property (readonly, nonnull) NSString *planId;
@property (readonly, nonnull) NSString *name;
@property (readonly) int64_t amount;
@property (readonly) int64_t amountUnit;
@property (readonly) int64_t noteClass;
@property (readonly) int64_t duration;

- (nonnull instancetype)initWithName:(nonnull NSString *)name planId:(nonnull NSString *)planId amount:(int64_t)amount amountUnit:(int64_t)amountUnit noteClass:(int64_t)noteClass duration:(int64_t)duration;

@end

//
// Interface: TLSubscription
//

@interface TLSubscription : NSObject

@property (readonly, nonnull) NSString *features;
@property (readonly, nullable) TLSubscriptionPlan *plan;
@property (readonly, nonnull) NSString *purchaseToken;
@property (readonly) TLSubscriptionStatus status;
@property (readonly) TLMerchantIdentificationType merchant;
@property (readonly) int64_t validationDate;
@property (readonly) int64_t expirationDate;
@property (readonly) int64_t terminationDate;

- (nonnull instancetype)initWithFeatures:(nonnull NSString *)features merchant:(TLMerchantIdentificationType)merchant status:(TLSubscriptionStatus)status plan:(nullable TLSubscriptionPlan *)plan purchaseToken:(nonnull NSString *)purchaseToken validationDate:(int64_t)validationDate expirationDate:(int64_t)expirationDate terminationDate:(int64_t)terminationDate;

@end

//
// Interface: TLAccountServiceConfiguration
//

@interface TLAccountServiceConfiguration : TLBaseServiceConfiguration

@property TLAccountServiceAuthenticationAuthority defaultAuthenticationAuthority;

@end

//
// Protocol: TLAccountServiceDelegate
//

@protocol TLAccountServiceDelegate <TLBaseServiceDelegate>
@optional

- (void)onSignIn;

- (void)onSignInErrorWithErrorCode:(TLBaseServiceErrorCode)errorCode;

- (void)onSignOut;

- (void)onCreateAccountWithRequestId:(int64_t)requestId;

- (void)onDeleteAccountWithRequestId:(int64_t)requestId;

@end

//
// Interface: TLAccountService
//

@interface TLAccountService:TLBaseService

+ (nonnull NSString *)VERSION;

- (TLAccountServiceAuthenticationAuthority)getAuthenticationAuthority;

- (BOOL)isReconnectable;

- (BOOL)isFeatureSubscribedWithName:(nonnull NSString *)name;

- (void)createAccountWithRequestId:(int64_t)requestId etoken:(nullable NSString *)etoken;

- (void)signOut;

- (void)deleteAccountWithRequestId:(int64_t)requestId;

/// Get the list of subscription plans available from the given merchant.
- (void)listSubscriptionPlansWithMerchant:(TLMerchantIdentificationType)merchant noteClass:(int64_t)noteClass withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, NSArray<TLSubscriptionPlan *> *_Nullable))block;

/// Get the current subscription plan.
- (void)getCurrentSubscriptionWithBlock:(nonnull void (^)(TLBaseServiceErrorCode status, TLSubscription *_Nullable))block;

/// Subscribe to the product with the given merchant.  If the subscription succeeds, we get the subscription instance.
- (void)subscribeFeatureWithMerchant:(TLMerchantIdentificationType)merchant purchaseProductId:(nonnull NSString *)purchaseProductId purchaseToken:(nonnull NSString *)purchaseToken purchaseOrderId:(nonnull NSString *)purchaseOrderId withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, TLSubscription *_Nullable))block;

- (void)cancelFeatureWithMerchant:(TLMerchantIdentificationType)merchant purchaseToken:(nonnull NSString *)purchaseToken purchaseOrderId:(nonnull NSString *)purchaseOrderId withBlock:(nonnull void (^)(TLBaseServiceErrorCode status, TLSubscription *_Nullable))block;

- (void)restoreAccountSecuredConfigurationWithAccountConfiguration:(nonnull TLAccountServiceSecuredConfiguration *)accountConfiguration restoreCount:(int)restoreCount;

- (void)restoreChallengeWithAccountConfiguration:(nonnull TLAccountServiceSecuredConfiguration *)accountConfiguration backupId:(nonnull NSUUID *)backupId withBlock:(nonnull void (^)(TLBaseServiceErrorCode status))block;

- (BOOL)isCurrentAccountWithAccountConfiguration:(nonnull TLAccountServiceSecuredConfiguration *)accountConfiguration;

- (void)commitRestoreWithBlock:(nonnull void (^)(TLBaseServiceErrorCode status, int incarnationCount))block;

- (void)rollbackRestoreWithBlock:(nonnull void (^)(TLBaseServiceErrorCode status, int incarnationCount))block;

@end
