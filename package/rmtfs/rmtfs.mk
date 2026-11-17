################################################################################
#
# rmtfs
#
################################################################################

RMTFS_VERSION = v1.3
RMTFS_SITE = $(call github,linux-msm,rmtfs,$(RMTFS_VERSION))
RMTFS_LICENSE = BSD-3-Clause
RMTFS_LICENSE_FILES = LICENSE
RMTFS_DEPENDENCIES = qrtr

# TARGET_CONFIGURE_OPTS puts LDFLAGS on the make command line, which
# overrides the Makefile's own "LDFLAGS += -l...", so repeat the libraries.
define RMTFS_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) $(TARGET_CONFIGURE_OPTS) \
		LDFLAGS="$(TARGET_LDFLAGS) -lqrtr -lpthread" -C $(@D) rmtfs
endef

# Only the daemon: the upstream install target also drops systemd units
# and a udev rule, neither of which Nerves uses.
define RMTFS_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/rmtfs $(TARGET_DIR)/usr/bin/rmtfs
endef

$(eval $(generic-package))
