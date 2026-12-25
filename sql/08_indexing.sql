-- INDEXING DEMONSTRATION
-- Run the whole file in one session. The large table is temporary,
-- so the real tables are not changed.

-- 1. All indexes of the project, including those created by
--    PRIMARY KEY and UNIQUE constraints.
SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
ORDER BY tablename, indexname;

-- 2. The real flights table has only 24 rows and fits in one page.
--    PostgreSQL usually chooses Seq Scan here: reading one page is cheaper
--    than reading an index and then the same page.
EXPLAIN ANALYZE
SELECT flight_id, departure_time
FROM flights
WHERE route_id = 1
  AND departure_time >= CURRENT_DATE + 3
  AND departure_time < CURRENT_DATE + 4;

-- 3. A large test table: 200 000 flights on 50 routes during two years.
CREATE TEMP TABLE flights_test AS
SELECT
    n AS flight_id,
    n % 50 + 1 AS route_id,
    TIMESTAMP '2026-01-01' + (n * 37 % 1051200) * INTERVAL '1 minute' AS departure_time,
    5000.00 AS base_price
FROM generate_series(1, 200000) AS n;

ANALYZE flights_test;

-- 4. Search without an index: every row is read (Seq Scan).
EXPLAIN ANALYZE
SELECT flight_id, departure_time
FROM flights_test
WHERE route_id = 7
  AND departure_time >= '2026-06-01'
  AND departure_time < '2026-06-02';

-- 5. The same index as idx_flights_route_departure on the real table.
--    route_id is first because it is compared with "=",
--    departure_time is second because it is a range.
CREATE INDEX idx_flights_test ON flights_test (route_id, departure_time);

ANALYZE flights_test;

-- 6. The same search with the index. Compare the plan, the number of
--    buffers and the execution time with step 4.
EXPLAIN ANALYZE
SELECT flight_id, departure_time
FROM flights_test
WHERE route_id = 7
  AND departure_time >= '2026-06-01'
  AND departure_time < '2026-06-02';

-- 7. The index does not help this query: route_id, its first column,
--    is not in the condition and half of the table is returned.
EXPLAIN ANALYZE
SELECT flight_id, departure_time
FROM flights_test
WHERE departure_time < '2027-01-01';

DROP TABLE flights_test;
