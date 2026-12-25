# Normalization

The schema has 10 tables and is in the Third Normal Form (3NF).

## First Normal Form (1NF)

Every column stores one value, and there are no repeating groups.

A wrong design would store passengers inside the reservation:

| reservation_id | passengers | seats |
| --- | --- | --- |
| 12 | Nurlan Isakov, Gulnara Isakova, Azamat Isakov | 2A, 2B, 1A |

In this project every passenger of a reservation is a separate row in `tickets`.

## Second Normal Form (2NF)

2NF forbids a column that depends only on a part of a composite key.

Every table has a one-column primary key. The tables with composite candidate
keys are also correct. In `flight_seats` the candidate key is
`(flight_id, seat_number)`, and `seat_class` depends on both columns: seat 1A
can be business on one flight and economy on another. Departure time depends
only on `flight_id`, so it is stored in `flights`.

## Third Normal Form (3NF)

3NF forbids a non-key column that depends on another non-key column.

- `flights` stores `airline_id`, but not the airline name.
  The name depends on `airline_id`, so it is stored in `airlines`.
- `flights` stores `route_id`, but not the cities.
  They depend on the airports of the route.
- `flights.flight_number` stores only `101`. The code `AT` depends on the
  airline, so the full number `AT101` is built in the `flight_details` view.
- `tickets` has no `flight_id`. It depends on `reservation_id`, so storing it
  would be a transitive dependency. The trigger `ticket_flight_check` checks
  that the seat and the reservation belong to the same flight.

## Functional dependencies

| Table | Dependencies |
| --- | --- |
| users | user_id → full_name, email, password_hash, role, created_at; email → user_id |
| airports | airport_id → name, city, country, iata_code; iata_code → airport_id |
| airlines | airline_id → name, airline_code; airline_code → airline_id |
| routes | route_id → departure_airport_id, arrival_airport_id; (departure_airport_id, arrival_airport_id) → route_id |
| flights | flight_id → airline_id, route_id, flight_number, departure_time, arrival_time, base_price, status; (airline_id, flight_number, departure_time) → flight_id |
| flight_seats | seat_id → flight_id, seat_number, seat_class; (flight_id, seat_number) → seat_id |
| reservations | reservation_id → user_id, flight_id, booking_date, status |
| passengers | passenger_id → first_name, last_name, passport_number, date_of_birth; passport_number → passenger_id |
| tickets | ticket_id → reservation_id, passenger_id, seat_id, price, status; (reservation_id, passenger_id) → ticket_id |
| payments | payment_id → reservation_id, amount, payment_date, payment_method, status; reservation_id → payment_id |

In every dependency the left side is a candidate key.

`airports.city` and `airports.country` are entered together. The schema does not
treat city → country as a dependency, because cities in different countries can
have the same name.

## Why passengers and users are separate

A user has an account and a password. A passenger has a passport and a seat.
A mother can book tickets for her children, and they do not need accounts.
A user can also book tickets without travelling.

## Why reservations and tickets are separate

A reservation is one order: who made it, when, for which flight and its status.
A ticket is one passenger on one seat with one price. In one table the order
data would be repeated for every passenger.

## One reservation with several passengers

`tickets` connects reservations and passengers (a many-to-many relationship).
Reservation 12 in the sample data:

| reservation_id | passenger | seat | price |
| --- | --- | --- | --- |
| 12 | Nurlan Isakov | 2A | 5000 |
| 12 | Gulnara Isakova | 2B | 5000 |
| 12 | Azamat Isakov | 1A | 7500 |

It has one payment of 17500 KGS.

## How redundancy is minimized

- The number of free seats is not stored. It is counted from active tickets in
  the `available_seats` view, so there is only one source of information.
- `tickets.price` is not a copy of `flights.base_price`. It is the price on the
  day of booking, and it must not change when the admin edits the flight.
- `payments.amount` is the amount of the payment document. While a reservation
  is unpaid, it is updated together with ticket prices in one transaction.
