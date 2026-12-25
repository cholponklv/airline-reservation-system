-- TRANSACTION DEMONSTRATION (one session)
-- The double booking demonstration is in session_a.sql and session_b.sql.
--
-- Reset the data first (02_schema.sql, 03_seed.sql, 04_views.sql), because the
-- script uses the IDs from the seed data.
-- In pgAdmin run it block by block. In psql run the whole file: the two errors
-- marked "EXPECTED ERROR" are part of the demonstration.
--
-- currval(...) returns the last reservation_id created in this session.


-- ============================================================
-- PART 1. One reservation for three passengers
-- ============================================================

BEGIN;

SELECT flight_id, status, departure_time
FROM flights
WHERE flight_id = 6
FOR SHARE;

SELECT seat_id, seat_number, seat_class
FROM flight_seats
WHERE flight_id = 6 AND seat_number IN ('1A', '2A', '2B')
ORDER BY seat_id
FOR UPDATE;

INSERT INTO reservations (user_id, flight_id) VALUES (2, 6);

INSERT INTO passengers (first_name, last_name, passport_number, date_of_birth) VALUES
('Janyl', 'Osmonova', 'DEMO00001', '1992-03-10'),
('Bakyt', 'Osmonov', 'DEMO00002', '1990-06-24'),
('Alina', 'Osmonova', 'DEMO00003', '2015-09-01');

INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT
    currval('reservations_reservation_id_seq'),
    p.passenger_id,
    s.seat_id,
    calculate_ticket_price(f.base_price, s.seat_class)
FROM (VALUES
    ('DEMO00001', '2A'),
    ('DEMO00002', '2B'),
    ('DEMO00003', '1A')
) AS choice (passport_number, seat_number)
JOIN passengers p ON p.passport_number = choice.passport_number
JOIN flight_seats s ON s.flight_id = 6 AND s.seat_number = choice.seat_number
JOIN flights f ON f.flight_id = s.flight_id;

INSERT INTO payments (reservation_id, amount)
SELECT reservation_id, SUM(price)
FROM tickets
WHERE reservation_id = currval('reservations_reservation_id_seq')
GROUP BY reservation_id;

COMMIT;

-- Result: one reservation, three passengers, three tickets, one payment.
SELECT
    r.reservation_id,
    p.first_name || ' ' || p.last_name AS passenger,
    s.seat_number,
    s.seat_class,
    t.price,
    pay.payment_id,
    pay.amount AS payment_amount
FROM reservations r
JOIN tickets t ON t.reservation_id = r.reservation_id
JOIN passengers p ON p.passenger_id = t.passenger_id
JOIN flight_seats s ON s.seat_id = t.seat_id
JOIN payments pay ON pay.reservation_id = r.reservation_id
WHERE r.reservation_id = currval('reservations_reservation_id_seq')
ORDER BY s.seat_number;


-- ============================================================
-- PART 2. One of three seats is taken: nothing is saved
-- ============================================================

SELECT COUNT(*) AS reservations_before FROM reservations;

BEGIN;

INSERT INTO reservations (user_id, flight_id) VALUES (3, 6);

-- EXPECTED ERROR: seat 2A was sold in part 1 (unique_active_seat).
INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT
    currval('reservations_reservation_id_seq'),
    choice.passenger_id,
    s.seat_id,
    calculate_ticket_price(f.base_price, s.seat_class)
FROM (VALUES (4, '3A'), (5, '3B'), (6, '2A')) AS choice (passenger_id, seat_number)
JOIN flight_seats s ON s.flight_id = 6 AND s.seat_number = choice.seat_number
JOIN flights f ON f.flight_id = s.flight_id;

ROLLBACK;

-- The number of reservations is the same and seats 3A and 3B are still free.
SELECT COUNT(*) AS reservations_after FROM reservations;

SELECT seat_number
FROM available_seats
WHERE flight_id = 6 AND seat_number IN ('2A', '3A', '3B');


-- ============================================================
-- PART 3. Cancellation makes the seats available again
-- ============================================================

-- Before: reservation 10 is confirmed, seats 2A and 2B are not available.
SELECT r.reservation_id, r.status AS reservation_status, s.seat_number,
       t.status AS ticket_status, p.status AS payment_status
FROM reservations r
JOIN tickets t ON t.reservation_id = r.reservation_id
JOIN flight_seats s ON s.seat_id = t.seat_id
JOIN payments p ON p.reservation_id = r.reservation_id
WHERE r.reservation_id = 10;

SELECT seat_number
FROM available_seats
WHERE flight_id = 4 AND seat_number IN ('2A', '2B');

BEGIN;

-- The owner is user 2. No row here means "not your reservation".
SELECT reservation_id, status
FROM reservations
WHERE reservation_id = 10 AND user_id = 2
FOR UPDATE;

UPDATE reservations SET status = 'cancelled' WHERE reservation_id = 10;

UPDATE tickets SET status = 'cancelled' WHERE reservation_id = 10;

UPDATE payments
SET status = CASE status WHEN 'paid' THEN 'refunded' ELSE 'cancelled' END
WHERE reservation_id = 10 AND status IN ('paid', 'pending');

COMMIT;

-- After: the history is kept and the seats are available.
SELECT r.reservation_id, r.status AS reservation_status, s.seat_number,
       t.status AS ticket_status, p.status AS payment_status
FROM reservations r
JOIN tickets t ON t.reservation_id = r.reservation_id
JOIN flight_seats s ON s.seat_id = t.seat_id
JOIN payments p ON p.reservation_id = r.reservation_id
WHERE r.reservation_id = 10;

SELECT seat_number
FROM available_seats
WHERE flight_id = 4 AND seat_number IN ('2A', '2B');

-- Another customer (user 5) books the released seat 2A.
BEGIN;

INSERT INTO reservations (user_id, flight_id) VALUES (5, 4);

INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT currval('reservations_reservation_id_seq'), 4, seat_id, price
FROM available_seats
WHERE flight_id = 4 AND seat_number = '2A';

INSERT INTO payments (reservation_id, amount)
SELECT reservation_id, SUM(price)
FROM tickets
WHERE reservation_id = currval('reservations_reservation_id_seq')
GROUP BY reservation_id;

COMMIT;

-- Seat 2A now has two tickets: the old cancelled one and the new active one.
SELECT t.ticket_id, t.reservation_id, s.seat_number, t.status
FROM tickets t
JOIN flight_seats s ON s.seat_id = t.seat_id
WHERE s.flight_id = 4 AND s.seat_number = '2A'
ORDER BY t.ticket_id;


-- ============================================================
-- PART 4. Changing the seat of an unpaid reservation
-- ============================================================

-- Reservation 11: economy seat 3A, 16000 KGS.
SELECT t.ticket_id, s.seat_number, t.price, p.amount
FROM tickets t
JOIN flight_seats s ON s.seat_id = t.seat_id
JOIN payments p ON p.reservation_id = t.reservation_id
WHERE t.reservation_id = 11;

BEGIN;

SELECT reservation_id, status FROM reservations WHERE reservation_id = 11 FOR UPDATE;

SELECT seat_id FROM flight_seats WHERE flight_id = 4 AND seat_number = '1C' FOR UPDATE;

UPDATE tickets
SET seat_id = new_seat.seat_id, price = new_seat.price
FROM available_seats new_seat
WHERE tickets.reservation_id = 11
  AND new_seat.flight_id = 4
  AND new_seat.seat_number = '1C';

UPDATE payments
SET amount = (SELECT SUM(price) FROM tickets WHERE reservation_id = 11 AND status = 'reserved')
WHERE reservation_id = 11;

COMMIT;

-- Now it is business seat 1C and the amount is 24000 KGS.
SELECT t.ticket_id, s.seat_number, t.price, p.amount
FROM tickets t
JOIN flight_seats s ON s.seat_id = t.seat_id
JOIN payments p ON p.reservation_id = t.reservation_id
WHERE t.reservation_id = 11;

-- EXPECTED ERROR: seat 2A is taken, so the ticket keeps its old seat.
BEGIN;

UPDATE tickets
SET seat_id = (SELECT seat_id FROM flight_seats WHERE flight_id = 4 AND seat_number = '2A')
WHERE reservation_id = 11;

ROLLBACK;

SELECT t.ticket_id, s.seat_number, t.price
FROM tickets t
JOIN flight_seats s ON s.seat_id = t.seat_id
WHERE t.reservation_id = 11;
