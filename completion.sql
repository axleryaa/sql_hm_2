BEGIN;
SET CONSTRAINTS ALL DEFERRED;

INSERT INTO station (name, tariff_zone, line_order, is_active) VALUES
('Северная', 0, 1, TRUE),
('Озерная',  0, 2, TRUE),
('Центр',    1, 3, TRUE),
('Парк',     1, 4, TRUE),
('Университет', 2, 5, TRUE),
('Вокзал',   2, 6, TRUE),
('Южная',    3, 7, TRUE),
('Аэропорт', 3, 8, TRUE);

INSERT INTO fare (zones_crossed, price_amount, currency_code) VALUES
(0,  55.00, 'RUB'),
(1,  75.00, 'RUB'),
(2,  95.00, 'RUB'),
(3, 115.00, 'RUB'),
(4, 135.00, 'RUB');

INSERT INTO route (start_station_id, end_station_id, route_name, is_active) VALUES
(1, 6, 'R-01 Северная → Вокзал', TRUE),   -- route_id = 1
(6, 1, 'R-01 Вокзал → Северная', TRUE),   -- route_id = 2
(3, 8, 'R-02 Центр → Аэропорт', TRUE),    -- route_id = 3
(8, 3, 'R-02 Аэропорт → Центр', TRUE);    -- route_id = 4

INSERT INTO route_operating_day (route_id, weekday) VALUES
(1, 1), (1, 2), (1, 3), (1, 4), (1, 5),  -- маршрут 1: Пн-Пт
(2, 1), (2, 2), (2, 3), (2, 4), (2, 5),  -- маршрут 2: Пн-Пт
(3, 6), (3, 7),                          -- маршрут 3: Сб-Вс
(4, 6), (4, 7);                          -- маршрут 4: Сб-Вс

INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(1, 1, 1, '13:50'),
(1, 3, 2, '14:10'),
(1, 6, 3, '14:35');

INSERT INTO route_nonstop (route_id, station_id) VALUES
(1, 2),
(1, 4),
(1, 5);

INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(2, 6, 1, '14:05'),
(2, 4, 2, '14:25'),
(2, 1, 3, '14:50');

INSERT INTO route_nonstop (route_id, station_id) VALUES
(2, 2),
(2, 3),
(2, 5);

INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(3, 3, 1, '13:55'),
(3, 5, 2, '14:20'),
(3, 8, 3, '14:58');

INSERT INTO route_nonstop (route_id, station_id) VALUES
(3, 4),
(3, 6),
(3, 7);

INSERT INTO route_stop (route_id, station_id, stop_order, arrival_time) VALUES
(4, 8, 1, '14:10'),
(4, 6, 2, '14:40'),
(4, 3, 3, '14:59');

INSERT INTO route_nonstop (route_id, station_id) VALUES
(4, 4),
(4, 5),
(4, 7);

COMMIT;
