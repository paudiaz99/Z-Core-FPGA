ZCORE_CAVE_VERSION = 1f093d1423cc395eb199230cd609b806ef1daa36
ZCORE_CAVE_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/nxengine-evo
ZCORE_CAVE_SITE_METHOD = local
ZCORE_CAVE_LICENSE = GPL-3.0+, Zlib (Linux adapter)
ZCORE_CAVE_LICENSE_FILES = LICENSE
ZCORE_CAVE_DEPENDENCIES = zcore-sdl2-image zcore-cavedata

define ZCORE_CAVE_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-cave.py --source $(@D) --output $(@D)/cavestory-bin --cxx "$(TARGET_CXX)" --sdl-prefix $(STAGING_DIR)/usr --reuse-existing
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/prepare-cave-data.py --original $(ZCORE_CAVEDATA_DIR)/CaveStory --engine $(@D) --output $(@D)/zcore-data --cxx "$(HOSTCXX)" --sdl-include $(STAGING_DIR)/usr/include/SDL2
endef
define ZCORE_CAVE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/cavestory-bin $(TARGET_DIR)/usr/bin/cavestory-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/cavestory $(TARGET_DIR)/usr/bin/cavestory
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/games $(TARGET_DIR)/usr/bin/games
	mkdir -p $(TARGET_DIR)/usr/share/zcore/game-data
	cd $(@D)/zcore-data && tar -czf $(TARGET_DIR)/usr/share/zcore/game-data/nxengine.tar.gz data
	$(INSTALL) -D -m 0644 $(@D)/LICENSE $(TARGET_DIR)/usr/share/zcore/licenses/nxengine-evo
	$(INSTALL) -D -m 0644 $(ZCORE_CAVEDATA_DIR)/CaveStory/Readme.txt $(TARGET_DIR)/usr/share/zcore/licenses/cave-story-data
endef
$(eval $(generic-package))
