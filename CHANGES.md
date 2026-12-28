# Changelog

## main (unreleased)

## 0.4.2

- **breaking**: a subclass follows a `snowflake_id` call made on its parent after the subclass was defined, like other Rails class settings. It kept the settings from when it was defined, so a late `snowflake_id id: false` on a parent now also stops the IDs of its subclasses. To keep the old behavior, call `snowflake_id` in the subclass
- feat: the database connection that `machine_id = :database` opens is named `snowflaked`, if the driver supports it (`pg` and `mysql2` do), so it is easy to tell from the connections of your app

## 0.4.1

- feat: `config.machine_id = :database` leases a free machine ID for each process with a PostgreSQL, MySQL or MariaDB advisory lock, so hosts and pods need no numbers of their own
- feat: models work in worker Ractors after `Rails.application.ractorize!`. `create!` raised `Ractor::IsolationError`. Rails may need `define_attribute_methods` on each model first. Column comments are no longer cached on each model
- fix: when several threads generate the first ID at the same time, a `machine_id` proc runs once. Each thread called it, and `machine_id_value` could differ from the machine ID in the IDs
- docs: correct the [Machine ID](README.md#machine-id) section. A fixed `machine_id` is not safe with several Puma workers, separately started processes get random fallback values even on one host, and the Kubernetes pod index is a label that only StatefulSets have
- fix: `Snowflaked.id` raises `RuntimeError` when the clock steps backwards after all 4096 IDs of a millisecond are used. It blocked every Ruby thread until the clock caught up
- fix: the `:database` lease always uses the primary database. A first ID inside `connected_to` leased from that shard or replica, so two processes could get the same machine ID

## 0.4.0

- **breaking**: `epoch` has no default. `configure` and the first ID raise `ConfigurationError` until you set it. 0.3.0 changed the default from the Unix epoch to 2024-01-01 without a warning, so apps that upgraded from 0.2.0 or earlier without setting `epoch` got new IDs on a different epoch. Set `epoch = nil` if your IDs came from 0.2.0 or earlier, or `Time.utc(2024, 1, 1)` if you started on 0.3.0. If you upgraded from 0.2.0 to 0.3.0 without setting `epoch`, your table has IDs on both epochs: `Snowflaked.timestamp` returns dates about 54 years in the future for the older IDs, and they sort after the newer ones. `Snowflaked::DEFAULT_EPOCH` is removed
- fix: `Snowflaked.id` raises `RangeError` when the 41-bit timestamp runs out, on 2093-09-06 with a 2024-01-01 epoch or 2039-09-07 with `epoch = nil`
- fix: reject non-integer numeric machine IDs (such as `1.9` or `5.0`) that previously truncated to integers, and parse machine ID strings as base 10, so `"010"` is 10 instead of 8
- feat: `machine_id` accepts a proc so each forked worker can resolve its own ID
- fix: a failed native init (bad `machine_id` or `epoch`) no longer seals the configuration, so the error can be corrected without a restart
- fix: `epoch` must be a `Time` (or `TimeWithZone`) between 1970-01-01 and now. Strings and pre-1970 values raise `ConfigurationError` instead of being silently read as a Rational or failing with `RangeError`
- fix: an out-of-range `machine_id` reaching the native extension raises `ArgumentError` instead of a non-rescuable `fatal`
- perf: fork detection moved to a `pthread_atfork` handler, so `Snowflaked.id` no longer calls `getpid` twice per ID. `parse` uses cached static symbols
- fix: mark the native extension Ractor-safe (`rb_ext_ractor_safe`), so `Snowflaked.id` and the other readers work from a non-main Ractor instead of raising `Ractor::UnsafeError`. Set up the gem on the main Ractor first, as documented
- fix: generate IDs in `before_create` instead of `before_validation`, so `save(validate: false)` gets IDs; `insert_all`/`upsert_all` still skip generation (documented). IDs are no longer available during validations
- fix: silence the Rust panic output for the expected clock-backwards panic; it is still raised as a `RuntimeError`
- docs: rewrite the [Configuration](README.md#configuration) section with one `configure` example. It documents how to choose an epoch, the machine ID resolution order (`config.machine_id` takes priority over `SNOWFLAKED_MACHINE_ID` and `MACHINE_ID`), the collision odds of the hostname and PID fallback across hosts, which processes need their own machine ID, Puma cluster mode and Kubernetes setup, and clock-backwards behavior. It no longer recommends leaving `machine_id` unset in Puma cluster mode

## 0.3.0 (2026-07-17)

- feat: epoch now defaults to Jan 1st. 2024, old behavior can be maintained by setting epoch to nil in the configuration
- chore: dropped support to Rails <= 7.2 and ruby < 3.3
- fix: Ruby now owns configuration resolution and locks it before native extension initialization to prevent race conditions

## 0.2.0 (2026-02-27)

- feat: replace RwLock with arc-swap to prevent fork deadlocks and eliminate read contention (#20)
- fix: harden native extension against lock poisoning and reduce lock contention
- fix: performance improvements and consolidations (#15)

## 0.1.4 (2026-01-14)

- feat: optimize ID generation performance
- chore: added benchmarks

## 0.1.3 (2026-01-11)

- fix: memoize `table_exists?`
- fix: handle processing fork sharing the same PID

## 0.1.2 (2026-01-10)

- fix: correctly offset the epoch when configured
- chore: refresh appraisal gemfiles with latest Rails

## 0.1.1 (2026-01-09)

- Fix loading of precompiled extension for the current Ruby version

## 0.1.0 (2026-01-08)

- Initial release.
