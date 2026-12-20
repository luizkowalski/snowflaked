# Snowflake ID model

Run `bash test/tla/check.sh` from the repository root with Java installed.
The script downloads TLC into `tmp/tla`, verifies its SHA-256 checksum and
writes one log per model. The gem and Ruby tests do not need Java.

| Model | Scenario | Expected result |
| --- | --- | --- |
| `contention` | Two callers share one generator | Unique, increasing IDs with correct fields |
| `machines` | Independent generators use machine IDs 0 and 1023 | Unique IDs across both, increasing within each |
| `fork` | A child starts with a distinct machine ID | No duplicates across parent and child |
| `wrap` | A generator reaches its timestamp limit | It emits no out-of-range IDs |
| `shared_machine` | A child shares its parent's machine ID | Both can issue the same ID |
| `restart` | A process restarts with the same machine ID and timestamp | The sequence can repeat |
| `unchecked_wrap` | The timestamp check is disabled | Milliseconds 1 and 5 can encode the same ID |

The last three checks require TLC to violate `Unique`. An unexpected pass or
a different failure fails the run. To see the collision, read the final
`history` in `tmp/tla/unchecked_wrap.log`. Both entries have ID 4096.

## What the model checks

[Snowflake.tla](Snowflake.tla) models the synchronized generator in the
`snowflaked` Rust crate (1.0.4). Each generator has a fixed machine ID and
stores its last millisecond and **next** sequence number. Times are offsets
from a common epoch.

1. `Read` saves a caller's snapshot. Other callers can commit before it does.
2. `Attempt` samples any millisecond in the configured range, including
   earlier ones. A stale snapshot or a clock rollback leaves the generator
   and its output unchanged. The caller can read again.
3. `Commit` emits sequence zero in a new millisecond. At the exact epoch
   the initial sequence is one. When the next sequence wraps to zero,
   the caller must wait for a later millisecond. The timestamp check
   suppresses output when the elapsed time no longer fits.
4. `Start` gives a child or restarted process a fresh counter. The model
   keeps prior outputs so it can detect reuse across process lifetimes.

TLC explores all reachable states within each configuration. `Unique`
checks for repeats within and across generators. `Increasing` checks
per-generator commit order. `ValidFields` decodes each ID and checks
its timestamp, machine ID and expected sequence.

The model keeps the 10-bit machine field and reduces the timestamp and
sequence fields from 41 and 12 bits to 2 bits each. This makes both kinds
of wrap reachable in a few steps. The production limit is 2^41 milliseconds.

These are bounded safety checks. They assume one initialized generator
per process and model the effect of an atomic update. They do not check
the native fork hook, machine ID assignment, Ruby exceptions, or whether a
waiting caller eventually returns. Review the model when the generator
or ID layout changes.
