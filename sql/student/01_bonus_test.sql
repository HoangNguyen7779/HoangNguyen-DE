-- Session 01 Bonus - test: insert dữ liệu SAI phải bị constraint chặn.
-- Chạy SAU 01_create_oltp.sql. Kỳ vọng: mỗi TEST báo ERROR "violates ...".
-- Cuối file xóa dữ liệu thử để DB trở lại như cũ.
-- (Session 02: cập nhật theo tên cột mới; dùng ID TEST* để không đụng seed data)

-- Dữ liệu HỢP LỆ làm bảng cha cho các test
INSERT INTO core.customers (customer_id, full_name, email)
VALUES ('CUSTEST01', 'Nguyen Van A', 'test-a@example.com');

INSERT INTO core.orders (order_id, customer_id, order_date, channel, order_total)
VALUES ('ORDTEST01', 'CUSTEST01', '2026-12-01', 'web', 450000);

-- TEST 1: số tiền thanh toán âm
INSERT INTO core.payments (payment_id, order_id, payment_date, payment_method, amount)
VALUES ('PAYTEST01', 'ORDTEST01', '2026-12-02', 'card', -100000);

-- TEST 2: order_date ở tương lai
INSERT INTO core.orders (order_id, customer_id, order_date, channel)
VALUES ('ORDTEST02', 'CUSTEST01', '2099-01-01', 'web');

-- TEST 3: category là cha của chính nó
INSERT INTO core.categories (category_id, category_name, parent_category_id)
VALUES ('CATTEST01', 'Test self parent', 'CATTEST01');

-- TEST 4: trạng thái không có trong bảng order_status
INSERT INTO core.orders (order_id, customer_id, order_date, status, channel)
VALUES ('ORDTEST04', 'CUSTEST01', '2026-12-01', 'shipping', 'web');

-- Dọn dữ liệu thử (con trước, cha sau)
DELETE FROM core.orders    WHERE order_id    = 'ORDTEST01';
DELETE FROM core.customers WHERE customer_id = 'CUSTEST01';
