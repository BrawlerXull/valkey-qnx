# Valkey on QNX 8.0

A port of [Valkey](https://github.com/valkey-io/valkey), the BSD-licensed in-memory key/value server (the open-source
fork of Redis), to **QNX 8.0** on aarch64le. `valkey-server`, `valkey-cli` and `valkey-benchmark` build with the QNX
SDP's `qcc` and run on QNX 8.0: daemonized server, Lua scripting, background saves of large values, and 300 concurrent clients.

- **Upstream project:** https://github.com/valkey-io/valkey (referenced by URL; this repository does not copy its history)
- **Upstream:** findings contributed to the QNX 8.0 support discussion, [valkey-io/valkey#5722](https://github.com/valkey-io/valkey/issues/5722#issuecomment-7709562735). See [Upstream](#upstream)
- **Ported release:** tag `9.2.2`. The same changes also apply to current `unstable`.
- **Size of the port:** 8 files, +64/−5 lines. No new files in the Valkey tree, nothing vendored.

| File | What it is |
|---|---|
| [`patches/valkey-9.2.2-qnx.patch`](patches/valkey-9.2.2-qnx.patch) | The port, against release tag `9.2.2` |
| [`patches/valkey-unstable-qnx.patch`](patches/valkey-unstable-qnx.patch) | The same changes against current `unstable`, clang-format-18 clean |
| [`build.sh`](build.sh) | Clones upstream at the tag, applies the patch, cross-builds with `qcc` |
| [`deploy.sh`](deploy.sh) | Strips the binaries and copies them to a QNX target over SSH |
| [`smoke-test.sh`](smoke-test.sh) | Runs on the target: daemonize, commands, Lua, BGSAVE (small and 1.6 MB), 300 clients; prints ok/FAIL |
| [`docs/CHANGES.md`](docs/CHANGES.md) | Every change: the error, the QNX reason, the fix |
| [`docs/RESULTS.md`](docs/RESULTS.md) | Captured output from QNX 8.0: build, smoke test, benchmark |
| [`evidence/`](evidence/) | `fork-mutex.c` (the change 11 repro), scan of the unmodified tree, build and target logs |

## Build and run

You need the QNX SDP 8.0 (free [non-commercial licence](https://www.qnx.com/products/everywhere/)) and a QNX 8.0 target:
a board, or a QEMU VM made with the SDP's `mkqnximage --type=qemu --arch=aarch64le`.

```sh
# 1. Build (Linux or macOS host with the SDP installed)
source ~/qnx800/qnxsdp-env.sh
./build.sh                         # -> build/valkey/bin/valkey-{server,cli,benchmark}, stripped

# 2. Copy to the target
QNX_HOST=root@<target-ip> ./deploy.sh

# 3. Test on the target
ssh root@<target-ip> 'cd /data/home/root/valkey && sh smoke-test.sh'
```

`build.sh` can also build inside a Docker image that has the SDP installed: set `QNX_SDP_IMAGE` (and `QNX_DOCKER_ARGS` for
the volume and licence-bound hostname). `VALKEY_REF=unstable ./build.sh` builds current upstream with the PR's patch.

Run the server yourself on the target:

```sh
./valkey-server --daemonize yes --save '' --logfile /data/home/root/valkey.log
./valkey-cli SET greeting "hello from QNX" && ./valkey-cli GET greeting
```

## What QNX needed

Twelve problems, in the order the build and the runs hit them. Details, error text and reasoning in
[docs/CHANGES.md](docs/CHANGES.md).

| # | Problem on QNX | Fix |
|---|---|---|
| 1 | No QNX branch in `src/Makefile`: QNX gets the Linux link line (`-ldl -lrt`, libraries QNX does not have) and no `-lsocket` | QNX branch: `-lsocket`, `-rdynamic`, `-DFD_SETSIZE=16384` |
| 2 | `#define _XOPEN_SOURCE` with no value: QNX `<sys/platform.h>` stops with `#error` | `_XOPEN_SOURCE 700` on QNX |
| 3 | Under strict POSIX, QNX hides `asprintf` and friends | `#define _QNX_SOURCE` (QNX's `_GNU_SOURCE`) |
| 4 | QNX `<limits.h>` `#undef`s `IOV_MAX` | `IOV_MAX = UIO_MAXIOV` (1024, as on Linux) |
| 5 | QNX `<sys/param.h>` has no `MIN`/`MAX` | Define them if missing |
| 6 | `struct timezone` is incomplete on QNX | Use the POSIX `timezone` global, like Linux |
| 7 | QNX `<net/netbyte.h>` defines `bswap16/32/64` as macros | Include it first, `#undef` the macros |
| 8 | QNX `<malloc.h>` already has a `struct malloc_stats` | Rename Valkey's to `valkey_malloc_stats` |
| 9 | `bzero()` is not declared by any QNX header | `memset()` |
| 10 | **Run time:** `Failed creating the event loop`. QNX has no epoll/kqueue, so Valkey uses `select()`, and `FD_SETSIZE` is 256 while the loop needs 10,128 | `-DFD_SETSIZE=16384` (QNX honours an override) |
| 11 | **Run time:** `--daemonize yes` hangs after "Ready to accept connections". The module GIL is locked before `fork()`; on QNX the child does not own the parent's mutex, so unlock fails with `EPERM` and the next lock blocks forever | Release the GIL before `fork()`, re-take it in the child |
| 12 | **Run time:** BGSAVE of a large compressible value: the save child dies with signal 32 (`SIGDOOM`). `lzf_compress()` overflows the 512 KB default main-thread stack, and the SIGSEGV handler has no stack left to run on | Link with `qcc -N8M` (main-thread stack size) |

Number 11 is the interesting one. Linux lets the forked child unlock a copy of a mutex its parent held; QNX records
the owning process and refuses. A five-line test on the target confirmed it (`unlock` in the child: `EPERM`; `trylock`:
`EBUSY`), and `pidin` showed the server's main thread parked in `MUTEX` state.

## Results on QNX 8.0

From [docs/RESULTS.md](docs/RESULTS.md): `smoke-test.sh` on QNX 8.0.0 aarch64le under QEMU, with the binaries from `build.sh`:

```
== QNX qnxport-target 8.0.0 2026/10/30-09:09:47EDT QEMU_virt aarch64le
Valkey server v=9.2.2 sha=c9494773:1 malloc=libc bits=64 build=e741a4692d881520
ok    daemonized server answers PING
ok    SET
ok    GET
ok    INCR
ok    LRANGE
ok    Lua EVAL
ok    INFO os
ok    event loop
ok    BGSAVE
ok    BGSAVE with a 1.6 MB value
SET: 1973.04 requests per second, p50=112.255 msec
GET: 2245.51 requests per second, p50=94.719 msec

ok    300 clients, none rejected
== 0 failure(s)
```

The VM's CPU is emulated (QEMU TCG on an Apple Silicon Mac, no hardware acceleration), so the request rates only show that
300 clients are served and none rejected. They say nothing about speed on real hardware.

**Not tested:** TLS, replication, cluster mode, AOF, Valkey modules other than built-in Lua, and Valkey's own test
suite on the target (`runtest` needs `tclsh`, which the QNX image does not have). The patch passes `unit/info` and
`unit/other` on macOS, to check that the non-QNX build is unchanged.

**Known from #5722, not fixed here:** a crash in `gettimeofday()` with a timezone argument, and inexact
`printf("%.17Lf")` in QNX's libc affecting `INCRBYFLOAT` output. Neither showed up in these runs (`INCRBYFLOAT` of
10.5 by 0.1 returns `10.6`), but they were not tested for specifically.

## Upstream

QNX 8.0 support is already being discussed upstream in [valkey-io/valkey#5722](https://github.com/valkey-io/valkey/issues/5722),
from an independent and more complete port (a native `ionotify()` event loop instead of a larger `select()` set, and
Valkey's test suite run against QNX). The Valkey and qnx-ports maintainers asked for one joint proposal, so this port
was offered there as input instead of a competing pull request ([the comment](https://github.com/valkey-io/valkey/issues/5722#issuecomment-7709562735)): an independent confirmation on aarch64le of the
`fork()`/GIL hang (11), the `FD_SETSIZE` failure (10) and the stack overflow (12), plus the header clashes that `qcc`
hit on this target (2, 4, 7, 8).

Everything is behind `#ifdef __QNX__` or the `uname_S=QNX` Makefile branch except two portable edits (`bzero` →
`memset`, the `malloc_stats` struct rename), so other platforms build exactly as before. The `unstable` patch is
clang-format-18 clean, its commit carries a DCO sign-off, and it is ready to send as a pull request if upstream
prefers build support on its own.

## How the port was found

The port started with [qnxport](https://github.com/BrawlerXull/qnx), a C/C++ → QNX porting checker built in the same
hackathon. On the unmodified tree it reported 4 errors, none of them in code the default build compiles; the real
problems were among its info-level findings or not detected at all (see [evidence/scan-before.txt](evidence/scan-before.txt)).
Problems 1 to 11 that it missed became new qnxport rules, so the next port finds them before the compiler does.

## Licence

BSD 3-Clause, the same as Valkey. See [LICENSE](LICENSE).
