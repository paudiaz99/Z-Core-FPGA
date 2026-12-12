ZCORE_APPS_VERSION = 1
ZCORE_APPS_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/userspace
ZCORE_APPS_SITE_METHOD = local
ZCORE_APPS_LICENSE = GPL-2.0+, Apache-2.0, BSD-3-Clause, MIT, Zlib, public-domain
ZCORE_APPS_DEPENDENCIES = zcore-sdl2
ZCORE_APPS_DOOM_WAD = $(call qstrip,$(BR2_PACKAGE_ZCORE_DOOM_WAD))
define ZCORE_APPS_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-apps.py --cc "$(TARGET_CC)" --source $(@D) --target $(TARGET_DIR) --sdl-prefix $(STAGING_DIR)/usr --doom-engine $(BR2_EXTERNAL_ZCORE_PATH)/games/z-core-doom/src --doom-wad "$(ZCORE_APPS_DOOM_WAD)"
endef
$(eval $(generic-package))
