-- Flight data with airline and airport names, used by most pages.
CREATE OR REPLACE VIEW flight_details AS
SELECT
    f.flight_id,
    al.airline_code || f.flight_number AS flight_number,
    al.name AS airline,
    dep.city AS departure_city,
    dep.name AS departure_airport,
    dep.iata_code AS departure_code,
    arr.city AS arrival_city,
    arr.name AS arrival_airport,
    arr.iata_code AS arrival_code,
    f.departure_time,
    f.arrival_time,
    f.base_price,
    f.status
FROM flights f
JOIN airlines al ON al.airline_id = f.airline_id
JOIN routes r ON r.route_id = f.route_id
JOIN airports dep ON dep.airport_id = r.departure_airport_id
JOIN airports arr ON arr.airport_id = r.arrival_airport_id;

-- Seats that can be booked now: the flight is scheduled, it has not departed
-- and the seat has no active ticket.
CREATE OR REPLACE VIEW available_seats AS
SELECT
    s.seat_id,
    s.flight_id,
    s.seat_number,
    s.seat_class,
    calculate_ticket_price(f.base_price, s.seat_class) AS price
FROM flight_seats s
JOIN flights f ON f.flight_id = s.flight_id
WHERE f.status = 'scheduled'
  AND f.departure_time > LOCALTIMESTAMP
  AND NOT EXISTS (
      SELECT 1
      FROM tickets t
      WHERE t.seat_id = s.seat_id
        AND t.status IN ('reserved', 'issued')
  );
