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
# It also fails if a command exits with a status it should not. Above
# all, `run` must keep running until it is stopped: it needs `flock` in
# the image (Detchi.Lock), and the image of a run that cannot start must
# not be pushed.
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

# check NAME STATUS COMMAND: runs COMMAND in a new container of the
# image, then prints the peak memory and the CPU time of that container,
# and the exit status of COMMAND. Fails if the peak is over LIMIT_MB, or
# if the exit status is not STATUS; then the output of COMMAND goes to
# stderr.
check() {
  name=$1
  want=$2
  command=$3
  # The memory limit keeps a regression from taking the host down; it
  # then shows as a peak at the limit, and fails all the same.
  result=$(docker run --rm \
    --ulimit "nofile=$nofile:$nofile" \
    --memory=1g --memory-swap=1g \
    -v "$dir/detchi.yml:/etc/detchi/detchi.yml:ro" \
    --entrypoint sh "$image" -c "
      n=\$(ulimit -n)
      { $command; } >/tmp/check.out 2>&1
      status=\$?
      peak=\$(( \$(cat /sys/fs/cgroup/memory.peak) / 1048576 ))
      cpu=\$(sed -n 's/^usage_usec //p' /sys/fs/cgroup/cpu.stat)
      [ \$status -eq $want ] || cat /tmp/check.out >&2
      echo \"\$n \$peak \$cpu \$status\"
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
  if [ "$4" -ne "$want" ]; then
    verdict=FAIL
    failed=1
  fi
  printf '%-4s  %-14s  peak %5d MB  cpu %6d ms  exit %3d (want %d)\n' \
    "$verdict" "$name" "$2" "$(($3 / 1000))" "$4" "$want"
}

check --version 0 "detchi --version"
check check-config 0 "detchi check-config"
# 1: nothing has been written to data_dir, so every target is stale.
check status 1 "detchi status -q"
# run must still be running after 10 seconds, long enough to resolve the
# names and to send every kind of probe, and then stop with 0 on SIGTERM.
# A run that cannot start (with no flock in the image, say: Detchi.Lock)
# exits with 1 at once; kill then fails, and so does the check.
check run 0 'detchi run & pid=$!; sleep 10; kill -TERM $pid 2>/dev/null && wait $pid'

if [ "$failed" -ne 0 ]; then
  echo "peak memory over $limit_mb MB, or an unexpected exit status" >&2
  exit 1
fi
