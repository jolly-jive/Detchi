#!/bin/sh
# Checks that the VM of the image stays small where `ulimit -n` is huge
# (docs/basic-design.md, 3 and 8).
#
#   test/image/check-memory.sh IMAGE [LIMIT_MB]
#
# Under LimitNOFILE=infinity of containerd, `ulimit -n` in a container is
# 1073741816. Without +Q in the escript, the VM sized its port table by
# it, and took about 2 GB at every start. This runs each command of the
# image under that limit, in a container of its own, and fails if the
# peak memory of the container (memory.peak of cgroup v2) is over
# LIMIT_MB (200 by default).
#
# Needs Docker with cgroup v2, and fs.nr_open of the host at least
# 1073741816: no process can have a larger `ulimit -n` than that. systemd
# raises it so; the kernel default is 1048576. To raise it:
#
#   sudo sysctl -w fs.nr_open=1073741816

set -eu

image=${1:?usage: $0 IMAGE [LIMIT_MB]}
limit_mb=${2:-200}
nofile=1073741816

# Docker runs the containers on this host, unless DOCKER_HOST says
# otherwise; then this check is skipped, and runc tells.
if [ -z "${DOCKER_HOST:-}" ] && [ -r /proc/sys/fs/nr_open ]; then
  nr_open=$(cat /proc/sys/fs/nr_open)
  if [ "$nr_open" -lt "$nofile" ]; then
    echo "fs.nr_open is $nr_open, less than $nofile; raise it first:" >&2
    echo "  sudo sysctl -w fs.nr_open=$nofile" >&2
    exit 2
  fi
fi

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

# Every kind of probe, and a host name, so that `run` also opens the
# ports it can: inet_gethost, and the UDP of snmpm. Nothing answers;
# timeouts are fine.
cat >"$dir/detchi.yml" <<'EOF'
data_dir: /var/lib/detchi
defaults:
  interval: 1s
  timeout: 500ms
  snmp_timeout: 500ms
credentials:
  v2c: { version: v2c, community: "check-memory-community" }
  v3:  { version: v3, user: "detchi", auth: sha256, auth_pass: "check-memory-auth", priv: aes128, priv_pass: "check-memory-priv" }
targets:
  - name: local
    host: localhost
    family: ipv4
    snmp: { credential: v2c }
    probes:
      - { name: ping, protocol: icmp }
      - { name: tcp, protocol: tcp, port: 9 }
      - { name: dns, protocol: udp, service: dns }
      - { name: snmp, protocol: snmp, interval: 2s, oids: [1.3.6.1.2.1.1.3.0] }
  - name: v3
    host: 127.0.0.2
    snmp: { credential: v3 }
    probes:
      - { name: snmp, protocol: snmp, interval: 2s, oids: [1.3.6.1.2.1.1.3.0] }
EOF
chmod 644 "$dir/detchi.yml"

failed=0

# check NAME COMMAND: runs COMMAND in a new container of the image, then
# prints the peak memory and the CPU time of that container.
check() {
  name=$1
  command=$2
  # The memory limit keeps a regression from taking the host down; it
  # then shows as a peak at the limit, and fails all the same.
  result=$(docker run --rm \
    --ulimit "nofile=$nofile:$nofile" \
    --memory=1g --memory-swap=1g \
    -v "$dir/detchi.yml:/etc/detchi/detchi.yml:ro" \
    --entrypoint sh "$image" -c "
      n=\$(ulimit -n)
      $command >/dev/null 2>&1
      peak=\$(( \$(cat /sys/fs/cgroup/memory.peak) / 1048576 ))
      cpu=\$(sed -n 's/^usage_usec //p' /sys/fs/cgroup/cpu.stat)
      echo \"\$n \$peak \$cpu\"
    ")
  set -- $result
  if [ "$1" != "$nofile" ]; then
    echo "$name: ulimit -n is $1, not $nofile; this check proves nothing here" >&2
    exit 2
  fi
  verdict=ok
  if [ "$2" -gt "$limit_mb" ]; then
    verdict=FAIL
    failed=1
  fi
  printf '%-4s  %-14s  peak %5d MB  cpu %6d ms\n' "$verdict" "$name" "$2" "$(($3 / 1000))"
}

check --version "detchi --version"
check check-config "detchi check-config"
check status "detchi status -q"
# Long enough to resolve the names and to send every kind of probe.
check run "timeout -s TERM 10 detchi run"

if [ "$failed" -ne 0 ]; then
  echo "peak memory over $limit_mb MB" >&2
  exit 1
fi
