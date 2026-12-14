-- 1.1
SELECT product_id, title, list_price
FROM p18_practice.products
WHERE category = 'Аксессуары'
  AND list_price BETWEEN 1000 AND 3000
ORDER BY list_price, product_id;

-- 1.2
SELECT customer_id, name, city
FROM p18_practice.customers
WHERE city IN ('Москва', 'Санкт-Петербург')
  AND name ILIKE '%а%'
ORDER BY customer_id;

-- 1.3
SELECT customer_id,
       name,
       COALESCE(email, 'Не указан') AS email_display
FROM p18_practice.customers
WHERE email IS NULL
ORDER BY customer_id;

-- 1.4
SELECT product_id,
       title,
       CASE
           WHEN list_price >= 15000 THEN 'Дорогой'
           WHEN list_price >= 3000 THEN 'Средний'
           ELSE 'Бюджетный'
       END AS price_group
FROM p18_practice.products
ORDER BY product_id;

-- 1.5
SELECT product_id, title, list_price
FROM p18_practice.products
ORDER BY list_price DESC, product_id
LIMIT 2 OFFSET 2;

-- 2.1
SELECT COUNT(*) AS order_count,
       COUNT(DISTINCT customer_id) AS customer_count,
       MIN(order_date) AS first_order,
       MAX(order_date) AS last_order
FROM p18_practice.orders;

-- 2.2
SELECT o.order_id,
       SUM(oi.quantity * oi.sale_price) AS revenue
FROM p18_practice.orders AS o
JOIN p18_practice.order_items AS oi ON oi.order_id = o.order_id
WHERE o.status = 'paid'
GROUP BY o.order_id
ORDER BY o.order_id;

-- 2.3
SELECT c.customer_id,
       c.name,
       COUNT(*) AS paid_count
FROM p18_practice.customers AS c
JOIN p18_practice.orders AS o ON o.customer_id = c.customer_id
WHERE o.status = 'paid'
GROUP BY c.customer_id, c.name
HAVING COUNT(*) >= 2
ORDER BY c.customer_id;

-- 2.4
SELECT p.product_id,
       p.title,
       COALESCE(SUM(CASE WHEN o.status = 'paid' THEN oi.quantity ELSE 0 END), 0) AS units_sold,
       COALESCE(SUM(CASE WHEN o.status = 'paid' THEN oi.quantity * oi.sale_price ELSE 0 END), 0) AS revenue
FROM p18_practice.products AS p
LEFT JOIN p18_practice.order_items AS oi ON oi.product_id = p.product_id
LEFT JOIN p18_practice.orders AS o ON o.order_id = oi.order_id
GROUP BY p.product_id, p.title
ORDER BY p.product_id;

-- 3.1
DO $$
BEGIN
    CREATE ROLE p18_analyst NOLOGIN;
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    CREATE ROLE p18_manager NOLOGIN;
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

REVOKE ALL ON SCHEMA p18_practice FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA p18_practice FROM PUBLIC;

GRANT USAGE ON SCHEMA p18_practice TO p18_analyst, p18_manager;

GRANT SELECT ON
    p18_practice.customers,
    p18_practice.products,
    p18_practice.orders,
    p18_practice.order_items
TO p18_analyst, p18_manager;

GRANT INSERT, UPDATE ON
    p18_practice.orders,
    p18_practice.order_items
TO p18_manager;

-- 3.2
SET ROLE p18_analyst;
SELECT order_id, status
FROM p18_practice.orders
ORDER BY order_id;
RESET ROLE;

DO $$
BEGIN
    SET LOCAL ROLE p18_analyst;
    UPDATE p18_practice.orders
    SET status = 'paid'
    WHERE order_id = 1001;
    RAISE EXCEPTION 'аналитику UPDATE неожиданно разрешён';
EXCEPTION
    WHEN insufficient_privilege THEN
        RAISE NOTICE '42501: аналитику UPDATE запрещён';
END $$;

DO $$
DECLARE
    changed_order integer;
BEGIN
    SET LOCAL ROLE p18_manager;
    UPDATE p18_practice.orders
    SET status = 'paid'
    WHERE order_id = 1001
    RETURNING order_id INTO changed_order;
    RAISE NOTICE 'менеджеру UPDATE разрешён, заказ %', changed_order;
    RAISE EXCEPTION 'откат пробного изменения';
EXCEPTION
    WHEN raise_exception THEN
        NULL;
END $$;

DO $$
BEGIN
    SET LOCAL ROLE p18_manager;
    UPDATE p18_practice.products
    SET title = title
    WHERE product_id = 101;
    RAISE EXCEPTION 'менеджеру UPDATE products неожиданно разрешён';
EXCEPTION
    WHEN insufficient_privilege THEN
        RAISE NOTICE '42501: менеджеру UPDATE products запрещён';
END $$;

-- 3.3
REVOKE UPDATE ON p18_practice.orders FROM p18_manager;

SELECT has_table_privilege('p18_manager', 'p18_practice.orders', 'SELECT') AS can_read,
       has_table_privilege('p18_manager', 'p18_practice.orders', 'INSERT') AS can_insert,
       has_table_privilege('p18_manager', 'p18_practice.orders', 'UPDATE') AS can_update,
       has_table_privilege('p18_manager', 'p18_practice.orders', 'DELETE') AS can_delete;