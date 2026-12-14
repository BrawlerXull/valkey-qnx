# Changes needed for QNX 8.0

Against Valkey tag `9.2.2`, in the order the build and the runs hit them. All of them are in
[`patches/valkey-9.2.2-qnx.patch`](../patches/valkey-9.2.2-qnx.patch).
Each change notes whether [qnxport](https://github.com/BrawlerXull/qnx) flagged the construct *before* the port.

## 1. Link line: no QNX branch in src/Makefile

**Symptom.** `src/Makefile` has no QNX branch, so QNX gets the Linux link line: `cannot find -ldl`, `cannot find -lrt`, and no `-lsocket`

**Change.** Add an `ifeq ($(uname_S),QNX)` branch: `-lsocket`, `-rdynamic`, no `-ldl/-lrt/-pthread`

**Found by qnxport before the port?** -ldl/-lrt: detected, QP061 (info then; an error since the evaluation confirmed the libraries do not exist). The missing `-lsocket`: not detected

## 2. _XOPEN_SOURCE with no value

**Symptom.** `src/fmacros.h` does `#define _XOPEN_SOURCE` with no value on non-Linux. QNX `<sys/platform.h>`: `#error This version of XOPEN_SOURCE is not supported`

**Change.** Use `_XOPEN_SOURCE 700` on `__QNX__`

**Found by qnxport before the port?** Not detected

## 3. QNX extensions hidden under strict POSIX

**Symptom.** With only `_XOPEN_SOURCE 700`, QNX hides its extensions: `asprintf` is implicitly declared in valkey-benchmark

**Change.** `#define _QNX_SOURCE` on `__QNX__` (QNX's counterpart of `_GNU_SOURCE`)

**Found by qnxport before the port?** Not detected (QP050 on fmacros.h is generic)

## 4. IOV_MAX undefined

**Symptom.** `networking.c`: `'IOV_MAX' undeclared`. QNX `<limits.h>` runs `#undef IOV_MAX`

**Change.** `src/config.h`: on QNX include `<limits.h>` and `<sys/uio.h>`, then `#define IOV_MAX UIO_MAXIOV` (1024, same as Linux)

**Found by qnxport before the port?** Not detected

## 5. MIN/MAX missing

**Symptom.** `bgiteration.c`: implicit declaration of `MIN`. QNX `<sys/param.h>` has no `MIN`/`MAX`

**Change.** `src/config.h`: define `MIN`/`MAX` if missing (QNX only)

**Found by qnxport before the port?** Not detected

## 6. struct timezone incomplete

**Symptom.** `util.c getTimeZone()`: `storage size of 'tz' isn't known`. The non-Linux fallback uses `struct timezone`, which is incomplete on QNX

**Change.** Add `__QNX__` to the branch that uses the POSIX `timezone` global

**Found by qnxport before the port?** Detected, QP050 at util.c:1318 (info)

## 7. bswap16/32/64 are macros on QNX

**Symptom.** `endianconv.h`: `expected declaration specifiers before '('` on `bswap16/32/64`. QNX `<net/netbyte.h>` (via `<netinet/in.h>`) defines these as macros

**Change.** On QNX, include `<net/netbyte.h>` first, then `#undef` the three macros

**Found by qnxport before the port?** Not detected

## 8. struct malloc_stats name clash

**Symptom.** `server.h`: `redefinition of 'struct malloc_stats'`. QNX `<malloc.h>` (pulled in by `<stdlib.h>`) defines a struct with this name

**Change.** Rename Valkey's struct to `valkey_malloc_stats` (2 lines)

**Found by qnxport before the port?** Not detected

## 9. bzero not declared

**Symptom.** `script_lua.c`: implicit declaration of `bzero`. No QNX libc header declares `bzero`

**Change.** Use `memset`

**Found by qnxport before the port?** Not detected

## 10. Run time: event loop fails to start (FD_SETSIZE)

**Symptom.** Runtime: `Failed creating the event loop. Error message: 'No such process'`. QNX has no epoll or kqueue, so ae uses select(). `FD_SETSIZE` is 256, but the event loop size is maxclients (10000) + 128

**Change.** QNX Makefile branch: `-DFD_SETSIZE=16384`. QNX `<sys/select.h>` only defines it `#ifndef FD_SETSIZE`

**Found by qnxport before the port?** Partly detected: QP045 on ae_select.c (info). The startup failure is not predicted

## 11. Run time: daemonized server hangs (mutex held across fork)

**Symptom.** Runtime: with `--daemonize yes`, the server prints "Ready to accept connections", then hangs. The main thread sits in `MUTEX` state (`pidin`), blocked on `moduleGIL`. The GIL is locked in `moduleInitModulesSystem()` before `daemonize()` forks. On QNX the forked child is not the mutex owner, so `pthread_mutex_unlock` returns EPERM and the next lock blocks forever. A standalone test on the target confirmed this: lock, fork, unlock in the child gives `1 (Operation not permitted)`, then trylock gives `16 (Resource busy)`

**Change.** `daemonize()`: on QNX, release the GIL before `fork()` and re-acquire it in the child

**Found by qnxport before the port?** Not detected

## 12. Run time: save child dies on a large value (stack size)

**Symptom.** BGSAVE of a 1.6 MB compressible value: `Background saving terminated by signal 32`. Signal 32 on QNX is
`SIGDOOM`, "target thread unable to process signal": `lzf_compress()` overflows the 512 KB default stack of the main
thread in the forked save child, and Valkey's SIGSEGV handler has no stack left to run on. Small saves work, so the
first runs did not show it. Found after reading [valkey-io/valkey#5722](https://github.com/valkey-io/valkey/issues/5722),
which reports the same stack limit.

**Change.** In the QNX Makefile branch, link with `qcc -N8M`, which sets the main thread's stack size.
After the change the same value saves to an 18 KB RDB file (`rdb_last_bgsave_status:ok`).

**Found by qnxport before the port?** Not detected

## Build settings (no source change)

Toolchain note: the plain `aarch64-unknown-nto-qnx8.0.0-gcc` driver does not predefine
`__unix__`. `qcc -Vgcc_ntoaarch64le` does. With the plain driver,
`deps/libvalkey/src/conn.c` hits `#error "No call-once implementation available on this platform"`.
The build uses `qcc`/`q++`, which needs no source change.

Build-flag changes (no patch needed, given on the make command line in `build.sh`):
`uname_S=QNX uname_M=aarch64` (the container's `uname` says Linux),
`CC="qcc -Vgcc_ntoaarch64le"`, `MALLOC=libc` (jemalloc is not built), `BUILD_TLS=no`,
`USE_SYSTEMD=no`, `OPTIMIZATION=-O2` (skips `-flto`).

`make` also prints `Makefile:114: *** googletest not found ... Stop.` from the unit-test
Makefile. That message does not stop the build. One harmless compiler warning remains: `pqsort.c: "min" redefined`. QNX `<stdlib.h>` defines
`min`/`max` macros, and `pqsort.c` redefines `min` locally.
