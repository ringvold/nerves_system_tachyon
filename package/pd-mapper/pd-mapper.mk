################################################################################
#
# pd-mapper
#
################################################################################

PD_MAPPER_VERSION = v1.1
PD_MAPPER_SITE = $(call github,linux-msm,pd-mapper,$(PD_MAPPER_VERSION))
PD_MAPPER_LICENSE = BSD-3-Clause
PD_MAPPER_LICENSE_FILES = LICENSE
PD_MAPPER_DEPENDENCIES = qrtr xz

# TARGET_CONFIGURE_OPTS puts LDFLAGS on the make command line, which
# overrides the Makefile's own "LDFLAGS += -l...", so repeat the libraries.
define PD_MAPPER_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) $(TARGET_CONFIGURE_OPTS) \
		LDFLAGS="$(TARGET_LDFLAGS) -lqrtr -llzma" -C $(@D) pd-mapper
endef

define PD_MAPPER_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/pd-mapper $(TARGET_DIR)/usr/bin/pd-mapper
endef

$(eval $(generic-package))
