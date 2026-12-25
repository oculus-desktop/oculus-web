/* Tests that leave with _exit() skip the exit handlers, which is where gcov writes its counters */
#pragma once

#ifdef EPHY_TEST_COVERAGE
extern void __gcov_dump (void);
#endif

static inline void
ephy_test_flush_coverage (void)
{
#ifdef EPHY_TEST_COVERAGE
  __gcov_dump ();
#endif
}
