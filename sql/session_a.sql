-- DOUBLE BOOKING DEMONSTRATION: FIRST USER (Aibek, user_id 2)
--
-- Open session_a.sql and session_b.sql in two pgAdmin Query Tool tabs
-- (or two psql terminals) connected to airline_db.
-- Run one step at a time, in this order:
--
--   A1 -> B1 (waits) -> A2 -> B2 -> B3 -> A3
--
-- Then repeat with the rollback variant at the end of the file.
-- Reset the data before every new demonstration.


-- ============================================================
-- VARIANT 1. The first transaction COMMITS (flight 1, seat 5D)
-- ============================================================

-- STEP A1. Lock the last free seat, check it and create the reservation.
BEGIN;

SELECT flight_id FROM flights
WHERE flight_id = 1 AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
FOR SHARE;

SELECT seat_id, seat_number FROM flight_seats
WHERE flight_id = 1 AND seat_number = '5D'
FOR UPDATE;

SELECT seat_number, price FROM available_seats
WHERE flight_id = 1 AND seat_number = '5D';

INSERT INTO reservations (user_id, flight_id) VALUES (2, 1);

INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT currval('reservations_reservation_id_seq'), 20, seat_id, price
FROM available_seats
WHERE flight_id = 1 AND seat_number = '5D';

INSERT INTO payments (reservation_id, amount)
SELECT reservation_id, price FROM tickets
WHERE reservation_id = currval('reservations_reservation_id_seq');

-- >>> Do not commit yet. Go to session B and run STEP B1. It will wait.

-- STEP A2. Commit. Session B stops waiting at this moment.
COMMIT;

-- >>> Go to session B and run STEP B2 and STEP B3.

-- STEP A3. The seat has exactly one active ticket, and it belongs to user 2.
SELECT t.ticket_id, r.user_id, s.seat_number, t.status
FROM tickets t
JOIN reservations r ON r.reservation_id = t.reservation_id
JOIN flight_seats s ON s.seat_id = t.seat_id
WHERE s.flight_id = 1 AND s.seat_number = '5D' AND t.status IN ('reserved', 'issued');


-- ============================================================
-- VARIANT 2. The first transaction ROLLS BACK (flight 2, seat 5D)
-- Order: A4 -> B4 (waits) -> A5 -> B5 -> A6
-- ============================================================

-- STEP A4. Lock the last free seat and create the reservation.
BEGIN;

SELECT flight_id FROM flights
WHERE flight_id = 2 AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
FOR SHARE;

SELECT seat_id, seat_number FROM flight_seats
WHERE flight_id = 2 AND seat_number = '5D'
FOR UPDATE;

INSERT INTO reservations (user_id, flight_id) VALUES (2, 2);

INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT currval('reservations_reservation_id_seq'), 20, seat_id, price
FROM available_seats
WHERE flight_id = 2 AND seat_number = '5D';

-- >>> Go to session B and run STEP B4. It will wait.

-- STEP A5. Roll back. The seat stays free and session B continues.
ROLLBACK;

-- >>> Go to session B and run STEP B5.

-- STEP A6. The only active ticket belongs to user 3.
SELECT t.ticket_id, r.user_id, s.seat_number, t.status
FROM tickets t
JOIN reservations r ON r.reservation_id = t.reservation_id
JOIN flight_seats s ON s.seat_id = t.seat_id
WHERE s.flight_id = 2 AND s.seat_number = '5D' AND t.status IN ('reserved', 'issued');
