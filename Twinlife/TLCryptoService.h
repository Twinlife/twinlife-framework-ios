/*
 *  Copyright (c) 2024-2026 twinlife SA.
 *  SPDX-License-Identifier: AGPL-3.0-only
 *
 *  Contributors:
 *   Stephane Carrez (Stephane.Carrez@twin.life)
 */

#import "TLBaseService.h"
#import "TLTwincode.h"

@class TLTwincodeOutbound;
@class TLAttributeNameValue;
@class TLSdp;
@class TLSignatureInfoIQ;

#define TLCryptoServiceUseSecret1   0x01
#define TLCryptoServiceUseSecret2   0x02
#define TLCryptoServiceNewSecret1   0x10
#define TLCryptoServiceNewSecret2   0x20

//
// Interface: TLPublicKeyData
//

@interface TLPublicKeyData : NSObject

- (nonnull instancetype)initWithString:(nonnull NSString *)publicKey;

- (nonnull instancetype)initWithData:(nonnull NSData *)data;

- (nullable NSData *)publicKey;

- (BOOL)isEmpty;

@end

//
// Interface: TLVerifyResult
//

@interface TLVerifyResult : NSObject

@property (readonly, nonatomic) TLBaseServiceErrorCode errorCode;
@property (readonly, nonatomic, nullable) NSData *publicSigningKey;
@property (readonly, nonatomic, nullable) NSData *publicEncryptionKey;
@property (readonly, nonatomic, nullable) NSData *imageSha;

@end

//
// Interface: TLCipherResult
//

@interface TLCipherResult : NSObject

@property (readonly, nonatomic) TLBaseServiceErrorCode errorCode;
@property (readonly, nonatomic, nullable) NSData *data;
@property (readonly, nonatomic) int length;

@end

//
// Interface: TLDecipherResult
//

@interface TLDecipherResult : NSObject

@property (readonly, nonatomic) TLBaseServiceErrorCode errorCode;
@property (readonly, nonatomic, nullable) NSMutableArray<TLAttributeNameValue *> *attributes;
@property (readonly, nonatomic, nullable) NSUUID *peerTwincodeId;
@property (readonly, nonatomic, nullable) NSData *secretKey;
@property (readonly, nonatomic, nullable) NSString *publicKey;
@property (readonly, nonatomic) int keyIndex;
@property (readonly, nonatomic) TLTrustMethod trustMethod;

@end

//
// Protocol: TLSessionKeyPair
//

@protocol TLSessionKeyPair

@property (readonly, nonatomic, nonnull) NSUUID *sessionId;

- (int64_t)sequenceCount;

- (int64_t)nonceSequence;

- (int64_t)allocateNonce;

- (BOOL)needRenew;

- (nullable TLSdp *)encryptWithSdp:(nonnull TLSdp *)sdp errorCode:(nonnull TLBaseServiceErrorCode *)errorCode;

- (nullable TLSdp *)decryptWithSdp:(nonnull TLSdp *)sdp errorCode:(nonnull TLBaseServiceErrorCode *)errorCode;

/// Check if this session key pair is for the given twincode association.
- (BOOL)isAssociationWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound peerTwincodeOutbound:(nonnull TLTwincodeOutbound *)peerTwincodeOutbound;

@end

//
// Interface: TLCryptoServiceConfiguration
//

@interface TLCryptoServiceConfiguration : TLBaseServiceConfiguration

@end

//
// Interface: TLCryptoService
//

@interface TLCryptoService : TLBaseService

+ (nonnull NSString *)VERSION;

/// Get the public key encoded in Base64url associated with the twincode.
- (nullable NSString *)getPublicKeyWithTwincode:(nonnull TLTwincodeOutbound*)twincodeOutbound;

- (nullable TLPublicKeyData *)getRawPublicKeyWithTwincode:(nonnull TLTwincodeOutbound*)twincodeOutbound;

/// Sign the twincode attributes by using the twincode private key.
- (nullable NSData *)signWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound attributes:(nonnull NSMutableArray<TLAttributeNameValue *> *)attributes;

- (nullable NSData *)signContentRawWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound content:(nonnull NSData *)content;

/// Sign the content as is with the twincode Ed25519 private key: there is no version, no key identifier
/// prefix and no pre-hash.  The signature can be verified by standard Ed25519 verifiers (JWS RFC 8037).
- (nullable NSData *)signRawWithTwincode:(nonnull TLTwincodeOutbound *)twincodeOutbound content:(nonnull NSData *)content;

/// Verify the signature of the twincode attributes by using the public key encoded in Base64url
/// or by using the public key already associated with the twincodeOutbound object.
- (nonnull TLVerifyResult *)verifyWithPublicKey:(nonnull NSString *)publicKey twincodeId:(nonnull NSUUID *)twincodeId attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes signature:(nonnull NSData *)signature;

- (nonnull TLVerifyResult *)verifyWithTwincode:(nonnull TLTwincodeOutbound *)twincode attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes signature:(nonnull NSData *)signature;
 
- (TLBaseServiceErrorCode)verifyContentWithPublicKey:(nonnull TLPublicKeyData *)publicKey keyId:(nonnull NSUUID *)keyId content:(nonnull NSData *)content signature:(nonnull NSData *)signature;

/// Verify a pure Ed25519 signature of the content with the given public key.  This is the counterpart
/// of signRawWithTwincode:content:: the content is verified as is, without the version and key identifier
/// prefix used by verifyContentWithPublicKey:keyId:content:signature:.
- (TLBaseServiceErrorCode)verifyRawWithPublicKey:(nonnull TLPublicKeyData *)publicKey content:(nonnull NSData *)content signature:(nonnull NSData *)signature;

/// Encrypt by using the encryption keys defined for the `cipherTwincode` for a message to the
/// `targetTwincode`.  Give in the message the public keys used by the `senderTwincode`
/// (which can be the `cipherTwincode`).
- (nonnull TLCipherResult *)encryptWithTwincode:(nonnull TLTwincodeOutbound *)cipherTwincode senderTwincode:(nonnull TLTwincodeOutbound *)senderTwincode targetTwincode:(nonnull TLTwincodeOutbound *)targetTwincode options:(int)options attributes:(nonnull NSArray<TLAttributeNameValue *> *)attributes;

/// Decrypt and authenticate the message received by using the private key associated with the twincode.
- (nonnull TLDecipherResult *)decryptWithTwincode:(nonnull TLTwincodeOutbound *)receiverTwincode encrypted:(nonnull NSData *)encrypted;

@end
