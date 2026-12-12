/* Exercise actual adapter conversion and the real Z-Core SDL framebuffer. */
#include <SDL2/SDL.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "../userspace/ports/poke-runtime.h"
int main(int argc, char **argv)
{
    unsigned short pixels[240*160] = {0};
    unsigned char frame[64000];
    FILE *f;
    assert(argc == 2);
    assert(setenv("SDL_ZCORE_VGA", argv[1], 1) == 0);
    assert(SDL_Init(SDL_INIT_VIDEO) == 0);
    SDL_Window *w = SDL_CreateWindow("test", 0, 0, 320, 200, 0);
    assert(w);
    pixels[0] = 0x001f; /* GBA red, alpha bit clear */
    pixels[1] = 0x03e0;
    pixels[2] = 0x7c00;
    pixels[3] = 0x7fff;
    pixels[4] = 0x801f; /* Same red, alpha bit set */
    assert(ZCore_PokeBlit(w, pixels, 240, 160) == 0);
    SDL_DestroyWindow(w);
    SDL_Quit();
    f = fopen(argv[1], "rb"); assert(f);
    assert(fread(frame, 1, sizeof(frame), f) == sizeof(frame));
    assert(fgetc(f) == EOF); fclose(f);
    for (int i = 0; i < 64000; i++) {
        int p = i - (20*320+40);
        unsigned char expected = p == 0 || p == 4 ? 0xe0 :
            p == 1 ? 0x1c : p == 2 ? 3 : p == 3 ? 0xff : 0;
        assert(frame[i] == expected);
    }
    puts("POKE_VIDEO_OK: RGB channels, alpha ignored, centered frame, black borders");
}
