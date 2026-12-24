-- Lumière Dentaire. Схема по этапам 1 и 2.
-- Норма расхода — отдельная таблица связи процедуры и материала.

CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE specialty (
    name TEXT PRIMARY KEY
);

CREATE TABLE room (
    number TEXT PRIMARY KEY,
    name TEXT
);

CREATE TABLE patient (
    card_number TEXT PRIMARY KEY,
    last_name TEXT NOT NULL,
    first_name TEXT NOT NULL,
    patronymic TEXT,
    birth_date DATE NOT NULL,
    registered_on DATE NOT NULL,
    email TEXT NOT NULL UNIQUE,
    password_hash TEXT
);

CREATE TABLE patient_phone (
    number TEXT PRIMARY KEY,
    card_number TEXT NOT NULL REFERENCES patient (card_number)
);

CREATE TABLE employee (
    personnel_number TEXT PRIMARY KEY,
    last_name TEXT NOT NULL,
    first_name TEXT NOT NULL,
    patronymic TEXT,
    position TEXT NOT NULL CHECK (position IN ('врач', 'администратор')),
    specialty TEXT REFERENCES specialty (name),
    room_number TEXT REFERENCES room (number),
    password_hash TEXT NOT NULL,
    CONSTRAINT doctor_needs_specialty CHECK (position <> 'врач' OR specialty IS NOT NULL),
    CONSTRAINT doctor_needs_room CHECK (position <> 'врач' OR room_number IS NOT NULL)
);

CREATE TABLE procedure (
    code TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    price NUMERIC(12, 2) NOT NULL CHECK (price >= 0),
    duration_min INTEGER NOT NULL CHECK (duration_min > 0),
    specialty TEXT REFERENCES specialty (name)
);

CREATE TABLE material (
    sku TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    unit TEXT NOT NULL,
    stock NUMERIC(12, 3) NOT NULL DEFAULT 0 CHECK (stock >= 0),
    min_stock NUMERIC(12, 3) NOT NULL DEFAULT 0 CHECK (min_stock >= 0)
);

CREATE TABLE consumption_norm (
    procedure_code TEXT NOT NULL REFERENCES procedure (code),
    material_sku TEXT NOT NULL REFERENCES material (sku),
    quantity NUMERIC(12, 3) NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (procedure_code, material_sku)
);

CREATE TABLE appointment (
    id BIGSERIAL PRIMARY KEY,
    starts_at TIMESTAMP NOT NULL,
    ends_at TIMESTAMP NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('запланирован', 'идёт', 'завершён', 'отменён', 'неявка')),
    complaint TEXT,
    card_number TEXT NOT NULL REFERENCES patient (card_number),
    doctor_number TEXT NOT NULL REFERENCES employee (personnel_number),
    room_number TEXT NOT NULL REFERENCES room (number),
    CHECK (ends_at > starts_at),
    CONSTRAINT appointment_doctor_no_overlap
        EXCLUDE USING gist (
            doctor_number WITH =,
            tsrange(starts_at, ends_at, '[)') WITH &&
        ) WHERE (status IN ('запланирован', 'идёт')),
    CONSTRAINT appointment_room_no_overlap
        EXCLUDE USING gist (
            room_number WITH =,
            tsrange(starts_at, ends_at, '[)') WITH &&
        ) WHERE (status IN ('запланирован', 'идёт'))
);

CREATE TABLE provided_procedure (
    id BIGSERIAL PRIMARY KEY,
    appointment_id BIGINT NOT NULL REFERENCES appointment (id),
    procedure_code TEXT NOT NULL REFERENCES procedure (code),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    price NUMERIC(12, 2) NOT NULL CHECK (price >= 0),
    UNIQUE (appointment_id, procedure_code)
);

CREATE TABLE invoice (
    number TEXT PRIMARY KEY,
    issued_on DATE NOT NULL,
    amount NUMERIC(12, 2) NOT NULL CHECK (amount >= 0),
    payment_status TEXT NOT NULL CHECK (payment_status IN ('выставлен', 'оплачен', 'отменён')),
    appointment_id BIGINT NOT NULL REFERENCES appointment (id),
    card_number TEXT NOT NULL REFERENCES patient (card_number)
);

CREATE UNIQUE INDEX invoice_one_active_per_appointment
    ON invoice (appointment_id)
    WHERE payment_status <> 'отменён';

CREATE TABLE material_movement (
    id BIGSERIAL PRIMARY KEY,
    moved_at TIMESTAMP NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('приход', 'расход')),
    quantity NUMERIC(12, 3) NOT NULL CHECK (quantity > 0),
    material_sku TEXT NOT NULL REFERENCES material (sku),
    provided_procedure_id BIGINT REFERENCES provided_procedure (id),
    employee_number TEXT NOT NULL REFERENCES employee (personnel_number),
    CONSTRAINT expense_needs_procedure CHECK (
        (kind = 'расход' AND provided_procedure_id IS NOT NULL)
        OR (kind = 'приход' AND provided_procedure_id IS NULL)
    )
);

CREATE INDEX appointment_doctor_starts_idx ON appointment (doctor_number, starts_at);
CREATE INDEX appointment_room_starts_idx ON appointment (room_number, starts_at);
CREATE INDEX appointment_patient_starts_idx ON appointment (card_number, starts_at);
CREATE INDEX provided_procedure_appointment_idx ON provided_procedure (appointment_id);
CREATE INDEX material_movement_material_idx ON material_movement (material_sku, moved_at);
CREATE INDEX invoice_patient_idx ON invoice (card_number, issued_on);
CREATE INDEX patient_phone_card_idx ON patient_phone (card_number);

CREATE OR REPLACE FUNCTION appointment_doctor_must_be_doctor()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM employee
        WHERE personnel_number = NEW.doctor_number AND position = 'врач'
    ) THEN
        RAISE EXCEPTION 'Приём может вести только сотрудник с должностью «врач»';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER appointment_doctor_must_be_doctor
BEFORE INSERT OR UPDATE OF doctor_number ON appointment
FOR EACH ROW
EXECUTE FUNCTION appointment_doctor_must_be_doctor();

CREATE OR REPLACE FUNCTION provided_procedure_guard()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    appt appointment%ROWTYPE;
    proc procedure%ROWTYPE;
    doctor_specialty TEXT;
    norm RECORD;
    need NUMERIC(12, 3);
    have NUMERIC(12, 3);
BEGIN
    SELECT * INTO appt FROM appointment WHERE id = NEW.appointment_id FOR UPDATE;
    IF appt.status <> 'идёт' THEN
        RAISE EXCEPTION 'Процедуру можно зафиксировать только во время приёма';
    END IF;

    SELECT * INTO proc FROM procedure WHERE code = NEW.procedure_code;
    SELECT specialty INTO doctor_specialty FROM employee WHERE personnel_number = appt.doctor_number;
    IF proc.specialty IS NOT NULL AND proc.specialty <> doctor_specialty THEN
        RAISE EXCEPTION 'Процедуру «%» оказывает только врач нужной специальности', proc.name;
    END IF;

    NEW.price := proc.price;

    FOR norm IN
        SELECT material_sku, quantity
        FROM consumption_norm
        WHERE procedure_code = NEW.procedure_code
        ORDER BY material_sku
    LOOP
        SELECT stock INTO have
        FROM material
        WHERE sku = norm.material_sku
        FOR UPDATE;

        need := norm.quantity * NEW.quantity;
        IF have < need THEN
            RAISE EXCEPTION 'Недостаточно материала для процедуры «%»', proc.name;
        END IF;
    END LOOP;

    RETURN NEW;
END;
$$;

CREATE TRIGGER provided_procedure_guard
BEFORE INSERT ON provided_procedure
FOR EACH ROW
EXECUTE FUNCTION provided_procedure_guard();

CREATE OR REPLACE FUNCTION provided_procedure_write_off()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    doctor TEXT;
    norm RECORD;
BEGIN
    SELECT doctor_number INTO doctor FROM appointment WHERE id = NEW.appointment_id;

    FOR norm IN
        SELECT material_sku, quantity
        FROM consumption_norm
        WHERE procedure_code = NEW.procedure_code
    LOOP
        INSERT INTO material_movement (
            moved_at, kind, quantity, material_sku, provided_procedure_id, employee_number
        ) VALUES (
            CURRENT_TIMESTAMP, 'расход', norm.quantity * NEW.quantity, norm.material_sku, NEW.id, doctor
        );
    END LOOP;

    RETURN NEW;
END;
$$;

CREATE TRIGGER provided_procedure_write_off
AFTER INSERT ON provided_procedure
FOR EACH ROW
EXECUTE FUNCTION provided_procedure_write_off();

CREATE OR REPLACE FUNCTION material_movement_apply()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.kind = 'приход' THEN
        UPDATE material SET stock = stock + NEW.quantity WHERE sku = NEW.material_sku;
    ELSE
        UPDATE material SET stock = stock - NEW.quantity WHERE sku = NEW.material_sku;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER material_movement_apply
AFTER INSERT ON material_movement
FOR EACH ROW
EXECUTE FUNCTION material_movement_apply();

CREATE OR REPLACE FUNCTION invoice_guard()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    appt appointment%ROWTYPE;
    calculated NUMERIC(12, 2);
BEGIN
    SELECT * INTO appt FROM appointment WHERE id = NEW.appointment_id;
    IF appt.status <> 'завершён' THEN
        RAISE EXCEPTION 'Счёт выставляется только по завершённому приёму';
    END IF;
    IF NEW.card_number <> appt.card_number THEN
        RAISE EXCEPTION 'Счёт должен быть выставлен пациенту этого приёма';
    END IF;

    SELECT COALESCE(SUM(price * quantity), 0)
    INTO calculated
    FROM provided_procedure
    WHERE appointment_id = NEW.appointment_id;

    NEW.amount := calculated;
    RETURN NEW;
END;
$$;

CREATE TRIGGER invoice_guard
BEFORE INSERT ON invoice
FOR EACH ROW
EXECUTE FUNCTION invoice_guard();
