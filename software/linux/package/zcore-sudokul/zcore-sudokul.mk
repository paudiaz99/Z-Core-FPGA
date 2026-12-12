ZCORE_SUDOKUL_VERSION = ef32fb770c7bfbc4e55f9b165590b9ab8256d0d4
ZCORE_SUDOKUL_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/sudokul
ZCORE_SUDOKUL_SITE_METHOD = local
ZCORE_SUDOKUL_LICENSE = MIT
ZCORE_SUDOKUL_LICENSE_FILES = LICENSE
ZCORE_SUDOKUL_DEPENDENCIES = zcore-sdl2-ttf zcore-sdl2-image

define ZCORE_SUDOKUL_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-sudokul.py --source $(@D) --output $(@D)/sudokul-bin --cxx "$(TARGET_CXX)" --sdl-prefix $(STAGING_DIR)/usr
endef
define ZCORE_SUDOKUL_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/sudokul-bin $(TARGET_DIR)/usr/bin/sudokul-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/sudokul $(TARGET_DIR)/usr/bin/sudokul
	$(INSTALL) -D -m 0644 $(@D)/LICENSE $(TARGET_DIR)/usr/share/zcore/licenses/sudokul
endef
$(eval $(generic-package))
