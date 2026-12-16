/* Some start scripts replace QT_PLUGIN_PATH, and then Qt does not find the
 * Wayland plugins of this kit. Puts them first again when the process starts. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
__attribute__((constructor)) static void fix(void)
{
    const char *ours = getenv("LINAUTO_QT_PLUGINS"), *now = getenv("QT_PLUGIN_PATH");
    char buf[4096];
    if (!ours || (now && !strncmp(now, ours, strlen(ours)))) return;
    snprintf(buf, sizeof buf, "%s%s%s", ours, now && *now ? ":" : "", now ? now : "");
    setenv("QT_PLUGIN_PATH", buf, 1);
}
