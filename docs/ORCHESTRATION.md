# HCG Nexus orchestration foundation (Command Mode)

Status: development source only (0.7.1~dev1). No release candidate is built or published from this work until
physical validation of 0.6.0 has been reviewed. The approved 0.7.0~beta1 artifact is unchanged.

## Roles

| Layer | Role | In this work |
|---|---|---|
| **HCG Nexus** | Interface and system-access layer: shows state and offers navigation; in Unleashed Mode it is the system-wide command surface | Command Mode redesign, capability matrix, command gate |
| **FR33D0M** | Intelligent command hub (wake, converse, routines, briefings) | Status module and actions: groundwork |
| **HCG Server** | Ecosystem link and orchestration backbone (HCG Device Link: pairing, presence, capabilities, messages, actions) | App Mode: real pairing state. Unleashed Mode: identity, advertisement and command gate ready; client not built |
| **HCG AI** | Intelligence: help, summaries, routing, command interpretation | Status card and actions: groundwork |

## What each product exposes to HCG Nexus today

- **FR33D0M:** no interface HCG Nexus can use (no link, no local service, no published contract). The planned route
  is through HCG Server: FR33D0M and Nexus each pair with the owner's server, and FR33D0M publishes a status and a
  navigation-only command contract there. Nexus will not open a direct network channel to another computer.
- **HCG Server (HCG Device Link, `hcg.devicelink/1`, vendored client in `HCGDeviceLink/`):**
  - pairing with owner approval and signed requests;
  - capability advertisements `{id, state, reason?, verifiedAt?, evidence?}` (available / verified / unavailable /
    disabled), which are information only;
  - an installation `variant` (`vanilla` / `unleashed`);
  - an action request envelope (`actionId`, `type`, `target`, `parameters`, `createdAt`, `expiresAt`,
    `requiredPermission`).
  - Action execution is disabled on the server, and HCG Nexus has no HCG Connect client ID yet.
- **HCG AI:** no integration contract for other apps is published, and HCG Nexus has no HCG Connect client. The
  website is reachable by navigation only.

Inspection notes with product internals are kept privately with the owner, not in this public repository.

## Architecture

```
Sources/Core/HCGOrchestration.{h,m}   Foundation only, host-tested, shared by every environment
  ├─ HCGNexusEnvironment              App / Unleashed / Settings / Preview
  ├─ capabilitiesForEnvironment:      the capability matrix (available / planned / unavailable + reason)
  ├─ freedomStatusWithReport:         FR33D0M card (Offline … Error), actions with reasons
  ├─ serverLinkStatusWithReport:      HCG Server card (Not paired … Revoked)
  ├─ aiStatusWithConfiguration:…      HCG AI card (Not connected … Error)
  ├─ healthSummaryWithDisplays:…      the ecosystem health line
  ├─ verdictForCommand:…              the command gate (default deny, owner approval)
  └─ capabilityAdvertisementFor…      LinkCapability list + variant for pairing / heartbeat

Sources/Panel/HCGCommandModeViewController.m   one UI for every environment; content differs by capability
Sources/Panel/HCGPanelContext.h                HCGAccountProviding gains optional -serverLinkReport
Sources/Platform/App/DeviceLink/HCGAppAccountProvider.m   App Mode: maps the existing Device Link snapshot
```

**Evidence rules (enforced in Core and tested).**

- With no report, a component is Offline / Not connected / Not paired, and is marked *groundwork*.
- A report is live only when:
  - its state is a known value;
  - its time is present, not in the future, and at most 120 s old. Older reports show *Last seen*.
- Connected HCG Server needs a fresh successful sync (the app's `lastSync`). Otherwise it is Paired.
- HCG AI is Configured only with both an HCG Connect client and a published gateway contract. It is Connected only
  after a successful authenticated exchange within 15 minutes.
- Report text is truncated, and anything containing a link is dropped.
- Only fresh live states are coloured as positive and counted as connected in the health line.

**Command gate** (`verdictForCommand:installationID:linkState:seenNonces:now:`).

The envelope is HCG Device Link's action request. The gate is Nexus's side, ready for the day HCG Server enables
execution. It refuses unless *all* of the following hold:

- only the fields of the envelope are present;
- the type is one of the navigation types Nexus proposes: `nexus.open`, `nexus.open-product` (parameters
  `{product: <registry id>}`) or `nexus.show-status` (no parameters);
- the link is Connected (paired, owner-approved, fresh signed exchange);
- `requiredPermission` is `link.actions.request`;
- `target` is this installation;
- `createdAt` is not in the future (±120 s), the request has not expired, and its lifetime is at most 5 minutes;
- `actionId` is a UUID that has not been seen before (replay).

Even then the verdict is **NeedsOwnerApproval**: the owner approves in the Nexus panel. The gate executes nothing. It
never runs shell commands, installs, removes, resprings or changes settings, and refusals never echo the request back.

**Identity and trust.**

- Nexus creates no identity authority. The installation key, `app` and client ID are HCG Device Link's and HCG
  Connect's, and none is invented here.
- The capability advertisement uses HCG Device Link's own shape and states, and only `available` / `unavailable` (never
  `verified`, which needs server-side evidence). Planned features are `unavailable` with reason "Planned: …".
- A jailbroken device gains no privilege from any of this. HCG Server decides, and HCG UEM classifies devices.

## Command Mode: UI structure

From top to bottom (one scrolling glass card, at most 600 pt wide, cyan and violet accents on the HCG obsidian theme):

1. **Hero:**
   - the kicker *HCG NEXUS · INTELLIGENT COMMAND ENVIRONMENT*;
   - *COMMAND MODE*;
   - an environment badge: **UNLEASHED** (violet), **APP MODE** (cyan) or **PREVIEW**;
   - close;
   - the clock and date.
2. **Feedback line:** the result of the last tap.
3. **Ecosystem:**
   - the health line: *n connected · n ready to open · n need attention · n not connected*;
   - where Nexus runs: *system-wide in SpringBoard*, or *inside the iOS sandbox*.
4. **FR33D0M · Command hub:**
   - a state pill (symbol and text, never colour alone), the detail and the last reported activity;
   - action chips: *Wake FR33D0M*, *Send command*, *Open workspace*, *Recent response*, *Last action*.
   - Unavailable chips show a lock and stay tappable: the tap explains why.
5. **Device:** battery, power mode, network and storage (unchanged; values from iOS).
6. **Shortcuts:** the active workspace's shortcuts (unchanged).
7. **HCG Server · HCG AI:**
   - HCG Server link card: Pair, Capabilities advertised (shows the advertisement), Commands from HCG Server,
     Disconnect;
   - HCG AI card: Open HCG AI website (navigation, from the registry), Ask, Summarize, Route, Interpret, Open the HCG
     AI app.
8. **HCG Integrations:** the existing integration rows (unchanged).
9. **Recent activity:** the last five ecosystem activity entries Nexus recorded itself.
10. **This environment:** the capability matrix. *Available* (✓), *Planned* (clock, violet) or *Requires jailbreak*
    (lock): App Mode states its limits here.
11. **Footnote:** where every value comes from.

Opening Command Mode makes **no network request** and initializes no connection. The design reference's "FR33D0M
Online" is deliberately not reproduced: an online state is shown only from a fresh report.

## Phases

| Phase | Scope | Status |
|---|---|---|
| **1. Control Center redesign** | Hero, environment badge, ecosystem health, component cards, recent activity, capability matrix; Core logic and tests | **Done in source** (this change). Needs a device check on both iPhones before any release |
| **2. FR33D0M** | Done: states, actions, evidence rules. Next: FR33D0M publishes a status export and a navigation-only command contract through HCG Server; FR33D0M gets a central registry entry; Nexus adds an adapter that maps FR33D0M's published states and reads the FR33D0M installation's presence and capabilities from HCG Server | Groundwork. Needs: FR33D0M's HCG Connect client and pairing, and a published contract |
| **3. HCG Server pairing / Device Link for Unleashed** | Done: capability advertisement in the server's format (variant `unleashed`), command gate on the Device Link action request, App Mode's real pairing state in Command Mode. Next: the tweak's own client. The signing key and pairing must live outside SpringBoard (a small helper or the app, sharing the pairing through a protected store); SpringBoard only reads the status and shows approvals | Groundwork. Needs: a `client_id` for HCG Nexus, HCG Server execution enabled for specific navigation types, owner approval UI |
| **4. HCG AI** | Done: states, actions, website navigation. Next: when HCG AI publishes its integration contract and an HCG Nexus client is issued, read its capabilities and show Configured, then Connected | Groundwork. Needs: the published contract, a client, and HCG AI's request service |

## Real now vs groundwork

**Real now:**

- the environment capability matrix and App Mode limits;
- the ecosystem health line, computed from real integration rows;
- the HCG Server card in App Mode, which reflects the app's actual Device Link state (not paired, awaiting approval,
  paired, connected after a fresh sync, offline, ended or removed), with local development labelled;
- recent activity, from Nexus's own record;
- Open HCG AI website (navigation);
- the capability advertisement view;
- all Command Mode device, shortcut and integration content.

**Groundwork (code and tests exist; no live connection):**

- FR33D0M status and actions;
- the HCG Server link from the tweak;
- the command gate (HCG Server keeps execution disabled);
- HCG AI states and requests.

All of these show their state as Offline / Not paired / Not connected, with the reason.

**Not done, by design:**

- no remote command execution and no shell;
- no privileges for jailbroken devices;
- no tokens in SpringBoard or preferences;
- no invented client IDs or permissions;
- no automatic release.

## Tests

`Tests/Host/OrchestrationTests.m` checks:

- the capability matrix;
- every component state transition, including stale, future, unknown and link-bearing reports;
- the health line;
- RFC 3339 parsing;
- the gate: every refusal path, replay, link states, target, lifetime, permission, parameters and no echo;
- the advertisement against HCG Device Link's capability rules: ID pattern, unique IDs, at most 40, states, reason length.
