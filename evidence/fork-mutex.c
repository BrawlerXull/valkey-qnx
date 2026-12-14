/* What change 11 is about: a mutex locked by the parent, then fork().
 * On Linux the child can unlock its copy. On QNX 8.0 it cannot: the mutex
 * records its owner, so unlock fails with EPERM and the next lock blocks.
 * Valkey's daemonize() forked with the module GIL held and hung this way.
 *
 *   qcc -Vgcc_ntoaarch64le -o fork-mutex fork-mutex.c && ./fork-mutex   (on QNX)
 */
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static pthread_mutex_t gil = PTHREAD_MUTEX_INITIALIZER;

int main(void) {
    pthread_mutex_lock(&gil);
    printf("parent: locked the mutex, now fork()\n");
    fflush(stdout);
    pid_t pid = fork();
    if (pid == 0) {
        int rc = pthread_mutex_unlock(&gil);
        printf("child:  pthread_mutex_unlock -> %d (%s)\n", rc, rc ? strerror(rc) : "ok");
        rc = pthread_mutex_trylock(&gil);
        printf("child:  pthread_mutex_trylock -> %d (%s)%s\n", rc, rc ? strerror(rc) : "ok",
               rc == EBUSY ? "  <- a blocking lock here never returns" : "");
        return 0;
    }
    waitpid(pid, NULL, 0);

    /* The fix in daemonize(): release before fork(), re-take in the child. */
    pthread_mutex_unlock(&gil);
    printf("fixed:  unlock before fork()\n");
    fflush(stdout);
    pid = fork();
    if (pid == 0) {
        int rc = pthread_mutex_lock(&gil);
        printf("child:  pthread_mutex_lock -> %d (%s)\n", rc, rc ? strerror(rc) : "ok");
        rc = pthread_mutex_unlock(&gil);
        printf("child:  pthread_mutex_unlock -> %d (%s)\n", rc, rc ? strerror(rc) : "ok");
        return 0;
    }
    waitpid(pid, NULL, 0);
    return 0;
}
