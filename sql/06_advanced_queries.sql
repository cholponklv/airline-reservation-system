-- ADVANCED QUERIES

-- 1. Find available flights for a given number of passengers (here: 3).
SELECT
    d.flight_number,
    d.departure_city,
    d.arrival_city,
    d.departure_time,
    COUNT(*) AS available_seats,
    MIN(s.price) AS starting_price
FROM flight_details d
JOIN available_seats s ON s.flight_id = d.flight_id
GROUP BY d.flight_id, d.flight_number, d.departure_city, d.arrival_city, d.departure_time
HAVING COUNT(*) >= 3
ORDER BY d.departure_time;

-- 2. Show available seats for a selected flight (written without the view).
SELECT s.seat_number, s.seat_class
FROM flight_seats s
LEFT JOIN tickets t ON t.seat_id = s.seat_id AND t.status IN ('reserved', 'issued')
WHERE s.flight_id = 4
  AND t.ticket_id IS NULL
ORDER BY s.seat_number;

-- 3. Calculate total revenue by airline.
-- Payments are not joined with tickets here, so no payment is counted twice.
SELECT al.name AS airline, COALESCE(SUM(p.amount), 0) AS revenue
FROM airlines al
LEFT JOIN flights f ON f.airline_id = al.airline_id
LEFT JOIN reservations r ON r.flight_id = f.flight_id
LEFT JOIN payments p ON p.reservation_id = r.reservation_id AND p.status = 'paid'
GROUP BY al.airline_id, al.name
ORDER BY revenue DESC;

-- 4. Calculate revenue by month.
SELECT
    TO_CHAR(DATE_TRUNC('month', payment_date), 'YYYY-MM') AS month,
    COUNT(*) AS paid_reservations,
    SUM(amount) AS revenue
FROM payments
WHERE status = 'paid'
GROUP BY DATE_TRUNC('month', payment_date)
ORDER BY month;

-- 5. Find the most popular routes by the number of sold tickets.
SELECT
    dep.city AS departure_city,
    arr.city AS arrival_city,
    COUNT(t.ticket_id) AS sold_tickets
FROM tickets t
JOIN reservations res ON res.reservation_id = t.reservation_id
JOIN flights f ON f.flight_id = res.flight_id
JOIN routes r ON r.route_id = f.route_id
JOIN airports dep ON dep.airport_id = r.departure_airport_id
JOIN airports arr ON arr.airport_id = r.arrival_airport_id
WHERE t.status = 'issued'
GROUP BY r.route_id, dep.city, arr.city
ORDER BY sold_tickets DESC
LIMIT 5;

-- 6. Calculate seat occupancy percentage for each flight.
-- COUNT(t.ticket_id) ignores the NULLs that LEFT JOIN creates for free seats.
SELECT
    d.flight_number,
    d.departure_time,
    COUNT(s.seat_id) AS total_seats,
    COUNT(t.ticket_id) AS booked_seats,
    ROUND(COUNT(t.ticket_id) * 100.0 / COUNT(s.seat_id), 1) AS occupancy_percent
FROM flight_details d
JOIN flight_seats s ON s.flight_id = d.flight_id
LEFT JOIN tickets t ON t.seat_id = s.seat_id AND t.status IN ('reserved', 'issued')
GROUP BY d.flight_id, d.flight_number, d.departure_time
ORDER BY occupancy_percent DESC, d.departure_time;

-- 7. Find customers with the highest total spending.
SELECT u.full_name, COUNT(*) AS paid_reservations, SUM(p.amount) AS total_spent
FROM users u
JOIN reservations r ON r.user_id = u.user_id
JOIN payments p ON p.reservation_id = r.reservation_id
WHERE p.status = 'paid'
GROUP BY u.user_id, u.full_name
ORDER BY total_spent DESC
LIMIT 3;

-- 8. Show reservation details with all passengers and tickets.
-- The window function calculates the total without hiding separate tickets.
SELECT
    r.reservation_id,
    u.full_name AS booked_by,
    d.flight_number,
    p.first_name || ' ' || p.last_name AS passenger,
    s.seat_number,
    s.seat_class,
    t.price,
    SUM(t.price) OVER (PARTITION BY r.reservation_id) AS reservation_total,
    CASE pay.status
        WHEN 'paid' THEN 'E-tickets are ready'
        WHEN 'pending' THEN 'Waiting for payment'
        ELSE 'Not active'
    END AS payment_note
FROM reservations r
JOIN users u ON u.user_id = r.user_id
JOIN flight_details d ON d.flight_id = r.flight_id
JOIN tickets t ON t.reservation_id = r.reservation_id
JOIN passengers p ON p.passenger_id = t.passenger_id
JOIN flight_seats s ON s.seat_id = t.seat_id
JOIN payments pay ON pay.reservation_id = r.reservation_id
WHERE r.reservation_id IN (11, 12, 14)
ORDER BY r.reservation_id, s.seat_number;

-- 9. Find flights with prices above the average price.
SELECT
    flight_number,
    base_price,
    (SELECT ROUND(AVG(base_price), 2) FROM flights) AS average_price
FROM flights
WHERE base_price > (SELECT AVG(base_price) FROM flights)
ORDER BY base_price DESC;

-- 10. Rank airlines by revenue.
WITH airline_revenue AS (
    SELECT f.airline_id, SUM(p.amount) AS revenue
    FROM payments p
    JOIN reservations r ON r.reservation_id = p.reservation_id
    JOIN flights f ON f.flight_id = r.flight_id
    WHERE p.status = 'paid'
    GROUP BY f.airline_id
)
SELECT
    RANK() OVER (ORDER BY COALESCE(ar.revenue, 0) DESC) AS place,
    al.name AS airline,
    COALESCE(ar.revenue, 0) AS revenue
FROM airlines al
LEFT JOIN airline_revenue ar ON ar.airline_id = al.airline_id
ORDER BY place;
