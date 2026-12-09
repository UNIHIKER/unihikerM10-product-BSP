# Release / open-source checklist

Use this before tagging a public Release or flipping the product repo to public.

## 1. Attach inventory + SHA-256

```bash
# After ./build.sh all (or with existing output/firmware)
./oss-scripts/gen-release-inventory.sh output/firmware

# Optional: include dpkg query against an extracted rootfs tree
ROOTFS_DIR=rootfs/debian/binary ./oss-scripts/gen-release-inventory.sh output/firmware
```

Upload `release-inventory/<stamp>/FILES.sha256` (and `SUMMARY.md`) as Release
assets next to `update.img` / base tarball / large wheels.

## 2. Secret scan

```bash
./oss-scripts/secret-scan.sh
# optional stricter pass:
./oss-scripts/secret-scan.sh --strict
```

CI workflow: [`.github/workflows/secret-scan.yml`](../.github/workflows/secret-scan.yml).
Allowlist: [`oss-scripts/secret-scan-allowlist.txt`](../oss-scripts/secret-scan-allowlist.txt).

When adding a large binary, update [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md)
(path, upstream, version, license, modified?).

## 3. Image unpack spot-check

On a disposable machine / VM:

1. Flash or mount `update.img` / `rootfs.img`.
2. Confirm present: `/opt/unihiker/SECURITY.txt` (after first boot), no shared
   `key.pem` under SIoT until firstRun; Jupyter uses empty token (lab default).
3. Confirm absent from public git delivery expectations: Infineon/Broadcom trees,
   Rockchip Confidential tool PDFs, `rockdev` historical images.
4. Spot-check `busybox` version string and that `docs/SOURCE_OFFERING.md` matches.

## 4. Buildroot legal-info (optional helper)

If you rebuild initramfs components via Buildroot:

```bash
# from a Buildroot tree configured for the product initramfs
make legal-info
```

Treat warnings manually. This does **not** replace review of pre-shipped
BusyBox/e2fsprogs/tslib binaries described in `docs/SOURCE_OFFERING.md`.

## 5. Docs to keep in sync

| Doc | Role |
|-----|------|
| `LICENSE` / `THIRD_PARTY_NOTICES.md` | License boundary (GPL-2.0-only + third-party) |
| `docs/SOURCE_OFFERING.md` | GPL/LGPL corresponding source |
| `README.md` security section | Jupyter empty-token lab default, SIoT TLS, Samba/VNC |
| This file | Release process |
