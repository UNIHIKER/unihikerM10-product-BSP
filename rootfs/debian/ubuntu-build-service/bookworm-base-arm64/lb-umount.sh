#!/bin/sh
# Unmount one path, including stacked mounts. Fall back to a lazy unmount
# when a file watcher still holds the directory open.
target=
for arg in "$@"; do
	case "$arg" in
		-*) ;;
		*) target=$arg ;;
	esac
done
if [ -z "$target" ]; then
	exec /usr/bin/umount "$@"
fi
i=0
while /usr/bin/mountpoint -q "$target" && [ "$i" -lt 8 ]; do
	i=$((i + 1))
	/usr/bin/umount "$target" 2>/dev/null && continue
	/usr/bin/umount -l "$target" 2>/dev/null || exit 1
done
exit 0
