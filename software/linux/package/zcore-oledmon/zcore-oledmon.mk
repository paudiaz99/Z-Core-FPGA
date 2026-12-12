################################################################################
#
# zcore-oledmon
#
################################################################################

ZCORE_OLEDMON_VERSION = 1
ZCORE_OLEDMON_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/userspace
ZCORE_OLEDMON_SITE_METHOD = local
ZCORE_OLEDMON_LICENSE = GPL-2.0-only

define ZCORE_OLEDMON_BUILD_CMDS
	$(TARGET_CC) -O2 -fPIC -fno-strict-aliasing \
		-march=rv32imac_zicsr_zifencei -mabi=ilp32 -static \
		'-Wl,-elf2flt=-r -s65536' \
		-o $(@D)/oledmon $(@D)/oledmon.c $(@D)/oledmon_logic.c
	$(TARGET_CC) -O2 -fPIC -fno-strict-aliasing \
		-march=rv32imac_zicsr_zifencei -mabi=ilp32 -static \
		'-Wl,-elf2flt=-r -s65536' \
		-o $(@D)/oledtest $(@D)/oledtest.c $(@D)/oledmon_logic.c
endef

define ZCORE_OLEDMON_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/oledmon $(TARGET_DIR)/usr/bin/oledmon
	$(INSTALL) -D -m 0755 $(@D)/oledtest $(TARGET_DIR)/usr/bin/oledtest
	ln -sf oledmon $(TARGET_DIR)/usr/bin/lcdmon
	ln -sf oledtest $(TARGET_DIR)/usr/bin/lcdtest
endef

$(eval $(generic-package))
