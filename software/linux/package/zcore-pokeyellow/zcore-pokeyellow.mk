################################################################################
#
# zcore-pokeyellow: Pokémon Yellow, statically recompiled to RV32 C
#
################################################################################

# Sources are the Z-Core runtime and front end; the game itself comes from
# the user's own ROM dump (BR2_PACKAGE_ZCORE_POKEYELLOW_ROM), recompiled at
# build time.  Neither the ROM nor anything derived from it may be shipped.
ZCORE_POKEYELLOW_VERSION = 1
ZCORE_POKEYELLOW_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/gbrecomp
ZCORE_POKEYELLOW_SITE_METHOD = local
ZCORE_POKEYELLOW_LICENSE = MIT (gb-recompiled runtime, Z-Core front end), Proprietary (game ROM)
ZCORE_POKEYELLOW_LICENSE_FILES = runtime/LICENSE
ZCORE_POKEYELLOW_REDISTRIBUTE = NO
ZCORE_POKEYELLOW_DEPENDENCIES = host-zcore-gbrecomp zlib

ZCORE_POKEYELLOW_ROM = $(call qstrip,$(BR2_PACKAGE_ZCORE_POKEYELLOW_ROM))
ZCORE_POKEYELLOW_ROM_TARGET = /usr/share/games/gb/pokeyellow.gbc.gz

define ZCORE_POKEYELLOW_BUILD_CMDS
	sh $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-gbrecomp-game.sh \
		--rom "$(ZCORE_POKEYELLOW_ROM)" \
		--name pokeyellow \
		--out $(@D)/build \
		--source $(@D) \
		--recompiler $(HOST_DIR)/bin/gbrecomp \
		--trace $(ZCORE_POKEYELLOW_PKGDIR)/pokeyellow.trace \
		--installed-rom $(ZCORE_POKEYELLOW_ROM_TARGET) \
		--cc "$(TARGET_CC)" \
		--max-footprint 4194304
endef

define ZCORE_POKEYELLOW_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/build/pokeyellow-bin $(TARGET_DIR)/usr/bin/pokeyellow-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/pokeyellow $(TARGET_DIR)/usr/bin/pokeyellow
	$(INSTALL) -D -m 0644 $(@D)/build/rom.gbc.gz $(TARGET_DIR)$(ZCORE_POKEYELLOW_ROM_TARGET)
	$(INSTALL) -D -m 0644 $(@D)/runtime/LICENSE $(TARGET_DIR)/usr/share/zcore/licenses/gb-recompiled
endef

$(eval $(generic-package))
