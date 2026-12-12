/* SPDX-License-Identifier: Zlib */
/*
 * Silent SDL_mixer stand-in for SuDokuL on Z-Core. The SDL2 build has no
 * audio backend, so the real mixer (and libmikmod plus ~6 MB of MOD data in a
 * flat no-MMU binary) would buy nothing. Every call succeeds and does nothing.
 */
#ifndef ZCORE_SDL_MIXER_SHIM_H
#define ZCORE_SDL_MIXER_SHIM_H
#include <SDL.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct Mix_Music Mix_Music;
typedef struct Mix_Chunk Mix_Chunk;
#define MIX_DEFAULT_FORMAT AUDIO_S16SYS
static inline int Mix_OpenAudio(int f, Uint16 fmt, int ch, int size) { (void)f; (void)fmt; (void)ch; (void)size; return 0; }
static inline void Mix_CloseAudio(void) {}
static inline void Mix_Quit(void) {}
static inline const char *Mix_GetError(void) { return ""; }
static inline Mix_Music *Mix_LoadMUS_RW(SDL_RWops *rw, int freesrc) { if (rw && freesrc) SDL_RWclose(rw); return NULL; }
static inline Mix_Chunk *Mix_LoadWAV_RW(SDL_RWops *rw, int freesrc) { if (rw && freesrc) SDL_RWclose(rw); return NULL; }
static inline void Mix_FreeMusic(Mix_Music *m) { (void)m; }
static inline void Mix_FreeChunk(Mix_Chunk *c) { (void)c; }
static inline int Mix_PlayMusic(Mix_Music *m, int loops) { (void)m; (void)loops; return 0; }
static inline int Mix_HaltMusic(void) { return 0; }
static inline int Mix_PlayingMusic(void) { return 0; }
static inline int Mix_VolumeMusic(int v) { (void)v; return 0; }
static inline int Mix_Volume(int ch, int v) { (void)ch; (void)v; return 0; }
static inline int Mix_PlayChannel(int ch, Mix_Chunk *c, int loops) { (void)ch; (void)c; (void)loops; return -1; }
#ifdef __cplusplus
}
#endif
#endif
