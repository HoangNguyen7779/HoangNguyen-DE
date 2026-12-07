-- Session 01 Bonus - test: insert dữ liệu SAI phải bị constraint chặn.
-- Chạy SAU 01_create_oltp.sql. Kỳ vọng: mỗi TEST báo ERROR "violates ...".
-- Cuối file xóa dữ liệu thử để DB trở lại trống.

-- Dữ liệu HỢP LỆ làm bảng cha cho các test
INSERT INTO core.customers (customer_id, full_name, email, registered_at)
VALUES ('CUS000001', 'Nguyen Van A', 'a@example.com', '2026-01-01');

INSERT INTO core.orders (order_id, customer_id, order_date, channel, gross_amount, discount_amount, net_amount)
VALUES ('ORD000001', 'CUS000001', '2026-12-01', 'web', 500000, 50000, 450000);

-- TEST 1: số tiền thanh toán âm
INSERT INTO core.payments (payment_id, order_id, payment_date, payment_method, amount)
VALUES ('PAY000001', 'ORD000001', '2026-12-02', 'card', -100000);

-- TEST 2: order_date ở tương lai
INSERT INTO core.orders (order_id, customer_id, order_date, channel)
VALUES ('ORD000002', 'CUS000001', '2099-01-01', 'web');

-- TEST 3: net_amount sai công thức (500000 - 50000 phải là 450000)
INSERT INTO core.orders (order_id, customer_id, order_date, channel, gross_amount, discount_amount, net_amount)
VALUES ('ORD000003', 'CUS000001', '2026-12-01', 'web', 500000, 50000, 999999);

-- TEST 4: trạng thái không có trong bảng order_status
INSERT INTO core.orders (order_id, customer_id, order_date, status, channel)
VALUES ('ORD000004', 'CUS000001', '2026-12-01', 'shipping', 'web');

-- Dọn dữ liệu thử (con trước, cha sau)
DELETE FROM core.orders    WHERE order_id    = 'ORD000001';
DELETE FROM core.customers WHERE customer_id = 'CUS000001';
