/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include "zcore_lcd.h"
#include "doomdef.h"
#include "doomstat.h"
#include "i_system.h"
#include "i_video.h"
#include "v_video.h"
static int fd=-1, lcd;
static struct zcore_lcd_palette palette565;
static byte palette332[256], frame[320*200];
static unsigned frames;
static int game_frame_written;
extern int linux_frame_limit;
void I_InitGraphics(void) {
    const char *display=getenv("ZCORE_DISPLAY");
    struct zcore_lcd_info info;
    if(!display || strcmp(display,"vga")) {
        fd=open("/dev/zcore-lcd",O_WRONLY);
        if(fd>=0) {
            if(ioctl(fd,ZCORE_LCD_GETINFO,&info)==0 && info.id==ZCORE_LCD_ID) lcd=1;
            else { close(fd); fd=-1; }
        }
        if(!lcd && display && !strcmp(display,"lcd")) I_Error("LCD unavailable");
    }
    if(!lcd) fd=open("/dev/zcore-vga",O_WRONLY);
    if(fd<0) I_Error("Cannot open Z-Core display");
    usegamma=1;
}
void I_ShutdownGraphics(void) { if(fd>=0) { close(fd); fd=-1; } }
void I_SetPalette(byte *p) {
    for(int i=0;i<256;i++) {
        byte r=gammatable[usegamma][*p++],g=gammatable[usegamma][*p++],b=gammatable[usegamma][*p++];
        palette565.rgb565[i]=((r>>3)<<11)|((g>>2)<<5)|(b>>3);
        palette332[i]=(r&0xe0)|((g>>3)&0x1c)|(b>>6);
    }
    if(lcd && ioctl(fd,ZCORE_LCD_PALETTE,&palette565)<0) I_Error("LCD palette failed");
}
void I_UpdateNoBlit(void) {}
void I_FinishUpdate(void) {
    if(lcd) {
        struct zcore_lcd_blit b={ (uintptr_t)screens[0],0,20,320,200,320,ZCORE_LCD_INDEX8 };
        if(ioctl(fd,ZCORE_LCD_PRESENT,&b)<0) I_Error("LCD present failed");
    } else {
        for(int i=0;i<320*200;i++) frame[i]=palette332[screens[0][i]];
        if(write(fd,frame,sizeof(frame))!=sizeof(frame)) I_Error("VGA frame write failed");
    }
    if(++frames==1) { printf("DOOM: first %s frame written\n",lcd?"LCD":"VGA"); fflush(stdout); }
    if(gamestate==GS_LEVEL && !game_frame_written) {
        game_frame_written=1;
        printf("DOOM: first gameplay %s frame written\n",lcd?"LCD":"VGA"); fflush(stdout);
    }
    if(linux_frame_limit>0 && frames>=(unsigned)linux_frame_limit) I_Quit();
}
void I_WaitVBL(int n) { usleep(n*1000000/70); }
void I_ReadScreen(byte *p) { memcpy(p,screens[0],320*200); }
