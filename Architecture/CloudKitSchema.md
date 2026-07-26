# CloudKit schema

Container: `iCloud.RapturePress.RaptureBoard`
Database: **private** (the user's own iCloud account)
Zone: **`BoardZone`** — a custom zone, created on demand by
`CloudBoardRepository.ensureZone()`

## Record type: `Board`

Exactly one record exists, at the deterministic ID **`active-board`** inside
`BoardZone`. That is a deliberate design choice: with a known ID there is no
"query for the newest record" step, so there are no duplicate active records
and no query-before-update race.

| Field | Type | Index | Purpose |
|---|---|---|---|
| `content` | String | — | Normalized board text, at most 132 cells after formatting. Empty means the board was cleared and ambient rotation resumes. |
| `revision` | Int64 | Queryable | Monotonically increasing client revision. Higher wins. |
| `updatedAt` | Date/Time | Queryable | Write timestamp. Breaks revision ties. |
| `writerDeviceID` | String | — | Random per-install UUID, for debugging only. Never a hardware identifier. |
| `formatVersion` | Int64 | — | Lets a future build migrate character sets or layout rules. |
| `pinBehavior` | String | — | `forever`, `hours-N`, or `next-rotation`. |
| `ambientEnabled` | Int64 | — | `0`/`1`. Whether ambient quotes run when nothing is pinned. |
| `ambientCategories` | String | — | JSON array of category names, e.g. `["books","people"]`. |
| `rotationSeconds` | Int64 | — | Ambient rotation interval. Seconds, because 30 s is a legitimate choice that whole minutes cannot express. |
| `rotationMinutes` | Int64 | — | Legacy mirror of the above, rounded **up** so an older build never rotates faster than intended. Written but never preferred on read. |
| `soundEnabled` | Int64 | — | Optional. Absent means the TV keeps its local preference. |
| `tileColorScheme` | String | — | `charcoal`, `randomPerTile`, or `randomPerMessage`. |
| `blankTileColor` | String | — | Optional fixed colour for the empty tiles around a message. Absent keeps them charcoal. |
| `schedule` | String | — | JSON array of schedule rules. Absent or unparseable means no schedule, which is a no-op. Decoded per rule so an unknown action type costs one rule, not the whole schedule. |

`animationStyle` from the original design is intentionally **not** created yet —
adding an unused field to a production schema is harder to remove than to add.

## Conflict resolution

Writes use `.changedKeys` so each write claims only the fields it touched.

On `CKError.serverRecordChanged`, `CloudBoardRepository` takes the server copy
from `CKRecordChangedErrorServerRecordKey`, raises its own revision above the
server's, and resolves with `BoardRecord.resolve` — **newest wins**: higher
revision, then later `updatedAt`, then a stable comparison of `writerDeviceID`.

That last tiebreak looks like paranoia but isn't: without a total order, two
devices writing in the same instant can each conclude they won and the board
never converges. It is covered by `BoardRecordTests`.

## Record type: `BoardStatus`

One record at **`tv-status`** in the same zone, written by the TV so the phone
can show what is actually on screen and when it next changes.

| Field | Type | Purpose |
|---|---|---|
| `displayedText` | String | What the board currently shows. |
| `isPinned` | Int64 | Whether a user message holds the board. |
| `pinExpiresAt` | Date/Time | When the pin lapses, if it does. |
| `lastRotationAt` | Date/Time | When the ambient board last changed. |
| `nextRotationAt` | Date/Time | When the next rotation is due. |
| `ambientEnabled` | Int64 | Whether rotation is running. |
| `updatedAt` | Date/Time | Freshness — the phone dims the card once this is over 5 minutes old. |

Kept **separate from `Board`** deliberately. The TV writes this on every
rotation; `Board` carries the revision that drives newest-wins. Writing both
from the TV would have it bumping revisions and competing with the phone for
authorship of the board. Status uses `.allKeys` (last writer wins outright)
because it is a live readout, not history — there is nothing to merge.

## Change notifications

A `CKRecordZoneSubscription` on `BoardZone` with the deterministic subscription
ID **`board-zone-changes`**, registered by `CloudBoardRepository
.ensureSubscription()`. The deterministic ID keeps re-registration idempotent
instead of accumulating duplicate subscriptions on the account.

`shouldSendContentAvailable = true` and nothing else: the notification is
**silent**, carries no payload worth reading, and exists only to say "something
changed". The app always refetches the authoritative record.

Push is never trusted as the delivery mechanism. `RefreshPolicy` debounces
duplicate notifications (CloudKit can deliver the same change more than once,
and replaying a transition looks like a glitch) and runs a periodic
reconciliation while the board is frontmost, which covers every push that was
delayed, dropped, or never sent.

Requires the **Remote Notifications** capability and `aps-environment` in both
targets' entitlements — present in both. Note that `aps-environment` is
`development`; distribution builds need `production`, which Xcode substitutes
automatically when archiving with a distribution profile.

## Deploying to production

**Development schema does not automatically become production schema.** Before
any TestFlight build:

1. Run both apps against development until every field above exists in the
   CloudKit Console (`Development` → `Schema` → `Record Types` → `Board`).
   This includes `schedule`: it must exist in Production before any build
   carrying it ships, or the TV cannot read a phone's schedule writes back.
2. CloudKit Console → **Deploy Schema Changes** → review the diff → deploy to
   Production.
3. Verify in `Production` → `Schema` that `Board`, `BoardZone` and all fields
   are present.
4. Only then distribute. A TestFlight build pointed at a production container
   with no schema fails in ways that look like app bugs.

Schema changes are additive-only in production: fields cannot be renamed or
retyped, only added. Choose names carefully.

## Requirements and limits

- **Same Apple Account on both devices** for the MVP (see ADR-001).
  Cross-account sharing is Milestone 12 via `CKShare`.
- Both targets need the iCloud capability with CloudKit and this container, and
  Remote Notifications for Milestone 10 subscriptions.
- A build signed with `CODE_SIGNING_ALLOWED=NO` has no entitlements, so
  `CKContainer` traps at launch. Use a signed build to run anywhere real.
