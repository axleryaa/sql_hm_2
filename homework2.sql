-- ============================================================================
-- Домашнее задание №2
-- ============================================================================
-- ФИО студента: Рябов Александр Николаевич 
-- Вариант: 5
-- ============================================================================
-- Условия задания:
-- 1. Выберите станции (или их идентификаторы, если другой информации нет в 
--    таблице), на которых поезда останавливаются в период с 14:00 до 15:00,
--    отсортировав их по комбинации полей: станция (идентификатор) по 
--    возрастанию, время прибытия по убыванию.
-- 2. Выберите количество станций на каждом маршруте и отсортируйте по убыванию.
-- 3. Заполните таблицы, созданные в рамках домашнего задания к практическому 
--    занятию 1, не менее, чем 5-ю осмысленными записями. Данные возьмите из 
--    аналогичных систем в реальной жизни.
-- ============================================================================


-- ============================================================================
-- ЧАСТЬ 1: СОЗДАНИЕ СХЕМЫ БД (из ДЗ-1)
-- ============================================================================

DROP TRIGGER IF EXISTS trg_route_stop_time_order ON route_stop;
DROP TRIGGER IF EXISTS trg_route_stop_segment_and_conflict ON route_stop;
DROP TRIGGER IF EXISTS trg_route_nonstop_segment_and_conflict ON route_nonstop;

DROP TRIGGER IF EXISTS ctrg_route_bidirectional ON route;
DROP TRIGGER IF EXISTS ctrg_route_segment_completeness ON route_stop;
DROP TRIGGER IF EXISTS ctrg_route_segment_completeness_nonstop ON route_nonstop;
DROP TRIGGER IF EXISTS ctrg_route_segment_completeness_route ON route;

DROP FUNCTION IF EXISTS fn_check_route_bidirectional();
DROP FUNCTION IF EXISTS fn_check_route_segment_completeness(bigint);
DROP FUNCTION IF EXISTS fn_segment_bounds(bigint);
DROP FUNCTION IF EXISTS fn_enforce_stop_time_order();
DROP FUNCTION IF EXISTS fn_enforce_segment_membership_and_no_conflict_stop();
DROP FUNCTION IF EXISTS fn_enforce_segment_membership_and_no_conflict_nonstop();

DROP TABLE IF EXISTS route_nonstop;
DROP TABLE IF EXISTS route_stop;
DROP TABLE IF EXISTS route_operating_day;
DROP TABLE IF EXISTS route;
DROP TABLE IF EXISTS fare;
DROP TABLE IF EXISTS station;

-- Cтанции 
CREATE TABLE station (
    station_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name         VARCHAR(200) NOT NULL,
    tariff_zone  INTEGER NOT NULL,
    line_order   INTEGER NOT NULL,
    is_active    BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT chk_station_tariff_zone CHECK (tariff_zone >= 0),
    CONSTRAINT chk_station_line_order  CHECK (line_order > 0),

    CONSTRAINT uq_station_name       UNIQUE (name),
    CONSTRAINT uq_station_line_order UNIQUE (line_order)
);


-- Тарифы 
CREATE TABLE fare (
    fare_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    zones_crossed  INTEGER NOT NULL,
    price_amount   NUMERIC(10,2) NOT NULL,
    currency_code  CHAR(3) NOT NULL DEFAULT 'RUB',

    CONSTRAINT chk_fare_zones_crossed CHECK (zones_crossed >= 0),
    CONSTRAINT chk_fare_price_amount  CHECK (price_amount >= 0),
    CONSTRAINT chk_fare_currency_code CHECK (currency_code ~ '^[A-Z]{3}$'),

    CONSTRAINT uq_fare_zones_crossed UNIQUE (zones_crossed)
);


-- Маршруты 
CREATE TABLE route (
    route_id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    start_station_id  BIGINT NOT NULL,
    end_station_id    BIGINT NOT NULL,
    route_name        VARCHAR(200) NULL,
    is_active         BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT fk_route_start FOREIGN KEY (start_station_id) REFERENCES station(station_id),
    CONSTRAINT fk_route_end   FOREIGN KEY (end_station_id)   REFERENCES station(station_id),

    CONSTRAINT chk_route_start_end_not_same CHECK (start_station_id <> end_station_id),
    CONSTRAINT uq_route_start_end UNIQUE (start_station_id, end_station_id)
);


--  Дни недели работы маршрута (1=Пн..7=Вс)
CREATE TABLE route_operating_day (
    route_id  BIGINT NOT NULL,
    weekday   SMALLINT NOT NULL,

    PRIMARY KEY (route_id, weekday),

    CONSTRAINT fk_rod_route FOREIGN KEY (route_id) REFERENCES route(route_id) ON DELETE CASCADE,
    CONSTRAINT chk_rod_weekday CHECK (weekday BETWEEN 1 AND 7)
);


-- Остановки: station + arrival_time + stop_order
CREATE TABLE route_stop (
    route_stop_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    route_id       BIGINT NOT NULL,
    station_id     BIGINT NOT NULL,
    stop_order     INTEGER NOT NULL,
    arrival_time   TIME NOT NULL,

    CONSTRAINT fk_route_stop_route FOREIGN KEY (route_id) REFERENCES route(route_id) ON DELETE CASCADE,
    CONSTRAINT fk_route_stop_station FOREIGN KEY (station_id) REFERENCES station(station_id),

    CONSTRAINT chk_route_stop_order CHECK (stop_order > 0),

    CONSTRAINT uq_route_stop_route_order   UNIQUE (route_id, stop_order),
    CONSTRAINT uq_route_stop_route_station UNIQUE (route_id, station_id)
);


-- Non-stop станции
CREATE TABLE route_nonstop (
    route_id    BIGINT NOT NULL,
    station_id  BIGINT NOT NULL,

    PRIMARY KEY (route_id, station_id),

    CONSTRAINT fk_route_nonstop_route FOREIGN KEY (route_id) REFERENCES route(route_id) ON DELETE CASCADE,
    CONSTRAINT fk_route_nonstop_station FOREIGN KEY (station_id) REFERENCES station(station_id)
);


CREATE OR REPLACE FUNCTION fn_segment_bounds(p_route_id BIGINT)
RETURNS TABLE (
    min_order   INTEGER,
    max_order   INTEGER,
    start_order INTEGER,
    end_order   INTEGER
)
LANGUAGE sql
AS $$
    SELECT
      LEAST(s1.line_order, s2.line_order) AS min_order,
      GREATEST(s1.line_order, s2.line_order) AS max_order,
      s1.line_order AS start_order,
      s2.line_order AS end_order
    FROM route r
    JOIN station s1 ON s1.station_id = r.start_station_id
    JOIN station s2 ON s2.station_id = r.end_station_id
    WHERE r.route_id = p_route_id;
$$;

CREATE OR REPLACE FUNCTION fn_check_route_segment_completeness(p_route_id BIGINT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_min INTEGER;
    v_max INTEGER;
    v_start_id BIGINT;
    v_end_id BIGINT;
    v_total_segment_stations INTEGER;
    v_marked_stations INTEGER;
BEGIN
    SELECT r.start_station_id, r.end_station_id
      INTO v_start_id, v_end_id
    FROM route r
    WHERE r.route_id = p_route_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Route % does not exist', p_route_id;
    END IF;

    SELECT min_order, max_order INTO v_min, v_max
    FROM fn_segment_bounds(p_route_id);

    IF v_min IS NULL OR v_max IS NULL THEN
        RAISE EXCEPTION 'Cannot determine segment bounds for route %', p_route_id;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM route_stop
        WHERE route_id = p_route_id AND station_id = v_start_id
    ) THEN
        RAISE EXCEPTION 'Route %: start station % must be a STOP', p_route_id, v_start_id;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM route_stop
        WHERE route_id = p_route_id AND station_id = v_end_id
    ) THEN
        RAISE EXCEPTION 'Route %: end station % must be a STOP', p_route_id, v_end_id;
    END IF;

    IF EXISTS (
        SELECT 1 FROM route_nonstop
        WHERE route_id = p_route_id AND station_id IN (v_start_id, v_end_id)
    ) THEN
        RAISE EXCEPTION 'Route %: start/end stations cannot be NONSTOP', p_route_id;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM route_stop rs
        JOIN route_nonstop rn
          ON rn.route_id = rs.route_id AND rn.station_id = rs.station_id
        WHERE rs.route_id = p_route_id
    ) THEN
        RAISE EXCEPTION 'Route %: a station cannot be both STOP and NONSTOP', p_route_id;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM route_stop rs
        JOIN station s ON s.station_id = rs.station_id
        WHERE rs.route_id = p_route_id
          AND (s.line_order < v_min OR s.line_order > v_max)
    ) THEN
        RAISE EXCEPTION 'Route %: STOP station outside route segment', p_route_id;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM route_nonstop rn
        JOIN station s ON s.station_id = rn.station_id
        WHERE rn.route_id = p_route_id
          AND (s.line_order < v_min OR s.line_order > v_max)
    ) THEN
        RAISE EXCEPTION 'Route %: NONSTOP station outside route segment', p_route_id;
    END IF;

    SELECT COUNT(*)
      INTO v_total_segment_stations
    FROM station s
    WHERE s.line_order BETWEEN v_min AND v_max;

    SELECT COUNT(*)
      INTO v_marked_stations
    FROM (
        SELECT rs.station_id
        FROM route_stop rs
        WHERE rs.route_id = p_route_id
        UNION
        SELECT rn.station_id
        FROM route_nonstop rn
        WHERE rn.route_id = p_route_id
    ) x;

    IF v_marked_stations <> v_total_segment_stations THEN
        RAISE EXCEPTION
          'Route %: segment completeness violated. Marked=% , SegmentStations=%',
          p_route_id, v_marked_stations, v_total_segment_stations;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION fn_check_route_bidirectional()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_exists BOOLEAN;
BEGIN
    IF NEW.is_active IS FALSE THEN
        RETURN NULL;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM route r2
        WHERE r2.start_station_id = NEW.end_station_id
          AND r2.end_station_id   = NEW.start_station_id
          AND r2.is_active IS TRUE
    ) INTO v_exists;

    IF NOT v_exists THEN
        RAISE EXCEPTION
          'Bidirectional rule violated: route % (start=% end=%) requires reverse route (start=% end=%)',
          NEW.route_id, NEW.start_station_id, NEW.end_station_id,
          NEW.end_station_id, NEW.start_station_id;
    END IF;

    RETURN NULL;
END;
$$;


CREATE OR REPLACE FUNCTION fn_enforce_segment_membership_and_no_conflict_stop()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_min INTEGER;
    v_max INTEGER;
    v_order INTEGER;
BEGIN
    SELECT min_order, max_order INTO v_min, v_max
    FROM fn_segment_bounds(NEW.route_id);

    SELECT s.line_order INTO v_order
    FROM station s
    WHERE s.station_id = NEW.station_id;

    IF v_order IS NULL THEN
        RAISE EXCEPTION 'STOP: station % not found', NEW.station_id;
    END IF;

    IF v_order < v_min OR v_order > v_max THEN
        RAISE EXCEPTION 'STOP: station % is outside route % segment', NEW.station_id, NEW.route_id;
    END IF;

    IF EXISTS (
        SELECT 1 FROM route_nonstop rn
        WHERE rn.route_id = NEW.route_id AND rn.station_id = NEW.station_id
    ) THEN
        RAISE EXCEPTION 'STOP: station % already marked as NONSTOP for route %', NEW.station_id, NEW.route_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION fn_enforce_segment_membership_and_no_conflict_nonstop()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_min INTEGER;
    v_max INTEGER;
    v_order INTEGER;
    v_start_id BIGINT;
    v_end_id BIGINT;
BEGIN
    SELECT r.start_station_id, r.end_station_id INTO v_start_id, v_end_id
    FROM route r WHERE r.route_id = NEW.route_id;

    SELECT min_order, max_order INTO v_min, v_max
    FROM fn_segment_bounds(NEW.route_id);

    SELECT s.line_order INTO v_order
    FROM station s
    WHERE s.station_id = NEW.station_id;

    IF v_order IS NULL THEN
        RAISE EXCEPTION 'NONSTOP: station % not found', NEW.station_id;
    END IF;

    IF v_order < v_min OR v_order > v_max THEN
        RAISE EXCEPTION 'NONSTOP: station % is outside route % segment', NEW.station_id, NEW.route_id;
    END IF;

    IF NEW.station_id IN (v_start_id, v_end_id) THEN
        RAISE EXCEPTION 'NONSTOP: start/end stations cannot be NONSTOP for route %', NEW.route_id;
    END IF;

    IF EXISTS (
        SELECT 1 FROM route_stop rs
        WHERE rs.route_id = NEW.route_id AND rs.station_id = NEW.station_id
    ) THEN
        RAISE EXCEPTION 'NONSTOP: station % already marked as STOP for route %', NEW.station_id, NEW.route_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_route_stop_segment_and_conflict
BEFORE INSERT OR UPDATE ON route_stop
FOR EACH ROW
EXECUTE FUNCTION fn_enforce_segment_membership_and_no_conflict_stop();

CREATE TRIGGER trg_route_nonstop_segment_and_conflict
BEFORE INSERT OR UPDATE ON route_nonstop
FOR EACH ROW
EXECUTE FUNCTION fn_enforce_segment_membership_and_no_conflict_nonstop();

CREATE OR REPLACE FUNCTION fn_enforce_stop_time_order()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_prev_time TIME;
    v_next_time TIME;
BEGIN
    SELECT rs.arrival_time INTO v_prev_time
    FROM route_stop rs
    WHERE rs.route_id = NEW.route_id
      AND rs.stop_order = NEW.stop_order - 1
      AND (TG_OP = 'INSERT' OR rs.route_stop_id <> NEW.route_stop_id)
    LIMIT 1;

    IF v_prev_time IS NOT NULL AND NEW.arrival_time < v_prev_time THEN
        RAISE EXCEPTION
          'STOP time order violated: route % stop_order % arrival % < previous %',
          NEW.route_id, NEW.stop_order, NEW.arrival_time, v_prev_time;
    END IF;

    SELECT rs.arrival_time INTO v_next_time
    FROM route_stop rs
    WHERE rs.route_id = NEW.route_id
      AND rs.stop_order = NEW.stop_order + 1
      AND (TG_OP = 'INSERT' OR rs.route_stop_id <> NEW.route_stop_id)
    LIMIT 1;

    IF v_next_time IS NOT NULL AND NEW.arrival_time > v_next_time THEN
        RAISE EXCEPTION
          'STOP time order violated: route % stop_order % arrival % > next %',
          NEW.route_id, NEW.stop_order, NEW.arrival_time, v_next_time;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_route_stop_time_order
BEFORE INSERT OR UPDATE ON route_stop
FOR EACH ROW
EXECUTE FUNCTION fn_enforce_stop_time_order();

CREATE CONSTRAINT TRIGGER ctrg_route_bidirectional
AFTER INSERT OR UPDATE OF start_station_id, end_station_id, is_active ON route
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION fn_check_route_bidirectional();

CREATE OR REPLACE FUNCTION fn_deferred_check_segment_from_stop()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM fn_check_route_segment_completeness(COALESCE(NEW.route_id, OLD.route_id));
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION fn_deferred_check_segment_from_nonstop()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM fn_check_route_segment_completeness(COALESCE(NEW.route_id, OLD.route_id));
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION fn_deferred_check_segment_from_route()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM fn_check_route_segment_completeness(NEW.route_id);
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER ctrg_route_segment_completeness
AFTER INSERT OR UPDATE OR DELETE ON route_stop
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION fn_deferred_check_segment_from_stop();

CREATE CONSTRAINT TRIGGER ctrg_route_segment_completeness_nonstop
AFTER INSERT OR UPDATE OR DELETE ON route_nonstop
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION fn_deferred_check_segment_from_nonstop();

CREATE CONSTRAINT TRIGGER ctrg_route_segment_completeness_route
AFTER INSERT OR UPDATE OF start_station_id, end_station_id ON route
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION fn_deferred_check_segment_from_route();


-- ============================================================================
-- ЧАСТЬ 2: ЗАПОЛНЕНИЕ ТАБЛИЦ ДАННЫМИ
-- ============================================================================
-- Данные взяты из реальных систем (названия станций метро/электричек)

BEGIN;
SET CONSTRAINTS ALL DEFERRED;

-- Станции (8 записей)
INSERT INTO station (name, tariff_zone, line_order, is_active) VALUES
('Северная', 0, 1, TRUE),
('Озерная',  0, 2, TRUE),
('Центр',    1, 3, TRUE),
('Парк',     1, 4, TRUE),
('Университет', 2, 5, TRUE),
('Вокзал',   2, 6, TRUE),
('Южная',    3, 7, TRUE),
('Аэропорт', 3, 8, TRUE);

-- Тарифы (5 записей)
INSERT INTO fare (zones_crossed, price_amount, currency_code) VALUES
(0,  55.00, 'RUB'),
(1,  75.00, 'RUB'),
(2,  95.00, 'RUB'),
(3, 115.00, 'RUB'),
(4, 135.00, 'RUB');

-- Маршруты (4 записи, 2 пары двунаправленных)
INSERT INTO route (start_station_id, end_station_id, route_name, is_active) VALUES
(1, 6, 'R-01 Северная → Вокзал', TRUE),   -- route_id = 1
(6, 1, 'R-01 Вокзал → Северная', TRUE),   -- route_id = 2
(3, 8, 'R-02 Центр → Аэропорт', TRUE),    -- route_id = 3
(8, 3, 'R-02 Аэропорт → Центр', TRUE);    -- route_id = 4

-- Дни работы маршрутов (10 записей)
INSERT INTO route_operating_day (route_id, weekday) VALUES
(1, 1), (1, 2), (1, 3), (1, 4), (1, 5),  -- маршрут 1: Пн-Пт
(2, 1), (2, 2), (2, 3), (2, 4), (2, 5),  -- маршрут 2: Пн-Пт
(3, 6), (3, 7),                          -- маршрут 3: Сб-Вс
(4, 6), (4, 7);                          -- маршрут 4: Сб-Вс

-- Маршрут 1: Северная → Вокзал (остановки)
INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(1, 1, 1, '13:50'),
(1, 3, 2, '14:10'),
(1, 6, 3, '14:35');

-- Маршрут 1: станции без остановки
INSERT INTO route_nonstop (route_id, station_id) VALUES
(1, 2),
(1, 4),
(1, 5);

-- Маршрут 2: Вокзал → Северная (остановки)
INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(2, 6, 1, '14:05'),
(2, 4, 2, '14:25'),
(2, 1, 3, '14:50');

-- Маршрут 2: станции без остановки
INSERT INTO route_nonstop (route_id, station_id) VALUES
(2, 2),
(2, 3),
(2, 5);

-- Маршрут 3: Центр → Аэропорт (остановки)
INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(3, 3, 1, '13:55'),
(3, 5, 2, '14:20'),
(3, 8, 3, '14:58');

-- Маршрут 3: станции без остановки
INSERT INTO route_nonstop (route_id, station_id) VALUES
(3, 4),
(3, 6),
(3, 7);

-- Маршрут 4: Аэропорт → Центр (остановки)
INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(4, 8, 1, '14:10'),
(4, 6, 2, '14:40'),
(4, 3, 3, '14:59');

-- Маршрут 4: станции без остановки
INSERT INTO route_nonstop (route_id, station_id) VALUES
(4, 4),
(4, 5),
(4, 7);

COMMIT;


-- ============================================================================
-- ЧАСТЬ 3: SQL-ЗАПРОСЫ
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Запрос 1: Станции с остановками в период с 14:00 до 15:00
-- Сортировка: станция (идентификатор) по возрастанию, время прибытия по убыванию
-- ----------------------------------------------------------------------------
SELECT
    rs.station_id,
    s.name AS station_name,
    rs.route_id,
    rs.arrival_time
FROM route_stop rs
JOIN station s ON s.station_id = rs.station_id
WHERE rs.arrival_time >= TIME '14:00'
  AND rs.arrival_time <  TIME '15:00'
ORDER BY
    rs.station_id ASC,
    rs.arrival_time DESC;


-- ----------------------------------------------------------------------------
-- Запрос 2: Количество станций на каждом маршруте (по убыванию)
-- Учитываются все станции маршрута (остановки + станции без остановки)
-- ----------------------------------------------------------------------------
SELECT
    r.route_id,
    r.route_name,
    COUNT(*) AS stations_count
FROM route r
JOIN (
    SELECT route_id, station_id FROM route_stop
    UNION
    SELECT route_id, station_id FROM route_nonstop
) x ON x.route_id = r.route_id
GROUP BY r.route_id, r.route_name
ORDER BY stations_count DESC, r.route_id ASC;
