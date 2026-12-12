ZCORE_SDL2_TTF_VERSION = 2.24.0
ZCORE_SDL2_TTF_SOURCE = SDL2_ttf-$(ZCORE_SDL2_TTF_VERSION).tar.gz
ZCORE_SDL2_TTF_SITE = https://github.com/libsdl-org/SDL_ttf/releases/download/release-$(ZCORE_SDL2_TTF_VERSION)
ZCORE_SDL2_TTF_LICENSE = Zlib, FTL or GPL-2.0+ (bundled FreeType)
ZCORE_SDL2_TTF_LICENSE_FILES = LICENSE.txt
ZCORE_SDL2_TTF_INSTALL_STAGING = YES
ZCORE_SDL2_TTF_DEPENDENCIES = zcore-sdl2 host-pkgconf
ZCORE_SDL2_TTF_CONF_ENV = CFLAGS="$(TARGET_CFLAGS) -fPIC"
# FreeType is compiled into the static library; no HarfBuzz shaping is needed.
ZCORE_SDL2_TTF_CONF_OPTS = --enable-static --disable-shared --disable-sdltest \
	--enable-freetype-builtin --disable-freetype-shared --disable-harfbuzz

define ZCORE_SDL2_TTF_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/LICENSE.txt $(TARGET_DIR)/usr/share/zcore/licenses/sdl2-ttf
	$(INSTALL) -D -m 0644 $(@D)/external/freetype/docs/FTL.TXT $(TARGET_DIR)/usr/share/zcore/licenses/freetype
endef
$(eval $(autotools-package))
