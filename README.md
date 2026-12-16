# Inspire Production Server (IPS) 17

[![CI](https://github.com/jaturon2526/quadient-17-ips/actions/workflows/ci.yml/badge.svg)](https://github.com/jaturon2526/quadient-17-ips/actions/workflows/ci.yml)

Container ของ Quadient Inspire Production Server 17 (`localhost/inspire/ips:latest`) ที่ดึงงานจาก Inspire Content Manager [`inspire-icm`](https://github.com/jaturon2526/quadient-17-icm) และรับ license จาก License Manager [`inspire-lm-0f73b823`](https://github.com/jaturon2526/quadient-17-lm-0f73b823)
CI ตรวจ `yamllint`, `docker compose config` และ `trivy` (config + secret) ทุก push

```text
 Designer / InspirePSCLI ──30354──▶ inspire-ips ──quadientnet──▶ inspire-lm-0f73b823 (license 9961)
                                        │                   └──▶ inspire-icm (30353)
                                        ├──databasenet──▶ DB
                                        └── /mnt/quadient-file-share ──▶ /home/node
```

## ⚠️ ข้อควรระวัง

- **`inspire-ips.env`** มี `ICM_PASS` ห้ามนำขึ้น git และควรตั้ง `chmod 600` บน host ให้สร้างจาก `inspire-ips.env.example`
- **ต้องเริ่ม License Manager และ ICM ก่อน IPS** ห้าม restart หรือแตะ container LM/ICM จากโปรเจ็คนี้
- **`ICM_PASS` ต้องตรงกับรหัส `admin` ของ ICM** — เปลี่ยนรหัสใน Designer (Users | Change Password) แล้วแก้ `inspire-ips.env` และ `docker compose up -d --force-recreate`
- **Volume `quadient-data` ใช้ร่วมกับ `inspire-icm`** ห้ามใช้ `docker compose down -v` หรือ `docker volume prune`
- **Bind mount `/mnt/quadient-file-share`** ต้องมีอยู่บน host และให้ user ของ container เขียนได้
- **ไฟล์ `.sh`, `.yaml`, `.env` ต้องเป็น LF** (กำหนดไว้ใน `.gitattributes`)

## ตั้งค่าและรัน

```bash
cp inspire-ips.env.example inspire-ips.env   # แล้วใส่ค่า (ไฟล์นี้ไม่อยู่ใน git)
chmod 600 inspire-ips.env
docker compose up -d
docker compose logs -f inspire-ips
```

| ตัวแปร | ความหมาย | ตัวอย่าง |
| --- | --- | --- |
| `CX_LICENSE` | `LS` = License Manager, `CL` = cloud key | `LS` |
| `CX_LIC_SERVER` | host:port ของ License Manager | `inspire-lm-0f73b823:9961` |
| `THREAD_COUNT` | จำนวน thread ของ IPS | `2` |
| `ICM_HOST` / `ICM_PORT` | ICM server | `inspire-icm` / `30353` |
| `ICM_USER` / `ICM_PASS` | user/รหัสของ ICM | `admin` / — |

| Host port | ใช้ทำอะไร |
| --- | --- |
| 30354 | IPS server (Designer, `InspirePSCLI`) |
| 8092 | HTTP `/isalive` `/isready` `/metrics` (default bind `127.0.0.1`; ตั้ง `IPS_HTTP_BIND=0.0.0.0` / `IPS_HTTP_PORT` ใน `.env` เพื่อให้ Prometheus ภายนอกดึงได้) |

Network `quadientnet`, `databasenet` และ volume `quadient-data` เป็น `external` — สร้างไว้แล้วโดยโปรเจ็ค ICM/LM ต้อง `docker compose up -d` ฝั่ง ICM ก่อน

## เช็กว่า IPS ทำงานจริง

ใน `docker compose logs inspire-ips` ต้องเห็น:

```text
Inspire Production Server 17.0 SP8 Factory System
Net license (<IP ของ License Manager>)
Logged in to ICM server 'inspire-icm:30353' (...), username 'admin'.
Started listening on port 30354
```

Healthcheck ของ compose เรียก `/isready` (เปิดด้วย `ADD_PARAMS: "-enablehttpconnections -waitingtime 120"`) — `docker ps` ต้องเป็น `(healthy)` ตรวจจาก host ได้ที่ port 8092:

```bash
curl -s -w '%{http_code}\n' http://127.0.0.1:8092/isalive   # 200 = process ทำงาน
curl -s -w '%{http_code}\n' http://127.0.0.1:8092/isready   # 200 = พร้อม + มี license + ICM ทำงาน
curl -s http://127.0.0.1:8092/metrics                        # OpenMetrics (ips_*)
docker exec inspire-ips /opt/Quadient/Designer/InspirePSCLI -s localhost -p 30354 -api version   # ok;17.0.709.2;SP8
```

## Build image

ใช้ build kit เดียวกับ ICM (บน host อยู่ที่ `~/quadient-icm-build`) แต่เปลี่ยน target เป็น `ips`:

```bash
docker build -t localhost/inspire/ips:latest --target ips \
  --build-arg EULA_ACCEPTED=1 -f dockerfiles/Dockerfile content
```

Image รันเป็น non-root uid 1001 / gid 0; work dir อยู่ใน volume `quadient-data` (`ips/`, `ips-icmcache/`)

## รันงาน (WFD) บน IPS

IPS image มี font แค่ Arimo, Carlito, NotoSansMono — **WFD ต้อง include font ที่ใช้ (เช่น Arial) ไว้ในไฟล์** แล้วเรียกด้วย `-useincluded "*"` (ใช้ไฟล์ที่ include ก่อนไฟล์บนดิสก์; บน Unix ต้องใส่ `*` ในเครื่องหมายคำพูด) ไม่งั้นจะได้ `Warning 7884: File /opt/Quadient/Designer/Fonts/arial.ttf does not exist` + `Critical error 0833`

```bash
# วาง WFD ไว้ที่ /mnt/quadient-file-share (= /home/node ใน container)
docker exec inspire-ips /opt/Quadient/Designer/InspirePSCLI -s localhost -p 30354 \
  /home/node/test.wfd -useincluded "*" -o Output1 -e PDF -f /home/node/test_ips.pdf
```

- `-o` = ชื่อโมดูล Output ใน WFD, `-e` = engine (จำเป็นถ้า Output ตั้ง `DefaultEngineName` เป็น `None`)
- ดูชื่อโมดูล/ไฟล์ที่ WFD ใช้: แปลงเป็น XML ด้วย Designer บน Windows `"C:\Program Files\Quadient\Inspire Designer\InspireCLI.exe" -wfd2xml test.wfd -exportusedfiles false` (คำสั่ง `wfd2xml` ของ IPS ก็ต้องโหลด font ได้เช่นกัน)
- ดูข้อความของ job: `InspirePSCLI -s localhost -p 30354 -api qjm <jobId>`

## ทดสอบด้วย Designer CLI

```bash
# shell ใน image designer
docker run -it --rm -e CX_LICENSE=LS -e CX_LIC_SERVER=inspire-lm-0f73b823:9961 \
  -v quadient-data:/opt/Quadient/Inspire-Designer-data:rw --network quadientnet \
  localhost/inspire/designer:latest /bin/bash

# เรียก IPS ผ่าน InspirePSCLI
docker run -it --rm -e CX_LICENSE=LS -e CX_LIC_SERVER=inspire-lm-0f73b823:9961 \
  -v quadient-data:/opt/Quadient/Inspire-Designer-data:rw --network quadientnet \
  localhost/inspire/designer:latest /opt/Quadient/Designer/InspirePSCLI.bin -s inspire-ips -p 30354 -h
```

> Podman ใช้คำสั่งเดียวกันโดยเปลี่ยน `docker` เป็น `podman`

## ดูแลระบบ

| งาน | คำสั่ง |
| --- | --- |
| หยุด / เริ่ม | `docker compose stop` / `docker compose start` |
| อัปเดตหลัง build image ใหม่ | `docker compose up -d --force-recreate` |
| ลบ container (เก็บข้อมูลไว้) | `docker compose down` |

## ไฟล์ในโปรเจ็ค

| ไฟล์ | หน้าที่ |
| --- | --- |
| `docker-compose.yaml` | service IPS |
| `inspire-ips.env.example` | แม่แบบของ `inspire-ips.env` |
| `.github/workflows/ci.yml` | CI: yamllint, compose config, trivy |
| `deprecated/` | systemd unit และโน้ตเดิม (git-ignored) |
