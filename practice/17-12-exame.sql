SET search_path TO exam17, pg_catalog;

-- 2
CREATE TABLE payments (
    payment_id integer PRIMARY KEY,
    enrollment_id integer NOT NULL REFERENCES enrollments (enrollment_id),
    amount numeric(10, 2) NOT NULL CHECK (amount > 0),
    method text NOT NULL DEFAULT 'card' CHECK (method IN ('card', 'cash'))
);

ALTER TABLE courses
    ADD COLUMN seats integer NOT NULL DEFAULT 20 CHECK (seats > 0);

SELECT course_id, title, seats
FROM courses
ORDER BY course_id;

-- 3
INSERT INTO payments (payment_id, enrollment_id, amount, method)
VALUES
    (1001, 101, 1000, 'card'),
    (1002, 105, 2000, 'cash'),
    (1003, 106, 500, 'card')
RETURNING payment_id, amount;

SELECT payment_id, amount
FROM payments
WHERE payment_id = 1001;

UPDATE payments
SET amount = amount + 500
WHERE payment_id = 1001;

INSERT INTO payments (payment_id, enrollment_id, amount, method)
VALUES (1002, 105, 2300, 'cash')
ON CONFLICT (payment_id) DO UPDATE
SET amount = EXCLUDED.amount;

SELECT payment_id, amount
FROM payments
WHERE payment_id = 1003;

DELETE FROM payments
WHERE payment_id = 1003;

SELECT *
FROM payments
ORDER BY payment_id;

-- 4а
SELECT course_id,
       title,
       price,
       CASE
           WHEN price >= 3000 THEN 'high'
           ELSE 'standard'
       END AS price_band
FROM courses
WHERE is_active
  AND price BETWEEN 2000 AND 4000
ORDER BY price DESC, course_id ASC;

-- 4б
SELECT student_id,
       full_name,
       COALESCE(email, 'нет') AS contact
FROM students
WHERE email IS NULL
   OR full_name LIKE 'В%'
ORDER BY student_id;

-- 5
SELECT s.student_id,
       s.full_name,
       e.enrollment_id,
       c.title AS course_title,
       e.status
FROM students AS s
LEFT JOIN enrollments AS e ON e.student_id = s.student_id
LEFT JOIN courses AS c ON c.course_id = e.course_id
ORDER BY s.student_id, e.enrollment_id NULLS LAST;

-- 6а
SELECT c.course_id,
       c.title,
       COUNT(e.enrollment_id) AS active_count,
       COALESCE(SUM(e.fee), 0) AS active_total
FROM courses AS c
LEFT JOIN enrollments AS e
    ON e.course_id = c.course_id
   AND e.status = 'active'
GROUP BY c.course_id, c.title
ORDER BY c.course_id;

-- 6б
SELECT c.course_id,
       c.title,
       COUNT(e.enrollment_id) AS active_count
FROM courses AS c
JOIN enrollments AS e ON e.course_id = c.course_id
WHERE e.status = 'active'
GROUP BY c.course_id, c.title
HAVING COUNT(e.enrollment_id) >= 2
ORDER BY c.course_id;


-- 8
SELECT enrollment_id, fee
FROM enrollments
WHERE enrollment_id = 101;

BEGIN;

UPDATE enrollments
SET fee = 1.00
WHERE enrollment_id = 101;

SELECT enrollment_id, fee
FROM enrollments
WHERE enrollment_id = 101;

ROLLBACK;

SELECT enrollment_id, fee
FROM enrollments
WHERE enrollment_id = 101;

