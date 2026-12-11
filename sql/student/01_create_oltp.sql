-- Lab 01 - E-commerce OLTP (schema core, PostgreSQL 16)
-- ERD: database/ecommerce_oltp.dbml

-- 7 bảng. Quan hệ (cha 1 ──< N con):

-- Thứ tự tạo bảng: cha trước, con sau.

-- Session 02: tên cột được căn theo seed data (data/seed/*.csv) để
-- scripts/bootstrap.sh nạp được bằng \copy:
--   categories.parent_category_id (mới, FK tự tham chiếu)
--   customers.segment -> customer_segment; bỏ registered_at (dùng created_at)
--   orders: thêm shipping_city, order_total; bỏ gross/discount/net_amount
--   order_items.line_amount -> cột GENERATED (tự tính)
--   payments.status -> payment_status


CREATE SCHEMA IF NOT EXISTS core;

-- 1. categories (cha của products)
CREATE TABLE IF NOT EXISTS core.categories (
    category_id    VARCHAR(10)  PRIMARY KEY,           -- CAT001
    category_name  VARCHAR(100) NOT NULL UNIQUE,
    parent_category_id VARCHAR(10) REFERENCES core.categories (category_id),  -- NULL = danh mục gốc
    source_system  VARCHAR(50),
    ingested_at    TIMESTAMPTZ,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- 2. customers (cha của orders)
CREATE TABLE IF NOT EXISTS core.customers (
    customer_id    VARCHAR(10)  PRIMARY KEY,           -- CUS000001
    full_name      VARCHAR(150) NOT NULL,
    email          VARCHAR(255) NOT NULL UNIQUE,       -- email không trùng
    phone          VARCHAR(20),
    city           VARCHAR(100),
    customer_segment VARCHAR(30),                      -- Standard/Silver/Gold/Platinum
    status         VARCHAR(20)  NOT NULL DEFAULT 'active'
                   CHECK (status IN ('active', 'inactive')),
    source_system  VARCHAR(50),
    ingested_at    TIMESTAMPTZ,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- 3. order_status (bảng tra cứu, cha của orders)
--    Lưu danh sách trạng thái hợp lệ; orders.status phải trỏ tới 1 dòng ở đây.
--    5 dòng dưới là dữ liệu tham chiếu bắt buộc (không phải seed data).
CREATE TABLE IF NOT EXISTS core.order_status (
    status_code  VARCHAR(20) PRIMARY KEY,               -- pending, completed...
    status_name  VARCHAR(50) NOT NULL,
    sort_order   SMALLINT    NOT NULL UNIQUE,           -- thứ tự trong vòng đời đơn
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO core.order_status (status_code, status_name, sort_order) VALUES
    ('pending',   'Cho xac nhan', 1),
    ('confirmed', 'Da xac nhan',  2),
    ('shipped',   'Dang giao',    3),
    ('completed', 'Hoan thanh',   4),
    ('cancelled', 'Da huy',       5)
ON CONFLICT (status_code) DO NOTHING;                  -- chạy lại không bị trùng

-- 4. products (con của categories: mỗi product thuộc đúng 1 category)
CREATE TABLE IF NOT EXISTS core.products (
    product_id     VARCHAR(10)   PRIMARY KEY,          -- PRD000001
    product_name   VARCHAR(200)  NOT NULL,
    category_id    VARCHAR(10)   NOT NULL REFERENCES core.categories (category_id),
    unit_price     NUMERIC(14,2) NOT NULL CHECK (unit_price >= 0),
    cost_price     NUMERIC(14,2) NOT NULL CHECK (cost_price >= 0),
    status         VARCHAR(20)   NOT NULL DEFAULT 'active'
                   CHECK (status IN ('active', 'inactive', 'discontinued')),
    source_system  VARCHAR(50),
    ingested_at    TIMESTAMPTZ,
    created_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

-- 5. orders (con của customers và order_status)
CREATE TABLE IF NOT EXISTS core.orders (
    order_id         VARCHAR(10)   PRIMARY KEY,        -- ORD000001
    customer_id      VARCHAR(10)   NOT NULL REFERENCES core.customers (customer_id),
    order_date       TIMESTAMPTZ   NOT NULL,
    status           VARCHAR(20)   NOT NULL DEFAULT 'pending'
                     REFERENCES core.order_status (status_code),
    shipping_city    VARCHAR(100),
    channel          VARCHAR(20)   NOT NULL
                     CHECK (channel IN ('web', 'mobile_app', 'social')),
    order_total      NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (order_total >= 0),
                     -- = SUM(order_items.line_amount); đối soát ở Lab 02
    source_system    VARCHAR(50),
    ingested_at      TIMESTAMPTZ,
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

-- 6. order_items (con của orders và products; tách quan hệ N:N)
--    unit_price lưu giá TẠI THỜI ĐIỂM MUA vì giá products có thể đổi.
CREATE TABLE IF NOT EXISTS core.order_items (
    order_item_id    VARCHAR(12)   PRIMARY KEY,        -- ITM00000001
    order_id         VARCHAR(10)   NOT NULL REFERENCES core.orders (order_id),
    product_id       VARCHAR(10)   NOT NULL REFERENCES core.products (product_id),
    quantity         INTEGER       NOT NULL CHECK (quantity > 0),
    unit_price       NUMERIC(14,2) NOT NULL CHECK (unit_price >= 0),
    discount_amount  NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    line_amount      NUMERIC(14,2) GENERATED ALWAYS AS
                     (quantity * unit_price - discount_amount) STORED,  -- tự tính, không nạp
    source_system    VARCHAR(50),
    ingested_at      TIMESTAMPTZ,
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    CHECK (discount_amount <= quantity * unit_price)   -- discount không vượt gross của dòng
);

-- 7. payments (con của orders: 1 order có thể có nhiều lần thanh toán)
--    Quy tắc payment_date >= order_date nằm ở 2 bảng khác nhau nên CHECK
--    không làm được; sẽ kiểm tra ở tầng pipeline/staging.
CREATE TABLE IF NOT EXISTS core.payments (
    payment_id      VARCHAR(10)   PRIMARY KEY,         -- PAY000001
    order_id        VARCHAR(10)   NOT NULL REFERENCES core.orders (order_id),
    payment_date    TIMESTAMPTZ   NOT NULL,
    payment_method  VARCHAR(20)   NOT NULL
                    CHECK (payment_method IN ('cash', 'bank_transfer', 'card', 'e_wallet')),
    payment_status  VARCHAR(20)   NOT NULL DEFAULT 'pending'
                    CHECK (payment_status IN ('pending', 'success', 'failed', 'refunded')),
    amount          NUMERIC(14,2) NOT NULL CHECK (amount >= 0),
    source_system   VARCHAR(50),
    ingested_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

-- INDEX: PostgreSQL tự tạo index cho PK/UNIQUE nhưng KHÔNG tạo cho FK.

CREATE INDEX IF NOT EXISTS idx_products_category_id   ON core.products    (category_id);
CREATE INDEX IF NOT EXISTS idx_orders_customer_id     ON core.orders      (customer_id);
CREATE INDEX IF NOT EXISTS idx_orders_status          ON core.orders      (status);
CREATE INDEX IF NOT EXISTS idx_order_items_order_id   ON core.order_items (order_id);
CREATE INDEX IF NOT EXISTS idx_order_items_product_id ON core.order_items (product_id);
CREATE INDEX IF NOT EXISTS idx_payments_order_id      ON core.payments    (order_id);
CREATE INDEX IF NOT EXISTS idx_orders_order_date      ON core.orders      (order_date);  -- báo cáo theo ngày


-- KIỂM CHỨNG

-- (1) Có đúng 7 bảng trong schema core
SELECT COUNT(*) AS table_count
FROM information_schema.tables
WHERE table_schema = 'core' AND table_type = 'BASE TABLE';

-- (2) Các FK: bảng con -> bảng cha (phải ra 7 dòng, gồm categories -> categories)
SELECT conrelid::regclass AS child_table, confrelid::regclass AS parent_table
FROM pg_constraint
WHERE contype = 'f' AND connamespace = 'core'::regnamespace
ORDER BY 1;

-- (3) Bản ghi sai bị từ chối: product trỏ tới category không tồn tại.
--     Bọc trong DO ... EXCEPTION để script không dừng và không lưu dữ liệu thử.
DO $$
BEGIN
    INSERT INTO core.products (product_id, product_name, category_id, unit_price, cost_price)
    VALUES ('PRD000001', 'Test', 'CAT999', 100000, 80000);
    RAISE EXCEPTION 'FAIL: ban ghi sai van duoc chap nhan';
EXCEPTION WHEN foreign_key_violation THEN
    RAISE NOTICE 'OK - bi chan: %', SQLERRM;
END $$;


-- Session 01 Bonus: bổ sung CHECK + DEFAULT bằng ALTER TABLE
-- (DROP ... IF EXISTS trước ADD để chạy lại script không lỗi)
-- CHECK 1: order_date không được ở tương lai
ALTER TABLE core.orders   DROP CONSTRAINT IF EXISTS check_order_date;
ALTER TABLE core.orders   ADD  CONSTRAINT check_order_date   CHECK (order_date <= NOW());

-- CHECK 2: payment_date không được ở tương lai
ALTER TABLE core.payments DROP CONSTRAINT IF EXISTS check_payment_date;
ALTER TABLE core.payments ADD  CONSTRAINT check_payment_date CHECK (payment_date <= NOW());

-- CHECK 3: category không được là cha của chính nó
ALTER TABLE core.categories DROP CONSTRAINT IF EXISTS check_parent_not_self;
ALTER TABLE core.categories ADD  CONSTRAINT check_parent_not_self CHECK (parent_category_id <> category_id);

-- DEFAULT: ingested_at tự lấy thời điểm nạp dữ liệu
ALTER TABLE core.orders   ALTER COLUMN ingested_at SET DEFAULT NOW();
ALTER TABLE core.payments ALTER COLUMN ingested_at SET DEFAULT NOW();
