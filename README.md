# FFmpeg-Build

repo สำหรับ build FFmpeg n9.1 + libva 2.24.1 + libdrm 2.4.134 สำหรับ TMOS/TM-Forge บน GitHub Actions เท่านั้น

## asset ของ release

- `ffmpeg-linux-x64-n9.1.tar.gz`
- `ffmpeg-linux-x64-n9.1.tar.gz.sha256`

ภายในมี `sdk/`, `bin/`, `libva/` สำหรับให้แอปที่ต้องใช้ เช่น TMB-Linux และ TMS-Linux ดึงไปประกอบ runtime

## การตั้งค่าเวอร์ชัน

แก้ `ffmpeg-build.conf` เพื่อเปลี่ยนเวอร์ชันที่ build (`FEDORA_RELEASE`, `FFMPEG_TAG`, `LIBVA_VERSION`, `LIBDRM_VERSION`) โดย commit ของ source จะถูกอ่านจาก git tag ที่ checkout จริงอัตโนมัติ

## การ build

ใช้ workflow `.github/workflows/build-release.yml` ผ่าน `workflow_dispatch` โดย build ภายใน Fedora container (`fedora:${FEDORA_RELEASE}`) บน GitHub-hosted runner

## สัญญาอนุญาต

GPL-3.0-or-later ดูรายละเอียดได้ที่ [LICENSE](LICENSE)
