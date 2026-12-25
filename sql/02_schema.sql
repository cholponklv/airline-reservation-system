-- Tables, constraints, indexes, one function and one trigger.
-- Run this file while connected to airline_db.
-- WARNING: it drops the existing tables, so it is also used to reset the demo data.

DROP VIEW IF EXISTS available_seats, flight_details;
DROP TABLE IF EXISTS payments, tickets, passengers, reservations,
    flight_seats, flights, routes, airlines, airports, users;

CREATE TABLE users (
    user_id       INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name     VARCHAR(100) NOT NULL,
    email         VARCHAR(100) NOT NULL UNIQUE CHECK (email = LOWER(email)),
    password_hash VARCHAR(255) NOT NULL,
    role          VARCHAR(10)  NOT NULL DEFAULT 'customer'
                  CHECK (role IN ('admin', 'customer')),
    created_at    TIMESTAMP    NOT NULL DEFAULT LOCALTIMESTAMP
);

CREATE TABLE airports (
    airport_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       VARCHAR(100) NOT NULL,
    city       VARCHAR(50)  NOT NULL,
    country    VARCHAR(50)  NOT NULL,
    iata_code  CHAR(3)      NOT NULL UNIQUE CHECK (iata_code ~ '^[A-Z]{3}$')
);

CREATE TABLE airlines (
    airline_id   INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name         VARCHAR(100) NOT NULL,
    airline_code CHAR(2)      NOT NULL UNIQUE CHECK (airline_code ~ '^[A-Z0-9]{2}$')
);

CREATE TABLE routes (
    route_id             INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    departure_airport_id INTEGER NOT NULL REFERENCES airports ON DELETE RESTRICT,
    arrival_airport_id   INTEGER NOT NULL REFERENCES airports ON DELETE RESTRICT,
    UNIQUE (departure_airport_id, arrival_airport_id),
    CHECK (departure_airport_id <> arrival_airport_id)
);

-- flight_number stores only the digits ("101").
-- The full number "AT101" is airline_code + flight_number.
CREATE TABLE flights (
    flight_id      INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    airline_id     INTEGER       NOT NULL REFERENCES airlines ON DELETE RESTRICT,
    route_id       INTEGER       NOT NULL REFERENCES routes ON DELETE RESTRICT,
    flight_number  VARCHAR(4)    NOT NULL CHECK (flight_number ~ '^[1-9][0-9]{0,3}$'),
    departure_time TIMESTAMP     NOT NULL,
    arrival_time   TIMESTAMP     NOT NULL,
    base_price     NUMERIC(10,2) NOT NULL CHECK (base_price > 0),
    status         VARCHAR(10)   NOT NULL DEFAULT 'scheduled'
                   CHECK (status IN ('scheduled', 'completed', 'cancelled')),
    UNIQUE (airline_id, flight_number, departure_time),
    CHECK (arrival_time > departure_time)
);

CREATE TABLE flight_seats (
    seat_id     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    flight_id   INTEGER     NOT NULL REFERENCES flights ON DELETE RESTRICT,
    seat_number VARCHAR(3)  NOT NULL CHECK (seat_number ~ '^[1-9][0-9]?[A-D]$'),
    seat_class  VARCHAR(10) NOT NULL CHECK (seat_class IN ('economy', 'business')),
    UNIQUE (flight_id, seat_number)
);

CREATE TABLE reservations (
    reservation_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id        INTEGER     NOT NULL REFERENCES users ON DELETE RESTRICT,
    flight_id      INTEGER     NOT NULL REFERENCES flights ON DELETE RESTRICT,
    booking_date   TIMESTAMP   NOT NULL DEFAULT LOCALTIMESTAMP,
    status         VARCHAR(10) NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'confirmed', 'cancelled'))
);

CREATE TABLE passengers (
    passenger_id    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    first_name      VARCHAR(50) NOT NULL,
    last_name       VARCHAR(50) NOT NULL,
    passport_number VARCHAR(20) NOT NULL UNIQUE CHECK (passport_number ~ '^[A-Z0-9]{5,20}$'),
    date_of_birth   DATE        NOT NULL CHECK (date_of_birth <= CURRENT_DATE)
);

CREATE TABLE tickets (
    ticket_id      INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reservation_id INTEGER       NOT NULL REFERENCES reservations ON DELETE RESTRICT,
    passenger_id   INTEGER       NOT NULL REFERENCES passengers ON DELETE RESTRICT,
    seat_id        INTEGER       NOT NULL REFERENCES flight_seats ON DELETE RESTRICT,
    price          NUMERIC(10,2) NOT NULL CHECK (price > 0),
    status         VARCHAR(10)   NOT NULL DEFAULT 'reserved'
                   CHECK (status IN ('reserved', 'issued', 'cancelled')),
    UNIQUE (reservation_id, passenger_id)
);

CREATE TABLE payments (
    payment_id     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reservation_id INTEGER       NOT NULL UNIQUE REFERENCES reservations ON DELETE RESTRICT,
    amount         NUMERIC(10,2) NOT NULL CHECK (amount > 0),
    payment_date   TIMESTAMP,
    payment_method VARCHAR(20)   CHECK (payment_method IN ('card', 'cash', 'bank_transfer')),
    status         VARCHAR(10)   NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'paid', 'refunded', 'cancelled')),
    -- Date and method are known only after the customer has paid.
    CHECK (status NOT IN ('paid', 'refunded')
           OR (payment_date IS NOT NULL AND payment_method IS NOT NULL))
);

-- Protection from double booking: one seat can have only one active ticket.
-- Cancelled tickets are not in the index, so the seat can be sold again.
CREATE UNIQUE INDEX unique_active_seat
ON tickets (seat_id)
WHERE status IN ('reserved', 'issued');

-- Indexes for frequent queries (see 08_indexing.sql).
CREATE INDEX idx_flights_route_departure ON flights (route_id, departure_time);
CREATE INDEX idx_reservations_user ON reservations (user_id);
CREATE INDEX idx_reservations_flight ON reservations (flight_id);

-- The only place where the price rule is written: business = base price * 1.5.
CREATE OR REPLACE FUNCTION calculate_ticket_price(base_price NUMERIC, seat_class VARCHAR)
RETURNS NUMERIC
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
               WHEN seat_class = 'business' THEN ROUND(base_price * 1.5, 2)
               ELSE base_price
           END;
$$;

-- A foreign key cannot check that the seat and the reservation
-- belong to the same flight, so a small trigger does it.
CREATE OR REPLACE FUNCTION check_ticket_flight()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF (SELECT flight_id FROM flight_seats WHERE seat_id = NEW.seat_id)
       <> (SELECT flight_id FROM reservations WHERE reservation_id = NEW.reservation_id)
    THEN
        RAISE EXCEPTION 'The seat does not belong to the flight of the reservation';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER ticket_flight_check
BEFORE INSERT OR UPDATE OF seat_id, reservation_id ON tickets
FOR EACH ROW
EXECUTE FUNCTION check_ticket_flight();
