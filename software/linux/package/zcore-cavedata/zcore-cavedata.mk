ZCORE_CAVEDATA_VERSION = 1.0.0.6-en
ZCORE_CAVEDATA_SOURCE = cavestoryen.zip
ZCORE_CAVEDATA_SITE = https://www.cavestory.org/downloads
ZCORE_CAVEDATA_LICENSE = Freeware
ZCORE_CAVEDATA_LICENSE_FILES = CaveStory/Readme.txt
define ZCORE_CAVEDATA_EXTRACT_CMDS
	$(UNZIP) -d $(@D) $(ZCORE_CAVEDATA_DL_DIR)/$(ZCORE_CAVEDATA_SOURCE)
endef
$(eval $(generic-package))
