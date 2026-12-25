"""Checks double booking protection with real parallel PostgreSQL connections.

Run it only on a freshly prepared test database:
    DB_NAME=airline_test python tests/test_concurrency.py
"""

import os
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent / "app"))

from booking import SEATS_TAKEN, BookingError, create_reservation
from db import fetch_all, fetch_one, transaction

if "test" not in os.environ["DB_NAME"]:
    sys.exit("Use a separate test database, for example DB_NAME=airline_test")


def passenger(seat_id, number):
    return {
        "seat_id": seat_id,
        "first_name": "Test",
        "last_name": "Passenger",
        "passport_number": f"RACE{number:05}",
        "date_of_birth": "1990-01-01",
    }


def get_seat_id(flight_id, seat_number):
    return fetch_one(
        "SELECT seat_id FROM flight_seats WHERE flight_id = %s AND seat_number = %s",
        (flight_id, seat_number),
    )["seat_id"]


def active_ticket_owners(seat_id):
    rows = fetch_all(
        """
        SELECT r.user_id
        FROM tickets t
        JOIN reservations r ON r.reservation_id = t.reservation_id
        WHERE t.seat_id = %s AND t.status IN ('reserved', 'issued')
        """,
        (seat_id,),
    )
    return [row["user_id"] for row in rows]


def try_to_book(user_id, flight_id, seat_id, results):
    try:
        create_reservation(user_id, flight_id, [passenger(seat_id, user_id)])
        results.append("booked")
    except BookingError as error:
        results.append(str(error))


def second_user_waits(flight_id, first_user_commits):
    """User 2 holds the last seat while user 3 tries to book it."""
    seat_id = get_seat_id(flight_id, "5D")
    results = []
    second = threading.Thread(target=try_to_book, args=(3, flight_id, seat_id, results))

    try:
        with transaction() as cur:
            cur.execute("SELECT 1 FROM flight_seats WHERE seat_id = %s FOR UPDATE", (seat_id,))
            cur.execute(
                "INSERT INTO reservations (user_id, flight_id) VALUES (2, %s) RETURNING reservation_id",
                (flight_id,),
            )
            cur.execute(
                "INSERT INTO tickets (reservation_id, passenger_id, seat_id, price) VALUES (%s, 20, %s, 3500)",
                (cur.fetchone()["reservation_id"], seat_id),
            )
            second.start()
            time.sleep(1)
            assert second.is_alive(), "The second user must wait for the lock"
            if not first_user_commits:
                raise InterruptedError
    except InterruptedError:
        pass

    second.join()
    return results[0], active_ticket_owners(seat_id)


# 1. The first transaction commits, the second user is rejected.
result, owners = second_user_waits(flight_id=1, first_user_commits=True)
assert (result, owners) == (SEATS_TAKEN, [2]), (result, owners)
print("OK: first user committed, second user was rejected")

# 2. The first transaction rolls back, the second user gets the seat.
result, owners = second_user_waits(flight_id=2, first_user_commits=False)
assert (result, owners) == ("booked", [3]), (result, owners)
print("OK: first user rolled back, second user booked the seat")

# 3. Six customers try to book the same seat at the same moment.
seat_id = get_seat_id(6, "4A")
results = []
threads = [
    threading.Thread(target=try_to_book, args=(user_id, 6, seat_id, results))
    for user_id in range(2, 8)
]
for thread in threads:
    thread.start()
for thread in threads:
    thread.join()
assert results.count("booked") == 1 and results.count(SEATS_TAKEN) == 5, results
assert len(active_ticket_owners(seat_id)) == 1
print("OK: six parallel attempts, one ticket")
