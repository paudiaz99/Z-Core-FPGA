ZCORE_TYRIANDATA_VERSION = 2.1
ZCORE_TYRIANDATA_SOURCE = tyrian21.zip
ZCORE_TYRIANDATA_SITE = https://www.camanis.net/opentyrian
ZCORE_TYRIANDATA_LICENSE = Freeware
ZCORE_TYRIANDATA_LICENSE_FILES = tyrian21/license.doc
define ZCORE_TYRIANDATA_EXTRACT_CMDS
	$(UNZIP) -d $(@D) $(ZCORE_TYRIANDATA_DL_DIR)/$(ZCORE_TYRIANDATA_SOURCE)
endef
define ZCORE_TYRIANDATA_INSTALL_TARGET_CMDS
	mkdir -p $(@D)/zcore-data $(TARGET_DIR)/usr/share/zcore/game-data
	$(INSTALL) -m 0644 $(@D)/tyrian21/*.dat $(@D)/tyrian21/*.shp $(@D)/tyrian21/demo.* $(@D)/tyrian21/*.hdt $(@D)/tyrian21/*.cdt $(@D)/tyrian21/*.pic $(@D)/tyrian21/*.lvl $(@D)/tyrian21/*.anm $(@D)/zcore-data/
	cd $(@D)/zcore-data && tar -czf $(TARGET_DIR)/usr/share/zcore/game-data/tyrian.tar.gz .
	rm -rf $(TARGET_DIR)/usr/share/tyrian
	$(INSTALL) -D -m 0644 $(@D)/tyrian21/license.doc $(TARGET_DIR)/usr/share/zcore/licenses/tyrian-data
endef
$(eval $(generic-package))
