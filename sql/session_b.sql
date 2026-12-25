-- DOUBLE BOOKING DEMONSTRATION: SECOND USER (Aizada, user_id 3)
-- The order of steps is described in session_a.sql.


-- ============================================================
-- VARIANT 1. The first transaction COMMITS (flight 1, seat 5D)
-- ============================================================

-- STEP B1. Run it after STEP A1.
-- The last SELECT waits, because session A holds the lock on the seat.
BEGIN;

SELECT flight_id FROM flights
WHERE flight_id = 1 AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
FOR SHARE;

SELECT seat_id, seat_number FROM flight_seats
WHERE flight_id = 1 AND seat_number = '5D'
FOR UPDATE;

-- >>> Go to session A and run STEP A2 (COMMIT).

-- STEP B2. Check the seat again after the lock was received.
-- No rows: "One or more selected seats are no longer available."
SELECT seat_number, price FROM available_seats
WHERE flight_id = 1 AND seat_number = '5D';

ROLLBACK;

-- STEP B3. Even if a program forgets this check, the partial unique index
-- does not allow the second ticket.
-- EXPECTED ERROR: duplicate key value violates unique constraint "unique_active_seat"
BEGIN;

INSERT INTO reservations (user_id, flight_id) VALUES (3, 1);

INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT currval('reservations_reservation_id_seq'), 2, seat_id, 3500
FROM flight_seats
WHERE flight_id = 1 AND seat_number = '5D';

ROLLBACK;

-- >>> Go to session A and run STEP A3.


-- ============================================================
-- VARIANT 2. The first transaction ROLLS BACK (flight 2, seat 5D)
-- ============================================================

-- STEP B4. Run it after STEP A4. The last SELECT waits.
BEGIN;

SELECT flight_id FROM flights
WHERE flight_id = 2 AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
FOR SHARE;

SELECT seat_id, seat_number FROM flight_seats
WHERE flight_id = 2 AND seat_number = '5D'
FOR UPDATE;

-- >>> Go to session A and run STEP A5 (ROLLBACK).

-- STEP B5. The seat is still available, so the second user books it.
SELECT seat_number, price FROM available_seats
WHERE flight_id = 2 AND seat_number = '5D';

INSERT INTO reservations (user_id, flight_id) VALUES (3, 2);

INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
SELECT currval('reservations_reservation_id_seq'), 20, seat_id, price
FROM available_seats
WHERE flight_id = 2 AND seat_number = '5D';

INSERT INTO payments (reservation_id, amount)
SELECT reservation_id, price FROM tickets
WHERE reservation_id = currval('reservations_reservation_id_seq');

COMMIT;

-- >>> Go to session A and run STEP A6.
