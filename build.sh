#!/usr/bin/env bash
# Cross-build Valkey for QNX 8.0 aarch64le.
#
#   ./build.sh [workdir]            Valkey 9.2.2 + patches/valkey-9.2.2-qnx.patch
#   VALKEY_REF=unstable ./build.sh  upstream unstable + patches/valkey-unstable-qnx.patch
#
# Toolchain, in this order:
#   1. qcc on PATH (you ran `source ~/qnx800/qnxsdp-env.sh`), or
#   2. QNX_SDP_IMAGE=<docker image> with the SDP installed in it (see README).
#
# Output: <workdir>/valkey/src/valkey-{server,cli,benchmark}, and stripped copies
# in <workdir>/valkey/bin (what deploy.sh copies to the target)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REF="${VALKEY_REF:-9.2.2}"
WORK="${1:-$HERE/build}"
SRC="$WORK/valkey"
UPSTREAM=https://github.com/valkey-io/valkey

case "$REF" in
  9.2.2) PATCH="$HERE/patches/valkey-9.2.2-qnx.patch" ;;
  *)     PATCH="$HERE/patches/valkey-unstable-qnx.patch" ;;
esac

mkdir -p "$WORK"
if [ ! -d "$SRC/.git" ]; then
  echo "== clone $UPSTREAM @ $REF"
  git clone --depth 1 --branch "$REF" "$UPSTREAM" "$SRC"
  echo "== apply $(basename "$PATCH")"
  git -C "$SRC" apply "$PATCH"
fi

# uname_S/uname_M: the build host's uname is not QNX. MALLOC=libc: jemalloc is
# not built for QNX. OPTIMIZATION=-O2 skips -flto. One line: it is also passed
# through `bash -lc`, where a newline would end the make command.
MAKE_ARGS='-j8 -C src valkey-server valkey-cli valkey-benchmark uname_S=QNX uname_M=aarch64 CC="qcc -Vgcc_ntoaarch64le" CXX="q++ -Vgcc_ntoaarch64le_cxx" AR=ntoaarch64-ar RANLIB=ntoaarch64-ranlib MALLOC=libc BUILD_TLS=no USE_SYSTEMD=no OPTIMIZATION=-O2'
CHECK='file src/valkey-server src/valkey-cli src/valkey-benchmark && mkdir -p bin && for b in valkey-server valkey-cli valkey-benchmark; do ntoaarch64-strip -o bin/$b src/$b; done'

if command -v qcc >/dev/null 2>&1; then
  echo "== build with $(command -v qcc)"
  (cd "$SRC" && eval make $MAKE_ARGS && eval $CHECK)
elif [ -n "${QNX_SDP_IMAGE:-}" ]; then
  echo "== build in $QNX_SDP_IMAGE"
  # QNX_DOCKER_ARGS: extra `docker run` flags, e.g. the volume that holds the
  # SDP and the hostname/MAC address your SDP licence is bound to.
  # shellcheck disable=SC2086
  docker run --rm --platform linux/amd64 ${QNX_DOCKER_ARGS:-} \
    -v "$SRC":/work -w /work "$QNX_SDP_IMAGE" \
    bash -lc "source \${QNX_SDP_ENV:-/root/qnx800/qnxsdp-env.sh} >/dev/null && make $MAKE_ARGS && $CHECK"
else
  echo "No QNX toolchain: source qnxsdp-env.sh first, or set QNX_SDP_IMAGE." >&2
  exit 2
fi

# Refuse to report success for anything but QNX aarch64 executables.
for b in valkey-server valkey-cli valkey-benchmark; do
  if ! file "$SRC/src/$b" | grep -q 'ARM aarch64.*ldqnx'; then
    echo "error: $SRC/src/$b is not a QNX aarch64 executable:" >&2
    file "$SRC/src/$b" >&2
    exit 1
  fi
done
echo "== ok: QNX 8.0 aarch64le binaries in $SRC/src, stripped in $SRC/bin"
