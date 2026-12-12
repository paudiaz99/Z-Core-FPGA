/* SPDX-License-Identifier: Zlib */
#include "wl_def.h"
#include "wolf-runtime.h"
#include <signal.h>
static unsigned limit, frames;
static volatile sig_atomic_t stopped;
static void stop(int n) { (void)n; stopped = 1; }
void ZCore_WolfArgs(int *argc, char **argv)
{
    for (int i = 1; i < *argc; ++i) if (!strcmp(argv[i], "--frames")) {
        if (i + 1 >= *argc) { fputs("--frames requires 1..1000000\n", stderr); exit(2); }
        char *end;
        unsigned long n = strtoul(argv[i + 1], &end, 10);
        if (!*argv[i + 1] || *end || !n || n > 1000000) {
            fputs("--frames requires 1..1000000\n", stderr); exit(2);
        }
        limit = (unsigned)n;
        for (int j = i; j + 2 <= *argc; ++j) argv[j] = argv[j + 2];
        *argc -= 2; --i;
    }
    struct sigaction action;
    memset(&action, 0, sizeof(action)); action.sa_handler = stop;
    sigemptyset(&action.sa_mask);
    sigaction(SIGINT, &action, NULL); sigaction(SIGTERM, &action, NULL);
    SDL_SetHint(SDL_HINT_VIDEODRIVER, "zcore");
    SDL_SetHint(SDL_HINT_RENDER_DRIVER, "software");
}
void ZCore_WolfPoll(void) { if (stopped) Quit(NULL); }
void ZCore_WolfFrame(void)
{
    ++frames;
    if (frames == 1) {
        printf("WOLF3D: first gameplay frame; position=%d,%d angle=%d health=%d\n",
               player->x, player->y, player->angle, gamestate.health);
        fflush(stdout);
    }
    ZCore_WolfPoll();
    if (limit && frames >= limit) {
        printf("WOLF3D: %u gameplay frames; position=%d,%d angle=%d health=%d ammo=%d\n",
               frames, player->x, player->y, player->angle, gamestate.health, gamestate.ammo);
        fflush(stdout); Quit(NULL);
    }
}
