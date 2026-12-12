int main(int argc, char **argv)
{
/* One completed emulated frame per iteration. Never accumulate catch-up work
 * on the 50 MHz target; count frames only after drawing and VBlank finish. */
    int result = 0;
    ZCore_PokeArgs(&argc, argv);
    zcp_init(ZCore_PokeHeadless());
    videoScale = (unsigned int)ZCore_PokeScale();
    ReadSaveFile("pokeemerald.sav");
    fputs("POKE: save loaded; initializing SDL\n", stdout);
    fflush(stdout);
    if (ZCore_PokeInit() < 0) {
        fprintf(stderr, "POKE: SDL init failed: %s\n", SDL_GetError());
        CloseSaveFile();
        return 1;
    }
    if (!ZCore_PokeHeadless()) {
#ifdef POKE_ZCORE
        sdlWindow = SDL_CreateWindow("pokeemerald", 0, 0, 320, 200, SDL_WINDOW_SHOWN);
#else
        sdlWindow = SDL_CreateWindow("pokeemerald", SDL_WINDOWPOS_CENTERED,
            SDL_WINDOWPOS_CENTERED, DISPLAY_WIDTH * videoScale,
            DISPLAY_HEIGHT * videoScale, SDL_WINDOW_SHOWN);
#endif
        if (!sdlWindow || !SDL_GetWindowSurface(sdlWindow)) {
            fprintf(stderr, "POKE: window failed: %s\n", SDL_GetError());
            result = 1;
            goto done;
        }
    }
    fputs("POKE: initializing game\n", stdout);
    fflush(stdout);
    memset(&internalClock, 0, sizeof(internalClock));
    internalClock.status = SIIRTCINFO_24HOUR;
    UpdateInternalClock();
    AgbMain();
    fputs("POKE: game ready\n", stdout);
    fflush(stdout);
    while (isRunning && !ZCore_PokeQuit()) {
        Uint32 began;
        zcp_begin();
        began = SDL_GetTicks();
        zcp_phase_begin(ZCP_EVENTS);
        ProcessEvents();
        zcp_phase_end(ZCP_EVENTS);
        if (!isRunning || ZCore_PokeQuit()) {
            zcp_cancel();
            break;
        }
        if (paused) {
            zcp_cancel();
            SDL_Delay(10);
            continue;
        }
        ENTER_VBLANK();
        zcp_phase_begin(ZCP_LOGIC);
        MainLoop();
        zcp_phase_end(ZCP_LOGIC);
        VDraw(NULL);
        if (!isRunning) {
            result = 1;
            break;
        }
        zcp_phase_begin(ZCP_VBLANK);
        RunDMAsAndVBlank();
        zcp_phase_end(ZCP_VBLANK);
        ZCore_PokeTick();
        if (!ZCore_PokeHeadless() && !speedUp) {
            zcp_phase_begin(ZCP_PACING);
            Uint32 elapsed = SDL_GetTicks() - began;
            if (elapsed < 16)
                SDL_Delay(16 - elapsed);
            zcp_phase_end(ZCP_PACING);
        }
        zcp_complete();
    }
done:
    CloseSaveFile();
    SDL_DestroyWindow(sdlWindow);
    SDL_Quit();
    return result;
}
