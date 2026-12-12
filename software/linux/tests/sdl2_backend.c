/* SPDX-License-Identifier: Zlib */
#include <SDL.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "line %d: %s: %s\n", __LINE__, #expr, SDL_GetError()); return 1; } } while (0)

int main(void)
{
    char path[] = "/tmp/zcore-sdl-test-XXXXXX";
    int fd = mkstemp(path), input[2], saved_input, saved_flags, cycle;
    Uint8 frame[320 * 200];
    SDL_Window *window;
    SDL_Surface *surface;
    SDL_Renderer *renderer;
    SDL_Event event;
    CHECK(fd >= 0 && pipe(input) == 0);
    saved_input = dup(0);
    CHECK(saved_input >= 0 && dup2(input[0], 0) >= 0);
    close(input[0]);
    saved_flags = fcntl(0, F_GETFL);
    CHECK(SDL_setenv("SDL_ZCORE_VGA", path, 1) == 0);
    CHECK(SDL_setenv("SDL_VIDEODRIVER", "zcore", 1) == 0);
    SDL_SetHint(SDL_HINT_RENDER_DRIVER, "software");
    for (cycle = 0; cycle < 3; ++cycle) {
        int x, y, downs = 0, ups = 0, quit = 0;
        CHECK(ftruncate(fd, 0) == 0);
        CHECK(SDL_Init(SDL_INIT_VIDEO | SDL_INIT_TIMER) == 0);
        CHECK(!strcmp(SDL_GetCurrentVideoDriver(), "zcore"));
        CHECK(SDL_CreateWindow("bad", 0, 0, 640, 480, 0) == NULL);
        CHECK(SDL_CreateWindow("resize", 0, 0, 320, 200, SDL_WINDOW_RESIZABLE) == NULL);
        CHECK(SDL_CreateWindow("vga-full", 0, 0, 320, 240, 0) == NULL); /* 320x240 is LCD-only */
        window = SDL_CreateWindow("test", 0, 0, 320, 200, SDL_WINDOW_FULLSCREEN);
        CHECK(window != NULL);
        CHECK(SDL_CreateWindow("second", 0, 0, 320, 200, 0) == NULL);
        surface = SDL_GetWindowSurface(window);
        CHECK(surface != NULL);
        /* Every RGB332 code, including both low/high channel values. */
        for (y = 0; y < 200; ++y) {
            Uint32 *row = (Uint32 *)((Uint8 *)surface->pixels + y * surface->pitch);
            for (x = 0; x < 320; ++x) {
                Uint8 value = (Uint8)(x + y);
                row[x] = SDL_MapRGB(surface->format, value & 0xe0, (value & 0x1c) << 3, (value & 3) << 6);
            }
        }
        CHECK(SDL_UpdateWindowSurface(window) == 0);
        CHECK(pread(fd, frame, sizeof(frame), 0) == sizeof(frame));
        for (y = 0; y < 200; ++y)
            for (x = 0; x < 320; ++x) CHECK(frame[y * 320 + x] == (Uint8)(x + y));
        SDL_DestroyWindow(window);
        window = SDL_CreateWindow("renderer", 0, 0, 320, 200, 0);
        CHECK(window != NULL);
        renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE);
        CHECK(renderer != NULL);
        CHECK(SDL_SetRenderDrawColor(renderer, 255, 0, 0, 255) == 0);
        CHECK(SDL_RenderClear(renderer) == 0);
        {
            SDL_Surface *image = SDL_CreateRGBSurfaceWithFormat(0, 8, 8, 32, SDL_PIXELFORMAT_ARGB8888);
            SDL_Texture *texture;
            SDL_Rect rect = {20, 30, 8, 8};
            CHECK(image != NULL);
            CHECK(SDL_FillRect(image, NULL, SDL_MapRGBA(image->format, 0, 255, 0, 255)) == 0);
            texture = SDL_CreateTextureFromSurface(renderer, image);
            CHECK(texture != NULL);
            CHECK(SDL_RenderCopy(renderer, texture, NULL, &rect) == 0);
            SDL_DestroyTexture(texture);
            SDL_FreeSurface(image);
        }
        SDL_ClearError();
        SDL_RenderPresent(renderer);
        CHECK(!*SDL_GetError());
        CHECK(pread(fd, frame, sizeof(frame), sizeof(frame)) == sizeof(frame));
        CHECK(frame[0] == 0xe0 && frame[30 * 320 + 20] == 0x1c && frame[38 * 320 + 20] == 0xe0);
        while (SDL_PollEvent(&event)) { }
        CHECK(write(input[1], "wd", 2) == 2);
        SDL_PumpEvents();
        CHECK(SDL_GetKeyboardState(NULL)[SDL_SCANCODE_W] && SDL_GetKeyboardState(NULL)[SDL_SCANCODE_D]);
        while (SDL_PollEvent(&event)) if (event.type == SDL_KEYDOWN) ++downs;
        CHECK(downs == 2);
        /* Repeats extend holds without duplicate keydowns. */
        CHECK(write(input[1], "w", 1) == 1);
        SDL_PumpEvents();
        while (SDL_PollEvent(&event)) CHECK(event.type != SDL_KEYDOWN);
        SDL_Delay(170);
        SDL_PumpEvents();
        CHECK(!SDL_GetKeyboardState(NULL)[SDL_SCANCODE_W] && !SDL_GetKeyboardState(NULL)[SDL_SCANCODE_D]);
        while (SDL_PollEvent(&event)) if (event.type == SDL_KEYUP) ++ups;
        CHECK(ups == 2);
        /* An arrow sequence split across reads must not become Escape. */
        CHECK(write(input[1], "\033", 1) == 1);
        SDL_PumpEvents();
        CHECK(!SDL_GetKeyboardState(NULL)[SDL_SCANCODE_ESCAPE]);
        CHECK(write(input[1], "[A", 2) == 2);
        SDL_PumpEvents();
        CHECK(SDL_GetKeyboardState(NULL)[SDL_SCANCODE_UP]);
        CHECK(!SDL_GetKeyboardState(NULL)[SDL_SCANCODE_ESCAPE]);
        /* A 20 fps game polls slower than our UART console's 30 ms byte pace. */
        CHECK(write(input[1], "\033", 1) == 1);
        SDL_PumpEvents();
        SDL_Delay(50);
        CHECK(write(input[1], "[", 1) == 1);
        SDL_PumpEvents();
        CHECK(!SDL_GetKeyboardState(NULL)[SDL_SCANCODE_ESCAPE]);
        SDL_Delay(50);
        CHECK(write(input[1], "C", 1) == 1);
        SDL_PumpEvents();
        CHECK(SDL_GetKeyboardState(NULL)[SDL_SCANCODE_RIGHT]);
        CHECK(!SDL_GetKeyboardState(NULL)[SDL_SCANCODE_ESCAPE]);
        CHECK(write(input[1], "\033", 1) == 1);
        SDL_PumpEvents();
        SDL_Delay(60);
        SDL_PumpEvents();
        CHECK(SDL_GetKeyboardState(NULL)[SDL_SCANCODE_ESCAPE]);
        CHECK(write(input[1], "\003", 1) == 1);
        while (SDL_PollEvent(&event)) if (event.type == SDL_QUIT) quit = 1;
        CHECK(quit);
        SDL_DestroyRenderer(renderer);
        SDL_DestroyWindow(window);
        SDL_Quit();
        CHECK(fcntl(0, F_GETFL) == saved_flags);
    }
    CHECK(SDL_setenv("SDL_ZCORE_VGA", "/dev/full", 1) == 0);
    CHECK(SDL_Init(SDL_INIT_VIDEO) == 0);
    window = SDL_CreateWindow("write failure", 0, 0, 320, 200, 0);
    CHECK(window != NULL && SDL_GetWindowSurface(window) != NULL);
    CHECK(SDL_UpdateWindowSurface(window) < 0);
    CHECK(strstr(SDL_GetError(), "VGA write") != NULL);
    SDL_Quit();
    CHECK(fcntl(0, F_GETFL) == saved_flags);
    CHECK(SDL_setenv("SDL_ZCORE_VGA", "/missing-zcore-device", 1) == 0);
    CHECK(SDL_Init(SDL_INIT_VIDEO) < 0);
    SDL_Quit();
    CHECK(fcntl(0, F_GETFL) == saved_flags);
    CHECK(dup2(saved_input, 0) >= 0);
    close(saved_input);
    close(input[1]);
    close(fd);
    unlink(path);
    puts("SDL_BACKEND_TESTS_OK: RGB332, surface, renderer/texture, keys/release/arrows/quit, restart, failure cleanup");
    return 0;
}
