# Lab: PostgreSQL Streaming Replication trên local (Docker)

Lab này dựng 1 Primary + 1 Standby bằng Docker Compose, dùng physical
streaming replication (bất đồng bộ mặc định). Chạy được trên bất kỳ máy
có Docker Desktop / Docker Engine.

## 0. Yêu cầu

- Docker + Docker Compose đã cài.
- Chỉ cần vậy — không cần Postgres cài trên máy host.

## 1. Khởi động

```bash
cd postgres-replication-lab
chmod +x primary/init.sh standby/entrypoint.sh
docker compose up -d
docker compose logs -f standby   # xem standby lấy base backup và bắt đầu streaming
```

Primary lắng nghe ở `localhost:5432`, standby ở `localhost:5433`
(user/pass: `postgres` / `postgres`).

## 2. Kiểm tra replication đang chạy

Trên primary:

```bash
docker exec -it pg-primary psql -U postgres -c \
  "SELECT client_addr, state, sync_state, replay_lag FROM pg_stat_replication;"
```

Bạn phải thấy 1 dòng, `state = streaming`.

Trên standby, xác nhận nó đang ở recovery mode (read-only):

```bash
docker exec -it pg-standby psql -U postgres -c "SELECT pg_is_in_recovery();"
```

## 3. Bài tập 1 — Xem dữ liệu replicate

```bash
# Ghi trên primary
docker exec -it pg-primary psql -U postgres -c \
  "CREATE TABLE demo(id int, note text); INSERT INTO demo VALUES (1, 'hello from primary');"

# Đọc trên standby (có thể cần chờ 1-2 giây)
docker exec -it pg-standby psql -U postgres -c "SELECT * FROM demo;"

# Thử ghi trên standby -> phải bị chặn vì standby là read-only
docker exec -it pg-standby psql -U postgres -c \
  "INSERT INTO demo VALUES (2, 'should fail');"
```

## 4. Bài tập 2 — Chuyển sang Synchronous Replication

Sync replication yêu cầu primary chờ standby xác nhận trước khi commit.
Đặt tên application_name cho standby rồi bảo primary yêu cầu nó xác nhận:

```bash
docker exec -it pg-primary psql -U postgres -c \
  "ALTER SYSTEM SET synchronous_standby_names = 'standby1';"
docker exec -it pg-primary psql -U postgres -c "SELECT pg_reload_conf();"
```

Standby cần gửi `application_name=standby1` khi connect — sửa lại bằng
cách set trong `primary_conninfo` (file tự sinh bởi `-R`, nằm trong
`standby_data` volume) rồi restart standby. Đây là bài tập tốt để hiểu
vì sao sync replication cần cấu hình khớp cả hai phía.

## 5. Bài tập 3 — Giả lập mất kết nối và replication slot giữ WAL

```bash
docker compose stop standby
# Ghi tiếp vài dòng trên primary trong lúc standby offline
docker exec -it pg-primary psql -U postgres -c \
  "INSERT INTO demo VALUES (3, 'written while standby down');"

docker compose start standby
# Standby catch up lại nhờ replication slot giữ WAL trên primary
docker exec -it pg-standby psql -U postgres -c "SELECT * FROM demo;"
```

Quan sát: nếu không có replication slot, primary có thể đã recycle WAL
segment và standby sẽ không catch up được, phải làm base backup lại.

## 6. Bài tập 4 — Failover / Promotion (quan trọng nhất)

```bash
# Dừng "primary" để giả lập chết
docker compose stop primary

# Promote standby thành primary mới
docker exec -it pg-standby psql -U postgres -c "SELECT pg_promote();"

# Xác nhận không còn ở recovery mode
docker exec -it pg-standby psql -U postgres -c "SELECT pg_is_in_recovery();"

# Giờ có thể ghi trực tiếp vào standby (đã là primary mới)
docker exec -it pg-standby psql -U postgres -c \
  "INSERT INTO demo VALUES (4, 'written after promotion');"
```

Điểm cần suy nghĩ: nếu bạn `docker compose start primary` lại lúc này,
container "primary" cũ sẽ cố chạy tiếp như một primary độc lập — đây
chính là split-brain. Trong lab bạn sẽ thấy rõ tại sao production cần
Patroni/repmgr để tự động fencing, chứ không thể tự làm tay.

## 7. Dọn dẹp

```bash
docker compose down -v
```

## Bước học tiếp theo

- Thử đổi `synchronous_commit` thành `remote_apply` và so sánh độ trễ ghi.
- Thêm 1 container standby thứ 2, một cái stream trực tiếp từ primary,
  một cái cascading từ standby A.
- Thử logical replication: tạo publication trên primary, subscription
  trên một Postgres instance khác, so sánh trải nghiệm với physical.
- Khi đã quen, thử cài Patroni (dùng etcd) để thấy failover được tự
  động hóa như thế nào so với việc tự `pg_promote()` bằng tay ở trên.
