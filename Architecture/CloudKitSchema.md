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
| `rotationMinutes` | Int64 | — | Ambient rotation interval. |
| `soundEnabled` | Int64 | — | Optional. Absent means the TV keeps its local preference. |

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

## Deploying to production

**Development schema does not automatically become production schema.** Before
any TestFlight build:

1. Run both apps against development until every field above exists in the
   CloudKit Console (`Development` → `Schema` → `Record Types` → `Board`).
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
