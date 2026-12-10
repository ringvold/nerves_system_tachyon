################################################################################
#
# tachyon-rmtfs
#
################################################################################

TACHYON_RMTFS_VERSION = 1.3
TACHYON_RMTFS_SITE = $(call github,linux-msm,rmtfs,v$(TACHYON_RMTFS_VERSION))
TACHYON_RMTFS_LICENSE = BSD-3-Clause
TACHYON_RMTFS_LICENSE_FILES = LICENSE
TACHYON_RMTFS_DEPENDENCIES = qrtr

# TARGET_CONFIGURE_OPTS puts LDFLAGS on the make command line, which
# overrides the Makefile's own "LDFLAGS += -l...", so repeat the libraries.
define TACHYON_RMTFS_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) $(TARGET_CONFIGURE_OPTS) \
		LDFLAGS="$(TARGET_LDFLAGS) -lqrtr -lpthread" -C $(@D) rmtfs
endef

# Only the daemon: the upstream install target also drops systemd units
# and a udev rule, neither of which Nerves uses.
define TACHYON_RMTFS_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/rmtfs $(TARGET_DIR)/usr/bin/rmtfs
endef

$(eval $(generic-package))
