#import "HCGOrchestration.h"
#import "HCGRegistry.h"
#include <time.h>
#include <stdio.h>
#include <string.h>

const NSTimeInterval HCGComponentReportFreshInterval = 120;

@implementation HCGEnvironmentCapability
@synthesize identifier = _identifier, title = _title, available = _available, detail = _detail, state = _state;
@end

@implementation HCGOrchestrationAction
@synthesize identifier = _identifier, title = _title, symbolName = _symbolName, available = _available, reason = _reason;
@end

@implementation HCGComponentStatus
@synthesize name = _name, state = _state, stateTitle = _stateTitle, detail = _detail, lastActivity = _lastActivity,
            actions = _actions, evidenceBacked = _evidenceBacked, colorRole = _colorRole;
- (BOOL)isLive {
    return _colorRole == HCGStatusColorRolePositive;
}
@end

@implementation HCGCommandVerdict
@synthesize decision = _decision, reason = _reason, summary = _summary;
@end

static NSString *Text(id value, NSUInteger limit) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSString *s = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length) return nil;
    // No links or parameters from a report are ever shown.
    if ([s rangeOfString:@"://"].location != NSNotFound) return nil;
    return s.length > limit ? [[s substringToIndex:limit] stringByAppendingString:@"…"] : s;
}

static NSString *Clock(NSDate *date) {
    time_t t = (time_t)[date timeIntervalSince1970];
    struct tm tm;
    gmtime_r(&t, &tm);
    return [NSString stringWithFormat:@"%02d:%02d UTC", tm.tm_hour, tm.tm_min];
}

static HCGEnvironmentCapability *Capability(NSString *identifier, NSString *title, NSString *state, NSString *detail) {
    HCGEnvironmentCapability *c = [[HCGEnvironmentCapability alloc] init];
    c.identifier = identifier;
    c.title = title;
    c.state = state;
    c.available = [state isEqualToString:@"available"];
    c.detail = detail;
    return c;
}

static HCGOrchestrationAction *Action(NSString *identifier, NSString *title, NSString *symbol, BOOL available, NSString *reason) {
    HCGOrchestrationAction *a = [[HCGOrchestrationAction alloc] init];
    a.identifier = identifier;
    a.title = title;
    a.symbolName = symbol;
    a.available = available;
    a.reason = reason;
    return a;
}

// A report's time, or nil when missing, from the future (more than 60 s) or stale.
static NSDate *FreshTime(NSDictionary *report, NSDate *now, BOOL *stale) {
    id at = [report objectForKey:@"at"];
    if (stale) *stale = NO;
    if (![at isKindOfClass:[NSNumber class]]) return nil;
    NSDate *t = [NSDate dateWithTimeIntervalSince1970:[at doubleValue]];
    NSTimeInterval age = [now timeIntervalSinceDate:t];
    if (age < -60) return nil;
    if (age > HCGComponentReportFreshInterval && stale) *stale = YES;
    return t;
}

@implementation HCGOrchestration

+ (NSString *)nameForEnvironment:(HCGNexusEnvironment)environment {
    switch (environment) {
        case HCGNexusEnvironmentApp: return @"App Mode";
        case HCGNexusEnvironmentUnleashed: return @"Unleashed Mode";
        case HCGNexusEnvironmentSettings: return @"Settings";
        case HCGNexusEnvironmentPreview: return @"Preview (simulation)";
    }
    return @"Unknown";
}

+ (NSArray *)capabilitiesForEnvironment:(HCGNexusEnvironment)environment {
    BOOL tweak = environment == HCGNexusEnvironmentUnleashed;
    BOOL jailbreak = tweak || environment == HCGNexusEnvironmentSettings;
    BOOL app = environment == HCGNexusEnvironmentApp;
    NSMutableArray *out = [NSMutableArray array];
    [out addObject:Capability(@"system-surface", @"System-wide command surface",
                              tweak ? @"available" : @"unavailable",
                              tweak ? @"The panel and Command Mode open over any app and the Home Screen."
                                    : @"Requires the jailbreak package: this build runs only inside its own window.")];
    [out addObject:Capability(@"installed-products", @"Installed HCG products and versions",
                              jailbreak ? @"available" : @"unavailable",
                              jailbreak ? @"Read-only from dpkg and LaunchServices." : @"iOS keeps other apps private here: shown as Unable to check.")];
    [out addObject:Capability(@"product-interfaces", @"Product-owned interfaces on this iPhone",
                              tweak ? @"available" : @"unavailable",
                              tweak ? @"HCG Halo's border switch and products' own status records." : @"Requires the jailbreak package.")];
    [out addObject:Capability(@"open-apps", @"Open apps and their screens",
                              jailbreak ? @"available" : (app ? @"available" : @"unavailable"),
                              jailbreak ? @"By bundle identifier and the products' own links." : (app ? @"Only through links iOS lets this app open." : @"Simulated."))];
    [out addObject:Capability(@"server-link", @"HCG Server (HCG Device Link)",
                              app ? @"available" : (tweak ? @"planned" : @"unavailable"),
                              app ? @"Connected Devices: owner-approved pairing and signed requests."
                                  : (tweak ? @"Groundwork: identity, capability advertisement and the command gate are ready; the tweak's Device Link client is not built yet."
                                           : @"Not in this build."))];
    [out addObject:Capability(@"server-commands", @"Commands from HCG Server",
                              @"planned",
                              @"Never executed automatically: navigation-only commands, each approved by the owner in the panel.")];
    [out addObject:Capability(@"freedom", @"FR33D0M command hub", @"planned", @"Groundwork: states and actions are ready. FR33D0M exposes no interface to HCG Nexus yet; the planned route is through HCG Server.")];
    [out addObject:Capability(@"hcg-ai", @"HCG AI", @"planned", @"Groundwork: states and actions are ready; HCG AI publishes no integration contract for other apps yet.")];
    [out addObject:Capability(@"public-reads", @"Public HCG services (News, Store, central registry)",
                              environment == HCGNexusEnvironmentPreview ? @"unavailable" : @"available",
                              environment == HCGNexusEnvironmentPreview ? @"The preview harness makes no network requests." : @"Read-only, only when you tap Check now or Update.")];
    return out;
}

+ (NSString *)titleForFreedomState:(HCGFreedomState)state {
    switch (state) {
        case HCGFreedomStateOffline: return @"Offline";
        case HCGFreedomStateAvailable: return @"Available";
        case HCGFreedomStateConnected: return @"Connected";
        case HCGFreedomStateListening: return @"Listening";
        case HCGFreedomStateBusy: return @"Busy";
        case HCGFreedomStateError: return @"Error";
    }
    return @"Offline";
}

+ (NSString *)titleForAIState:(HCGAIState)state {
    switch (state) {
        case HCGAIStateNotConnected: return @"Not connected";
        case HCGAIStateConfigured: return @"Configured";
        case HCGAIStateConnected: return @"Connected";
        case HCGAIStateLimited: return @"Limited";
        case HCGAIStateError: return @"Error";
    }
    return @"Not connected";
}

+ (NSString *)titleForServerLinkState:(HCGServerLinkState)state {
    switch (state) {
        case HCGServerLinkStateNotPaired: return @"Not paired";
        case HCGServerLinkStateAwaitingApproval: return @"Awaiting approval";
        case HCGServerLinkStatePaired: return @"Paired";
        case HCGServerLinkStateConnected: return @"Connected";
        case HCGServerLinkStateUnreachable: return @"Unreachable";
        case HCGServerLinkStateRevoked: return @"Revoked";
    }
    return @"Not paired";
}

+ (HCGComponentStatus *)freedomStatusWithReport:(NSDictionary *)report environment:(HCGNexusEnvironment)environment now:(NSDate *)now {
    HCGComponentStatus *s = [[HCGComponentStatus alloc] init];
    s.name = @"FR33D0M";
    s.state = HCGFreedomStateOffline;
    s.detail = @"FR33D0M exposes no interface to HCG Nexus yet. Planned route: both pair with your HCG Server (HCG Device Link).";
    BOOL live = NO;
    if ([report isKindOfClass:[NSDictionary class]]) {
        BOOL stale = NO;
        NSDate *at = FreshTime(report, now, &stale);
        NSString *state = Text([report objectForKey:@"state"], 20);
        NSArray *states = [NSArray arrayWithObjects:@"offline", @"available", @"connected", @"listening", @"busy", @"error", nil];
        NSUInteger index = state ? [states indexOfObject:state] : NSNotFound;
        if (!at || index == NSNotFound) {
            s.state = HCGFreedomStateError;
            s.detail = @"FR33D0M's report could not be read; nothing from it is shown.";
        } else if (stale) {
            s.state = HCGFreedomStateOffline;
            s.detail = [NSString stringWithFormat:@"Last seen %@.", Clock(at)];
            s.evidenceBacked = YES;
        } else {
            s.state = (HCGFreedomState)index;
            s.detail = Text([report objectForKey:@"detail"], 160) ?: [NSString stringWithFormat:@"Reported %@.", Clock(at)];
            s.evidenceBacked = YES;
            live = s.state == HCGFreedomStateAvailable || s.state == HCGFreedomStateConnected || s.state == HCGFreedomStateListening;
            NSString *action = Text([report objectForKey:@"lastAction"], 120), *response = Text([report objectForKey:@"lastResponse"], 160);
            if (action || response) s.lastActivity = [NSString stringWithFormat:@"%@%@%@", action ? [@"Last action: " stringByAppendingString:action] : @"",
                                                      action && response ? @" · " : @"", response ? [@"Response: " stringByAppendingString:response] : @""];
        }
    }
    s.stateTitle = [self titleForFreedomState:(HCGFreedomState)s.state];
    s.colorRole = live ? HCGStatusColorRolePositive
                       : (s.state == HCGFreedomStateError ? HCGStatusColorRoleCritical
                                                          : (s.state == HCGFreedomStateBusy ? HCGStatusColorRoleNeutral : HCGStatusColorRoleMuted));
    NSString *why = live ? @"The FR33D0M command contract is not published yet." : @"Needs a connected FR33D0M.";
    s.actions = [NSArray arrayWithObjects:
        Action(@"wake", @"Wake FR33D0M", @"power", NO, why),
        Action(@"send-command", @"Send command", @"paperplane", NO, why),
        Action(@"open-workspace", @"Open workspace", @"rectangle.3.group", NO, why),
        Action(@"recent-response", @"Recent response", @"text.bubble", s.lastActivity != nil, s.lastActivity ? @"Shown above, as FR33D0M reported it." : @"Nothing reported yet."),
        Action(@"last-action", @"Last action", @"clock.arrow.circlepath", s.lastActivity != nil, s.lastActivity ? @"Shown above, as FR33D0M reported it." : @"Nothing reported yet."), nil];
    (void)environment;
    return s;
}

+ (HCGComponentStatus *)aiStatusWithConfiguration:(NSDictionary *)configuration lastExchange:(NSDictionary *)lastExchange
                                       environment:(HCGNexusEnvironment)environment now:(NSDate *)now {
    HCGComponentStatus *s = [[HCGComponentStatus alloc] init];
    s.name = @"HCG AI";
    s.state = HCGAIStateNotConnected;
    s.detail = @"HCG AI publishes no integration contract for other apps yet, and HCG Nexus has no HCG Connect client.";
    BOOL client = [[configuration objectForKey:@"clientConfigured"] isKindOfClass:[NSNumber class]] && [[configuration objectForKey:@"clientConfigured"] boolValue];
    BOOL contract = Text([configuration objectForKey:@"gatewayContract"], 80) != nil;
    if (client && contract) {
        s.state = HCGAIStateConfigured;
        s.detail = [NSString stringWithFormat:@"Client and gateway (%@) configured; no successful exchange yet.", Text([configuration objectForKey:@"gatewayContract"], 80)];
        s.evidenceBacked = YES;
        if ([lastExchange isKindOfClass:[NSDictionary class]]) {
            BOOL stale = NO;
            NSDate *at = FreshTime(lastExchange, now, &stale);
            BOOL ok = [[lastExchange objectForKey:@"ok"] isKindOfClass:[NSNumber class]] && [[lastExchange objectForKey:@"ok"] boolValue];
            BOOL limited = [[lastExchange objectForKey:@"limited"] isKindOfClass:[NSNumber class]] && [[lastExchange objectForKey:@"limited"] boolValue];
            if (at && !ok) {
                s.state = HCGAIStateError;
                s.detail = Text([lastExchange objectForKey:@"detail"], 160) ?: [NSString stringWithFormat:@"The last exchange failed (%@).", Clock(at)];
            } else if (at && ok && [now timeIntervalSinceDate:at] <= 900) {
                s.state = limited ? HCGAIStateLimited : HCGAIStateConnected;
                s.detail = Text([lastExchange objectForKey:@"detail"], 160) ?: [NSString stringWithFormat:@"Authenticated exchange %@.", Clock(at)];
            }
        }
    } else if (client || contract) {
        s.detail = client ? @"An HCG Connect client is configured, but HCG AI publishes no integration contract." : @"An integration contract is known, but HCG Nexus has no HCG Connect client.";
    }
    s.stateTitle = [self titleForAIState:(HCGAIState)s.state];
    switch ((HCGAIState)s.state) {
        case HCGAIStateConnected: s.colorRole = HCGStatusColorRolePositive; break;
        case HCGAIStateLimited: s.colorRole = HCGStatusColorRoleCaution; break;
        case HCGAIStateError: s.colorRole = HCGStatusColorRoleCritical; break;
        case HCGAIStateConfigured: s.colorRole = HCGStatusColorRoleNeutral; break;
        case HCGAIStateNotConnected: s.colorRole = HCGStatusColorRoleMuted; break;
    }
    BOOL usable = s.state == HCGAIStateConnected || s.state == HCGAIStateLimited;
    NSString *why = usable ? @"Planned: the request contract is not defined yet." : @"Needs an HCG AI integration contract and an HCG Nexus client.";
    BOOL canOpen = environment != HCGNexusEnvironmentPreview;
    s.actions = [NSArray arrayWithObjects:
        Action(@"open-website", @"Open HCG AI website", @"safari", canOpen, canOpen ? @"Opens ai.hakmicapitalgroup.com in the browser (navigation only)." : @"Simulated."),
        Action(@"ask", @"Ask HCG AI for help", @"sparkles", NO, why),
        Action(@"summarize", @"Generate a summary", @"doc.text.magnifyingglass", NO, why),
        Action(@"route", @"Help route an action", @"arrow.triangle.branch", NO, why),
        Action(@"interpret", @"Interpret a command", @"text.cursor", NO, why),
        Action(@"open-app", @"Open the HCG AI app", @"app", NO, @"No HCG AI app link for other apps is published."), nil];
    return s;
}

+ (HCGComponentStatus *)serverLinkStatusWithReport:(NSDictionary *)link environment:(HCGNexusEnvironment)environment now:(NSDate *)now {
    HCGComponentStatus *s = [[HCGComponentStatus alloc] init];
    s.name = environment == HCGNexusEnvironmentUnleashed ? @"HCG Server link (Unleashed)" : @"HCG Server link";
    s.state = HCGServerLinkStateNotPaired;
    s.detail = environment == HCGNexusEnvironmentApp ? @"Not paired: open Connected Devices to pair with your HCG Server."
             : (environment == HCGNexusEnvironmentUnleashed ? @"The tweak has no HCG Device Link client yet. Pairing will need the owner's approval on HCG Server; the identity, capability advertisement and command gate are ready."
                                                             : @"Not available in this build.");
    if ([link isKindOfClass:[NSDictionary class]]) {
        NSArray *states = [NSArray arrayWithObjects:@"not-paired", @"awaiting-approval", @"paired", @"connected", @"unreachable", @"revoked", nil];
        NSString *state = Text([link objectForKey:@"state"], 30);
        NSUInteger index = state ? [states indexOfObject:state] : NSNotFound;
        BOOL stale = NO;
        NSDate *at = FreshTime(link, now, &stale);
        if (index != NSNotFound) {
            s.state = (HCGServerLinkState)index;
            // Connected only with a fresh, signed exchange; an old one is Paired.
            if (s.state == HCGServerLinkStateConnected && (!at || stale)) s.state = HCGServerLinkStatePaired;
            NSString *server = Text([link objectForKey:@"serverName"], 60);
            BOOL local = [[link objectForKey:@"localDevelopment"] isKindOfClass:[NSNumber class]] && [[link objectForKey:@"localDevelopment"] boolValue];
            s.detail = [NSString stringWithFormat:@"%@%@%@", server ? server : @"HCG Server", local ? @" · LOCAL DEVELOPMENT, not an HCG account" : @"",
                                                  Text([link objectForKey:@"detail"], 120) ? [@" · " stringByAppendingString:Text([link objectForKey:@"detail"], 120)] : @""];
            s.evidenceBacked = YES;
        }
    }
    s.stateTitle = [self titleForServerLinkState:(HCGServerLinkState)s.state];
    switch ((HCGServerLinkState)s.state) {
        case HCGServerLinkStateConnected: s.colorRole = HCGStatusColorRolePositive; break;
        case HCGServerLinkStatePaired: s.colorRole = HCGStatusColorRoleNeutral; break;
        case HCGServerLinkStateAwaitingApproval: s.colorRole = HCGStatusColorRoleCaution; break;
        case HCGServerLinkStateUnreachable: s.colorRole = HCGStatusColorRoleCaution; break;
        case HCGServerLinkStateRevoked: s.colorRole = HCGStatusColorRoleCritical; break;
        case HCGServerLinkStateNotPaired: s.colorRole = HCGStatusColorRoleMuted; break;
    }
    BOOL app = environment == HCGNexusEnvironmentApp;
    s.actions = [NSArray arrayWithObjects:
        Action(@"pair", @"Pair with HCG Server", @"link", app, app ? @"Connected Devices: the owner approves the pairing on HCG Server." : @"Planned for the tweak: needs its HCG Device Link client."),
        Action(@"capabilities", @"Capabilities advertised", @"list.bullet.rectangle", YES, @"What this build would tell HCG Server it can do (nothing it cannot)."),
        Action(@"commands", @"Commands from HCG Server", @"tray.and.arrow.down", NO, @"Planned: navigation-only commands, each approved by the owner in the panel."),
        Action(@"disconnect", @"Disconnect", @"xmark.circle", app && s.state != HCGServerLinkStateNotPaired, app ? @"Connected Devices › Remove pairing." : @"Nothing to disconnect."), nil];
    return s;
}

#pragma mark Health

+ (NSDictionary *)healthSummaryWithDisplays:(NSArray *)displays components:(NSArray *)components {
    NSUInteger connected = 0, ready = 0, attention = 0, inactive = 0;
    for (HCGStatusDisplay *d in displays) {
        if (![d isKindOfClass:[HCGStatusDisplay class]]) continue;
        if (d.connectionState == HCGConnectionDisplayStateConnected) connected++;
        else if (d.connectionState == HCGConnectionDisplayStateLaunchAvailable) ready++;
        else if (d.colorRole == HCGStatusColorRoleCaution || d.colorRole == HCGStatusColorRoleCritical) attention++;
        else inactive++;
    }
    for (HCGComponentStatus *c in components) {
        if (![c isKindOfClass:[HCGComponentStatus class]]) continue;
        if (c.isLive) connected++;
        else if (c.colorRole == HCGStatusColorRoleCaution || c.colorRole == HCGStatusColorRoleCritical) attention++;
        else inactive++;
    }
    NSMutableArray *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"%lu connected", (unsigned long)connected]];
    if (ready) [parts addObject:[NSString stringWithFormat:@"%lu ready to open", (unsigned long)ready]];
    if (attention) [parts addObject:[NSString stringWithFormat:@"%lu %@ attention", (unsigned long)attention, attention == 1 ? @"needs" : @"need"]];
    if (inactive) [parts addObject:[NSString stringWithFormat:@"%lu not connected", (unsigned long)inactive]];
    return [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithUnsignedInteger:connected], @"connected",
                                                      [NSNumber numberWithUnsignedInteger:ready], @"ready",
                                                      [NSNumber numberWithUnsignedInteger:attention], @"attention",
                                                      [NSNumber numberWithUnsignedInteger:inactive], @"inactive",
                                                      [parts componentsJoinedByString:@" · "], @"text", nil];
}

#pragma mark Command gate

+ (NSArray *)acceptableCommandKinds {
    return [NSArray arrayWithObjects:@"nexus.open", @"nexus.open-product", @"nexus.show-status", nil];
}

static HCGCommandVerdict *Verdict(HCGCommandDecision decision, NSString *reason, NSString *summary) {
    HCGCommandVerdict *v = [[HCGCommandVerdict alloc] init];
    v.decision = decision;
    v.reason = reason;
    v.summary = summary;
    return v;
}

static BOOL IsUUID(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length != 36) return NO;
    for (NSUInteger i = 0; i < 36; i++) {
        unichar c = [s characterAtIndex:i];
        if (i == 8 || i == 13 || i == 18 || i == 23) { if (c != '-') return NO; continue; }
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) return NO;
    }
    return YES;
}

+ (NSDate *)dateFromRFC3339:(NSString *)text {
    if (![text isKindOfClass:[NSString class]] || text.length < 20 || text.length > 40) return nil;
    const char *c = [text UTF8String];
    int Y, M, D, h, m, sec, n = 0;
    if (sscanf(c, "%4d-%2d-%2dT%2d:%2d:%2d%n", &Y, &M, &D, &h, &m, &sec, &n) != 6 || n != 19) return nil;
    if (M < 1 || M > 12 || D < 1 || D > 31 || h > 23 || m > 59 || sec > 60 || Y < 1970) return nil;
    const char *p = c + 19;
    double frac = 0;
    if (*p == '.') {
        double scale = 0.1;
        p++;
        if (*p < '0' || *p > '9') return nil;
        while (*p >= '0' && *p <= '9') { frac += (*p - '0') * scale; scale /= 10; p++; }
    }
    long offset = 0;
    if (*p == 'Z' || *p == 'z') {
        p++;
    } else if (*p == '+' || *p == '-') {
        int oh, om, k = 0;
        if (sscanf(p + 1, "%2d:%2d%n", &oh, &om, &k) != 2 || k != 5 || oh > 23 || om > 59) return nil;
        offset = (*p == '-' ? -1 : 1) * (oh * 3600L + om * 60L);
        p += 6;
    } else {
        return nil;
    }
    if (*p != '\0') return nil;
    struct tm tm;
    memset(&tm, 0, sizeof tm);
    tm.tm_year = Y - 1900; tm.tm_mon = M - 1; tm.tm_mday = D; tm.tm_hour = h; tm.tm_min = m; tm.tm_sec = sec;
    time_t t = timegm(&tm);
    return [NSDate dateWithTimeIntervalSince1970:(double)t - offset + frac];
}

+ (HCGCommandVerdict *)verdictForCommand:(NSDictionary *)command installationID:(NSString *)installationID
                              linkState:(HCGServerLinkState)link seenNonces:(NSSet *)seenNonces now:(NSDate *)now {
    if (![command isKindOfClass:[NSDictionary class]]) return Verdict(HCGCommandDecisionRefused, @"Not an action request.", @"Unreadable request");
    NSSet *allowedKeys = [NSSet setWithObjects:@"actionId", @"type", @"target", @"parameters", @"createdAt", @"expiresAt", @"requiredPermission", nil];
    for (id key in command) {
        if (![allowedKeys containsObject:key]) return Verdict(HCGCommandDecisionRefused, @"The request carries fields Nexus does not accept.", @"Request with unexpected fields");
    }
    NSString *type = [[command objectForKey:@"type"] isKindOfClass:[NSString class]] ? [command objectForKey:@"type"] : nil;
    if (![[self acceptableCommandKinds] containsObject:type]) {
        return Verdict(HCGCommandDecisionRefused, @"Nexus accepts only navigation requests (open Nexus, open a product page, show status). It never runs shell commands, installs, removes, resprings or changes settings.", @"Unsupported request");
    }
    if (link != HCGServerLinkStateConnected) return Verdict(HCGCommandDecisionRefused, @"No paired, connected HCG Server: requests are accepted only over an owner-approved, signed link.", @"Request without a connected link");
    if (![[command objectForKey:@"requiredPermission"] isEqual:@"link.actions.request"]) return Verdict(HCGCommandDecisionRefused, @"The request does not carry HCG Server's action permission.", @"Request without permission");
    NSString *target = [[command objectForKey:@"target"] isKindOfClass:[NSString class]] ? [[command objectForKey:@"target"] lowercaseString] : nil;
    if (!installationID.length || ![target isEqualToString:[installationID lowercaseString]]) return Verdict(HCGCommandDecisionRefused, @"The request is addressed to another installation.", @"Request for another device");
    NSDate *created = [self dateFromRFC3339:[command objectForKey:@"createdAt"]], *expires = [self dateFromRFC3339:[command objectForKey:@"expiresAt"]];
    if (!created || !expires) return Verdict(HCGCommandDecisionRefused, @"The request has no valid creation or expiry time.", @"Request without times");
    if ([created timeIntervalSinceDate:now] > 120) return Verdict(HCGCommandDecisionRefused, @"The request is dated in the future.", @"Request from the future");
    if ([expires timeIntervalSinceDate:now] <= 0) return Verdict(HCGCommandDecisionRefused, @"The request expired.", @"Expired request");
    if ([expires timeIntervalSinceDate:created] > 300) return Verdict(HCGCommandDecisionRefused, @"Requests may live at most 5 minutes.", @"Request lives too long");
    NSString *actionID = [command objectForKey:@"actionId"];
    if (!IsUUID(actionID)) return Verdict(HCGCommandDecisionRefused, @"The request has no valid action ID.", @"Request without an ID");
    if ([seenNonces containsObject:[actionID lowercaseString]]) return Verdict(HCGCommandDecisionRefused, @"The request was already received once (replay).", @"Replayed request");
    id parameters = [command objectForKey:@"parameters"];
    if (parameters == [NSNull null]) parameters = nil;
    if (parameters && ![parameters isKindOfClass:[NSDictionary class]]) return Verdict(HCGCommandDecisionRefused, @"The parameters are not readable.", @"Request with unreadable parameters");
    if ([type isEqualToString:@"nexus.open-product"]) {
        id product = [parameters objectForKey:@"product"];
        if ([parameters count] != 1 || !HCGRegistryIsValidIdentifier(product)) return Verdict(HCGCommandDecisionRefused, @"The product is not a registry identifier.", @"Open an unknown product");
        return Verdict(HCGCommandDecisionNeedsOwnerApproval, @"Approve in the Nexus panel to open this product's page.",
                       [NSString stringWithFormat:@"HCG Server asks to open %@ in HCG Nexus", product]);
    }
    if ([parameters count]) return Verdict(HCGCommandDecisionRefused, @"This request takes no parameters.", @"Request with unexpected parameters");
    return Verdict(HCGCommandDecisionNeedsOwnerApproval, @"Approve in the Nexus panel.",
                   [type isEqualToString:@"nexus.open"] ? @"HCG Server asks to open HCG Nexus" : @"HCG Server asks to show Nexus's status");
}

+ (NSDictionary *)capabilityAdvertisementForEnvironment:(HCGNexusEnvironment)environment version:(NSString *)version {
    NSMutableArray *caps = [NSMutableArray array];
    for (HCGEnvironmentCapability *c in [self capabilitiesForEnvironment:environment]) {
        BOOL available = [c.state isEqualToString:@"available"];
        NSString *reason = available ? c.detail : ([c.state isEqualToString:@"planned"] ? [@"Planned: " stringByAppendingString:c.detail] : c.detail);
        if (reason.length > 300) reason = [reason substringToIndex:300];
        [caps addObject:[NSDictionary dictionaryWithObjectsAndKeys:[@"nexus." stringByAppendingString:c.identifier], @"id",
                                                                   available ? @"available" : @"unavailable", @"state", reason, @"reason", nil]];
    }
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithObjectsAndKeys:caps, @"capabilities", version ?: @"", @"appVersion",
                                                                                [self nameForEnvironment:environment], @"environment", nil];
    if (environment == HCGNexusEnvironmentUnleashed) [out setObject:@"unleashed" forKey:@"variant"];
    if (environment == HCGNexusEnvironmentApp) [out setObject:@"vanilla" forKey:@"variant"];
    return out;
}

@end
