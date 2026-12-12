################################################################################
#
# zcore-gbrecomp: host gb-recompiled static recompiler (Game Boy SM83 -> C)
#
################################################################################

# Pokémon Yellow's pinned commit; Silver's (bb6ac27) is an ancestor.
ZCORE_GBRECOMP_VERSION = ceb856bb66dcf0d839054148b9f96f49d4fe23b8
ZCORE_GBRECOMP_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/games/gb-recompiled
ZCORE_GBRECOMP_SITE_METHOD = local
ZCORE_GBRECOMP_LICENSE = MIT
ZCORE_GBRECOMP_LICENSE_FILES = LICENSE

# Only the recompiler is built; the SDL/ImGui runtime is replaced by the
# Z-Core runtime in userspace/ports/gbrecomp.
HOST_ZCORE_GBRECOMP_CONF_OPTS = \
	-DCMAKE_DISABLE_FIND_PACKAGE_SDL2=ON \
	-DBUILD_TESTS=OFF

define HOST_ZCORE_GBRECOMP_INSTALL_CMDS
	$(INSTALL) -D -m 0755 $(HOST_ZCORE_GBRECOMP_BUILDDIR)/bin/gbrecomp $(HOST_DIR)/bin/gbrecomp
endef

$(eval $(host-cmake-package))
