-- Рабочие запросы по клинике. Все запросы только читают данные.

-- Расписание врача Соколова на 24 декабря 2026 года: время, пациент, кабинет и статус.
SELECT
    a.starts_at,
    a.ends_at,
    p.card_number,
    p.last_name || ' ' || p.first_name AS patient_name,
    a.room_number,
    a.status
FROM appointment a
JOIN patient p ON p.card_number = a.card_number
WHERE a.doctor_number = 'В-101'
  AND a.starts_at >= TIMESTAMP '2026-12-24'
  AND a.starts_at < TIMESTAMP '2026-12-25'
ORDER BY a.starts_at;

-- История завершённых приёмов пациента Морозовой вместе с оказанными процедурами и ценой на момент оказания.
SELECT
    a.starts_at,
    e.last_name AS doctor_name,
    pr.name AS procedure_name,
    pp.quantity,
    pp.price
FROM appointment a
JOIN employee e ON e.personnel_number = a.doctor_number
JOIN provided_procedure pp ON pp.appointment_id = a.id
JOIN procedure pr ON pr.code = pp.procedure_code
WHERE a.card_number = '10482'
  AND a.status = 'завершён'
ORDER BY a.starts_at, pr.name;

-- Действующий прайс: процедуры дороже 3000 рублей, сначала самые дорогие.
SELECT code, name, specialty, duration_min, price
FROM procedure
WHERE price > 3000
ORDER BY price DESC, name;

-- Материалы, у которых остаток ниже минимального запаса.
SELECT sku, name, unit, stock, min_stock, min_stock - stock AS shortage
FROM material
WHERE stock < min_stock
ORDER BY shortage DESC, name;

-- Приёмы по врачам: число завершённых визитов и сумма выставленных счетов.
SELECT
    e.personnel_number,
    e.last_name || ' ' || e.first_name AS doctor_name,
    e.specialty,
    COUNT(DISTINCT a.id) AS completed_visits,
    COALESCE(SUM(i.amount), 0) AS billed_amount
FROM employee e
LEFT JOIN appointment a
    ON a.doctor_number = e.personnel_number
   AND a.status = 'завершён'
LEFT JOIN invoice i
    ON i.appointment_id = a.id
   AND i.payment_status <> 'отменён'
WHERE e.position = 'врач'
GROUP BY e.personnel_number, e.last_name, e.first_name, e.specialty
ORDER BY billed_amount DESC, doctor_name;

-- Неоплаченные счета: пациент, номер счёта, сумма и дата.
SELECT
    i.number,
    i.issued_on,
    i.amount,
    p.card_number,
    p.last_name || ' ' || p.first_name AS patient_name
FROM invoice i
JOIN patient p ON p.card_number = i.card_number
WHERE i.payment_status = 'выставлен'
ORDER BY i.issued_on, i.number;

-- Расход материалов: сколько единиц списано по каждой оказанной процедуре.
SELECT
    pr.name AS procedure_name,
    m.name AS material_name,
    m.unit,
    SUM(mm.quantity) AS written_off
FROM material_movement mm
JOIN material m ON m.sku = mm.material_sku
JOIN provided_procedure pp ON pp.id = mm.provided_procedure_id
JOIN procedure pr ON pr.code = pp.procedure_code
WHERE mm.kind = 'расход'
GROUP BY pr.name, m.name, m.unit
ORDER BY pr.name, m.name;

-- Пациенты с несколькими телефонами.
SELECT
    p.card_number,
    p.last_name || ' ' || p.first_name AS patient_name,
    COUNT(ph.number) AS phone_count
FROM patient p
JOIN patient_phone ph ON ph.card_number = p.card_number
GROUP BY p.card_number, p.last_name, p.first_name
HAVING COUNT(ph.number) > 1
ORDER BY p.card_number;

-- Выручка по специальностям за завершённые приёмы с действующим счётом.
SELECT
    e.specialty,
    COUNT(DISTINCT a.id) AS visits,
    SUM(i.amount) AS revenue,
    ROUND(AVG(i.amount), 2) AS avg_invoice
FROM invoice i
JOIN appointment a ON a.id = i.appointment_id
JOIN employee e ON e.personnel_number = a.doctor_number
WHERE i.payment_status <> 'отменён'
  AND a.status = 'завершён'
GROUP BY e.specialty
ORDER BY revenue DESC;

-- Занятые интервалы кабинетов 21-23 декабря: проверка, что в одном кабинете нет двух активных пересечений.
WITH active AS (
    SELECT id, room_number, starts_at, ends_at, status
    FROM appointment
    WHERE status IN ('запланирован', 'идёт', 'завершён')
      AND starts_at >= TIMESTAMP '2026-12-21'
      AND starts_at < TIMESTAMP '2026-12-24'
)
SELECT
    a.room_number,
    a.id AS first_appointment,
    b.id AS second_appointment,
    a.starts_at AS first_start,
    b.starts_at AS second_start
FROM active a
JOIN active b
  ON a.room_number = b.room_number
 AND a.id < b.id
 AND tsrange(a.starts_at, a.ends_at, '[)') && tsrange(b.starts_at, b.ends_at, '[)')
ORDER BY a.room_number, a.starts_at;
