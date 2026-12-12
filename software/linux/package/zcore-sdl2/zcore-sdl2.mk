ZCORE_SDL2_VERSION = 2.30.12
ZCORE_SDL2_SOURCE = SDL2-$(ZCORE_SDL2_VERSION).tar.gz
ZCORE_SDL2_SITE = https://www.libsdl.org/release
ZCORE_SDL2_LICENSE = Zlib
ZCORE_SDL2_LICENSE_FILES = LICENSE.txt
ZCORE_SDL2_INSTALL_STAGING = YES
# uClibc exports getauxval but this toolchain has no sys/auxv.h.
ZCORE_SDL2_CONF_ENV = CFLAGS="$(TARGET_CFLAGS) -fPIC" ac_cv_func_getauxval=no
ZCORE_SDL2_CONF_OPTS = --enable-static --disable-shared --enable-video-zcore \
	--disable-video-x11 --disable-video-wayland --disable-video-kmsdrm \
	--disable-video-directfb --disable-video-vivante --disable-video-rpi \
	--disable-video-opengl --disable-video-opengles --disable-video-vulkan \
	--disable-video-dummy --disable-video-offscreen \
	--disable-audio --disable-joystick --disable-haptic --disable-sensor \
	--disable-hidapi --disable-libudev --disable-dbus --disable-ime \
	--disable-ibus --disable-fcitx --disable-loadso --disable-misc \
	--disable-sdl2-config --disable-rpath

define ZCORE_SDL2_PREPARE
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/prepare-sdl2.py $(@D)
endef
ZCORE_SDL2_POST_PATCH_HOOKS += ZCORE_SDL2_PREPARE
ZCORE_SDL2_PRE_CONFIGURE_HOOKS += ZCORE_SDL2_PREPARE
ZCORE_SDL2_PRE_BUILD_HOOKS += ZCORE_SDL2_PREPARE

define ZCORE_SDL2_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/LICENSE.txt $(TARGET_DIR)/usr/share/zcore/licenses/sdl2
endef
$(eval $(autotools-package))
