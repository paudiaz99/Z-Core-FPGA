################################################################################
#
# zcore-pokesilver: Pokémon Silver, statically recompiled to RV32 C
#
################################################################################

# Sources are the Z-Core runtime and front end; the game itself comes from
# the user's own ROM dump (BR2_PACKAGE_ZCORE_POKESILVER_ROM), recompiled at
# build time.  Neither the ROM nor anything derived from it may be shipped.
ZCORE_POKESILVER_VERSION = 1
ZCORE_POKESILVER_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/gbrecomp
ZCORE_POKESILVER_SITE_METHOD = local
ZCORE_POKESILVER_LICENSE = MIT (gb-recompiled runtime, Z-Core front end), Proprietary (game ROM)
ZCORE_POKESILVER_LICENSE_FILES = runtime/LICENSE
ZCORE_POKESILVER_REDISTRIBUTE = NO
ZCORE_POKESILVER_DEPENDENCIES = host-zcore-gbrecomp zlib

ZCORE_POKESILVER_ROM = $(call qstrip,$(BR2_PACKAGE_ZCORE_POKESILVER_ROM))
ZCORE_POKESILVER_ROM_TARGET = /usr/share/games/gb/pokesilver.gbc.gz

define ZCORE_POKESILVER_BUILD_CMDS
	sh $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-gbrecomp-game.sh \
		--rom "$(ZCORE_POKESILVER_ROM)" \
		--name pokesilver \
		--out $(@D)/build \
		--source $(@D) \
		--recompiler $(HOST_DIR)/bin/gbrecomp \
		--trace $(ZCORE_POKESILVER_PKGDIR)/pokesilver.trace \
		--installed-rom $(ZCORE_POKESILVER_ROM_TARGET) \
		--cc "$(TARGET_CC)" \
		--max-footprint 4194304
endef

define ZCORE_POKESILVER_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/build/pokesilver-bin $(TARGET_DIR)/usr/bin/pokesilver-bin
	$(INSTALL) -D -m 0755 $(BR2_EXTERNAL_ZCORE_PATH)/userspace/ports/pokesilver $(TARGET_DIR)/usr/bin/pokesilver
	$(INSTALL) -D -m 0644 $(@D)/build/rom.gbc.gz $(TARGET_DIR)$(ZCORE_POKESILVER_ROM_TARGET)
	$(INSTALL) -D -m 0644 $(@D)/runtime/LICENSE $(TARGET_DIR)/usr/share/zcore/licenses/gb-recompiled
endef

$(eval $(generic-package))
