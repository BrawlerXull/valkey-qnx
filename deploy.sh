#!/usr/bin/env bash
# Copy the stripped QNX binaries (from build.sh) to a QNX 8.0 target over SSH.
#
#   QNX_HOST=root@192.168.1.50 ./deploy.sh
#   QNX_HOST=root@localhost QNX_PORT=2222 QNX_KEY=~/.qnxport/target/id_ed25519 ./deploy.sh
#
# QNX_DIR is the directory on the target (default /data/home/root/valkey).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${1:-$HERE/build}/valkey/bin"   # stripped by build.sh
: "${QNX_HOST:?set QNX_HOST, e.g. root@192.168.1.50}"
PORT="${QNX_PORT:-22}"
DIR="${QNX_DIR:-/data/home/root/valkey}"
SSH_OPTS=(-p "$PORT" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
[ -n "${QNX_KEY:-}" ] && SSH_OPTS+=(-i "$QNX_KEY")

for b in valkey-server valkey-cli valkey-benchmark; do
  [ -x "$BIN/$b" ] || { echo "missing $BIN/$b: run ./build.sh first" >&2; exit 1; }
done

ssh "${SSH_OPTS[@]}" "$QNX_HOST" "mkdir -p $DIR && cd $DIR && rm -f valkey-server valkey-cli valkey-benchmark"  # QNX will not overwrite a busy executable
scp -q -P "$PORT" "${SSH_OPTS[@]:2}" "$BIN"/valkey-* "$HERE/smoke-test.sh" "$QNX_HOST:$DIR/"
echo "Copied to $QNX_HOST:$DIR. Run on the target:  cd $DIR && sh smoke-test.sh"
