ZCORE_WOLF3D_VERSION = a51c229ed89cab1904d68abb8938def3cf456725
ZCORE_WOLF3D_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/wolf4sdl
ZCORE_WOLF3D_SITE_METHOD = local
ZCORE_WOLF3D_LICENSE = GPL-2.0+, Zlib
ZCORE_WOLF3D_LICENSE_FILES = license-gpl.txt
ZCORE_WOLF3D_DEPENDENCIES = zcore-sdl2 zcore-wolfdata

define ZCORE_WOLF3D_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-wolf.py --source $(@D) --output $(@D)/wolf3d-bin --cxx "$(TARGET_CXX)" --sdl-prefix $(STAGING_DIR)/usr
endef
define ZCORE_WOLF3D_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/wolf3d-bin $(TARGET_DIR)/usr/bin/wolf3d-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/wolf3d $(TARGET_DIR)/usr/bin/wolf3d
	$(INSTALL) -D -m 0644 $(@D)/license-gpl.txt $(TARGET_DIR)/usr/share/zcore/licenses/wolf4sdl
endef
$(eval $(generic-package))
