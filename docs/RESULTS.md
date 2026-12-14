# Results on QNX 8.0

Target: QNX 8.0.0 aarch64le, a VM made with the SDP's `mkqnximage --type=qemu`, under QEMU on an Apple Silicon Mac
(TCG emulation: no hardware acceleration). Host: the QNX SDP 8.0 in Docker. Captured 2026-12-14.

## Build (`./build.sh`, Valkey 9.2.2)

Full log: [evidence/build-qnx.log](../evidence/build-qnx.log). The end of it:

```
make: Leaving directory '/work/src'
src/valkey-server:    ELF 64-bit LSB pie executable, ARM aarch64, version 1 (SYSV), dynamically linked, interpreter /usr/lib/ldqnx-64.so.2, BuildID[md5/uuid]=8b9989cf02ab82779f84f6bc3dce11ec, with debug_info, not stripped
src/valkey-cli:       ELF 64-bit LSB pie executable, ARM aarch64, version 1 (SYSV), dynamically linked, interpreter /usr/lib/ldqnx-64.so.2, BuildID[md5/uuid]=76db7338d009d6f1644e2292f522ec50, with debug_info, not stripped
src/valkey-benchmark: ELF 64-bit LSB pie executable, ARM aarch64, version 1 (SYSV), dynamically linked, interpreter /usr/lib/ldqnx-64.so.2, BuildID[md5/uuid]=2d73f8fecc7ac552b3999f8e25fc622b, with debug_info, not stripped
== ok: QNX 8.0 aarch64le binaries in ./build/valkey/src
```

`build.sh` refuses to finish unless all three files are QNX aarch64 executables. That check exists because an earlier
version of the script quietly built x86-64 Linux binaries (the make arguments were split across lines, so the
container's own gcc ran), and only the smoke test on the target caught it.

## Smoke test on the target (`smoke-test.sh`)

Log: [evidence/smoke-test-qnx.log](../evidence/smoke-test-qnx.log)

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

What the checks cover: `--daemonize yes` (change 11), the `select()` event loop with 300 clients against a default
`FD_SETSIZE` of 256 (change 10), BGSAVE of a 1.6 MB value (change 12), Lua scripting, and `INFO` reporting QNX.

**The CPU is emulated, so the requests-per-second figures say nothing about real hardware.** What they show is that
300 clients are served at once and none is rejected.

## Change 11, isolated (`evidence/fork-mutex.c`)

Log: [evidence/fork-mutex-qnx.log](../evidence/fork-mutex-qnx.log)

```
parent: locked the mutex, now fork()
child:  pthread_mutex_unlock -> 1 (Operation not permitted)
child:  pthread_mutex_trylock -> 16 (Resource busy)  <- a blocking lock here never returns
fixed:  unlock before fork()
child:  pthread_mutex_lock -> 0 (ok)
child:  pthread_mutex_unlock -> 0 (ok)
```

## Same patch on `unstable`

`patches/valkey-unstable-qnx.patch` on upstream `unstable` (commit `dfaa189e6`, 2026-12-14) also builds for QNX and passes
the same smoke test (reported version `255.255.255`, as unstable builds do). On macOS, with the patch applied,
`./runtest --single unit/info --single unit/other` gives `103 passed, 0 failed`.
