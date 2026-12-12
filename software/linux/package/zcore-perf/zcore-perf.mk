################################################################################
#
# zcore-perf
#
################################################################################

ZCORE_PERF_VERSION = 1
ZCORE_PERF_SITE = $(BR2_EXTERNAL_ZCORE_PATH)/userspace
ZCORE_PERF_SITE_METHOD = local
ZCORE_PERF_LICENSE = GPL-2.0-only
define ZCORE_PERF_BUILD_CMDS
	python3 $(BR2_EXTERNAL_ZCORE_PATH)/scripts/build-apps.py --cc "$(TARGET_CC)" --source $(@D) --target $(TARGET_DIR) --sdl-prefix $(STAGING_DIR)/usr --only perf,zcore-counters,lcd-bench
endef
$(eval $(generic-package))
