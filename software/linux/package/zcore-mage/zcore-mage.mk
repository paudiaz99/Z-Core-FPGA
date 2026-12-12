ZCORE_MAGE_VERSION = 131a52dc5cb4b8d0b3aee5f15efd0c4c02b31c0b
ZCORE_MAGE_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/mage-embler
ZCORE_MAGE_SITE_METHOD = local
# Upstream has no license grant; retain provenance for this private build.
ZCORE_MAGE_LICENSE = Proprietary, Zlib (Linux adapter)
ZCORE_MAGE_REDISTRIBUTE = NO
ZCORE_MAGE_DEPENDENCIES = zcore-sdl2
define ZCORE_MAGE_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-mage.py --source $(@D) --output $(@D)/mage-embler --cc "$(TARGET_CC)" --sdl-prefix $(STAGING_DIR)/usr
endef
define ZCORE_MAGE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/mage-embler $(TARGET_DIR)/usr/bin/mage-embler
	$(INSTALL) -D -m 0644 $(@D)/README.md $(TARGET_DIR)/usr/share/zcore/licenses/mage-upstream-readme
endef
$(eval $(generic-package))
