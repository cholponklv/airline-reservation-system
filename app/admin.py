from datetime import datetime
from decimal import Decimal, InvalidOperation

from flask import Blueprint, abort, flash, redirect, render_template, request, session, url_for
from psycopg2 import DataError, errors
from werkzeug.security import generate_password_hash

import booking
from booking import BookingError
from db import execute, fetch_all, fetch_one, transaction

admin_pages = Blueprint("admin", __name__, url_prefix="/admin")


@admin_pages.before_request
def check_admin():
    """Runs before every page of this file, so no admin page is left open."""
    if session.get("role") is None:
        return redirect(url_for("login"))
    if session["role"] != "admin":
        abort(403)


def save(sql, params, message):
    """Execute one change and show its result. Return True if it was saved."""
    try:
        execute(sql, params)
    except errors.UniqueViolation:
        flash("A record with the same data already exists.", "error")
    except (errors.ForeignKeyViolation, errors.RestrictViolation):
        flash("This record is used by other data and cannot be deleted.", "error")
    except (errors.CheckViolation, errors.NotNullViolation, DataError):
        flash("Some fields have incorrect values.", "error")
    else:
        flash(message, "success")
        return True
    return False


# ---------- Airports ----------


@admin_pages.route("/airports", methods=["GET", "POST"])
def airports():
    if request.method == "POST":
        save(
            "INSERT INTO airports (name, city, country, iata_code) VALUES (%s, %s, %s, %s)",
            read_airport_form(),
            "The airport was added.",
        )
        return redirect(url_for("admin.airports"))
    return render_template("admin/airports.html", airports=get_airports(), editing=None)


@admin_pages.route("/airports/<int:airport_id>/edit", methods=["GET", "POST"])
def edit_airport(airport_id):
    airport = fetch_one("SELECT * FROM airports WHERE airport_id = %s", (airport_id,))
    if airport is None:
        abort(404)

    if request.method == "POST":
        name, city, country, iata_code = read_airport_form()
        location_changed = (city, country, iata_code) != (
            airport["city"], airport["country"], airport["iata_code"],
        )
        used_in_route = fetch_one(
            "SELECT 1 FROM routes WHERE departure_airport_id = %s OR arrival_airport_id = %s LIMIT 1",
            (airport_id, airport_id),
        )
        if location_changed and used_in_route:
            flash("This airport is used in routes, so only its name can be changed.", "error")
        elif save(
            "UPDATE airports SET name = %s, city = %s, country = %s, iata_code = %s WHERE airport_id = %s",
            (name, city, country, iata_code, airport_id),
            "The airport was updated.",
        ):
            return redirect(url_for("admin.airports"))
    return render_template("admin/airports.html", airports=get_airports(), editing=airport)


@admin_pages.route("/airports/<int:airport_id>/delete", methods=["POST"])
def delete_airport(airport_id):
    save("DELETE FROM airports WHERE airport_id = %s", (airport_id,), "The airport was deleted.")
    return redirect(url_for("admin.airports"))


def get_airports():
    return fetch_all("SELECT * FROM airports ORDER BY city, name")


def read_airport_form():
    # An empty value becomes NULL, and the NOT NULL constraint rejects it.
    return (
        request.form["name"].strip() or None,
        request.form["city"].strip() or None,
        request.form["country"].strip() or None,
        request.form["iata_code"].strip().upper(),
    )


# ---------- Airlines ----------


@admin_pages.route("/airlines", methods=["GET", "POST"])
def airlines():
    if request.method == "POST":
        save(
            "INSERT INTO airlines (name, airline_code) VALUES (%s, %s)",
            read_airline_form(),
            "The airline was added.",
        )
        return redirect(url_for("admin.airlines"))
    return render_template("admin/airlines.html", airlines=get_airlines(), editing=None)


@admin_pages.route("/airlines/<int:airline_id>/edit", methods=["GET", "POST"])
def edit_airline(airline_id):
    airline = fetch_one("SELECT * FROM airlines WHERE airline_id = %s", (airline_id,))
    if airline is None:
        abort(404)

    if request.method == "POST":
        name, airline_code = read_airline_form()
        used_in_flight = fetch_one(
            "SELECT 1 FROM flights WHERE airline_id = %s LIMIT 1", (airline_id,)
        )
        if airline_code != airline["airline_code"] and used_in_flight:
            flash("This airline has flights, so only its name can be changed.", "error")
        elif save(
            "UPDATE airlines SET name = %s, airline_code = %s WHERE airline_id = %s",
            (name, airline_code, airline_id),
            "The airline was updated.",
        ):
            return redirect(url_for("admin.airlines"))
    return render_template("admin/airlines.html", airlines=get_airlines(), editing=airline)


@admin_pages.route("/airlines/<int:airline_id>/delete", methods=["POST"])
def delete_airline(airline_id):
    save("DELETE FROM airlines WHERE airline_id = %s", (airline_id,), "The airline was deleted.")
    return redirect(url_for("admin.airlines"))


def get_airlines():
    return fetch_all("SELECT * FROM airlines ORDER BY name")


def read_airline_form():
    return request.form["name"].strip() or None, request.form["airline_code"].strip().upper()


# ---------- Routes ----------


@admin_pages.route("/routes", methods=["GET", "POST"])
def routes():
    if request.method == "POST":
        save(
            "INSERT INTO routes (departure_airport_id, arrival_airport_id) VALUES (%s, %s)",
            (request.form["departure_airport_id"], request.form["arrival_airport_id"]),
            "The route was added.",
        )
        return redirect(url_for("admin.routes"))
    return render_template(
        "admin/routes.html", routes=get_routes(), airports=get_airports(), editing=None
    )


@admin_pages.route("/routes/<int:route_id>/edit", methods=["GET", "POST"])
def edit_route(route_id):
    route = fetch_one("SELECT * FROM routes WHERE route_id = %s", (route_id,))
    if route is None:
        abort(404)

    if request.method == "POST":
        if fetch_one("SELECT 1 FROM flights WHERE route_id = %s LIMIT 1", (route_id,)):
            flash("This route has flights and cannot be changed.", "error")
        elif save(
            "UPDATE routes SET departure_airport_id = %s, arrival_airport_id = %s WHERE route_id = %s",
            (request.form["departure_airport_id"], request.form["arrival_airport_id"], route_id),
            "The route was updated.",
        ):
            return redirect(url_for("admin.routes"))
    return render_template(
        "admin/routes.html", routes=get_routes(), airports=get_airports(), editing=route
    )


@admin_pages.route("/routes/<int:route_id>/delete", methods=["POST"])
def delete_route(route_id):
    save("DELETE FROM routes WHERE route_id = %s", (route_id,), "The route was deleted.")
    return redirect(url_for("admin.routes"))


def get_routes():
    return fetch_all(
        """
        SELECT
            r.route_id,
            dep.city || ' (' || dep.iata_code || ')' AS departure,
            arr.city || ' (' || arr.iata_code || ')' AS arrival
        FROM routes r
        JOIN airports dep ON dep.airport_id = r.departure_airport_id
        JOIN airports arr ON arr.airport_id = r.arrival_airport_id
        ORDER BY departure, arrival
        """
    )


# ---------- Flights ----------


@admin_pages.route("/flights")
def flights():
    rows = fetch_all(
        """
        SELECT
            *,
            status = 'scheduled' AND departure_time > LOCALTIMESTAMP AS can_change,
            status = 'scheduled' AND arrival_time <= LOCALTIMESTAMP AS can_complete
        FROM flight_details
        ORDER BY departure_time DESC
        """
    )
    return render_template("admin/flights.html", flights=rows)


def read_flight_form():
    """Read and check the fields used for both creating and editing a flight."""
    try:
        departure_time = datetime.fromisoformat(request.form["departure_time"])
        arrival_time = datetime.fromisoformat(request.form["arrival_time"])
        base_price = Decimal(request.form["base_price"])
    except (ValueError, InvalidOperation):
        raise BookingError("Enter a correct schedule and price.")

    if departure_time <= datetime.now():
        raise BookingError("The departure time must be in the future.")
    if arrival_time <= departure_time:
        raise BookingError("The arrival time must be later than the departure time.")
    if not base_price.is_finite() or not 0 < base_price < 1000000:
        raise BookingError("The base price must be between 0 and 1 000 000 KGS.")

    return {
        "airline_id": request.form["airline_id"],
        "route_id": request.form["route_id"],
        "flight_number": request.form["flight_number"].strip(),
        "departure_time": departure_time,
        "arrival_time": arrival_time,
        "base_price": base_price,
    }


def show_flight_form(flight, title):
    return render_template(
        "admin/flight_form.html",
        flight=flight,
        title=title,
        airlines=get_airlines(),
        routes=get_routes(),
    )


@admin_pages.route("/flights/new", methods=["GET", "POST"])
def new_flight():
    if request.method == "POST":
        try:
            create_flight(read_flight_form(), request.form.get("seat_rows", type=int))
            flash("The flight and its seats were created.", "success")
            return redirect(url_for("admin.flights"))
        except BookingError as error:
            flash(str(error), "error")
        return show_flight_form(request.form, "New flight")
    return show_flight_form({}, "New flight")


def create_flight(flight, seat_rows):
    """Insert a flight and its seats in one transaction. Row 1 is business."""
    if seat_rows is None or not 1 <= seat_rows <= 50:
        raise BookingError("The number of seat rows must be from 1 to 50.")
    try:
        with transaction() as cur:
            cur.execute(
                """
                INSERT INTO flights (airline_id, route_id, flight_number,
                                     departure_time, arrival_time, base_price)
                VALUES (%(airline_id)s, %(route_id)s, %(flight_number)s,
                        %(departure_time)s, %(arrival_time)s, %(base_price)s)
                RETURNING flight_id
                """,
                flight,
            )
            flight_id = cur.fetchone()["flight_id"]
            cur.execute(
                """
                INSERT INTO flight_seats (flight_id, seat_number, seat_class)
                SELECT %s, seat_row || letter,
                       CASE WHEN seat_row = 1 THEN 'business' ELSE 'economy' END
                FROM generate_series(1, %s) AS seat_row
                CROSS JOIN unnest(ARRAY['A', 'B', 'C', 'D']) AS letter
                ORDER BY seat_row, letter
                """,
                (flight_id, seat_rows),
            )
    except errors.UniqueViolation:
        raise BookingError("This flight already exists.")
    except (errors.CheckViolation, errors.ForeignKeyViolation, DataError):
        raise BookingError("Some fields have incorrect values.")


@admin_pages.route("/flights/<int:flight_id>/edit", methods=["GET", "POST"])
def edit_flight(flight_id):
    flight = fetch_one("SELECT * FROM flights WHERE flight_id = %s", (flight_id,))
    if flight is None:
        abort(404)

    if request.method == "POST":
        try:
            update_flight(flight_id, read_flight_form())
            flash("The flight was updated.", "success")
            return redirect(url_for("admin.flights"))
        except BookingError as error:
            flash(str(error), "error")
        return show_flight_form(request.form, "Edit flight")

    # The format of <input type="datetime-local">.
    flight["departure_time"] = flight["departure_time"].strftime("%Y-%m-%dT%H:%M")
    flight["arrival_time"] = flight["arrival_time"].strftime("%Y-%m-%dT%H:%M")
    return show_flight_form(flight, "Edit flight")


def update_flight(flight_id, new):
    try:
        with transaction() as cur:
            cur.execute(
                """
                SELECT airline_id, route_id, flight_number
                FROM flights
                WHERE flight_id = %s AND status = 'scheduled' AND departure_time > LOCALTIMESTAMP
                FOR UPDATE
                """,
                (flight_id,),
            )
            old = cur.fetchone()
            if old is None:
                raise BookingError("Only a scheduled future flight can be edited.")

            # Customers have already booked this airline and route,
            # so after the first reservation only the schedule and price can change.
            cur.execute("SELECT 1 FROM reservations WHERE flight_id = %s LIMIT 1", (flight_id,))
            has_reservations = cur.fetchone() is not None
            flight_changed = any(str(old[field]) != new[field] for field in old)
            if has_reservations and flight_changed:
                raise BookingError(
                    "This flight has reservations. Only its schedule and base price can be changed."
                )

            cur.execute(
                """
                UPDATE flights
                SET airline_id = %(airline_id)s,
                    route_id = %(route_id)s,
                    flight_number = %(flight_number)s,
                    departure_time = %(departure_time)s,
                    arrival_time = %(arrival_time)s,
                    base_price = %(base_price)s
                WHERE flight_id = %(flight_id)s
                """,
                {**new, "flight_id": flight_id},
            )
    except errors.UniqueViolation:
        raise BookingError("This flight already exists.")
    except (errors.CheckViolation, errors.ForeignKeyViolation, DataError):
        raise BookingError("Some fields have incorrect values.")


@admin_pages.route("/flights/<int:flight_id>/cancel", methods=["POST"])
def cancel_flight(flight_id):
    try:
        booking.cancel_flight(flight_id)
        flash("The flight and its reservations were cancelled. Paid money was refunded.", "success")
    except BookingError as error:
        flash(str(error), "error")
    return redirect(url_for("admin.flights"))


@admin_pages.route("/flights/<int:flight_id>/complete", methods=["POST"])
def complete_flight(flight_id):
    try:
        booking.complete_flight(flight_id)
        flash("The flight was marked as completed.", "success")
    except BookingError as error:
        flash(str(error), "error")
    return redirect(url_for("admin.flights"))


# ---------- Seats of a flight ----------


@admin_pages.route("/flights/<int:flight_id>/seats", methods=["GET", "POST"])
def flight_seats(flight_id):
    flight = fetch_one("SELECT * FROM flight_details WHERE flight_id = %s", (flight_id,))
    if flight is None:
        abort(404)

    if request.method == "POST":
        if flight["status"] != "scheduled":
            flash("Seats can be added only to a scheduled flight.", "error")
        else:
            save(
                "INSERT INTO flight_seats (flight_id, seat_number, seat_class) VALUES (%s, %s, %s)",
                (flight_id, request.form["seat_number"].strip().upper(), request.form["seat_class"]),
                "The seat was added.",
            )
        return redirect(url_for("admin.flight_seats", flight_id=flight_id))

    seats = fetch_all(
        """
        SELECT
            s.seat_id,
            s.seat_number,
            s.seat_class,
            COUNT(t.ticket_id) AS all_tickets,
            COUNT(t.ticket_id) FILTER (WHERE t.status <> 'cancelled') AS active_tickets
        FROM flight_seats s
        LEFT JOIN tickets t ON t.seat_id = s.seat_id
        WHERE s.flight_id = %s
        GROUP BY s.seat_id
        ORDER BY LENGTH(s.seat_number), s.seat_number
        """,
        (flight_id,),
    )
    return render_template("admin/flight_seats.html", flight=flight, seats=seats)


@admin_pages.route("/seats/<int:seat_id>/<action>", methods=["POST"])
def change_flight_seat(seat_id, action):
    """Change the class of a seat or delete it. Allowed only if it was never sold."""
    if action not in ("change-class", "delete"):
        abort(404)

    with transaction() as cur:
        # The same lock is used by booking, so the seat cannot be sold meanwhile.
        cur.execute("SELECT flight_id FROM flight_seats WHERE seat_id = %s FOR UPDATE", (seat_id,))
        seat = cur.fetchone()
        if seat is None:
            abort(404)

        cur.execute("SELECT 1 FROM tickets WHERE seat_id = %s LIMIT 1", (seat_id,))
        if cur.fetchone():
            flash("This seat has tickets in the sales history and cannot be changed.", "error")
        elif action == "delete":
            cur.execute("DELETE FROM flight_seats WHERE seat_id = %s", (seat_id,))
            flash("The seat was deleted.", "success")
        else:
            cur.execute(
                """
                UPDATE flight_seats
                SET seat_class = CASE seat_class WHEN 'economy' THEN 'business' ELSE 'economy' END
                WHERE seat_id = %s
                """,
                (seat_id,),
            )
            flash("The seat class was changed.", "success")
    return redirect(url_for("admin.flight_seats", flight_id=seat["flight_id"]))


# ---------- Reservations, reports and admins ----------


def get_booking_report():
    # Tickets are counted in a subquery, so the payment amount is not repeated.
    return fetch_all(
        """
        SELECT
            r.reservation_id,
            u.full_name AS customer,
            d.flight_number,
            d.departure_city,
            d.arrival_city,
            (SELECT COUNT(*) FROM tickets t WHERE t.reservation_id = r.reservation_id) AS passengers,
            p.amount,
            p.status AS payment_status,
            r.status,
            r.booking_date
        FROM reservations r
        JOIN users u ON u.user_id = r.user_id
        JOIN flight_details d ON d.flight_id = r.flight_id
        JOIN payments p ON p.reservation_id = r.reservation_id
        ORDER BY r.booking_date DESC
        """
    )


@admin_pages.route("/reservations")
def reservations():
    return render_template("admin/reservations.html", reservations=get_booking_report())


@admin_pages.route("/reports")
def reports():
    flight_report = fetch_all(
        """
        SELECT
            d.flight_number,
            d.departure_city,
            d.arrival_city,
            d.departure_time,
            d.status,
            COUNT(s.seat_id) AS total_seats,
            COUNT(t.ticket_id) AS booked_seats,
            COUNT(s.seat_id) - COUNT(t.ticket_id) AS available_seats,
            ROUND(COUNT(t.ticket_id) * 100.0 / NULLIF(COUNT(s.seat_id), 0), 1) AS occupancy
        FROM flight_details d
        LEFT JOIN flight_seats s ON s.flight_id = d.flight_id
        LEFT JOIN tickets t ON t.seat_id = s.seat_id AND t.status IN ('reserved', 'issued')
        GROUP BY d.flight_id, d.flight_number, d.departure_city, d.arrival_city,
                 d.departure_time, d.status
        ORDER BY d.departure_time DESC
        """
    )
    # First one row per paid reservation, then the sums by airline.
    # Otherwise a payment for three tickets would be added three times.
    sales_report = fetch_all(
        """
        WITH paid_reservations AS (
            SELECT r.reservation_id, r.flight_id, p.amount, COUNT(t.ticket_id) AS tickets
            FROM reservations r
            JOIN payments p ON p.reservation_id = r.reservation_id
            JOIN tickets t ON t.reservation_id = r.reservation_id
            WHERE p.status = 'paid' AND t.status = 'issued'
            GROUP BY r.reservation_id, p.payment_id
        )
        SELECT
            al.name AS airline,
            COUNT(pr.reservation_id) AS paid_reservations,
            COALESCE(SUM(pr.tickets), 0) AS sold_tickets,
            COALESCE(SUM(pr.amount), 0) AS revenue
        FROM airlines al
        LEFT JOIN flights f ON f.airline_id = al.airline_id
        LEFT JOIN paid_reservations pr ON pr.flight_id = f.flight_id
        GROUP BY al.airline_id
        ORDER BY revenue DESC
        """
    )
    return render_template(
        "admin/reports.html",
        flight_report=flight_report,
        booking_report=get_booking_report(),
        sales_report=sales_report,
    )


@admin_pages.route("/admins", methods=["GET", "POST"])
def admins():
    if request.method == "POST":
        full_name = request.form["full_name"].strip()
        email = request.form["email"].strip().lower()
        password = request.form["password"]
        if not full_name or "@" not in email or len(password) < 8:
            flash("Enter a name, a correct email and a password of at least 8 characters.", "error")
        else:
            save(
                "INSERT INTO users (full_name, email, password_hash, role) VALUES (%s, %s, %s, 'admin')",
                (full_name, email, generate_password_hash(password, method="pbkdf2:sha256")),
                "The admin was added.",
            )
        return redirect(url_for("admin.admins"))

    rows = fetch_all(
        "SELECT full_name, email, created_at FROM users WHERE role = 'admin' ORDER BY created_at"
    )
    return render_template("admin/admins.html", admins=rows)
