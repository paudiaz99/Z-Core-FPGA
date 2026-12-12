void VDraw(SDL_Texture *texture)
{
    static uint16_t image[DISPLAY_WIDTH * DISPLAY_HEIGHT];
    (void)texture;
    int blit_result;
    zcp_phase_begin(ZCP_DRAW);
    DrawFrame(image);
    zcp_phase_end(ZCP_DRAW);
    zcp_phase_begin(ZCP_CHECKSUM);
    ZCore_PokePresent(image, DISPLAY_WIDTH, DISPLAY_HEIGHT);
    zcp_phase_end(ZCP_CHECKSUM);
    if (!ZCore_PokeHeadless()) {
        zcp_phase_begin(ZCP_BLIT);
        blit_result = ZCore_PokeBlit(sdlWindow, image, DISPLAY_WIDTH, DISPLAY_HEIGHT);
        zcp_phase_end(ZCP_BLIT);
        if (blit_result < 0) {
            fprintf(stderr, "POKE: display update failed: %s\n", SDL_GetError());
            isRunning = false;
        }
    }
    REG_VCOUNT = 161;
}
