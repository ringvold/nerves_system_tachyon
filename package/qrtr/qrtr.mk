################################################################################
#
# qrtr
#
################################################################################

QRTR_VERSION = v1.2
QRTR_SITE = $(call github,linux-msm,qrtr,$(QRTR_VERSION))
QRTR_LICENSE = BSD-3-Clause
QRTR_LICENSE_FILES = LICENSE
QRTR_INSTALL_STAGING = YES

# The QRTR name service has lived in the kernel since v5.7, so the
# userspace qrtr-ns daemon is not built. What is left is libqrtr (needed by
# rmtfs, pd-mapper and tqftpserv) and the qrtr-lookup/qrtr-cfg tools.
QRTR_CONF_OPTS = -Dqrtr-ns=disabled -Dsystemd-service=disabled

$(eval $(meson-package))
