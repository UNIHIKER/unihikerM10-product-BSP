#!/bin/sh

# (C) 2012-2016 Fathi Boudra <fathi.boudra@linaro.org>

# Calls all necessary live-build programs in the correct order to complete
# the bootstrap, chroot, binary, and source stage.

# You need live-build package installed and superuser privileges.

BUILD_NUMBER?=1
BASEIMG=unihiker-bookworm
IMAGEPREFIX := $(BASEIMG)-$(shell date +%Y%m%d)-$(BUILD_NUMBER)
LOGFILE=$(IMAGEPREFIX).build-log.txt
CONFIGFILE=$(IMAGEPREFIX).config.tar.bz2
LISTFILE=$(IMAGEPREFIX).contents
PKGSFILE=$(IMAGEPREFIX).packages
TARGZFILE=$(IMAGEPREFIX).tar.gz
MD5SUMSFILE=$(IMAGEPREFIX).md5sums.txt
SHA1SUMSFILE=$(IMAGEPREFIX).sha1sums.txt

all: unmount-chroot
	mkdir -p "$(CURDIR)/.lb-bin"
	cp -f "$(CURDIR)/lb-umount.sh" "$(CURDIR)/.lb-bin/umount"
	chmod +x "$(CURDIR)/.lb-bin/umount"
	set -e; \
	if [ ! -f "$(TARGZFILE)" ]; then \
		bash -o pipefail -c 'sudo env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u all_proxy -u ALL_PROXY -u ftp_proxy -u FTP_PROXY \
			-u LANG -u LANGUAGE -u LC_CTYPE -u LC_NUMERIC -u LC_TIME -u LC_COLLATE \
			-u LC_MONETARY -u LC_MESSAGES -u LC_PAPER -u LC_NAME -u LC_ADDRESS \
			-u LC_TELEPHONE -u LC_MEASUREMENT -u LC_IDENTIFICATION \
			LC_ALL=C LANG=C PATH="$(CURDIR)/.lb-bin:$$PATH" lb build 2>&1 | tee "$(LOGFILE)"'; \
		packages=chroot.packages.live; \
		if [ -e binary-tar.tar.gz ] && [ -e live-image-arm64.tar.tar.gz ]; then \
			echo "Error: both live-build archive names are present; cannot select one safely" >&2; \
			exit 1; \
		elif [ -s binary-tar.tar.gz ] && [ -s binary.contents ]; then \
			archive=binary-tar.tar.gz; contents=binary.contents; \
			if [ -s binary.packages ]; then packages=binary.packages; fi; \
		elif [ -s live-image-arm64.tar.tar.gz ] && [ -s chroot.files ]; then \
			archive=live-image-arm64.tar.tar.gz; contents=chroot.files; \
		else \
			echo "Error: no complete live-build archive and file-list pair found" >&2; \
			exit 1; \
		fi; \
		if [ ! -s "$$packages" ]; then \
			echo "Error: live-build package list $$packages is missing or empty" >&2; \
			exit 1; \
		fi; \
		bash -o pipefail -c 'tar -tzf "$$1" | grep -E "^(\./)?binary/etc(/|$$)" >/dev/null' _ "$$archive" || { \
			echo "Error: $$archive is unreadable or does not contain binary/etc" >&2; \
			exit 1; \
		}; \
		tar -jcf "$(CONFIGFILE)" auto/ config/ configure; \
		sudo cp -- "$$contents" "$(LISTFILE)"; \
		sudo cp -- "$$packages" "$(PKGSFILE)"; \
		sudo mv -- "$$archive" "$(TARGZFILE)"; \
	fi
	md5sum $(CONFIGFILE) $(LISTFILE) $(PKGSFILE) $(TARGZFILE) > $(MD5SUMSFILE)
	sha1sum $(CONFIGFILE) $(LISTFILE) $(PKGSFILE) $(TARGZFILE) > $(SHA1SUMSFILE)

unmount-chroot:
	@for m in chroot/proc/sys/fs/binfmt_misc chroot/proc chroot/sys chroot/dev/pts chroot/dev/shm chroot/dev chroot/run chroot/var/lib/dpkg; do \
		i=0; \
		while mountpoint -q $$m 2>/dev/null && [ $$i -lt 8 ]; do \
			i=$$((i + 1)); \
			sudo umount $$m 2>/dev/null || sudo umount -l $$m 2>/dev/null || break; \
		done; \
	done

clean: unmount-chroot
	sudo lb clean --purge
	rm -f $(BASEIMG)-*
	rm -rf config
