# SPDX-License-Identifier: Apache-2.0
include $(TOPDIR)/rules.mk

PKG_NAME:=fwlive-poll-runtime
PKG_VERSION:=1
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0

include $(INCLUDE_DIR)/package.mk

define Package/fwlive-poll-runtime
  SECTION:=luci
  CATEGORY:=LuCI
  TITLE:=Firewall Live View bounded Poll runtime
  DEPENDS:=+ucode +ucode-mod-fs
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_CPPFLAGS) -std=c11 -Wall -Wextra -Werror \
		$(CURDIR)/src/guard.c -o $(PKG_BUILD_DIR)/guard $(TARGET_LDFLAGS)
endef

define Package/fwlive-poll-runtime/install
	$(INSTALL_DIR) -m 0700 $(1)/usr/libexec/fwlive-poll-runtime
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/guard $(1)/usr/libexec/fwlive-poll-runtime/guard
	chmod 0700 $(1)/usr/libexec/fwlive-poll-runtime/guard
	$(INSTALL_DATA) ./files/guarded-reply.uc $(1)/usr/libexec/fwlive-poll-runtime/
	$(INSTALL_DATA) ./files/reply-budget.uc $(1)/usr/libexec/fwlive-poll-runtime/
	$(INSTALL_DATA) ./files/admission.sh $(1)/usr/libexec/fwlive-poll-runtime/
	chmod 0600 $(1)/usr/libexec/fwlive-poll-runtime/*.uc $(1)/usr/libexec/fwlive-poll-runtime/admission.sh
	touch $(1)/usr/libexec/fwlive-poll-runtime/abi-1
	chmod 0600 $(1)/usr/libexec/fwlive-poll-runtime/abi-1
	touch $(1)/usr/libexec/fwlive-poll-runtime/admission-gate $(1)/usr/libexec/fwlive-poll-runtime/slot-one $(1)/usr/libexec/fwlive-poll-runtime/slot-two
	chmod 0600 $(1)/usr/libexec/fwlive-poll-runtime/admission-gate $(1)/usr/libexec/fwlive-poll-runtime/slot-one $(1)/usr/libexec/fwlive-poll-runtime/slot-two
endef

define Package/fwlive-poll-runtime/postinst
#!/bin/sh
[ -z "$${IPKG_INSTROOT:-}" ] || [ "$${IPKG_INSTROOT}" = / ] || exit 0
rm -f /var/run/fwlive-poll-runtime.retiring
endef

define Package/fwlive-poll-runtime/prerm
#!/bin/sh
set -eu
[ -z "$${IPKG_INSTROOT:-}" ] || [ "$${IPKG_INSTROOT}" = / ] || exit 0
[ "$${PKG_UPGRADE:-}" != 1 ] || exit 0
case "$${2-}" in upgrade) exit 0 ;; esac
pool=/usr/libexec/fwlive-poll-runtime
flag=/var/run/fwlive-poll-runtime.retiring
[ ! -e "$$flag" ] && [ ! -L "$$flag" ] || exit 1
exec 7<"$$pool/admission-gate"
flock -n -x 7 || exit 1
umask 077
( set -C; : > "$$flag" ) || exit 1
exec 7<&-
exec 8<"$$pool/slot-one" 9<"$$pool/slot-two"
attempt=0
until flock -n -x 8 && flock -n -x 9; do
	[ "$$attempt" -lt 115 ] || exit 1
	ucode -e 'sleep(50)' || exit 1
	attempt=$$((attempt + 1))
done
exit 0
endef

$(eval $(call BuildPackage,fwlive-poll-runtime))
