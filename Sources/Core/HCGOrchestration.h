#import <Foundation/Foundation.h>
#import "HCGCommandMode.h"

NS_ASSUME_NONNULL_BEGIN

// HCG Nexus orchestration foundation (docs/ORCHESTRATION.md).
//
// Roles: Nexus is the interface and system-access layer; FR33D0M the intelligent command hub; HCG Server the ecosystem
// link and orchestration backbone; HCG AI the intelligence layer. This file holds the shared, host-tested logic that the
// App Mode and the Unleashed (SpringBoard) Mode both use, so the UI stays coherent while capabilities differ:
//
//   * Environment capabilities: what this build can really do, with the reason when it cannot.
//   * Component states for FR33D0M, HCG AI and the tweak's HCG Server link. A state comes only from evidence an adapter
//     reported; with no evidence the component is Offline / Not connected / Not paired, never "Connected".
//   * The command gate: how a command arriving from outside (HCG Server, FR33D0M) is judged. Default deny; only
//     navigation-class commands can ever be accepted; every accepted command still needs the owner's approval in the
//     Nexus panel; nothing is executed by this code.

#pragma mark Environment

typedef NS_ENUM(NSInteger, HCGNexusEnvironment) {
    HCGNexusEnvironmentApp = 0,        // sandboxed iOS app (App Mode)
    HCGNexusEnvironmentUnleashed = 1,  // jailbreak tweak in SpringBoard (Unleashed Mode)
    HCGNexusEnvironmentSettings = 2,   // jailbreak package, Settings › HCG Nexus
    HCGNexusEnvironmentPreview = 3,    // preview harness (simulation)
};

@interface HCGEnvironmentCapability : NSObject {
    NSString *_identifier;
    NSString *_title;
    BOOL _available;
    NSString *_detail;
    NSString *_state;
}
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) BOOL available;
@property (nonatomic, copy) NSString *state;    // "available", "planned" (groundwork exists), "unavailable" (not in this environment)
@property (nonatomic, copy) NSString *detail;   // what it does here, or why not ("Requires the jailbreak package")
@end

#pragma mark Components

typedef NS_ENUM(NSInteger, HCGFreedomState) {
    HCGFreedomStateOffline = 0,    // no FR33D0M interface reachable (the default)
    HCGFreedomStateAvailable = 1,  // FR33D0M answered and is idle
    HCGFreedomStateConnected = 2,  // a session with FR33D0M is open
    HCGFreedomStateListening = 3,  // FR33D0M reports it is listening for a command
    HCGFreedomStateBusy = 4,       // FR33D0M reports it is working
    HCGFreedomStateError = 5,      // FR33D0M reported an error, or its report was invalid
};

typedef NS_ENUM(NSInteger, HCGAIState) {
    HCGAIStateNotConnected = 0,    // no gateway contract or client (the default)
    HCGAIStateConfigured = 1,      // client and gateway known; no successful exchange yet
    HCGAIStateConnected = 2,       // an authenticated exchange succeeded recently
    HCGAIStateLimited = 3,         // reachable, but only part of the service is allowed or working
    HCGAIStateError = 4,           // the last exchange failed
};

typedef NS_ENUM(NSInteger, HCGServerLinkState) {
    HCGServerLinkStateNotPaired = 0,         // no pairing (the default)
    HCGServerLinkStateAwaitingApproval = 1,  // pairing requested; the owner has not approved it on HCG Server
    HCGServerLinkStatePaired = 2,            // approved; no recent signed exchange
    HCGServerLinkStateConnected = 3,         // a signed exchange succeeded recently
    HCGServerLinkStateUnreachable = 4,       // paired, last exchange failed
    HCGServerLinkStateRevoked = 5,           // the pairing was revoked or ended: pair again
};

// An action a component may offer. Shown either way; only `available` ones can be tapped.
@interface HCGOrchestrationAction : NSObject {
    NSString *_identifier;
    NSString *_title;
    NSString *_symbolName;
    BOOL _available;
    NSString *_reason;
}
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic) BOOL available;
@property (nonatomic, copy) NSString *reason;   // why it is not available, or what it does
@end

// What Command Mode shows for one component.
@interface HCGComponentStatus : NSObject {
    NSString *_name;
    NSInteger _state;
    NSString *_stateTitle;
    NSString *_detail;
    NSString *_lastActivity;
    NSArray *_actions;
    BOOL _evidenceBacked;
    HCGStatusColorRole _colorRole;
}
@property (nonatomic, copy) NSString *name;
@property (nonatomic) NSInteger state;                 // HCGFreedomState / HCGAIState / HCGServerLinkState
@property (nonatomic, copy) NSString *stateTitle;      // "Offline", "Not connected", "Awaiting approval"
@property (nonatomic, copy) NSString *detail;          // the evidence, or why there is none
@property (nonatomic, copy, nullable) NSString *lastActivity; // "Last action: … (10:41)" when reported
@property (nonatomic, copy) NSArray<HCGOrchestrationAction *> *actions;
@property (nonatomic) BOOL evidenceBacked;             // NO: no adapter reported anything (groundwork state)
@property (nonatomic) HCGStatusColorRole colorRole;    // Positive only for a fresh live state; Muted when nothing is known
@property (nonatomic, readonly) BOOL isLive;           // colorRole == Positive
@end

FOUNDATION_EXPORT const NSTimeInterval HCGComponentReportFreshInterval; // 120 s: older reports count as Offline / stale

#pragma mark Command gate

typedef NS_ENUM(NSInteger, HCGCommandDecision) {
    HCGCommandDecisionRefused = 0,              // never runs; the reason is recorded
    HCGCommandDecisionNeedsOwnerApproval = 1,   // may run only after the owner approves it in the Nexus panel
};

@interface HCGCommandVerdict : NSObject {
    HCGCommandDecision _decision;
    NSString *_reason;
    NSString *_summary;
}
@property (nonatomic) HCGCommandDecision decision;
@property (nonatomic, copy) NSString *reason;    // why refused, or what approval is asked for
@property (nonatomic, copy) NSString *summary;   // safe one-line description (no parameters echoed back)
@end

@interface HCGOrchestration : NSObject

+ (NSString *)nameForEnvironment:(HCGNexusEnvironment)environment; // "App Mode", "Unleashed Mode", …
// The capability matrix (system-wide surface, installed-product visibility, HCG Server link from the tweak, local
// product interfaces, FR33D0M, HCG AI, …) for an environment.
+ (NSArray<HCGEnvironmentCapability *> *)capabilitiesForEnvironment:(HCGNexusEnvironment)environment;

// `report` is what an adapter read from the component ({state, at (epoch seconds), detail, lastAction, lastResponse}),
// or nil when no adapter is connected. Unknown or missing state, a report from the future or older than
// HCGComponentReportFreshInterval never becomes a "live" state.
+ (HCGComponentStatus *)freedomStatusWithReport:(nullable NSDictionary *)report environment:(HCGNexusEnvironment)environment now:(NSDate *)now;
// `configuration` {clientConfigured, gatewayContract} and `lastExchange` {ok, at, detail, limited} as recorded; nil when none.
+ (HCGComponentStatus *)aiStatusWithConfiguration:(nullable NSDictionary *)configuration lastExchange:(nullable NSDictionary *)lastExchange
                                       environment:(HCGNexusEnvironment)environment now:(NSDate *)now;
// `link` {state, at, serverName, localDevelopment, detail} as reported by the HCG Device Link client of this build; nil
// when this build has none (today: the tweak).
+ (HCGComponentStatus *)serverLinkStatusWithReport:(nullable NSDictionary *)link environment:(HCGNexusEnvironment)environment now:(NSDate *)now;

// Command Mode's ecosystem health line, from the integration rows and the component cards:
// {connected, ready, attention, inactive} counts and `text` ("2 connected · 1 ready to open · 4 not connected").
// "connected" counts only Connected rows and live components; "ready" apps Nexus can open; "attention" Caution or
// Critical states (signed out, disconnected, awaiting approval, errors).
+ (NSDictionary *)healthSummaryWithDisplays:(NSArray<HCGStatusDisplay *> *)displays components:(NSArray<HCGComponentStatus *> *)components;

+ (NSString *)titleForFreedomState:(HCGFreedomState)state;
+ (NSString *)titleForAIState:(HCGAIState)state;
+ (NSString *)titleForServerLinkState:(HCGServerLinkState)state;

// Judges an action request that arrived over HCG Device Link. The envelope is HCG Device Link's action request
// (HCGDeviceLink/Models.swift): {actionId (UUID), type, target (the receiving installation), parameters, createdAt,
// expiresAt (RFC 3339), requiredPermission ("link.actions.request")}. HCG Server keeps action execution disabled;
// this gate is Nexus's side, ready for when it is enabled.
// Default deny. Accepted only: a type in +acceptableCommandKinds, addressed to this installation, from a Connected
// link, not expired, at most 5 minutes' lifetime, a UUID not seen before, and parameters Nexus understands. Even then
// the verdict is NeedsOwnerApproval: the owner approves in the Nexus panel. Nothing is executed by this code.
+ (HCGCommandVerdict *)verdictForCommand:(nullable NSDictionary *)command
                         installationID:(nullable NSString *)installationID
                              linkState:(HCGServerLinkState)link
                             seenNonces:(nullable NSSet<NSString *> *)seenNonces
                                    now:(NSDate *)now;
// Navigation-class types Nexus proposes (nexus.open, nexus.open-product, nexus.show-status). HCG Server defines none yet.
+ (NSArray<NSString *> *)acceptableCommandKinds;
// RFC 3339 / Go time.Time JSON ("2026-12-03T10:00:00.123Z", "+01:00" offsets); nil when invalid.
+ (nullable NSDate *)dateFromRFC3339:(nullable NSString *)text;

// The capability part of a Device Link pairing / heartbeat for this environment, in HCG Device Link's LinkCapability shape:
// [{id, state, reason}], state "available" or "unavailable" (groundwork is "unavailable" with reason "Planned: …").
// Plus `variant` ("vanilla" for the app, "unleashed" for the tweak), as HCG Server accepts. Identity (installation key,
// app ID) stays HCG Device Link's; no client ID is invented here. Nothing claims a capability the environment lacks,
// and HCG Server never grants anything because of an advertisement.
+ (NSDictionary *)capabilityAdvertisementForEnvironment:(HCGNexusEnvironment)environment version:(NSString *)version;

@end

NS_ASSUME_NONNULL_END
