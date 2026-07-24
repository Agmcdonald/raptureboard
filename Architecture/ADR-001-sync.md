# ADR-001: Synchronization architecture for MVP

Status: Accepted — Milestone 0
Date: 2026-07-23

## Context

RaptureBoard is a split-flap display: the iPhone composes and sends a message,
the Apple TV displays it. We need cross-device state without running a server.

## Decision

1. **CloudKit private database, same Apple Account.** The iPhone writes the
   newest board state to the user's private CloudKit database
   (container `iCloud.RapturePress.RaptureBoard`); the Apple TV reads it.
   The MVP requires both devices to be signed into the same Apple Account.
   Household sharing across accounts (CKShare) is deferred to Milestone 12.
2. **Fetch on launch/foreground is the source of truth.** CloudKit
   subscriptions/push are a timeliness optimization only — delivery is not
   guaranteed and background execution on tvOS is not guaranteed. The TV app
   always fetches when it launches or returns to the foreground, with a modest
   active-app periodic reconciliation as fallback (Milestone 10).
3. **No auto-launch guarantee.** tvOS does not let the app launch itself when
   the television powers on. The board restores instantly whenever the app is
   opened or foregrounded (cache-first startup, Milestone 6). Marketing and
   onboarding must never promise system-level auto-launch, an always-on
   display, or screensaver replacement.
4. **Deterministic singleton record.** The active board lives under a known
   record ID (`active-board`) in a custom zone (`BoardZone`, Milestone 9) —
   never "query for the newest record". Conflicts resolve newest-wins by
   client `revision`, with server `updatedAt` as a deterministic tiebreak.
5. **tvOS local storage is disposable.** The last rendered message is cached in
   a small JSON file for instant startup, but CloudKit remains authoritative
   and cache eviction must degrade gracefully.

## Consequences

- No external server, account system, or analytics SDK.
- Different-household-account support requires CKShare work later; the MVP UI
  must explain the same-account requirement (Milestone 11 onboarding).
- All CloudKit features must be verified on physical hardware; simulators do
  not exercise real push or account edge cases.
- Deployment targets are iOS 18.0 / tvOS 18.0 (lowered from the Xcode template
  default of 26.5) so older Apple TV hardware stays supported.
