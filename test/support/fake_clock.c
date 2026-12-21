#include <stdlib.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#ifdef __APPLE__
#define FAKE_CLOCK_GETTIME fake_clock_gettime
#define REAL_CLOCK_GETTIME(id, ts) clock_gettime(id, ts)
#else
#define FAKE_CLOCK_GETTIME clock_gettime
#define REAL_CLOCK_GETTIME(id, ts) syscall(SYS_clock_gettime, id, ts)
#endif

int FAKE_CLOCK_GETTIME(clockid_t id, struct timespec *ts) {
  const char *now = getenv("FAKE_CLOCK_MS");
  if (id != CLOCK_REALTIME || !now) return REAL_CLOCK_GETTIME(id, ts);

  long long ms = atoll(now);
  ts->tv_sec = ms / 1000;
  ts->tv_nsec = ms % 1000 * 1000000;

  const char *next = getenv("FAKE_CLOCK_NEXT_MS");
  if (next) setenv("FAKE_CLOCK_MS", next, 1);
  return 0;
}

#ifdef __APPLE__
__attribute__((used, section("__DATA,__interpose"))) static const void *interpose[] = {fake_clock_gettime, clock_gettime};
#endif
