# SIoT TLS materials

Private keys (`key.pem`) are **not** kept in the public source tree.

- Image build (`upgrade.sh`) deletes keys after extracting `SIoT042.tar.gz`.
- On first boot, `firstRun.sh` generates device-local self-signed CA/server/client
  certificates under `SIoT_v2/SIoT2.0_{cn,en}/ssl/`.
- Remaining `cert.pem` / `ca.pem` in git (if any) are example placeholders only and
  must not be trusted on untrusted networks.

See also `/opt/unihiker/SECURITY.txt` on the device after first boot.
