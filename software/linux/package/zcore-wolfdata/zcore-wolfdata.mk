ZCORE_WOLFDATA_VERSION = 1.4
ZCORE_WOLFDATA_SOURCE = wolfdata.zip
ZCORE_WOLFDATA_SITE = https://downloads.sourceforge.net/project/wolfgl/Data/Demo
ZCORE_WOLFDATA_LICENSE = Shareware
define ZCORE_WOLFDATA_EXTRACT_CMDS
	$(UNZIP) -d $(@D) $(ZCORE_WOLFDATA_DL_DIR)/$(ZCORE_WOLFDATA_SOURCE)
endef
define ZCORE_WOLFDATA_INSTALL_TARGET_CMDS
	mkdir -p $(TARGET_DIR)/usr/share/zcore/game-data
	cd $(@D) && tar -czf $(TARGET_DIR)/usr/share/zcore/game-data/wolf3d.tar.gz *.wl1
	rm -rf $(TARGET_DIR)/usr/share/wolf3d
endef
$(eval $(generic-package))
