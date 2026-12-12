ZCORE_SDL2_IMAGE_VERSION = 2.8.4
ZCORE_SDL2_IMAGE_SOURCE = SDL2_image-$(ZCORE_SDL2_IMAGE_VERSION).tar.gz
ZCORE_SDL2_IMAGE_SITE = https://www.libsdl.org/projects/SDL_image/release
ZCORE_SDL2_IMAGE_LICENSE = Zlib
ZCORE_SDL2_IMAGE_LICENSE_FILES = LICENSE.txt
ZCORE_SDL2_IMAGE_INSTALL_STAGING = YES
ZCORE_SDL2_IMAGE_DEPENDENCIES = zcore-sdl2 libpng host-pkgconf
ZCORE_SDL2_IMAGE_CONF_ENV = CFLAGS="$(TARGET_CFLAGS) -fPIC"
ZCORE_SDL2_IMAGE_CONF_OPTS = --enable-static --disable-shared --disable-sdltest \
	--enable-png --disable-png-shared --enable-bmp --disable-jpg --disable-tif \
	--disable-webp --disable-avif --disable-jxl --disable-stb-image --disable-imageio

define ZCORE_SDL2_IMAGE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/LICENSE.txt $(TARGET_DIR)/usr/share/zcore/licenses/sdl2-image
endef
$(eval $(autotools-package))
