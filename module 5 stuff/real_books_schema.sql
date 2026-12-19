-- =====================================================================
-- BAN6430 Milestone 2 - Real Books online bookstore
-- Fully normalized (3NF) MySQL database derived from the Milestone 1
-- UML class diagram. Run in MySQL 8.0+:  source real_books_schema.sql
-- =====================================================================

DROP DATABASE IF EXISTS real_books;
CREATE DATABASE real_books CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE real_books;

-- ---------------------------------------------------------------------
-- 1. People: User (parent) -> Customer, Staff (children)
--    Inheritance mapped as "table per class" sharing the same primary key
-- ---------------------------------------------------------------------
CREATE TABLE users (
    user_id        INT AUTO_INCREMENT PRIMARY KEY,
    full_name      VARCHAR(100) NOT NULL,
    email          VARCHAR(150) NOT NULL UNIQUE,
    password_hash  CHAR(64)     NOT NULL,
    user_type      ENUM('CUSTOMER','STAFF') NOT NULL,
    created_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_users_email CHECK (email LIKE '%_@_%._%')
);

CREATE TABLE customers (
    customer_id         INT PRIMARY KEY,
    preferred_currency  CHAR(3) NOT NULL DEFAULT 'USD',
    signup_date         DATE    NOT NULL,
    CONSTRAINT fk_customers_user FOREIGN KEY (customer_id)
        REFERENCES users (user_id) ON DELETE CASCADE
);

CREATE TABLE staff (
    staff_id  INT PRIMARY KEY,
    role      ENUM('STOCK_CLERK','ORDER_MANAGER','STORE_MANAGER') NOT NULL,
    CONSTRAINT fk_staff_user FOREIGN KEY (staff_id)
        REFERENCES users (user_id) ON DELETE CASCADE
);

-- ---------------------------------------------------------------------
-- 2. Addresses (normalized out of Customer.shippingAddress / country)
-- ---------------------------------------------------------------------
CREATE TABLE countries (
    country_code  CHAR(2)     PRIMARY KEY,
    country_name  VARCHAR(60) NOT NULL UNIQUE
);

CREATE TABLE addresses (
    address_id    INT AUTO_INCREMENT PRIMARY KEY,
    customer_id   INT          NOT NULL,
    address_line  VARCHAR(200) NOT NULL,
    city          VARCHAR(80)  NOT NULL,
    postal_code   VARCHAR(20),
    country_code  CHAR(2)      NOT NULL,
    is_default    BOOLEAN      NOT NULL DEFAULT FALSE,
    CONSTRAINT fk_addresses_customer FOREIGN KEY (customer_id)
        REFERENCES customers (customer_id) ON DELETE CASCADE,
    CONSTRAINT fk_addresses_country FOREIGN KEY (country_code)
        REFERENCES countries (country_code)
);

-- ---------------------------------------------------------------------
-- 3. Catalog: Book, with Author and Category normalized out
-- ---------------------------------------------------------------------
CREATE TABLE categories (
    category_id    INT AUTO_INCREMENT PRIMARY KEY,
    category_name  VARCHAR(60) NOT NULL UNIQUE
);

CREATE TABLE authors (
    author_id   INT AUTO_INCREMENT PRIMARY KEY,
    first_name  VARCHAR(60) NOT NULL,
    last_name   VARCHAR(60) NOT NULL
);

CREATE TABLE books (
    book_id         INT AUTO_INCREMENT PRIMARY KEY,
    isbn            CHAR(13)      NOT NULL UNIQUE,
    title           VARCHAR(200)  NOT NULL,
    category_id     INT           NOT NULL,
    unit_price      DECIMAL(10,2) NOT NULL,
    stock_quantity  INT           NOT NULL DEFAULT 0,
    CONSTRAINT fk_books_category FOREIGN KEY (category_id)
        REFERENCES categories (category_id),
    CONSTRAINT chk_books_price CHECK (unit_price > 0),
    CONSTRAINT chk_books_stock CHECK (stock_quantity >= 0),
    CONSTRAINT chk_books_isbn  CHECK (isbn REGEXP '^[0-9]{13}$')
);

CREATE TABLE book_authors (           -- resolves Book <-> Author (M:N)
    book_id    INT NOT NULL,
    author_id  INT NOT NULL,
    PRIMARY KEY (book_id, author_id),
    CONSTRAINT fk_ba_book   FOREIGN KEY (book_id)   REFERENCES books (book_id)   ON DELETE CASCADE,
    CONSTRAINT fk_ba_author FOREIGN KEY (author_id) REFERENCES authors (author_id)
);

-- ---------------------------------------------------------------------
-- 4. Shopping: ShoppingCart (1 per customer) composed of CartItems
-- ---------------------------------------------------------------------
CREATE TABLE shopping_carts (
    cart_id       INT AUTO_INCREMENT PRIMARY KEY,
    customer_id   INT  NOT NULL UNIQUE,          -- Customer 1 -- 0..1 ShoppingCart
    created_date  DATE NOT NULL,
    CONSTRAINT fk_carts_customer FOREIGN KEY (customer_id)
        REFERENCES customers (customer_id) ON DELETE CASCADE
);

CREATE TABLE cart_items (
    cart_id   INT NOT NULL,
    book_id   INT NOT NULL,
    quantity  INT NOT NULL,
    PRIMARY KEY (cart_id, book_id),
    CONSTRAINT fk_ci_cart FOREIGN KEY (cart_id)                 -- composition
        REFERENCES shopping_carts (cart_id) ON DELETE CASCADE,
    CONSTRAINT fk_ci_book FOREIGN KEY (book_id)                 -- aggregation
        REFERENCES books (book_id) ON DELETE RESTRICT,
    CONSTRAINT chk_ci_qty CHECK (quantity > 0)
);

-- ---------------------------------------------------------------------
-- 5. Fulfillment: Order composed of OrderItems, tracked by Shipment
-- ---------------------------------------------------------------------
CREATE TABLE orders (
    order_id             INT AUTO_INCREMENT PRIMARY KEY,
    customer_id          INT      NOT NULL,
    shipping_address_id  INT      NOT NULL,
    order_date           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    order_status         ENUM('PENDING','CONFIRMED','SHIPPED','DELIVERED','CANCELLED')
                         NOT NULL DEFAULT 'PENDING',
    CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id)
        REFERENCES customers (customer_id),
    CONSTRAINT fk_orders_address FOREIGN KEY (shipping_address_id)
        REFERENCES addresses (address_id)
);

CREATE TABLE order_items (
    order_id    INT           NOT NULL,
    book_id     INT           NOT NULL,
    quantity    INT           NOT NULL,
    unit_price  DECIMAL(10,2) NOT NULL,   -- price at time of sale (historical, not redundant)
    PRIMARY KEY (order_id, book_id),
    CONSTRAINT fk_oi_order FOREIGN KEY (order_id)               -- composition
        REFERENCES orders (order_id) ON DELETE CASCADE,
    CONSTRAINT fk_oi_book FOREIGN KEY (book_id)
        REFERENCES books (book_id) ON DELETE RESTRICT,
    CONSTRAINT chk_oi_qty   CHECK (quantity > 0),
    CONSTRAINT chk_oi_price CHECK (unit_price > 0)
);

CREATE TABLE shipments (
    shipment_id         INT AUTO_INCREMENT PRIMARY KEY,
    order_id            INT         NOT NULL UNIQUE,   -- Order 1 -- 0..1 Shipment
    tracking_number     VARCHAR(40) NOT NULL UNIQUE,
    carrier             VARCHAR(60) NOT NULL,
    shipment_status     ENUM('LABEL_CREATED','IN_TRANSIT','OUT_FOR_DELIVERY','DELIVERED','RETURNED')
                        NOT NULL DEFAULT 'LABEL_CREATED',
    shipped_date        DATE,
    estimated_delivery  DATE,
    CONSTRAINT fk_ship_order FOREIGN KEY (order_id)
        REFERENCES orders (order_id) ON DELETE CASCADE,
    CONSTRAINT chk_ship_dates CHECK (estimated_delivery IS NULL OR shipped_date IS NULL
                                     OR estimated_delivery >= shipped_date)
);

-- ---------------------------------------------------------------------
-- 6. Staff activity: resolves Staff <-> Book and Staff <-> Order (M:N)
-- ---------------------------------------------------------------------
CREATE TABLE stock_adjustments (
    adjustment_id  INT AUTO_INCREMENT PRIMARY KEY,
    book_id        INT          NOT NULL,
    staff_id       INT          NOT NULL,
    qty_change     INT          NOT NULL,
    reason         ENUM('RESTOCK','DAMAGED','RETURN','STOCK_COUNT') NOT NULL,
    adjusted_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_sa_book  FOREIGN KEY (book_id)  REFERENCES books (book_id),
    CONSTRAINT fk_sa_staff FOREIGN KEY (staff_id) REFERENCES staff (staff_id),
    CONSTRAINT chk_sa_qty  CHECK (qty_change <> 0)
);

CREATE TABLE order_status_history (
    history_id  INT AUTO_INCREMENT PRIMARY KEY,
    order_id    INT      NOT NULL,
    staff_id    INT      NOT NULL,
    new_status  ENUM('PENDING','CONFIRMED','SHIPPED','DELIVERED','CANCELLED') NOT NULL,
    changed_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_osh_order FOREIGN KEY (order_id) REFERENCES orders (order_id) ON DELETE CASCADE,
    CONSTRAINT fk_osh_staff FOREIGN KEY (staff_id) REFERENCES staff (staff_id)
);

-- ---------------------------------------------------------------------
-- 7. Data-quality rule in the database: an order line can only be
--    inserted if enough stock exists, and stock is reduced atomically
--    (implements Book.isAvailable() + Book.reduceStock())
-- ---------------------------------------------------------------------
DELIMITER $$
CREATE TRIGGER trg_order_items_check_stock
BEFORE INSERT ON order_items
FOR EACH ROW
BEGIN
    DECLARE available INT;
    SELECT stock_quantity INTO available FROM books WHERE book_id = NEW.book_id FOR UPDATE;
    IF available < NEW.quantity THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient stock for this book';
    END IF;
    UPDATE books SET stock_quantity = stock_quantity - NEW.quantity WHERE book_id = NEW.book_id;
END$$

-- Staff stock adjustments keep Book.stock_quantity in sync (Staff.updateStock())
CREATE TRIGGER trg_stock_adjustments_apply
AFTER INSERT ON stock_adjustments
FOR EACH ROW
BEGIN
    UPDATE books SET stock_quantity = stock_quantity + NEW.qty_change WHERE book_id = NEW.book_id;
END$$
DELIMITER ;

-- Order total is derived (not stored) to keep the design in 3NF
CREATE VIEW v_order_totals AS
SELECT o.order_id,
       o.customer_id,
       o.order_date,
       o.order_status,
       SUM(oi.quantity * oi.unit_price) AS total_amount
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
GROUP BY o.order_id, o.customer_id, o.order_date, o.order_status;

-- =====================================================================
-- Sample data
-- =====================================================================
INSERT INTO countries VALUES
 ('GB','United Kingdom'),('IN','India'),('AE','United Arab Emirates'),('US','United States'),
 ('KE','Kenya'),('CA','Canada'),('NG','Nigeria'),('DE','Germany'),('RW','Rwanda');

INSERT INTO users (full_name, email, password_hash, user_type, created_at) VALUES
 ('Amelia Clarke',  'amelia.clarke@example.com',  SHA2('pw1',256), 'CUSTOMER', '2020-01-26 09:00:00'),
 ('Rohan Mehta',    'rohan.mehta@example.com',    SHA2('pw2',256), 'CUSTOMER', '2020-09-07 10:15:00'),
 ('Layla Hassan',   'layla.hassan@example.com',   SHA2('pw3',256), 'CUSTOMER', '2020-05-22 14:30:00'),
 ('James Carter',   'james.carter@example.com',   SHA2('pw4',256), 'CUSTOMER', '2020-11-03 08:45:00'),
 ('Wanjiru Kamau',  'wanjiru.kamau@example.com',  SHA2('pw5',256), 'CUSTOMER', '2021-02-14 16:20:00'),
 ('Chidi Okafor',   'chidi.okafor@example.com',   SHA2('pw6',256), 'CUSTOMER', '2021-03-01 11:05:00'),
 ('Grace Uwase',    'grace.uwase@realbooks.com',  SHA2('pw7',256), 'STAFF',    '2019-06-01 08:00:00'),
 ('Daniel Moreau',  'daniel.moreau@realbooks.com',SHA2('pw8',256), 'STAFF',    '2019-08-15 08:00:00');

INSERT INTO customers VALUES
 (1,'GBP','2020-01-26'),(2,'INR','2020-09-07'),(3,'AED','2020-05-22'),
 (4,'USD','2020-11-03'),(5,'KES','2021-02-14'),(6,'NGN','2021-03-01');

INSERT INTO staff VALUES (7,'STOCK_CLERK'),(8,'ORDER_MANAGER');

INSERT INTO addresses (customer_id, address_line, city, postal_code, country_code, is_default) VALUES
 (1,'14 Baker Street','London','NW1 6XE','GB',TRUE),
 (2,'22 MG Road','Bengaluru','560001','IN',TRUE),
 (3,'Al Wasl Road, Villa 9','Dubai',NULL,'AE',TRUE),
 (4,'350 Fifth Avenue','New York','10118','US',TRUE),
 (5,'Ngong Road, Apt 4B','Nairobi','00100','KE',TRUE),
 (6,'12 Admiralty Way','Lagos','106104','NG',TRUE),
 (1,'Unit 3, Canary Wharf','London','E14 5AB','GB',FALSE);

INSERT INTO categories (category_name) VALUES
 ('Data Science'),('Data Engineering'),('Analytics'),('Programming'),('Software Design');

INSERT INTO authors (first_name, last_name) VALUES
 ('Maria','Lopez'),('Kofi','Mensah'),('Hannah','Schmidt'),('Arjun','Patel'),
 ('Emily','Nakamura'),('Samuel','Okoro'),('Claire','Dubois'),('Tom','Anderson');

INSERT INTO books (isbn, title, category_id, unit_price, stock_quantity) VALUES
 ('9780000000011','Clean Data Foundations',1,24.99,120),
 ('9780000000028','Warehousing at Scale',2,31.50,80),
 ('9780000000035','Mining Business Value',3,27.00,95),
 ('9780000000042','Python for Analysts',4,33.10,60),
 ('9780000000059','Modeling with UML',5,26.75,70),
 ('9780000000066','Streaming Systems Primer',2,29.95,55),
 ('9780000000073','SQL for Decision Makers',3,22.40,150),
 ('9780000000080','Visual Storytelling with Data',3,19.99,90),
 ('9780000000097','Machine Learning in Practice',1,38.00,40),
 ('9780000000103','Agile Data Projects',5,18.50,110);

INSERT INTO book_authors VALUES
 (1,1),(2,2),(2,3),(3,4),(4,5),(5,6),(6,2),(7,7),(8,8),(9,1),(9,4),(10,6);

INSERT INTO shopping_carts (customer_id, created_date) VALUES
 (1,'2021-04-28'),(3,'2021-04-29'),(5,'2021-04-30');

INSERT INTO cart_items VALUES (1,9,1),(1,8,2),(2,4,1),(3,6,3);

INSERT INTO orders (customer_id, shipping_address_id, order_date, order_status) VALUES
 (1,1,'2021-01-05 10:12:00','DELIVERED'),
 (2,2,'2021-01-18 15:40:00','DELIVERED'),
 (3,3,'2021-02-02 09:05:00','DELIVERED'),
 (4,4,'2021-02-20 19:22:00','SHIPPED'),
 (5,5,'2021-03-11 12:00:00','SHIPPED'),
 (6,6,'2021-03-29 17:45:00','CONFIRMED'),
 (3,3,'2021-04-14 08:30:00','PENDING'),
 (1,7,'2021-04-25 13:10:00','CANCELLED');

INSERT INTO order_items VALUES
 (1,2,1,31.50),(1,7,2,22.40),
 (2,4,1,33.10),(2,1,1,24.99),
 (3,6,3,29.95),(3,2,2,31.50),(3,5,1,26.75),
 (4,9,1,38.00),
 (5,3,2,27.00),(5,8,1,19.99),
 (6,10,4,18.50),
 (7,2,1,31.50),(7,6,1,29.95),
 (8,7,1,22.40);

INSERT INTO shipments (order_id, tracking_number, carrier, shipment_status, shipped_date, estimated_delivery) VALUES
 (1,'RB-DHL-100001','DHL Express','DELIVERED','2021-01-06','2021-01-09'),
 (2,'RB-FDX-100002','FedEx','DELIVERED','2021-01-19','2021-01-25'),
 (3,'RB-ARX-100003','Aramex','DELIVERED','2021-02-03','2021-02-07'),
 (4,'RB-UPS-100004','UPS','IN_TRANSIT','2021-02-21','2021-02-24'),
 (5,'RB-DHL-100005','DHL Express','OUT_FOR_DELIVERY','2021-03-12','2021-03-17');

INSERT INTO stock_adjustments (book_id, staff_id, qty_change, reason, adjusted_at) VALUES
 (2,7,40,'RESTOCK','2021-02-01 08:30:00'),
 (6,7,-2,'DAMAGED','2021-03-02 10:00:00'),
 (9,7,20,'RESTOCK','2021-04-01 09:15:00');

INSERT INTO order_status_history (order_id, staff_id, new_status, changed_at) VALUES
 (1,8,'CONFIRMED','2021-01-05 11:00:00'),(1,8,'SHIPPED','2021-01-06 09:00:00'),(1,8,'DELIVERED','2021-01-09 16:00:00'),
 (4,8,'CONFIRMED','2021-02-20 20:00:00'),(4,8,'SHIPPED','2021-02-21 09:30:00'),
 (8,8,'CANCELLED','2021-04-25 15:00:00');
