ZCORE_TYRIAN_VERSION = 624e2f242e66c0adec605acb9f9644664b1ea31e
ZCORE_TYRIAN_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/opentyrian
ZCORE_TYRIAN_SITE_METHOD = local
ZCORE_TYRIAN_LICENSE = GPL-2.0, Zlib
ZCORE_TYRIAN_LICENSE_FILES = COPYING
ZCORE_TYRIAN_DEPENDENCIES = zcore-sdl2 zcore-tyriandata
define ZCORE_TYRIAN_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-tyrian.py --source $(@D) --output $(@D)/opentyrian-bin --cc "$(TARGET_CC)" --sdl-prefix $(STAGING_DIR)/usr
endef
define ZCORE_TYRIAN_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/opentyrian-bin $(TARGET_DIR)/usr/bin/opentyrian-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/opentyrian $(TARGET_DIR)/usr/bin/opentyrian
	$(INSTALL) -D -m 0644 $(@D)/COPYING $(TARGET_DIR)/usr/share/zcore/licenses/opentyrian
endef
$(eval $(generic-package))
