# SPDX-License-Identifier: Apache-2.0
# Host build and install targets shared by the export and native pair tests.
TARGET_CC := cc
INSTALL_BIN := install -m 0755
INSTALL_DIR := install -d
INSTALL_DATA := install -m 0644
define BuildPackage
$$(eval $$(Package/$(1)))
check-conflict:
	@test '$$(CONFLICTS)' = 'fwlive-poll-runtime'
	@test '$$(EXTRA_DEPENDS)' = '$$(expected_extra)'
compile:
	$$(Build/Compile)
check: check-conflict compile
	$$(if $$(filter luci-lib-fwlive,$(1)),,$$(error unexpected package $(1)))
	$$(call Package/$(1)/install,$$(DESTDIR))
endef
