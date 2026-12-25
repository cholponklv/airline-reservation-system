"""Booking operations. Every public function here is one database transaction.

Lock order is always the same: flight, then reservation, then seats.
It reduces the chance of a deadlock between two transactions.
"""

from psycopg2 import errors

from db import transaction

SEATS_TAKEN = "One or more selected seats are no longer available."
TRY_AGAIN = "Another user is changing the same data. Please try again."


class BookingError(Exception):
    """An error with a message that can be shown to the user."""


def create_reservation(user_id, flight_id, passengers):
    """Create one reservation with a ticket for every passenger.

    Every passenger is a dictionary with seat_id, first_name, last_name,
    passport_number and date_of_birth.
    """
    if not passengers:
        raise BookingError("A reservation must have at least one passenger.")

    seat_ids = [passenger["seat_id"] for passenger in passengers]
    if len(set(seat_ids)) != len(seat_ids):
        raise BookingError("Every passenger must have a different seat.")

    passports = [passenger["passport_number"] for passenger in passengers]
    if len(set(passports)) != len(passports):
        raise BookingError("The same passenger cannot be added twice.")

    try:
        with transaction() as cur:
            lock_open_flight(cur, flight_id)
            lock_free_seats(cur, flight_id, seat_ids)

            cur.execute(
                """
                INSERT INTO reservations (user_id, flight_id)
                VALUES (%s, %s)
                RETURNING reservation_id
                """,
                (user_id, flight_id),
            )
            reservation_id = cur.fetchone()["reservation_id"]

            for passenger in passengers:
                passenger_id = get_or_create_passenger(cur, passenger)
                cur.execute(
                    """
                    INSERT INTO tickets (reservation_id, passenger_id, seat_id, price)
                    SELECT %s, %s, s.seat_id, calculate_ticket_price(f.base_price, s.seat_class)
                    FROM flight_seats s
                    JOIN flights f ON f.flight_id = s.flight_id
                    WHERE s.seat_id = %s
                    """,
                    (reservation_id, passenger_id, passenger["seat_id"]),
                )

            cur.execute(
                """
                INSERT INTO payments (reservation_id, amount)
                SELECT reservation_id, SUM(price)
                FROM tickets
                WHERE reservation_id = %s
                GROUP BY reservation_id
                """,
                (reservation_id,),
            )
            return reservation_id
    except errors.UniqueViolation:
        # The partial unique index is the last protection from double booking.
        raise BookingError(SEATS_TAKEN)
    except errors.DeadlockDetected:
        raise BookingError(TRY_AGAIN)


def pay_reservation(reservation_id, user_id, payment_method):
    with transaction() as cur:
        reservation = lock_reservation(cur, reservation_id, user_id)
        if reservation["status"] != "pending":
            raise BookingError("Only a pending reservation can be paid.")

        cur.execute(
            """
            UPDATE payments
            SET status = 'paid', payment_method = %s, payment_date = LOCALTIMESTAMP
            WHERE reservation_id = %s
            """,
            (payment_method, reservation_id),
        )
        cur.execute(
            "UPDATE reservations SET status = 'confirmed' WHERE reservation_id = %s",
            (reservation_id,),
        )
        cur.execute(
            "UPDATE tickets SET status = 'issued' WHERE reservation_id = %s",
            (reservation_id,),
        )


def cancel_reservation(reservation_id, user_id):
    with transaction() as cur:
        reservation = lock_reservation(cur, reservation_id, user_id)
        if reservation["status"] == "cancelled":
            raise BookingError("This reservation is already cancelled.")
        cancel_records(cur, [reservation_id])


def change_seat(ticket_id, new_seat_id, user_id):
    try:
        with transaction() as cur:
            cur.execute("SELECT reservation_id FROM tickets WHERE ticket_id = %s", (ticket_id,))
            row = cur.fetchone()
            if row is None:
                raise BookingError("Ticket not found.")

            reservation = lock_reservation(cur, row["reservation_id"], user_id)
            if reservation["status"] == "cancelled":
                raise BookingError("A cancelled reservation cannot be changed.")

            new_seat = lock_free_seats(cur, reservation["flight_id"], [new_seat_id])[0]
            cur.execute(
                """
                SELECT s.seat_class
                FROM tickets t
                JOIN flight_seats s ON s.seat_id = t.seat_id
                WHERE t.ticket_id = %s
                """,
                (ticket_id,),
            )
            old_class = cur.fetchone()["seat_class"]

            if reservation["status"] == "confirmed":
                # The ticket is paid, so its class and price stay the same.
                if new_seat["seat_class"] != old_class:
                    raise BookingError("A paid ticket can be moved only within the same class.")
                cur.execute(
                    "UPDATE tickets SET seat_id = %s WHERE ticket_id = %s",
                    (new_seat_id, ticket_id),
                )
                return

            cur.execute(
                """
                UPDATE tickets
                SET seat_id = s.seat_id,
                    price = calculate_ticket_price(f.base_price, s.seat_class)
                FROM flight_seats s
                JOIN flights f ON f.flight_id = s.flight_id
                WHERE s.seat_id = %s AND tickets.ticket_id = %s
                """,
                (new_seat_id, ticket_id),
            )
            cur.execute(
                """
                UPDATE payments
                SET amount = (SELECT SUM(price) FROM tickets WHERE reservation_id = %s)
                WHERE reservation_id = %s
                """,
                (reservation["reservation_id"], reservation["reservation_id"]),
            )
    except errors.UniqueViolation:
        raise BookingError(SEATS_TAKEN)


def cancel_flight(flight_id):
    """Cancel a flight together with all its reservations, tickets and payments."""
    with transaction() as cur:
        cur.execute(
            """
            SELECT flight_id
            FROM flights
            WHERE flight_id = %s AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
            FOR UPDATE
            """,
            (flight_id,),
        )
        if cur.fetchone() is None:
            raise BookingError("Only a scheduled future flight can be cancelled.")

        cur.execute("UPDATE flights SET status = 'cancelled' WHERE flight_id = %s", (flight_id,))
        cancel_flight_reservations(cur, flight_id, ["pending", "confirmed"])


def complete_flight(flight_id):
    """Mark a flight as completed. Reservations that were never paid are cancelled."""
    with transaction() as cur:
        cur.execute(
            """
            SELECT flight_id
            FROM flights
            WHERE flight_id = %s AND status = 'scheduled' AND arrival_time <= LOCALTIMESTAMP
            FOR UPDATE
            """,
            (flight_id,),
        )
        if cur.fetchone() is None:
            raise BookingError("Only a scheduled flight that has already arrived can be completed.")

        cur.execute("UPDATE flights SET status = 'completed' WHERE flight_id = %s", (flight_id,))
        cancel_flight_reservations(cur, flight_id, ["pending"])


# Helper functions. They work inside the transaction of the caller.


def lock_open_flight(cur, flight_id):
    """Check that the flight can be booked and protect it from changes.

    FOR SHARE lets other customers book different seats of the same flight,
    but an admin cannot cancel or edit the flight until we finish.
    """
    cur.execute(
        """
        SELECT flight_id
        FROM flights
        WHERE flight_id = %s AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
        FOR SHARE
        """,
        (flight_id,),
    )
    if cur.fetchone() is None:
        raise BookingError("This flight has departed or is not available any more.")


def lock_free_seats(cur, flight_id, seat_ids):
    """Lock the seats and check that all of them are free."""
    cur.execute(
        """
        SELECT seat_id, seat_class
        FROM flight_seats
        WHERE flight_id = %s AND seat_id = ANY(%s)
        ORDER BY seat_id
        FOR UPDATE
        """,
        (flight_id, seat_ids),
    )
    seats = cur.fetchall()
    if len(seats) != len(seat_ids):
        raise BookingError("The selected seats do not belong to this flight.")

    # This must be a separate query after the locks are received. Only then
    # it sees the tickets committed by a transaction we were waiting for.
    cur.execute(
        """
        SELECT ticket_id
        FROM tickets
        WHERE seat_id = ANY(%s) AND status IN ('reserved', 'issued')
        """,
        (seat_ids,),
    )
    if cur.fetchone():
        raise BookingError(SEATS_TAKEN)
    return seats


def lock_reservation(cur, reservation_id, user_id):
    """Lock a reservation of this user on a flight that has not departed."""
    cur.execute(
        "SELECT flight_id FROM reservations WHERE reservation_id = %s AND user_id = %s",
        (reservation_id, user_id),
    )
    row = cur.fetchone()
    if row is None:
        raise BookingError("Reservation not found.")

    lock_open_flight(cur, row["flight_id"])
    cur.execute(
        "SELECT * FROM reservations WHERE reservation_id = %s FOR UPDATE",
        (reservation_id,),
    )
    return cur.fetchone()


def get_or_create_passenger(cur, passenger):
    """Return the ID of a passenger with this passport, adding a new one if needed."""
    cur.execute(
        """
        INSERT INTO passengers (first_name, last_name, passport_number, date_of_birth)
        VALUES (%(first_name)s, %(last_name)s, %(passport_number)s, %(date_of_birth)s)
        ON CONFLICT (passport_number) DO NOTHING
        """,
        passenger,
    )
    cur.execute(
        """
        SELECT passenger_id
        FROM passengers
        WHERE passport_number = %(passport_number)s
          AND LOWER(first_name) = LOWER(%(first_name)s)
          AND LOWER(last_name) = LOWER(%(last_name)s)
          AND date_of_birth = %(date_of_birth)s
        """,
        passenger,
    )
    row = cur.fetchone()
    if row is None:
        raise BookingError(
            f"Passport {passenger['passport_number']} is already registered with another name or date of birth."
        )
    return row["passenger_id"]


def cancel_records(cur, reservation_ids):
    """Cancel reservations and tickets. Paid money is refunded, the history stays."""
    cur.execute(
        "UPDATE reservations SET status = 'cancelled' WHERE reservation_id = ANY(%s)",
        (reservation_ids,),
    )
    cur.execute(
        "UPDATE tickets SET status = 'cancelled' WHERE reservation_id = ANY(%s)",
        (reservation_ids,),
    )
    cur.execute(
        """
        UPDATE payments
        SET status = CASE status WHEN 'paid' THEN 'refunded' ELSE 'cancelled' END
        WHERE reservation_id = ANY(%s) AND status IN ('paid', 'pending')
        """,
        (reservation_ids,),
    )


def cancel_flight_reservations(cur, flight_id, statuses):
    cur.execute(
        """
        SELECT reservation_id
        FROM reservations
        WHERE flight_id = %s AND status = ANY(%s)
        ORDER BY reservation_id
        FOR UPDATE
        """,
        (flight_id, statuses),
    )
    cancel_records(cur, [row["reservation_id"] for row in cur.fetchall()])
