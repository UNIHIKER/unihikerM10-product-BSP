#!/bin/bash -e

TARGET_ROOTFS_DIR="${TARGET_ROOTFS_DIR:-./binary}"
ROOTFSIMAGE="${ROOTFSIMAGE:-linaro-rootfs.img}"

echo Making rootfs!

if [ -e "${ROOTFSIMAGE}" ]; then
	sudo rm -f "${ROOTFSIMAGE}"
fi

# Apparent size + maxium alignment(file_count * block_size) + maxium journal size
IMAGE_SIZE_MB=$(( $(sudo du --apparent-size -sm "${TARGET_ROOTFS_DIR}" | cut -f1) + \
	$(sudo find "${TARGET_ROOTFS_DIR}" | wc -l) * 4 / 1024 + 64 ))

# Extra 10%
IMAGE_SIZE_MB=$(( IMAGE_SIZE_MB * 110 / 100 ))

ROOTFS_SIZE="$(sudo du -sh "${TARGET_ROOTFS_DIR}" | cut -f1)"
echo "Source: ${TARGET_ROOTFS_DIR} (${ROOTFS_SIZE})"
echo "Output: ${ROOTFSIMAGE} (${IMAGE_SIZE_MB}MB ext4)"
echo "Copying files into ext4 (no progress bar, please wait)..."

sudo mkfs.ext4 \
	-O ^metadata_csum,^64bit,^extra_isize \
	-I 256 \
	-i 8192 \
	-m 0 \
	-E lazy_itable_init=0,lazy_journal_init=0 \
	"${ROOTFSIMAGE}" \
	"${IMAGE_SIZE_MB}M" \
	-d "${TARGET_ROOTFS_DIR}"

echo "Rootfs Image: ${ROOTFSIMAGE}"
