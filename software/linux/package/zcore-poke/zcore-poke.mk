ZCORE_POKE_VERSION = 58b0783eb7b5335dc20e4d3b47226819da5cc32a
ZCORE_POKE_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/pokeemerald-sdl2pc
ZCORE_POKE_SITE_METHOD = local
# The PC port carries no license grant of its own, and a decompilation embeds
# the original game's data.  Keep the built image for this private board only.
ZCORE_POKE_LICENSE = Proprietary, MIT (Z-Core RV32 adapter)
ZCORE_POKE_REDISTRIBUTE = NO
ZCORE_POKE_DEPENDENCIES = zcore-sdl2 host-pkgconf

define ZCORE_POKE_BUILD_CMDS
	sh $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-rv32-linux.sh \
		--source $(@D) --prepare --cross "$(TARGET_CROSS)" \
		--audio 0 --jobs $(PARALLEL_JOBS)
endef

define ZCORE_POKE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/pokeemerald-rv32 $(TARGET_DIR)/usr/bin/pokeemerald-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/pokeemerald $(TARGET_DIR)/usr/bin/pokeemerald
	$(INSTALL) -D -m 0644 $(@D)/README.md $(TARGET_DIR)/usr/share/zcore/licenses/pokeemerald-sdl2pc-readme
	$(INSTALL) -D -m 0644 $(@D)/INSTALL_PC.md $(TARGET_DIR)/usr/share/zcore/licenses/pokeemerald-sdl2pc-install
endef
$(eval $(generic-package))
