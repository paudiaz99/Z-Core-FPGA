/* SPDX-License-Identifier: Zlib */
#include <SDL.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static volatile sig_atomic_t stopped;
static void stop(int signal_number) { (void)signal_number; stopped = 1; }

int main(int argc, char **argv)
{
    SDL_Window *window = NULL;
    SDL_Renderer *renderer = NULL;
    SDL_Texture *sprite = NULL;
    SDL_Surface *image = NULL;
    unsigned frames = 0, limit = 0;
    Uint32 started;
    int x = 152, y = 92, running = 1, status = 1, i;
    struct sigaction action;
    for (i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--frames") && i + 1 < argc) {
            char *end;
            unsigned long value = strtoul(argv[++i], &end, 10);
            if (*end || !value || value > 1000000) {
                fprintf(stderr, "--frames requires 1..1000000\n");
                return 2;
            }
            limit = (unsigned)value;
        } else if (!strcmp(argv[i], "--help")) {
            puts("sdl-demo [--frames N]\nWASD/arrows: move; space: change color; Esc/Q/Ctrl-C: quit");
            return 0;
        } else {
            fprintf(stderr, "Usage: sdl-demo [--frames N]\n");
            return 2;
        }
    }
    memset(&action, 0, sizeof(action));
    action.sa_handler = stop;
    sigemptyset(&action.sa_mask);
    sigaction(SIGINT, &action, NULL);
    sigaction(SIGTERM, &action, NULL);
    SDL_SetHint(SDL_HINT_VIDEODRIVER, "zcore");
    SDL_SetHint(SDL_HINT_RENDER_DRIVER, "software");
    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_TIMER) < 0) goto done;
    window = SDL_CreateWindow("Z-Core SDL2", 0, 0, 320, 200, SDL_WINDOW_FULLSCREEN);
    if (!window) goto done;
    renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE);
    if (!renderer) goto done;
    image = SDL_CreateRGBSurfaceWithFormat(0, 16, 16, 32, SDL_PIXELFORMAT_ARGB8888);
    if (!image) goto done;
    SDL_FillRect(image, NULL, SDL_MapRGBA(image->format, 255, 255, 255, 255));
    {
        SDL_Rect inner = {3, 3, 10, 10};
        SDL_FillRect(image, &inner, SDL_MapRGBA(image->format, 0, 160, 255, 255));
    }
    sprite = SDL_CreateTextureFromSurface(renderer, image);
    SDL_FreeSurface(image);
    image = NULL;
    if (!sprite) goto done;
    printf("SDL2 %s: %s, 320x200 software renderer\n", SDL_GetRevision(), SDL_GetCurrentVideoDriver());
    puts("WASD/arrows move; space changes color; Esc/Q/Ctrl-C quits.");
    fflush(stdout);
    started = SDL_GetTicks();
    while (running && !stopped && (!limit || frames < limit)) {
        Uint32 frame_started = SDL_GetTicks(), elapsed;
        SDL_Event event;
        SDL_Rect destination;
        const Uint8 *keys;
        while (SDL_PollEvent(&event)) {
            if (event.type == SDL_QUIT) running = 0;
            if (event.type == SDL_KEYDOWN) {
                SDL_Scancode key = event.key.keysym.scancode;
                if (key == SDL_SCANCODE_ESCAPE || key == SDL_SCANCODE_Q) running = 0;
                if (key == SDL_SCANCODE_SPACE)
                    SDL_SetTextureColorMod(sprite, (frames & 1) ? 255 : 128, 255, 128);
            }
        }
        if (!running || stopped) break;
        keys = SDL_GetKeyboardState(NULL);
        x += 3 * ((keys[SDL_SCANCODE_D] || keys[SDL_SCANCODE_RIGHT]) -
                  (keys[SDL_SCANCODE_A] || keys[SDL_SCANCODE_LEFT]));
        y += 3 * ((keys[SDL_SCANCODE_S] || keys[SDL_SCANCODE_DOWN]) -
                  (keys[SDL_SCANCODE_W] || keys[SDL_SCANCODE_UP]));
        if (x < 0) x = 0;
        if (x > 304) x = 304;
        if (y < 0) y = 0;
        if (y > 184) y = 184;
        if (SDL_SetRenderDrawColor(renderer, 8, 16, 32, 255) < 0 || SDL_RenderClear(renderer) < 0) goto done;
        for (i = 0; i < 8; ++i) {
            SDL_Rect bar = {i * 40, 0, 40, 12};
            SDL_SetRenderDrawColor(renderer, (i & 4) ? 255 : 0, (i & 2) ? 255 : 0, (i & 1) ? 255 : 0, 255);
            if (SDL_RenderFillRect(renderer, &bar) < 0) goto done;
        }
        destination.x = x; destination.y = y; destination.w = destination.h = 16;
        if (SDL_RenderCopy(renderer, sprite, NULL, &destination) < 0) goto done;
        SDL_ClearError();
        SDL_RenderPresent(renderer);
        /* SDL2 RenderPresent is void; our framebuffer backend reports write errors. */
        if (*SDL_GetError()) goto done;
        ++frames;
        if (frames == 1) { puts("SDL: first VGA frame written"); fflush(stdout); }
        elapsed = SDL_GetTicks() - frame_started;
        if (elapsed < 50) SDL_Delay(50 - elapsed);
    }
    printf("SDL: %u frames in %u ms, sprite at %d,%d\n", frames, SDL_GetTicks() - started, x, y);
    status = 0;
done:
    if (status) fprintf(stderr, "SDL demo: %s\n", SDL_GetError());
    SDL_FreeSurface(image);
    SDL_DestroyTexture(sprite);
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return status;
}
