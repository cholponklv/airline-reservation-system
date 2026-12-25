-- Fictional sample data. Run it once, right after 02_schema.sql.
-- Flight dates are relative to CURRENT_DATE, so the data never becomes outdated.
--
-- Special flights for the demonstration:
--   flight 1: one free seat (5D)          -> double booking, first user commits
--   flight 2: one free seat (5D)          -> double booking, first user rolls back
--   flight 3: fully booked
--   flight 4: reservation 10 is confirmed -> cancellation
--             reservation 11 is unpaid    -> payment and seat change
--   flight 5: reservation 12 has three passengers

-- Password of the admin: admin123
-- Password of every customer: customer123
INSERT INTO users (full_name, email, password_hash, role) VALUES
('System Admin', 'admin@airline.test', 'pbkdf2:sha256:1000000$Akn1Qzr2LUXxUVwJ$f2121861e43a7f9acf4ed7cf3f4c407b57755fb652d2fa263a00d6f21a524854', 'admin');

INSERT INTO users (full_name, email, password_hash)
SELECT full_name, email, 'pbkdf2:sha256:1000000$3bEHVkSi2zdl0I86$1756c5447ca1bb11c1278befc3c781d4db1bab24892c4f2d01c03579f7ad7672'
FROM (VALUES
    ('Aibek Toktogulov', 'aibek@example.com'),
    ('Aizada Mamatova', 'aizada@example.com'),
    ('Timur Akhmetov', 'timur@example.com'),
    ('Elena Petrova', 'elena@example.com'),
    ('Bermet Asanova', 'bermet@example.com'),
    ('Daniyar Omarov', 'daniyar@example.com')
) AS customers (full_name, email);

INSERT INTO airports (name, city, country, iata_code) VALUES
('Manas International Airport', 'Bishkek', 'Kyrgyzstan', 'FRU'),
('Osh International Airport', 'Osh', 'Kyrgyzstan', 'OSS'),
('Almaty International Airport', 'Almaty', 'Kazakhstan', 'ALA'),
('Nursultan Nazarbayev Airport', 'Astana', 'Kazakhstan', 'NQZ'),
('Islam Karimov Tashkent Airport', 'Tashkent', 'Uzbekistan', 'TAS'),
('Istanbul Airport', 'Istanbul', 'Turkey', 'IST'),
('Sabiha Gokcen Airport', 'Istanbul', 'Turkey', 'SAW'),
('Dubai International Airport', 'Dubai', 'UAE', 'DXB'),
('Sheremetyevo Airport', 'Moscow', 'Russia', 'SVO'),
('Domodedovo Airport', 'Moscow', 'Russia', 'DME');

INSERT INTO airlines (name, airline_code) VALUES
('Ala-Too Airlines', 'AT'),
('Silk Road Airways', 'SR'),
('Nomad Wings', 'NW'),
('Steppe Air', 'SA');

INSERT INTO routes (departure_airport_id, arrival_airport_id) VALUES
(1, 2),   -- 1  Bishkek - Osh
(2, 1),   -- 2  Osh - Bishkek
(1, 3),   -- 3  Bishkek - Almaty
(3, 1),   -- 4  Almaty - Bishkek
(1, 6),   -- 5  Bishkek - Istanbul (IST)
(6, 1),   -- 6  Istanbul (IST) - Bishkek
(1, 8),   -- 7  Bishkek - Dubai
(1, 9),   -- 8  Bishkek - Moscow (SVO)
(9, 1),   -- 9  Moscow (SVO) - Bishkek
(1, 5),   -- 10 Bishkek - Tashkent
(3, 4),   -- 11 Almaty - Astana
(2, 10),  -- 12 Osh - Moscow (DME)
(1, 7);   -- 13 Bishkek - Istanbul (SAW)

INSERT INTO flights (airline_id, route_id, flight_number, departure_time, arrival_time, base_price, status)
SELECT
    airline_id,
    route_id,
    flight_number,
    CURRENT_DATE + days * INTERVAL '1 day' + departure::TIME,
    CURRENT_DATE + days * INTERVAL '1 day' + departure::TIME + duration::INTERVAL,
    base_price,
    status
FROM (VALUES
    (1,  1, 1,  '101',   3, '08:00', '50 minutes',         3500, 'scheduled'),
    (2,  1, 1,  '103',   3, '14:00', '50 minutes',         4000, 'scheduled'),
    (3,  2, 5,  '201',   5, '06:30', '5 hours 40 minutes', 18000, 'scheduled'),
    (4,  2, 7,  '205',   7, '10:15', '4 hours',            16000, 'scheduled'),
    (5,  3, 3,  '301',   4, '09:00', '1 hour',             5000, 'scheduled'),
    (6,  3, 1,  '305',   3, '18:30', '50 minutes',         3800, 'scheduled'),
    (7,  1, 2,  '102',   4, '10:00', '50 minutes',         3500, 'scheduled'),
    (8,  1, 2,  '104',   6, '16:00', '50 minutes',         3900, 'scheduled'),
    (9,  3, 4,  '302',   5, '12:00', '1 hour',             5000, 'scheduled'),
    (10, 2, 5,  '201',  12, '06:30', '5 hours 40 minutes', 18500, 'scheduled'),
    (11, 2, 6,  '202',  13, '15:00', '5 hours 10 minutes', 18500, 'scheduled'),
    (12, 4, 8,  '401',   8, '07:45', '4 hours 20 minutes', 14000, 'scheduled'),
    (13, 4, 9,  '402',  10, '20:00', '4 hours 10 minutes', 14500, 'scheduled'),
    (14, 1, 10, '110',   6, '11:00', '1 hour 15 minutes',  7000, 'scheduled'),
    (15, 4, 11, '410',   9, '13:30', '1 hour 45 minutes',  6500, 'scheduled'),
    (16, 1, 12, '120',  11, '05:00', '4 hours 30 minutes', 13000, 'scheduled'),
    (17, 2, 13, '211',  14, '09:20', '5 hours 45 minutes', 15500, 'scheduled'),
    (18, 1, 1,  '101',  10, '08:00', '50 minutes',         3500, 'scheduled'),
    (19, 3, 7,  '320',  15, '22:00', '4 hours',            17000, 'scheduled'),
    (20, 4, 8,  '401', -75, '07:45', '4 hours 20 minutes', 13500, 'completed'),
    (21, 1, 1,  '101', -40, '08:00', '50 minutes',         3500, 'completed'),
    (22, 2, 5,  '201', -35, '06:30', '5 hours 40 minutes', 17500, 'completed'),
    (23, 3, 3,  '301', -10, '09:00', '1 hour',             4800, 'completed'),
    (24, 4, 9,  '402',   9, '20:00', '4 hours 10 minutes', 14500, 'cancelled')
) AS data (number, airline_id, route_id, flight_number, days, departure, duration, base_price, status)
ORDER BY number;

-- 20 seats for every flight: row 1 is business, rows 2-5 are economy.
INSERT INTO flight_seats (flight_id, seat_number, seat_class)
SELECT
    f.flight_id,
    seat_row || letter,
    CASE WHEN seat_row = 1 THEN 'business' ELSE 'economy' END
FROM flights f
CROSS JOIN generate_series(1, 5) AS seat_row
CROSS JOIN unnest(ARRAY['A', 'B', 'C', 'D']) AS letter
ORDER BY f.flight_id, seat_row, letter;

INSERT INTO passengers (first_name, last_name, passport_number, date_of_birth) VALUES
('Aibek', 'Toktogulov', 'TEST00001', '1995-04-12'),
('Aizada', 'Mamatova', 'TEST00002', '1998-09-03'),
('Timur', 'Akhmetov', 'TEST00003', '1987-01-25'),
('Elena', 'Petrova', 'TEST00004', '1990-07-18'),
('Bermet', 'Asanova', 'TEST00005', '2001-11-30'),
('Daniyar', 'Omarov', 'TEST00006', '1993-02-14'),
('Nurlan', 'Isakov', 'TEST00007', '1979-05-06'),
('Gulnara', 'Isakova', 'TEST00008', '1982-08-21'),
('Azamat', 'Isakov', 'TEST00009', '2012-03-15'),
('Meerim', 'Kadyrova', 'TEST00010', '1999-12-01'),
('Ruslan', 'Karimov', 'TEST00011', '1985-10-09'),
('Dilnoza', 'Karimova', 'TEST00012', '1988-06-27'),
('Sergey', 'Volkov', 'TEST00013', '1975-03-19'),
('Olga', 'Volkova', 'TEST00014', '1978-11-11'),
('Kanat', 'Sydykov', 'TEST00015', '1991-01-08'),
('Aliya', 'Nurpeisova', 'TEST00016', '1996-04-22'),
('Yerlan', 'Nurpeisov', 'TEST00017', '1994-09-17'),
('Emre', 'Yildiz', 'TEST00018', '1983-07-05'),
('Selin', 'Yildiz', 'TEST00019', '1986-02-28'),
('Asel', 'Bekova', 'TEST00020', '2000-05-13');

INSERT INTO reservations (user_id, flight_id, booking_date, status) VALUES
(2, 1,  LOCALTIMESTAMP - INTERVAL '9 days',  'confirmed'),  -- 1
(3, 1,  LOCALTIMESTAMP - INTERVAL '8 days',  'confirmed'),  -- 2
(4, 1,  LOCALTIMESTAMP - INTERVAL '7 days',  'confirmed'),  -- 3
(5, 2,  LOCALTIMESTAMP - INTERVAL '9 days',  'confirmed'),  -- 4
(6, 2,  LOCALTIMESTAMP - INTERVAL '6 days',  'confirmed'),  -- 5
(7, 2,  LOCALTIMESTAMP - INTERVAL '5 days',  'confirmed'),  -- 6
(2, 3,  LOCALTIMESTAMP - INTERVAL '12 days', 'confirmed'),  -- 7
(4, 3,  LOCALTIMESTAMP - INTERVAL '11 days', 'confirmed'),  -- 8
(6, 3,  LOCALTIMESTAMP - INTERVAL '10 days', 'confirmed'),  -- 9
(2, 4,  LOCALTIMESTAMP - INTERVAL '3 days',  'confirmed'),  -- 10 cancellation demo
(3, 4,  LOCALTIMESTAMP - INTERVAL '1 day',   'pending'),    -- 11 unpaid
(5, 5,  LOCALTIMESTAMP - INTERVAL '2 days',  'confirmed'),  -- 12 three passengers
(4, 12, LOCALTIMESTAMP - INTERVAL '1 day',   'pending'),    -- 13 unpaid
(6, 7,  LOCALTIMESTAMP - INTERVAL '4 days',  'cancelled'),  -- 14 cancelled after payment
(7, 9,  LOCALTIMESTAMP - INTERVAL '4 days',  'cancelled'),  -- 15 cancelled before payment
(3, 24, LOCALTIMESTAMP - INTERVAL '6 days',  'cancelled'),  -- 16 flight was cancelled
(2, 20, LOCALTIMESTAMP - INTERVAL '80 days', 'confirmed'),  -- 17
(5, 21, LOCALTIMESTAMP - INTERVAL '45 days', 'confirmed'),  -- 18
(3, 22, LOCALTIMESTAMP - INTERVAL '42 days', 'confirmed'),  -- 19
(7, 23, LOCALTIMESTAMP - INTERVAL '15 days', 'confirmed');  -- 20

-- Flights 1, 2 and 3 are filled automatically: seat number N belongs to passenger N.
-- Every flight has three reservations: passengers 1-7, 8-13 and the rest.
INSERT INTO tickets (reservation_id, passenger_id, seat_id, price, status)
SELECT
    (s.flight_id - 1) * 3 + CASE WHEN s.n <= 7 THEN 1 WHEN s.n <= 13 THEN 2 ELSE 3 END,
    s.n,
    s.seat_id,
    calculate_ticket_price(f.base_price, s.seat_class),
    'issued'
FROM (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY flight_id ORDER BY seat_number) AS n
    FROM flight_seats
    WHERE flight_id IN (1, 2, 3)
) AS s
JOIN flights f ON f.flight_id = s.flight_id
WHERE s.flight_id = 3 OR s.n <= 19
ORDER BY s.flight_id, s.n;

-- Other tickets: reservation, passenger, seat number.
INSERT INTO tickets (reservation_id, passenger_id, seat_id, price, status)
SELECT
    data.reservation_id,
    data.passenger_id,
    s.seat_id,
    calculate_ticket_price(f.base_price, s.seat_class),
    CASE r.status
        WHEN 'pending' THEN 'reserved'
        WHEN 'confirmed' THEN 'issued'
        ELSE 'cancelled'
    END
FROM (VALUES
    (10, 1, '2A'), (10, 10, '2B'),
    (11, 2, '3A'),
    (12, 7, '2A'), (12, 8, '2B'), (12, 9, '1A'),
    (13, 3, '4C'), (13, 16, '4D'),
    (14, 5, '2A'),
    (15, 6, '3B'), (15, 15, '3C'),
    (16, 2, '1A'),
    (17, 1, '1A'), (17, 11, '2A'), (17, 12, '2B'),
    (18, 4, '2C'), (18, 20, '2D'),
    (19, 2, '1B'), (19, 18, '3A'), (19, 19, '3B'),
    (20, 6, '4A')
) AS data (reservation_id, passenger_id, seat_number)
JOIN reservations r ON r.reservation_id = data.reservation_id
JOIN flights f ON f.flight_id = r.flight_id
JOIN flight_seats s ON s.flight_id = r.flight_id AND s.seat_number = data.seat_number
ORDER BY data.reservation_id, data.passenger_id;

-- One payment per reservation. The amount is the sum of its tickets.
INSERT INTO payments (reservation_id, amount, payment_date, payment_method, status)
SELECT
    r.reservation_id,
    SUM(t.price),
    CASE WHEN r.status = 'confirmed' OR r.reservation_id IN (14, 16)
         THEN r.booking_date + INTERVAL '10 minutes' END,
    CASE WHEN r.status = 'confirmed' OR r.reservation_id IN (14, 16)
         THEN CASE WHEN r.reservation_id % 3 = 0 THEN 'cash' ELSE 'card' END END,
    CASE
        WHEN r.status = 'confirmed' THEN 'paid'
        WHEN r.status = 'pending' THEN 'pending'
        WHEN r.reservation_id IN (14, 16) THEN 'refunded'
        ELSE 'cancelled'
    END
FROM reservations r
JOIN tickets t ON t.reservation_id = r.reservation_id
GROUP BY r.reservation_id
ORDER BY r.reservation_id;

ANALYZE;
