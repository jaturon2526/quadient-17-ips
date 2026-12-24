# Deployment kit: Inspire Production Server (IPS) 17

ใช้ชุดนี้เมื่อต้องติดตั้ง IPS บน docker host ใหม่ ย้ายไปเครื่องอื่น หรืออัปเกรดเวอร์ชัน

## ⚠️ อ่านก่อน

- **ต้องติดตั้ง License Manager และ ICM ก่อน** IPS ใช้ network `quadientnet` (LM), `databasenet` และ volume `quadient-data` (ICM) แบบ external
- **IPS และ ICM ควรเป็น Designer เวอร์ชันเดียวกัน** (เช่น `17.0.723.0-SP9` ทั้งคู่) `install.sh` จะเตือนถ้าไม่ตรง
- **Image ของ IPS ไม่มีใน registry** ต้อง build จากไฟล์ติดตั้งของ Quadient (`./build-image.sh`) หรือใส่ไว้ใน kit ด้วย `--with-image` ถ้าแจกจ่าย image ต้องอยู่ภายใต้ license ของ Quadient เท่านั้น
- Kit จะไม่มี `.env` ติดไปด้วย เพราะ `.env` มี `ICM_PASS`
- IPS ไม่มีข้อมูลของตัวเอง (งานอยู่ใน ICM และ file share) จึง recreate / ย้ายเครื่องได้โดยไม่ต้อง backup แต่งานที่กำลังรันอยู่จะถูกยกเลิก

## ความต้องการของ host

- Linux x86_64, Docker Engine และ docker compose v2 (user อยู่ในกลุ่ม `docker`)
- License Manager (`quadient-17-lm-0f73b823`) และ ICM (`quadient-17-icm`) รันอยู่บน host เดียวกัน
- โฟลเดอร์ file share (default `/mnt/quadient-file-share`, เปลี่ยนได้ด้วย `IPS_FILE_SHARE`) ที่ uid 1001 / gid 0 เขียนได้
- พอร์ต 30354 และ 8092 (หรือ `IPS_HTTP_PORT`) ต้องว่าง
- ถ้าจะ build image บนเครื่องนั้น ต้องมี `InstallerPackage-InspireDesigner-*-Linux64.zip` และต่ออินเทอร์เน็ตได้ (ดึง base image UBI)

## Build image (เวอร์ชันตามไฟล์ติดตั้งของ Quadient)

```bash
./build-image.sh InstallerPackage-InspireDesigner-17.0.723.0-SP9-Linux64.zip --accept-eula
# -> localhost/inspire/ips:17.0.723.0-SP9 (+ :latest)
```

Tag มาจาก `LABEL com.quadient.version` และ `com.quadient.revision` ใน `dockerfiles/Dockerfile` ของ kit
`docker-compose.yaml` ใช้ tag นี้เป็นค่าเริ่มต้น ถ้าเป็นเวอร์ชันอื่นให้ตั้ง `IPS_IMAGE_TAG=<tag>` ใน `.env`

## สร้าง kit (บนเครื่องที่มี repo หรือบน host เดิม)

```bash
./deployment-kit/make-kit.sh --with-image
# -> dist/inspire-ips-kit-<tag>-*.tar.gz + .sha256
```

- `--with-image`: ใส่ image ของ IPS มาด้วย (~300 MB) ทำให้ host ใหม่ไม่ต้อง build และไม่ต้องต่ออินเทอร์เน็ต

## ติดตั้งบน host ใหม่ (Linux)

```bash
scp dist/inspire-ips-kit-*.tar.gz* user@newhost:~
ssh user@newhost
sha256sum -c inspire-ips-kit-*.tar.gz.sha256
tar xzf inspire-ips-kit-*.tar.gz
mv inspire-ips-kit-*/ quadient-17-ips && cd quadient-17-ips

./install.sh --check      # preflight อย่างเดียว ไม่แก้อะไร
./install.sh              # รอบแรกจะสร้าง .env (chmod 600) แล้วหยุด
vi .env                   # ใส่ CX_LIC_SERVER, ICM_HOST, ICM_PORT, ICM_USER/ICM_PASS (ชุดเดียวกับ ICM)
./install.sh              # load image -> start -> รอ healthy -> ตรวจ /isready + InspirePSCLI version
```

`install.sh` รันซ้ำได้ Compose ใช้ชื่อ project `quadient-17-ips` คงที่ ชื่อโฟลเดอร์จึงไม่มีผล

## หลังติดตั้ง

- ทดสอบรันงานจริงด้วย WFD ที่ include font แล้ว (README หัวข้อ "รันงาน (WFD) บน IPS")
- เมื่อเครื่องใหม่ผ่านแล้ว ให้หยุด IPS เครื่องเก่า (`docker compose down`)

## Rollback

ตั้ง `IPS_IMAGE_TAG` กลับเป็น tag เดิมใน `.env` แล้ว `docker compose up -d` (image เดิมต้องยังอยู่ใน host)
หรือหยุดเครื่องใหม่แล้วเปิดเครื่องเก่ากลับ (`docker compose start inspire-ips`)
