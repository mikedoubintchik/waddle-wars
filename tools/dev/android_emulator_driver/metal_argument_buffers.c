/* Local diagnostic workaround only; no SDK binary changes.
 * Opt in explicitly, and only override gfxstream's forced zero for this key.
 */
#include <stdlib.h>
#include <string.h>

static int ww_emulator_setenv(const char *name, const char *value, int overwrite) {
    const char *opt_in = getenv("WW_EMULATOR_METAL_ARGUMENT_BUFFERS");
    if (name && value && opt_in && strcmp(opt_in, "1") == 0 &&
        strcmp(name, "MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS") == 0 &&
        strcmp(value, "0") == 0) {
        value = "1";
    }
    /* dyld excludes this defining image from its own interpose tuple. */
    return setenv(name, value, overwrite);
}

__attribute__((used)) static const struct {
    const void *replacement;
    const void *replacee;
} ww_setenv_interposition __attribute__((section("__DATA,__interpose"))) = {
    (const void *)ww_emulator_setenv, (const void *)setenv
};
