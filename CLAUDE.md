# CLAUDE.md

## รูปแบบการตอบ

- ตอบกระชับ 1-3 บรรทัด เป็นภาษาไทย (ยกเว้นผู้ใช้ขอรายละเอียดเพิ่ม)
- คำสั่ง, syntax, ชื่อไฟล์, config และโค้ด ใช้ภาษาอังกฤษตามต้นฉบับ ไม่แปล
- ถ้าคำสั่งต่างกันตาม OS ให้ระบุว่าเป็นของ Windows (PowerShell) / Linux / macOS

## ขอบเขตความสามารถที่ใช้ในโปรเจ็คนี้

- **OS commands**: Windows (PowerShell), Linux (bash), macOS (zsh/bash); line endings (CRLF/LF)
- **Docker / Podman**: `docker load/tag/save`, `podman`, systemd unit (เลิกใช้แล้ว)
- **Docker Compose**: `docker compose` / `podman-compose`, ports, volumes, bind mount, networks, env_file
- **Inspire Production Server (IPS) / Designer CLI**: `InspirePSCLI.bin`, `InspireCLI.bin` — งาน server ใช้ skill `icm-server-administration`, งาน workflow ใช้ `inspire-designer-knowledge`
- **SSH**: remote host, `scp`/`rsync`
- **GitHub & CI scan**: `gh` CLI, GitHub Actions, `yamllint`
- **CVE / security scan**: `trivy`, `grype`, `docker scout` สำหรับ image และ compose config

## บริบทโปรเจ็ค

- Container `inspire-ips` รัน Quadient Inspire Production Server 17 จาก image `localhost/inspire/ips:latest` — build จาก kit ของ Quadient (บน host `~/quadient-icm-build`):
  `docker build -t localhost/inspire/ips:latest --target ips --build-arg EULA_ACCEPTED=1 -f dockerfiles/Dockerfile content`
- Port `30354` (IPS server) — client เช่น Designer / `InspirePSCLI.bin -s inspire-ips -p 30354`
- License: `CX_LIC_SERVER=inspire-lm-0f73b823:9961` ผ่าน network `quadientnet` (โปรเจ็ค `../quadient-17-lm-0f73b823`)
- ICM: `ICM_HOST=inspire-icm` / `ICM_PORT=30353` (โปรเจ็ค `../quadient-17-icm`); `ICM_PASS` ต้องตรงกับรหัส `admin` ของ ICM (เปลี่ยนรหัสผ่าน Designer: Users | Change Password — ไม่มี CLI สำหรับเปลี่ยน, `-insertadminname` ใช้กู้สิทธิ์เท่านั้น)
- คู่มือ: `G:\Documents\Inspire Designer 17.0` (`Inspire Production Server - User Manual 17.0 (EN).pdf`, `Inspire Content Manager - User Manual 17.0 (EN).pdf`)
- Network `quadientnet`, `databasenet` และ volume `quadient-data` เป็น `external` (สร้างโดย ICM — ต้อง up ICM ก่อน); bind mount `/mnt/quadient-file-share` → `/home/node`
- ตรวจสถานะ: `docker ps` ต้องเป็น `(healthy)` (healthcheck = `/isready` ที่ port 8080 ภายใน container, เปิดด้วย `ADD_PARAMS: -enablehttpconnections`); ทดสอบ `docker exec inspire-ips /opt/Quadient/Designer/InspirePSCLI -s localhost -p 30354 -api version`; log ต้องมี `Net license (<IP ของ LM>)`, `Logged in to ICM server 'inspire-icm:30353'`, `Started listening on port 30354`
- Deploy: `docker compose up -d` (systemd unit และ `ReadMe.txt` เดิมอยู่ใน `deprecated/`)

## ข้อควรระวัง

- `inspire-ips.env` มี `ICM_PASS` — git-ignored ห้ามแสดงค่า, ใช้ `inspire-ips.env.example` เป็นแม่แบบ (ต้องไม่มีค่า, CI ตรวจ)
- ต้องเริ่ม LM และ ICM ก่อน IPS; ห้ามแตะ/restart container LM หรือ ICM จากโปรเจ็คนี้
- Image รันเป็น non-root uid 1001 / gid 0 — ห้ามใส่ `user: root` หรือ `privileged`; คง `security_opt: no-new-privileges:true`
- ไฟล์ `.sh`, `.yaml`, `.env` ต้องเป็น LF (บังคับด้วย `.gitattributes`)
- Deploy ทดสอบ: host/user/path อยู่ใน `CLAUDE.local.md` (git-ignored) — host ใช้ร่วมกับ service อื่น; ห้ามใช้ `docker compose down -v` หรือ prune
- CI: `.github/workflows/ci.yml` (yamllint, `docker compose config`, trivy config/secret scan) ต้องผ่านก่อน merge
