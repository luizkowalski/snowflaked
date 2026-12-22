# Snowflaked

[![CI](https://github.com/luizkowalski/snowflaked/actions/workflows/ci.yml/badge.svg)](https://github.com/luizkowalski/snowflaked/actions/workflows/ci.yml)
[![Gem Version](https://badge.fury.io/rb/snowflaked.svg)](https://badge.fury.io/rb/snowflaked)
[![Downloads](https://img.shields.io/gem/dt/snowflaked.svg)](https://rubygems.org/gems/snowflaked)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE.txt)

A fast, thread-safe Snowflake ID generator for Ruby, written in Rust. It works with any database, and it costs next to nothing compared to database-generated IDs ([benchmarks](benchmarks/README.md)).

A Snowflake ID is a 64-bit integer made of a timestamp, a machine ID and a sequence number. That means IDs sort by age: IDs from one process always go up, and IDs from different processes sort by the millisecond they were made (as long as they share an epoch).

## Getting started

Add the gem:

```ruby
gem "snowflaked"
```

Tell it when your [epoch](#epoch) starts:

```ruby
# config/initializers/snowflaked.rb
Snowflaked.configure do |config|
  config.epoch = Time.utc(2024, 1, 1)
end
```

And you're ready:

```ruby
Snowflaked.id
# => 7193489234823847936
```

If more than one process will generate IDs, read [Machine ID](#machine-id) too.

You need Ruby 3.3 or newer. The gem depends on `railties` 8.0 or newer, even outside Rails. There are precompiled gems for Linux and macOS; elsewhere (including x64 Windows) it compiles on install, so you'll need Rust 1.85 or newer.

## Rails

Every model gets a Snowflake `:id` automatically:

```ruby
class User < ApplicationRecord
end

User.create!
# => #<User id: 7193489234823847936>
```

Want Snowflake IDs in other columns too? Create them with `t.snowflake`, and they're picked up automatically:

```ruby
create_table :users do |t|
  t.snowflake :external_id
end
```

For a `bigint` column you already have, name it in the model with `snowflake_id`. You can also use it to turn off the automatic `:id`:

```ruby
snowflake_id :uid                     # :id and :uid
snowflake_id :external_id, id: false  # only :external_id
snowflake_id id: false                # nothing
```

Subclasses use their parent's settings. If a subclass calls `snowflake_id` itself, its own list replaces the parent's.

Two things to watch out for:

- IDs are assigned in a `before_create` callback. They don't exist yet during validations, and `insert_all` and `upsert_all` skip callbacks, so call `Snowflaked.id` yourself there.
- SQLite has no column comments, which is how `t.snowflake` columns are detected. With SQLite, list them with `snowflake_id`.

## Configuration

Configure once, while your app boots and before it starts any threads or Ractors. The settings lock once they're in use.

| Setting | Required? | What it is |
| --- | --- | --- |
| `epoch` | Yes | The moment your timestamps count from. Without it you get a `Snowflaked::ConfigurationError` |
| `machine_id` | No | A number that keeps processes from generating the same ID |

### Epoch

IDs store time as milliseconds since the epoch. There's room for about 69 years, so pick a date close to where your data starts:

| Your IDs come from | Set `config.epoch` to |
| --- | --- |
| A new app | `Time.utc(2024, 1, 1)` |
| Snowflaked 0.2.0 or earlier, or `epoch = nil` | `nil` (the Unix epoch) |
| Snowflaked 0.3.0 with no `epoch` set | `Time.utc(2024, 1, 1)` |

It has to be `nil` or a `Time` between 1970 and now (`TimeWithZone` works). For a Unix timestamp, use `Time.at(seconds)`.

> [!WARNING]
> Don't change the epoch once you have IDs. Old ones will decode to the wrong date and sort after all the new ones.

When the 69 years run out, `Snowflaked.id` raises a `RangeError` instead of reusing old IDs. That's 2093-09-06 for a 2024 epoch and 2039-09-07 for the Unix epoch, so plan your move to a new column before then.

### Machine ID

Every process that generates IDs at the same time needs its own machine ID, or two of them can produce the same ID in the same millisecond. That includes each Puma worker, job process (Sidekiq, GoodJob, Solid Queue) and console, on every host. Threads in one process are fine.

What you need to do depends on your setup:

| Your setup | What to do |
| --- | --- |
| One process, any number of threads | Nothing |
| One Puma server with several workers, and nothing else generating IDs | Nothing. Don't set a fixed `machine_id`, or all workers will share it |
| Anything bigger, on PostgreSQL, MySQL or MariaDB | [Let the database hand them out](#database-machine-ids) |
| Anything bigger, on another database or PgBouncer in transaction mode | [Set them yourself](#setting-machine-ids-yourself) |

> [!WARNING]
> Duplicates can also happen over time: a restarted process may repeat IDs if it reuses a machine ID before its clock passes the old process's last timestamp. Your primary key will catch that. Add a unique index to any other Snowflake column that must be unique.

#### Database machine IDs

```ruby
config.machine_id = :database
```

Each process grabs a free machine ID using an advisory lock the first time it generates or parses an ID, or when you call `ractorize!`. The lock goes away when the process stops, even if it crashes, so there's nothing to number by hand.

Good to know before you switch:

- Use it in every process that generates IDs. A number you set yourself can collide with a leased one.
- Each process holds one extra database connection, outside the Rails pool. Leave `database.yml`'s pool size alone, but count it against your server's connection limit. It's named `snowflaked` if your database driver supports it (`pg` and `mysql2` do), so it's easy to spot.
- It doesn't work with PgBouncer in transaction mode, because the lock belongs to a single session. With `advisory_locks: false` in `database.yml`, you'll get a `Snowflaked::ConfigurationError`.
- If the connection drops, the lock is released but the process keeps its number, so a new process could lease it too. That's about a 1 in 1000 chance for each new process.
- MySQL and MariaDB close idle connections after `wait_timeout`, which Rails sets to about 24 days. If your processes live longer, raise it in `database.yml`.
- On macOS, `pg` can crash when connecting from a forked process. Setting `gssencmode: disable` in `database.yml` fixes it.

The extra connections grow with your processes, not your threads. With 4 Puma workers per pod and 5 threads each, your workers open at most:

| Pods | Without `:database` | With `:database` |
| --- | --- | --- |
| 1 | 20 | 24 |
| 10 | 200 | 240 |
| 20 | 400 | 480 |

#### Setting machine IDs yourself

If each host or container runs just one process, set `SNOWFLAKED_MACHINE_ID`. Don't use it with several Puma workers: they'd all get the same value.

For Puma workers, give each one a number as it boots:

```ruby
# config/puma.rb
WORKERS = 4
workers WORKERS

before_worker_boot do |index| # on_worker_boot before Puma 7
  pod = Integer(ENV.fetch("POD_INDEX", "0"), 10)
  ENV["WORKER_MACHINE_ID"] = ((pod * WORKERS) + index).to_s
end
```

```ruby
# config/initializers/snowflaked.rb, inside configure
config.machine_id = -> { ENV.fetch("WORKER_MACHINE_ID", "1023") }
```

Anything that isn't a Puma worker falls back to `1023`. That includes the Puma master with `preload_app!`, so never give `1023` to a worker. Give each job process its own `WORKER_MACHINE_ID`, outside the range your workers use.

On Kubernetes, only StatefulSet pods have an index (1.28 or newer):

```yaml
env:
  - name: POD_INDEX
    valueFrom:
      fieldRef:
        fieldPath: metadata.labels['apps.kubernetes.io/pod-index']
```

If a pod runs a single process, you can use that field for `SNOWFLAKED_MACHINE_ID` directly. Every StatefulSet starts at 0, so give each its own range. Deployment pods have no index, so use [database machine IDs](#database-machine-ids) there.

During a deploy, old and new processes running side by side mustn't share a number either.

#### Where the machine ID comes from

It's a number from `0` to `1023`, picked once per process from the first of these that's set:

1. `config.machine_id`: an integer, a string like `"42"`, a proc returning either, or `:database`
2. `SNOWFLAKED_MACHINE_ID`
3. `MACHINE_ID`
4. A fallback made from the hostname and process ID

Anything else, like `1.9`, `"0x10"` or `1024`, raises a `Snowflaked::ConfigurationError`.

The fallback is handy, but it's basically random for processes started separately, even on the same host, and it changes on restart. The odds of two sharing a number are 3% with 8 processes, 17% with 20, 53% with 40 and 99% with 100. Forked Puma workers are the exception: they get different numbers, unless their PIDs differ by a multiple of 1024.

## API

```ruby
id = Snowflaked.id

Snowflaked.parse(id)        # => {timestamp_ms: 1735123456789, machine_id: 42, sequence: 0}
Snowflaked.timestamp(id)    # => 2024-12-25 12:34:56 +0000
Snowflaked.timestamp_ms(id) # => 1735123456789
Snowflaked.machine_id(id)   # => 42
Snowflaked.sequence(id)     # => 0
```

## Clocks and Ractors

**If your clock jumps backwards** (an NTP correction, a VM migration), `Snowflaked.id` raises a `RuntimeError` until time catches up, rather than risk a duplicate. NTP in slew mode, the default on most systems, avoids this.

**Ractors work.** If your Rails app calls `ractorize!` (experimental, needs Rails main and Ruby 4.0), the gem needs no setup of its own. Rails itself may still need `define_attribute_methods` called on each model first. Anywhere else, or if you fork after that, generate one ID on the main Ractor before starting any others:

```ruby
Snowflaked.id

Ractor.new { Snowflaked.id }
```

## Development

You'll need [mise](https://mise.jdx.dev):

```bash
mise install
bundle install
bundle exec rake
```

There's also a [TLA+ model](test/tla/README.md) that checks for ID collisions, ordering and decoding. With Java installed, run `bash test/tla/check.sh`.

## Thanks and license

Built on [snowflaked-rs](https://github.com/MrGunflame/snowflaked-rs). MIT licensed.
