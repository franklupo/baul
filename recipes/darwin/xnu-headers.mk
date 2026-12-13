# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# Run in a folder of xnu with the build system of xnu left out (MakeInc_cmd and the others set to an
# empty file): includes the Makefile of the folder and prints the header lists it installs in
# /usr/include, one "<key>=<value>" per line. Used by recipes/darwin-sdk.sh.

include Makefile

print:
	@echo 'SUBDIRS=$(INSTINC_SUBDIRS) $(INSTINC_SUBDIRS_$(ARCH_CONFIG))'
	@echo 'MI_DIR=$(INSTALL_MI_DIR)'
	@echo 'MI=$(INSTALL_MI_LIST)'
	@echo 'MI_GEN=$(INSTALL_MI_GEN_LIST)'
	@echo 'MD_DIR=$(INSTALL_MD_DIR)'
	@echo 'MD=$(INSTALL_MD_LIST)'
	@echo 'MD_GEN=$(INSTALL_MD_GEN_LIST)'
