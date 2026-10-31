#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks;
static void check(int ok, const char *name) {
    ++checks;
    if (!ok) { fprintf(stderr, "FAIL: %s\n", name); exit(1); }
}
static void expect(const char *key, const char *value, const char *label) {
    const char *actual = getenv(key);
    check(actual && strcmp(actual, value) == 0, label);
}
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    const char *target = "MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS";
    check(unsetenv(target) == 0, "clear fixture target");
    check(setenv(target, "0", 1) == 0, "target set succeeds");
    expect(target, argv[1], "target exact expected value");
    check(setenv("WW_INTERPOSER_FIXTURE_UNRELATED", "0", 1) == 0, "unrelated set succeeds");
    expect("WW_INTERPOSER_FIXTURE_UNRELATED", "0", "unrelated zero unchanged");
    check(setenv("MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS_SUFFIX", "0", 1) == 0, "similar key succeeds");
    expect("MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS_SUFFIX", "0", "similar key unchanged");
    check(setenv(target, "2", 1) == 0, "nonzero target succeeds");
    expect(target, "2", "nonzero target unchanged");
    check(setenv(target, "00", 1) == 0, "nonexact zero succeeds");
    expect(target, "00", "nonexact zero unchanged");
    check(setenv(target, "retained", 1) == 0, "overwrite setup succeeds");
    check(setenv(target, "0", 0) == 0, "overwrite false succeeds");
    expect(target, "retained", "overwrite false preserved");
    errno = 0;
    check(setenv("INVALID=KEY", "0", 1) == -1 && errno == EINVAL, "original error preserved");
    printf("PASS %d checks\n", checks);
    return 0;
}
