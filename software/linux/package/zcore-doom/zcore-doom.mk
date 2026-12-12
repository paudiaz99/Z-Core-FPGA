ZCORE_DOOM_VERSION = 1
ZCORE_DOOM_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/userspace
ZCORE_DOOM_SITE_METHOD = local
ZCORE_DOOM_LICENSE = GPL-2.0+ (engine), Doom shareware data license
ZCORE_DOOM_LICENSE_FILES = doom/LICENSE
ZCORE_DOOM_WAD = $(call qstrip,$(BR2_PACKAGE_ZCORE_DOOM_WAD))

define ZCORE_DOOM_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-apps.py --cc "$(TARGET_CC)" --source $(@D) --target $(TARGET_DIR) --sdl-prefix $(STAGING_DIR)/usr --only doom --doom-engine $(BR2_EXTERNAL_ZCORE_PATH)/games/z-core-doom/src --doom-wad "$(ZCORE_DOOM_WAD)"
endef
$(eval $(generic-package))
