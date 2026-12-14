#!/bin/sh
# Smoke test for Valkey on QNX 8.0. Run on the target, in the directory that
# holds valkey-server, valkey-cli and valkey-benchmark (deploy.sh puts it there).
#
#   cd /data/home/root/valkey && sh smoke-test.sh
#
# Each check prints "ok" or "FAIL"; the exit status is the number of failures.
PORT=${PORT:-6380}
DIR=$(pwd)
CLI="./valkey-cli -p $PORT"
fails=0

check() { # check <name> <expected> <actual>; an empty expected value always fails
  if [ -n "$2" ] && [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: expected '$2', got '$3'"; fails=$((fails + 1)); fi
}

echo "== $(uname -a)"
./valkey-server --version

# Change 11: --daemonize yes used to hang (module GIL held across fork()).
rm -f "$DIR/dump.rdb" "$DIR/smoke.log"
./valkey-server --port "$PORT" --daemonize yes --save '' --appendonly no \
  --dir "$DIR" --logfile "$DIR/smoke.log" --pidfile "$DIR/smoke.pid"
i=0
until [ "$($CLI PING 2>/dev/null)" = PONG ] || [ $i -ge 50 ]; do sleep 0.2; i=$((i + 1)); done
check "daemonized server answers PING" PONG "$($CLI PING 2>/dev/null)"

check "SET" OK "$($CLI SET greeting 'hello from QNX')"
check "GET" "hello from QNX" "$($CLI GET greeting)"
$CLI DEL counter >/dev/null
$CLI INCR counter >/dev/null
check "INCR" 2 "$($CLI INCR counter)"
$CLI DEL l >/dev/null
$CLI RPUSH l a b c >/dev/null
check "LRANGE" "a b c" "$($CLI LRANGE l 0 -1 | tr '\n' ' ' | sed 's/ $//')"
check "Lua EVAL" "hello from QNX" "$($CLI EVAL 'return server.call("GET", KEYS[1])' 1 greeting)"
check "INFO os" QNX "$($CLI INFO server | sed -n 's/^os:\([A-Z]*\).*/\1/p')"
check "event loop" select "$($CLI INFO server | sed -n 's/^multiplexing_api:\([a-z]*\).*/\1/p')"

# BGSAVE forks a child that writes the RDB file.
bgsave() {
  $CLI BGSAVE >/dev/null
  i=0
  until [ "$($CLI INFO persistence | sed -n 's/^rdb_bgsave_in_progress:\([0-9]\).*/\1/p')" = 0 ] || [ $i -ge 100 ]; do sleep 0.2; i=$((i + 1)); done
  $CLI INFO persistence | sed -n 's/^rdb_last_bgsave_status:\([a-z]*\).*/\1/p'
}
check "BGSAVE" ok "$(bgsave)"

# Change 12: a large compressible value. lzf_compress() overflowed the 512 KB
# default main-thread stack in the save child (SIGDOOM).
$CLI EVAL 'server.call("SET", "big", string.rep("abcdefgh", 200000)) return 1' 0 >/dev/null
check "BGSAVE with a 1.6 MB value" ok "$(bgsave)"
$CLI DEL big >/dev/null

# Change 10: more clients than QNX's default FD_SETSIZE of 256.
before=$($CLI INFO stats | sed -n 's/^rejected_connections:\([0-9]*\).*/\1/p')
./valkey-benchmark -p "$PORT" -q -c 300 -n ${BENCH_N:-6000} -t set,get
after=$($CLI INFO stats | sed -n 's/^rejected_connections:\([0-9]*\).*/\1/p')
check "300 clients, none rejected" "$before" "$after"

$CLI SHUTDOWN NOSAVE >/dev/null 2>&1
echo "== $fails failure(s)"
exit $fails
