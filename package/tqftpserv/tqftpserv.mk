################################################################################
#
# tqftpserv
#
################################################################################

TQFTPSERV_VERSION = v1.3
TQFTPSERV_SITE = $(call github,linux-msm,tqftpserv,$(TQFTPSERV_VERSION))
TQFTPSERV_LICENSE = BSD-3-Clause
TQFTPSERV_LICENSE_FILES = LICENSE
TQFTPSERV_DEPENDENCIES = qrtr zstd

ifeq ($(BR2_PACKAGE_XZ),y)
TQFTPSERV_DEPENDENCIES += xz
endif

$(eval $(meson-package))
