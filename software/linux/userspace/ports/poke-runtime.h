/* SPDX-License-Identifier: MIT
 *
 * Z-Core / RV32 Linux runtime adapter for pokeemerald-sdl2pc.
 *
 * This header is copied into the game's src/platform/ tree by
 * scripts/prepare-poke.py and included from src/platform/sdl2.c.  It adds a
 * bounded, headless-capable run mode and lets the same source build against
 * the stock SDL2 on a development host and the static Z-Core SDL2 on the
 * target.  It changes no game logic.
 */
#ifndef ZCORE_POKE_RUNTIME_H
#define ZCORE_POKE_RUNTIME_H

/* Nonzero when video output is suppressed (--headless). */
int ZCore_PokeHeadless(void);

/* Nonzero when the SDL audio subsystem should be used. */
int ZCore_PokeAudio(void);

/* Requested integer window/display scale from --scale (default 1). */
int ZCore_PokeScale(void);

/* Parse wrapper arguments, install signal handlers and set SDL hints. */
void ZCore_PokeArgs(int *argc, char **argv);

/* Drop-in replacement for SDL_Init() used by the port's main(). */
int ZCore_PokeInit(void);

/* Advance the runtime frame counter and apply the --frames bound. */
void ZCore_PokeTick(void);

/* Nonzero once SIGINT/SIGTERM was received. */
int ZCore_PokeQuit(void);

/* Deterministic, scripted input merged into Platform_GetKeyInput(). */
unsigned short ZCore_PokeKeys(void);

struct SDL_Window;
/* Convert opaque GBA BGR555 into the window surface, respecting pitch. */
int ZCore_PokeBlit(struct SDL_Window *window, const unsigned short *pixels, int width, int height);

/* Receive a completed 240x160 BGR555 frame. */
void ZCore_PokePresent(const unsigned short *pixels, int width, int height);

#endif /* ZCORE_POKE_RUNTIME_H */
