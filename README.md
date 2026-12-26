# <img src="docs/images/detchi.svg" alt="Detchi icon" width="48" align="absmiddle"> Detchi

English | [日本語](README.ja.md)

A service that only collects and records network metrics: the RTT over ICMP / TCP / UDP, and values over SNMP. It runs on Linux, keeps measuring network devices, and writes what it measures to files as JSON Lines.

Detchi does not alert, chart, or compute statistics. Download the records and do that elsewhere.

Written in Elixir/OTP. Made to be built into [Koitohan](https://github.com/jolly-jive/Koitohan) (a small management server for network devices on a Raspberry Pi), but it does not depend on Koitohan.

*The latest release is [v0.2.4](https://github.com/jolly-jive/Detchi/releases/tag/v0.2.4).*

## The name

"でっち (丁稚)", the apprentice of a merchant house in old Osaka. Koitohan is named after the youngest daughter of such a house, so the two live under the same roof. An apprentice's work was hard, but it was also the start of a career: clerk, head clerk, and in the end a shop of one's own. For now Detchi only writes down RTTs and SNMP values; it may learn gNMI and NETCONF as it grows.

## Features (so far)

- RTT over ICMP Echo, TCP connect, and UDP (DNS, NTP, QUIC).
- SNMP get, v2c and v3 (noAuthNoPriv, authNoPriv, and authPriv; MD5, SHA-1 and SHA-2, DES and AES-128).
- One YAML config file, checked strictly: unknown keys, duplicate keys, and wrong types stop Detchi at startup, with the line and column.
- Credentials never appear in the records, error messages, or logs.
- Measurements of a probe start at a fixed phase of its interval, taken from the names, so they are spread out and stay the same across restarts.
- Host names are looked up again at an interval; a failed lookup keeps the last address.
- One record file per target per day (the local date, by `TZ`), compressed with gzip or zstd once the day is over, and deleted after `retention_days`.
- `start` and `stop` lines, a config fingerprint per target, and lines for steps of the wall clock, so gaps and changes can be read from the records.

## Requirements

- Linux.
- Erlang/OTP 28 or later (zstd needs OTP 28). The escript does not include ERTS.
- Elixir 1.19 or later, to build.
- The `flock` command, from util-linux or BusyBox (the image has it).
- For ICMP, `net.ipv4.ping_group_range` must include the group of the user (Detchi uses unprivileged ICMP sockets). The default of Docker is fine.

## Build and run

```sh
mix deps.get
MIX_ENV=prod mix escript.build   # writes ./detchi
```

```sh
./detchi check-config            # check the config file
./detchi run                     # run as a service
./detchi status                  # check that each target is being written to
```

Detchi also runs in a container. Releases are on Docker Hub as `cayenneryo/detchi`, for amd64 and arm64; or build the image yourself:

```sh
docker build -t detchi .
```

An example of Compose, and the settings it needs, are in [Operation](docs/operation.md#running-in-a-container).

The config file is `$DETCHI_CONFIG`, or `/etc/detchi/detchi.yml`. A short example:

```yaml
data_dir: /var/lib/detchi
compression: gzip

credentials:
  campus-v2c: { version: v2c, community: "..." }

targets:
  - name: core1
    host: 192.0.2.1
    snmp:
      credential: campus-v2c
    probes:
      - { name: ping, protocol: icmp }
      - { name: ssh,  protocol: tcp, port: 22 }
      - { name: sysuptime, protocol: snmp, interval: 300s, oids: ["1.3.6.1.2.1.1.3.0"] }
```

To change the config, restart Detchi. SIGHUP does not reload it.

## Documents

- [Configuration](docs/configuration.md): every key of the config file, the defaults, and how the file is checked.
- [Records](docs/records.md): the record files, the lines, what the results mean, and how to read them.
- [Operation](docs/operation.md): building, starting and stopping, logs, containers, and crash dumps.
- [Basic design](docs/basic-design.md) (Japanese only): the background, the decisions, and what is still open.

## Articles

Two articles on Qiita, in Japanese, about Detchi and [NexPinger](https://github.com/jolly-jive/nexpinger):

- [ネットワーク屋が Claude Code と Elixir/OTP で、機器更新の根拠になる「長期記録」の仕組みを作っている話](https://qiita.com/CayenneRyo/items/08ccbfa6a6fcae7cf8bb) (Elixir Advent Calendar 2026, day 20): how they are made with Claude Code.
- [Zabbix と並べて使う、ネットワーク機器の長期記録 Detchi と今を深掘りする NexPinger](https://qiita.com/CayenneRyo/items/88d6c5f391e16084e727) (Zabbix Advent Calendar 2026, day 23): what they are for, used alongside Zabbix.

## Koitohan

[Koitohan](https://github.com/jolly-jive/Koitohan) is a small management server for network devices, by the same author. Detchi is a general service; what is specific to Koitohan is added on the side of Koitohan.

## License

Copyright 2026 Cayenne Ryo

Licensed under the [Apache License 2.0](LICENSE). See also [NOTICE](NOTICE).

## Ice cream

If Detchi saves you some trouble, buy me an ice cream. 🍦

*This is a request, not a license term. Detchi is under Apache-2.0, with no extra conditions.*
