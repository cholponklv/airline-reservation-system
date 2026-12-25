-- BASIC QUERIES

-- 1. Show all airports.
SELECT airport_id, name, city, country, iata_code
FROM airports
ORDER BY city, name;

-- 2. Show all airlines.
SELECT airline_id, name, airline_code
FROM airlines
ORDER BY name;

-- 3. Show scheduled flights.
SELECT flight_id, airline_id, flight_number, departure_time, arrival_time
FROM flights
WHERE status = 'scheduled'
ORDER BY departure_time;

-- 4. Find flights by departure city.
SELECT f.flight_id, f.flight_number, a.city AS departure_city, f.departure_time
FROM flights f
JOIN routes r ON r.route_id = f.route_id
JOIN airports a ON a.airport_id = r.departure_airport_id
WHERE a.city = 'Bishkek'
ORDER BY f.departure_time;

-- 5. Find flights by destination city.
SELECT f.flight_id, f.flight_number, a.city AS destination_city, f.departure_time
FROM flights f
JOIN routes r ON r.route_id = f.route_id
JOIN airports a ON a.airport_id = r.arrival_airport_id
WHERE a.city = 'Moscow'
ORDER BY f.departure_time;

-- 6. Find flights on a specific date (here: three days from today).
SELECT flight_id, flight_number, departure_time, status
FROM flights
WHERE departure_time >= CURRENT_DATE + 3
  AND departure_time < CURRENT_DATE + 4
ORDER BY departure_time;

-- 7. Show reservations of a specific customer.
SELECT r.reservation_id, r.flight_id, r.booking_date, r.status
FROM reservations r
JOIN users u ON u.user_id = r.user_id
WHERE u.email = 'aibek@example.com'
ORDER BY r.booking_date DESC;

-- 8. Show passengers of a reservation.
SELECT p.first_name, p.last_name, p.passport_number, p.date_of_birth
FROM tickets t
JOIN passengers p ON p.passenger_id = t.passenger_id
WHERE t.reservation_id = 12
ORDER BY p.last_name, p.first_name;

-- 9. Show paid payments.
SELECT payment_id, reservation_id, amount, payment_method, payment_date
FROM payments
WHERE status = 'paid'
ORDER BY payment_date;

-- 10. Show flights ordered by price.
SELECT flight_id, flight_number, base_price
FROM flights
ORDER BY base_price DESC, flight_id;
