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
	chmod 0600 $(1)/usr/libexec/fwlive-poll-runtime/*.uc
	touch $(1)/usr/libexec/fwlive-poll-runtime/abi-1
	chmod 0600 $(1)/usr/libexec/fwlive-poll-runtime/abi-1
endef

$(eval $(call BuildPackage,fwlive-poll-runtime))
