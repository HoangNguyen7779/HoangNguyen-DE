# Reflection – Session 01

## 1. Khó khăn khi cài Docker/DBeaver
Lúc đầu lệnh `docker` báo lỗi vì Docker Desktop chưa bật; em mở Docker Desktop rồi chạy `docker compose up -d postgres` thì container chạy ở trạng thái healthy. DBeaver báo "password authentication failed" do em điền nhầm username; sửa thành `de_user` theo file `.env` là kết nối được.

## 2. Lựa chọn data type
Tiền dùng `NUMERIC(14,2)` để tính chính xác, tránh sai số làm tròn của FLOAT. Thời gian dùng `TIMESTAMPTZ` vì dữ liệu API có múi giờ +07:00. ID dùng `VARCHAR` vì dữ liệu nguồn có dạng `CUS000001`, không phải số. Ví dụ: `products.unit_price = 199000.00`.

## 3. Quan hệ 1:N giữa customers và orders
Một khách hàng có thể đặt nhiều đơn, nhưng mỗi đơn chỉ thuộc một khách, nên khóa ngoại `customer_id` nằm ở bảng `orders` (phía N).

```
CUS000001 ──┬── ORD000001
            ├── ORD000005
            └── ORD000012
```

## 4. Sửa schema sau này
Khi bảng đã có dữ liệu, em dùng `ALTER TABLE` (thêm cột, thêm hoặc đổi constraint) để không mất dữ liệu, và lưu mỗi thay đổi thành một file SQL mới rồi commit lên Git. Chỉ DROP rồi tạo lại khi database còn trống.
