# Airline Reservation System

Final project for the Databases course, American University of Central Asia (AUCA).

## 1. Project Overview

A small web application for booking airline tickets. Customers search for flights,
select seats, book tickets for several passengers and get e-tickets after a
simulated payment. Admins manage airports, airlines, routes and flights and view
reports.

The main part of the project is the PostgreSQL database: constraints,
transactions, row locks and protection from double booking.

## 2. Technologies

- PostgreSQL
- Python 3, Flask, psycopg2 (plain SQL, no ORM)
- HTML, CSS, Jinja2

## 3. Features

Customer:

- registration, login and logout
- flight search by cities, date and number of passengers
- seat map with economy and business prices
- one reservation for up to 9 passengers
- payment simulation and printable e-tickets
- seat change and cancellation

Admin:

- airports, airlines and routes: add, edit, delete unused records
- flights: create with seats, edit, cancel, mark as completed, manage seats
- all reservations
- flight, booking and sales reports
- adding other admins

All times are local times of one time zone, and all prices are in KGS.

## 4. Database Schema

| Table | Description |
| --- | --- |
| `users` | Accounts of customers and admins |
| `airports` | Airports with city, country and IATA code |
| `airlines` | Airlines with a two-character code |
| `routes` | Pairs of departure and arrival airports |
| `flights` | Schedule, base price and status of a flight |
| `flight_seats` | Seats of every flight and their class |
| `reservations` | One order of a user for one flight |
| `passengers` | People who travel |
| `tickets` | One passenger on one seat inside a reservation |
| `payments` | One payment for every reservation |

Views: `flight_details` and `available_seats`.
Function: `calculate_ticket_price` (business = base price * 1.5).
Trigger: `ticket_flight_check` (the seat must belong to the flight of the reservation).

Normalization is explained in [docs/normalization.md](docs/normalization.md).

## 5. ER Diagram

![ER diagram](docs/er_diagram.svg)

The Mermaid source is in [docs/er_diagram.md](docs/er_diagram.md).

## 6. Project Structure

```
app/
  app.py          customer pages, login and registration
  admin.py        admin pages and reports
  booking.py      booking transactions
  db.py           database connection
  templates/      HTML pages
  static/         CSS
sql/              setup and demonstration scripts
docs/             ER diagram, normalization, backup and recovery
backup/           backup and restore scripts
tests/            test of parallel booking
```

## 7. Installation

The commands are for macOS with [Homebrew](https://brew.sh). Run them from the
project folder.

```bash
brew install postgresql@18
brew services start postgresql@18
export PATH="$(brew --prefix postgresql@18)/bin:$PATH"
```

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
```

Open `.env` and set `DB_USER` (the output of `whoami` for Homebrew PostgreSQL)
and any random `SECRET_KEY`.

## 8. Database Setup

Setup scripts, in this order:

```bash
psql -d postgres -f sql/01_create_database.sql
psql -d airline_db -f sql/02_schema.sql -f sql/03_seed.sql -f sql/04_views.sql
```

To reset the data, run only the second command. It deletes all tables and creates
them again. Flight dates are counted from the current day, so reset the data
shortly before a demonstration.

Demonstration scripts, run when needed:

| File | Content |
| --- | --- |
| `05_basic_queries.sql` | 10 basic queries |
| `06_advanced_queries.sql` | 10 advanced queries |
| `07_transactions.sql` | group booking, rollback, cancellation, seat change |
| `08_indexing.sql` | EXPLAIN ANALYZE before and after an index |
| `session_a.sql`, `session_b.sql` | double booking in two sessions |

The scripts can also be opened in the pgAdmin Query Tool.

## 9. Running the Application

```bash
source .venv/bin/activate
python app/app.py
```

Open http://localhost:5001. Port 5000 is not used, because AirPlay occupies it on macOS.

## 10. Demo Accounts

These accounts are created by `sql/03_seed.sql` and are only for local use.

| Role | Email | Password |
| --- | --- | --- |
| Admin | admin@airline.test | admin123 |
| Customer | aibek@example.com | customer123 |
| Customer | aizada@example.com | customer123 |

Registration always creates a customer. New admins are added by an admin on the
Admins page.

## 11. Transaction Demonstration

Double booking is prevented in two steps:

1. `SELECT ... FOR UPDATE` locks the selected seats. A second user waits, and then
   the seats are checked again.
2. The partial unique index `unique_active_seat` allows only one active ticket for
   a seat, even if a program forgets to check it.

Open `sql/session_a.sql` and `sql/session_b.sql` in two pgAdmin tabs or two `psql`
terminals and follow the steps in the comments. The first variant ends with COMMIT,
the second one with ROLLBACK.

`sql/07_transactions.sql` shows group booking, cancellation and seat change. Reset
the data before running it. Two errors in its output are expected and marked in
the file.

The same protection is tested with parallel connections in a separate database:

```bash
createdb airline_test
psql -d airline_test -f sql/02_schema.sql -f sql/03_seed.sql -f sql/04_views.sql
DB_NAME=airline_test python tests/test_concurrency.py
dropdb airline_test
```

## 12. Indexing

| Index | Used for |
| --- | --- |
| `unique_active_seat` | double booking protection and the check of free seats |
| `idx_flights_route_departure` | flight search by route and date |
| `idx_reservations_user` | the My Reservations page |
| `idx_reservations_flight` | reservations of a flight, for example when it is cancelled |

There is no separate index on `tickets(reservation_id)`: the constraint
`UNIQUE (reservation_id, passenger_id)` already has an index that starts with this
column.

`sql/08_indexing.sql` compares execution plans on a temporary table with 200 000
rows. On the small sample tables PostgreSQL usually chooses Seq Scan, because a
table of one page is faster to read directly.

## 13. Backup and Recovery

```bash
./backup/backup.sh
./backup/restore.sh backup/dumps/<file>.dump airline_restore_test
```

The backup is restored into a new database, so the working one is not changed.
Details are in [docs/backup_recovery.md](docs/backup_recovery.md).
