ZCORE_POP_VERSION = 3c5add5fb7f83d4ceb542823ab66d00146c4271b
ZCORE_POP_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/sdlpop
ZCORE_POP_SITE_METHOD = local
ZCORE_POP_LICENSE = GPL-3.0+, Zlib (Linux adapter)
ZCORE_POP_LICENSE_FILES = COPYING
ZCORE_POP_DEPENDENCIES = zcore-sdl2-image
define ZCORE_POP_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-pop.py --source $(@D) --output $(@D)/prince-bin --cc "$(TARGET_CC)" --sdl-prefix $(STAGING_DIR)/usr
endef
define ZCORE_POP_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/prince-bin $(TARGET_DIR)/usr/bin/prince-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/prince $(TARGET_DIR)/usr/bin/prince
	mkdir -p $(@D)/zcore-data $(TARGET_DIR)/usr/share/zcore/game-data
	cp -a $(@D)/data $(@D)/zcore-data/
	rm -rf $(@D)/zcore-data/data/music
	cd $(@D)/zcore-data && tar -czf $(TARGET_DIR)/usr/share/zcore/game-data/sdlpop.tar.gz data
	rm -rf $(TARGET_DIR)/usr/share/sdlpop
	$(INSTALL) -D -m 0644 $(@D)/COPYING $(TARGET_DIR)/usr/share/zcore/licenses/sdlpop
endef
$(eval $(generic-package))
