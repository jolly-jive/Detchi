# Operation

English | [日本語](operation.ja.md)

How to build, run, stop, and watch Detchi.

## Contents

- [Building](#building)
- [Commands](#commands)
- [Starting](#starting)
- [Stopping](#stopping)
- [Changing the config, and upgrading](#changing-the-config-and-upgrading)
- [Logs](#logs)
- [Checking that Detchi is working](#checking-that-detchi-is-working)
- [What Detchi writes](#what-detchi-writes)
- [Running in a container](#running-in-a-container)
- [Memory and the open-file limit](#memory-and-the-open-file-limit)
- [Crash dumps](#crash-dumps)

## Building

Detchi is distributed as source tags, and built into an escript: one file, `detchi`.

```sh
git clone https://github.com/jolly-jive/detchi.git
cd detchi
git checkout <tag>
mix deps.get
MIX_ENV=prod mix escript.build   # writes ./detchi
```

- Building needs Elixir 1.19 or later and Erlang/OTP 28 or later.
- Running needs Erlang/OTP 28 or later. The escript does not include ERTS, and its first line is `#! /usr/bin/env escript`, so `escript` must be on `PATH`.
  - Every command checks this first: on an older Erlang/OTP, it prints `detchi: Erlang/OTP 28 or later is needed; this is OTP 27` to standard error and exits with 1.
  - Build the escript on the Erlang/OTP that runs it, or an older one (28 or later). An escript built on a newer Erlang/OTP may not load at all on an older one: it then fails before that check, with errors such as `undefined function nil_escript:main/1`, and exits with 127.
- `detchi run` also needs `/bin/sh` and the `flock` command on `PATH` (from util-linux, or BusyBox as on Alpine), to lock `data_dir` (see [Starting](#starting)).
- Detchi runs on Linux only.

To build a container image instead, see [Running in a container](#running-in-a-container).

## Commands

| Command | |
| --- | --- |
| `detchi run` | Runs as a service, recording measurements, until it is stopped. |
| `detchi check-config` | Checks the config file and exits (see [Configuration](configuration.md#checking-the-file)). |
| `detchi check-config --fingerprints` | Also prints the config fingerprint of each target. |
| `detchi status` | Prints when each target was last written, and exits (see [Checking that Detchi is working](#checking-that-detchi-is-working)). |
| `detchi status -q` | Prints only the targets that are not written to. |
| `detchi --version` | Prints the version. |
| `detchi --help` | Prints the usage. |

The config file is `$DETCHI_CONFIG`, or `/etc/detchi/detchi.yml`.

| Exit status | |
| --- | --- |
| 0 | Success. For `detchi run`, it was stopped by SIGTERM or SIGHUP. |
| 1 | An error: the config has errors, or `detchi run` could not start. For `detchi status`, also a target that is not written to. |
| 2 | Wrong usage (an unknown command or option). |

## Starting

`detchi run`:

1. Reads and checks the config file. With errors, prints them to stderr and exits with 1. Warnings go to the log.
2. Checks that it can open the ICMP sockets that the ICMP probes need. If not, prints why to stderr and exits with 1: `net.ipv4.ping_group_range` must include the group of the user.
3. Locks `data_dir`, so that a second `detchi run` cannot write to the same records: it makes `data_dir` if it is missing, and locks the file `<data_dir>/.detchi.lock` with `flock`. If another `detchi run` holds the lock, or `data_dir` or the lock cannot be made, prints why to stderr and exits with 1. The lock holds against another container on the same volume too.
4. Writes the files of the SNMP manager of Erlang into a new directory `<temporary directory>/detchi-<OS pid>-<random>/`, readable only by its user, and removes them when it stops. The temporary directory is the first writable one of `TMPDIR`, `TEMP`, `TMP`, `/tmp`, and, as a last resort, the current directory. If none is writable, Detchi exits with 1.
5. Writes a `start` line to the file of each target, and starts measuring.

The lock is released when Detchi ends, however it ends, SIGKILL included: one left behind never keeps Detchi from starting. If the lock is lost while Detchi runs (the process that holds it, a child of Detchi, was killed), Detchi logs it, writes its `stop` lines, and exits with 1. `detchi check-config` and `detchi status` take no lock, and run alongside a running Detchi.

The first measurement of a probe comes within its `interval` after the start, at the phase taken from its names (see [Configuration](configuration.md#probes)).

A host name that cannot be looked up at startup does not stop Detchi (see [Configuration](configuration.md#host-and-family)).

Keep the clock of the machine right: run an NTP client such as chrony, and, strongly recommended, give the machine an RTC with a battery, so that the clock is right from boot. A Raspberry Pi 5 has an RTC, which needs a battery to keep the time while the power is off; earlier models need an RTC module. The `ts` of the lines, the dates of the files, and the deletion of old files all go by the wall clock. When the clock is set by hand, check it before starting Detchi: a clock set more than `retention_days` days ahead makes Detchi delete every record file at startup (see [Records](records.md#files)).

## Stopping

Stop Detchi with **SIGTERM** (`kill`, `docker stop`, `systemctl stop`) or SIGHUP. It then:

- stops waiting for the answers of requests in flight, without writing their lines, so that it stops within the 10 seconds of `docker stop`,
- writes a `stop` line to the file of each target, with the count of the requests it stopped waiting for (`abandoned`),
- closes the files, and exits with 0.

SIGHUP does not reload the config; it stops Detchi, as SIGTERM does.

SIGINT (Ctrl-C in a terminal) stops Detchi at once, **without a `stop` line**, with exit status 130. The records then look as if Detchi had crashed. The Erlang VM does not let Detchi handle SIGINT.

## Changing the config, and upgrading

Detchi reads the config only at startup. To change it:

1. Edit the file.
2. Run `detchi check-config`. With an error, Detchi would not start.
3. Restart Detchi.

The restart shows in the records as `stop` and `start` lines. With an interval of 60 seconds, a restart loses about one measurement.

To upgrade, build the new tag and restart in the same way. Check the config with the new `detchi check-config` first: a new version can add checks. A new version can also change the config fingerprints without a change of the config (see [Configuration](configuration.md#changing-the-config)).

## Logs

Detchi logs to stdout, one line per message with the time and the level:

```
00:05:48.543 [error] core1: dropping lines: cannot write /var/lib/detchi/core1/core1-2026-10-28.jsonl (eacces)
00:05:53.921 [notice] SIGTERM received - shutting down
```

What is logged:

- warnings of the config, at startup,
- lines that cannot be written, or are dropped while writing has stalled (`dropping lines`), and when they can be written again (`writing again`),
- record files that cannot be compressed or deleted (they are tried again later),
- the details of `internal` errors of probes.

Detchi keeps running when it cannot write, so that it can go on when the disk has room again. Watch the log, or the records (below), to notice it.

Credentials never appear in the log.

## Checking that Detchi is working

Detchi writes a line for every measurement, failures included, so a target whose file is written to recently is being measured.

`detchi status` checks this for each target in the config:

```
$ detchi status
ok     core1  last 2026-10-24T01:23:45+09:00  age 12s    limit 121s
stale  sw1    last 2026-10-24T01:05:02+09:00  age 1135s  limit 121s
stale  sw2    never written                              limit 121s
```

- `last` is when the files of the target were last modified, and `age` how long ago that was. Just after midnight, the file of the previous day can be newer than the one of today, so the files of the two latest dates are looked at.
- A target is `stale` when `age` is longer than `limit`, or when it has never been written. `limit` is twice the shortest `interval` of its probes plus the longest `timeout`, and at least 30s. With the defaults (`interval` 60s, `timeout` 1s), it is 121s.
- `-q` prints only the `stale` lines, and nothing when every target is `ok`.
- It exits with 0 when every target is `ok`, and with 1 when a target is `stale`, or when it cannot tell: the config has errors, or a directory in `data_dir` cannot be read. Those errors, and the warnings of the config, go to stderr. A missing `data_dir` is not an error: every target is `never written`.
- The exit status fits the `HEALTHCHECK` of a container, which takes 0 as healthy and 1 as unhealthy.

`detchi status` reads the config file and `data_dir`, and writes nothing. It does not talk to the running Detchi: a Detchi that has stopped and one that is stuck look the same, not written to.

Things to know:

- It reads the config file as it is now. A target added without restarting Detchi is `never written`.
- When the wall clock jumps forward (when chrony sets the clock of a machine without an RTC, for example), a target can look `stale` until its next line is written. A file modified in the future (the clock jumped back) counts as written now.

## What Detchi writes

| Where | What |
| --- | --- |
| `data_dir` | The records. Directories are 0755 and files 0644 whatever the umask is, so that other users can read and download them. Also `.detchi.lock`, an empty file for the lock (see [Starting](#starting)), which is left in place when Detchi stops. |
| The temporary directory | The files of the SNMP manager, a few KB, removed at a stop by SIGTERM or SIGHUP. A stop by another signal (SIGINT, for example) leaves the directory behind, one for each such stop. |
| stdout | The log. |
| stderr | Errors that stop `detchi run` at startup, the output of `detchi check-config` when there are errors, and the errors and warnings of `detchi status`. |

Detchi writes nothing else: no PID file, and no crash dump unless asked for (see [Crash dumps](#crash-dumps)).

Detchi needs no privileges: no root, no capabilities, and no setuid. The config file must be readable by the user that runs it, and `data_dir` writable.

## Running in a container

Each release is published on Docker Hub as [`cayenneryo/detchi`](https://hub.docker.com/r/cayenneryo/detchi), for amd64 and arm64 (a Raspberry Pi, for example).

| Tag | |
| --- | --- |
| `0.2.5` | That release. |
| `0.2` | The latest release of 0.2. |
| `latest` | The latest release. |

```sh
docker pull cayenneryo/detchi:0.2.5
```

Pin a version (`0.2.5`) rather than `latest`, and upgrade as in [Changing the config, and upgrading](#changing-the-config-and-upgrading): check the config with the new image before switching.

The image is built from the `Dockerfile` of the repository. To build it yourself:

```sh
git clone https://github.com/jolly-jive/detchi.git
cd detchi
git checkout <tag>
docker build -t detchi .
```

The `Dockerfile` builds the escript in a first stage, and runs it on `erlang:28-alpine`. Both images are multi-arch, so it builds on amd64 and on arm64 alike.

The image:

- runs `detchi run` as the user `detchi` (uid 1000, gid 1000);
- reads the config at `/etc/detchi/detchi.yml`, and writes to `/var/lib/detchi` (the default `data_dir`);
- has `tzdata`, so `TZ` works;
- takes the other commands as arguments: `docker run --rm cayenneryo/detchi:0.2.5 --version`.

An example of Compose, with the config and the records in the directory of `compose.yaml`:

```yaml
services:
  detchi:
    image: cayenneryo/detchi:0.2.5   # or detchi, if built yourself
    restart: unless-stopped
    environment:
      TZ: Asia/Tokyo
    read_only: true
    tmpfs:
      - /tmp
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    ulimits:
      nofile: 65536
    mem_limit: 512m
    memswap_limit: 512m
    volumes:
      - ./detchi.yml:/etc/detchi/detchi.yml:ro
      - ./data:/var/lib/detchi
    healthcheck:
      test: ["CMD", "detchi", "status", "-q"]
      interval: 5m
      timeout: 20s
      start_period: 30s
```

```sh
mkdir data                                    # before the first start; see below
chmod 600 detchi.yml
docker compose run --rm detchi check-config
docker compose up -d
docker compose logs -f
```

What the settings are for:

- **`TZ`**: the dates of the files and the offsets of `ts`.
- **The volume at `data_dir`** holds the records. uid 1000 must be able to write to it. Create the directory before the first start: Docker creates a missing directory of a bind mount as root, and Detchi then cannot write, and exits at startup (`detchi: cannot create /var/lib/detchi/.detchi.lock (eacces)`).
- **The config file** must be readable by uid 1000. It holds the SNMP credentials, so make it 0600, owned by uid 1000.
- **`read_only: true`** works, with a tmpfs at `/tmp` (or `TMPDIR`) for the files of the SNMP manager.
- **`security_opt: no-new-privileges:true`** and **`cap_drop: [ALL]`** work: Detchi needs no setuid and no capabilities.
- **A user other than root.** The default `net.ipv4.ping_group_range` of Docker allows ICMP sockets for every group. To run as another uid, set `user:`; that uid must then read the config and write the records.
- **`restart: unless-stopped`** brings Detchi back after a crash. Run `detchi check-config` before a restart: with an error in the config, the container keeps restarting without measuring.
- **`ulimits: nofile`** and **`mem_limit`** / **`memswap_limit`** keep the container within bounds on a small host. Where Docker or containerd runs with `LimitNOFILE=infinity`, the open-file limit in a container is about a billion; see [Memory and the open-file limit](#memory-and-the-open-file-limit). 512 MB leaves plenty of room: one VM of Detchi takes about 60 MB.
- **`healthcheck`**: `detchi status -q` exits with 0 when every target is being written to, and 1 otherwise (see [Checking that Detchi is working](#checking-that-detchi-is-working)). Each check starts an Erlang VM of its own (about 0.5 seconds and 60 MB on a Raspberry Pi 5), so the example checks every 5 minutes; with the default 3 retries, a container shows as unhealthy within about 15 minutes. Docker itself does not restart an unhealthy container. The image has no `HEALTHCHECK` of its own; whether to use one is up to you.
- `docker stop` sends SIGTERM, and Detchi stops within its 10 seconds.
- The log is on stdout: `docker logs` or `docker compose logs`.
- Detchi only sends requests out. It opens no port for others to connect to; the SNMP manager receives the answers on a UDP port chosen by the OS, on every address of the host. It takes in only what comes from the addresses and ports of the SNMP targets, and drops anything else with no log and no answer.

To use an image of your own, build the escript as in [Building](#building), and run it on an image with Erlang/OTP 28 or later. On Alpine, add the `tzdata` package.

## Memory and the open-file limit

The Erlang VM sizes its table of ports by the open-file limit (`ulimit -n`), up to about 134 million ports. Where that limit is huge, every start of the VM takes gigabytes, whatever it then does.

The limit is huge where Docker or containerd runs with `LimitNOFILE=infinity`, as in the systemd units of some distributions: `ulimit -n` in a container is then 1073741816. Detchi 0.2.0 took about 2 GB there at every start of the VM, `detchi status` included, and so at every `healthcheck`. On a Raspberry Pi with 4 GB, that drove the host into swap until it stopped answering.

Since 0.2.1, the escript sets the limit itself (`+Q 65536`, the default of the VM under a smaller `ulimit -n`), for every command, in a container or not. One VM of Detchi then takes about 60 MB. Detchi needs only a few ports: its probes use sockets, which are not ports, and the number of targets is not bound by this limit.

To check what a container gets:

```sh
docker run --rm --entrypoint sh cayenneryo/detchi:0.2.5 -c 'ulimit -n'
```

Still, set `ulimits: nofile` and `mem_limit` as in the Compose example: other programs in a container can have the same problem, and a limit on memory keeps one container from taking the host down.

Options of the Erlang VM can be given in environment variables. `ERL_FLAGS` and `ERL_ZFLAGS` come after the options of the escript, and so can change `+Q`; `ERL_AFLAGS` and `ERL_MAX_PORTS` come before them, and cannot. Other options in `ERL_FLAGS` (`+S 1`, for example) leave `+Q 65536` as it is.

## Crash dumps

When the Erlang VM crashes, it can write a crash dump (`erl_crash.dump`). Detchi turns this off by default: a dump holds the memory of the processes, and so the SNMP communities of the config.

To get a dump while investigating a crash, set both variables when starting Detchi:

```sh
ERL_CRASH_DUMP=/var/tmp/detchi.dump ERL_CRASH_DUMP_SECONDS=60 detchi run
```

- `ERL_CRASH_DUMP` is where to write it. `ERL_CRASH_DUMP_SECONDS` is the time allowed to write it; `0` (the default of Detchi) writes none.
- A dump is several MB. Put it somewhere writable and lasting: not a tmpfs, which is lost when the container stops.
- **The dump holds the credentials.** Delete it when done, and do not share it as it is.

Without a dump, the reason for a stop is still in the log, just before it stops (`Kernel pid terminated ...` and so on).
