/* SPDX-License-Identifier: Zlib */
#include "SoundManager.h"
namespace NXE { namespace Sound {
SoundManager::SoundManager() { _music_dir_names.push_back("Silent"); }
SoundManager::~SoundManager() {}
SoundManager *SoundManager::getInstance(){return Singleton<SoundManager>::get();}
bool SoundManager::init(){return true;}
void SoundManager::shutdown(){}
void SoundManager::playSfx(SFX,int32_t){}
void SoundManager::playSfxResampled(SFX,uint32_t){}
void SoundManager::stopSfx(SFX){}
void SoundManager::startStreamSound(int32_t){}
void SoundManager::startPropSound(){}
void SoundManager::stopLoopSfx(){}
void SoundManager::music(uint32_t song,bool){_lastSong=_currentSong;_currentSong=song;}
void SoundManager::enableMusic(int){}
void SoundManager::setNewmusic(int){}
uint32_t SoundManager::currentSong(){return _currentSong;}
uint32_t SoundManager::lastSong(){return _lastSong;}
void SoundManager::fadeMusic(){}
void SoundManager::runFade(){}
void SoundManager::pause(){}
void SoundManager::resume(){}
void SoundManager::updateMusicVolume(){}
void SoundManager::updateSfxVolume(){}
std::vector<std::string> &SoundManager::music_dir_names(){return _music_dir_names;}
}}
