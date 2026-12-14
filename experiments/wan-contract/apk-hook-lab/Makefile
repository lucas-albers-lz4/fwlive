# SPDX-License-Identifier: Apache-2.0
# Dedicated fixture package. Never part of the fwlive feed.
include $(TOPDIR)/rules.mk
PKG_NAME:=fwlive-wan-hook-lab
PKG_VERSION:=$(if $(LAB_VERSION),$(LAB_VERSION),1.0)
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
include $(INCLUDE_DIR)/package.mk

define Package/fwlive-wan-hook-lab
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Disposable private WAN hook fixture
  PKGARCH:=all
endef

define Build/Compile
endef

define Package/fwlive-wan-hook-lab/install
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_BIN) ./files/fwlive-wan-hook-lab $(1)/usr/libexec/fwlive-wan-hook-lab
endef

define Package/fwlive-wan-hook-lab/prerm
#!/bin/sh
case "$${IPKG_INSTROOT}" in ''|/) ;; *) exit 0 ;; esac
[ "$${PKG_UPGRADE:-}" = 1 ] && exit 0
case "$${2-}" in
	remove) ;;
	upgrade) exit 0 ;;
	'') case "$${1-}" in remove) ;; upgrade|''|[!0-9]*) exit 0 ;; [0-9]*[.][0-9]*) ;; *) exit 0 ;; esac ;;
	*) exit 0 ;;
esac
/usr/libexec/fwlive-wan-hook-lab || logger -t fwlive-wan-hook-lab 'private fixture restore failed'
exit 0
endef

$(eval $(call BuildPackage,fwlive-wan-hook-lab))
