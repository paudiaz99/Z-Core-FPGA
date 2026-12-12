/* SPDX-License-Identifier: Zlib */
/* Z-Core has no audio device. Keep the engine's sound modes explicitly off. */
#include "wl_def.h"
globalsoundpos channelSoundPos[MIX_CHANNELS];
boolean AdLibPresent, SoundBlasterPresent, SoundPositioned;
SDMode SoundMode = sdm_Off;
SMMode MusicMode = smm_Off;
SDSMode DigiMode = sds_Off;
int DigiMap[LASTSOUND], DigiChannel[STARTMUSIC - STARTDIGISOUNDS];
word NumDigi;
void SD_Startup(void) { puts("WOLF3D: audio disabled on Z-Core"); }
void SD_Shutdown(void) {}
int SD_GetChannelForDigi(int) { return -1; }
void SD_PositionSound(int, int) { SoundPositioned = false; }
boolean SD_PlaySound(soundnames) { return false; }
void SD_SetPosition(int, int, int) {}
void SD_StopSound(void) {}
void SD_WaitSoundDone(void) {}
void SD_StartMusic(int) {}
void SD_ContinueMusic(int, int) {}
void SD_MusicOn(void) {}
void SD_FadeOutMusic(void) {}
int SD_MusicOff(void) { return 0; }
boolean SD_MusicPlaying(void) { return false; }
boolean SD_SetSoundMode(SDMode) { SoundMode = sdm_Off; return true; }
boolean SD_SetMusicMode(SMMode) { MusicMode = smm_Off; return true; }
word SD_SoundPlaying(void) { return 0; }
void SD_SetDigiDevice(SDSMode) { DigiMode = sds_Off; }
void SD_PrepareSound(int) {}
int SD_PlayDigitized(word, int, int) { return -1; }
void SD_StopDigitized(void) {}
