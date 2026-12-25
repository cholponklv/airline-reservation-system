import os
from datetime import date
from functools import wraps

from flask import Flask, abort, flash, redirect, render_template, request, session, url_for
from psycopg2 import errors
from werkzeug.security import check_password_hash, generate_password_hash

import booking
from admin import admin_pages
from booking import BookingError
from db import execute, fetch_all, fetch_one

MAX_PASSENGERS = 9
PAYMENT_METHODS = ["card", "cash", "bank_transfer"]

app = Flask(__name__)
app.secret_key = os.environ["SECRET_KEY"]
# The browser does not send the session cookie with forms from other websites.
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"
app.register_blueprint(admin_pages)


@app.template_filter("money")
def format_money(value):
    return f"{value:,.2f} KGS"


@app.template_filter("datetime")
def format_datetime(value):
    return value.strftime("%d %b %Y, %H:%M")


def customer_required(view):
    @wraps(view)
    def wrapper(*args, **kwargs):
        if session.get("role") is None:
            flash("Please log in to continue.", "error")
            if request.method == "GET":
                session["next_page"] = request.full_path
            return redirect(url_for("login"))
        if session["role"] != "customer":
            abort(403)
        return view(*args, **kwargs)

    return wrapper


# ---------- Registration and login ----------


@app.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        full_name = request.form["full_name"].strip()
        email = request.form["email"].strip().lower()
        password = request.form["password"]

        if not full_name or "@" not in email:
            flash("Enter your full name and a correct email.", "error")
        elif len(full_name) > 100 or len(email) > 100:
            flash("The name or the email is too long.", "error")
        elif len(password) < 8:
            flash("The password must have at least 8 characters.", "error")
        else:
            try:
                execute(
                    """
                    INSERT INTO users (full_name, email, password_hash, role)
                    VALUES (%s, %s, %s, 'customer')
                    """,
                    (full_name, email, generate_password_hash(password, method="pbkdf2:sha256")),
                )
                flash("Your account was created. Now you can log in.", "success")
                return redirect(url_for("login"))
            except errors.UniqueViolation:
                flash("This email is already registered.", "error")
    return render_template("register.html")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        user = fetch_one(
            "SELECT * FROM users WHERE email = %s",
            (request.form["email"].strip().lower(),),
        )
        if user and check_password_hash(user["password_hash"], request.form["password"]):
            next_page = session.get("next_page")
            session.clear()
            session["user_id"] = user["user_id"]
            session["full_name"] = user["full_name"]
            session["role"] = user["role"]
            if user["role"] == "admin":
                return redirect(url_for("admin.flights"))
            return redirect(next_page or url_for("search"))
        flash("Wrong email or password.", "error")
    return render_template("login.html")


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("search"))


# ---------- Flight search and seats ----------


@app.route("/")
def search():
    cities = fetch_all("SELECT DISTINCT city FROM airports ORDER BY city")
    return render_template(
        "search.html", cities=cities, today=date.today(), max_passengers=MAX_PASSENGERS
    )


@app.route("/flights")
def flights():
    departure_city = request.args.get("from", "")
    arrival_city = request.args.get("to", "")
    passengers = request.args.get("passengers", type=int)
    try:
        departure_date = date.fromisoformat(request.args.get("date", ""))
    except ValueError:
        departure_date = None

    if departure_date is None or passengers is None or not 1 <= passengers <= MAX_PASSENGERS:
        flash("Enter a correct date and number of passengers.", "error")
        return redirect(url_for("search"))

    # Before GROUP BY there is one row for every free seat of a flight,
    # so COUNT gives the number of free seats and MIN gives the lowest price.
    found_flights = fetch_all(
        """
        SELECT
            f.flight_id,
            al.name AS airline,
            al.airline_code || f.flight_number AS flight_number,
            dep.name AS departure_airport,
            dep.iata_code AS departure_code,
            arr.name AS arrival_airport,
            arr.iata_code AS arrival_code,
            f.departure_time,
            f.arrival_time,
            COUNT(s.seat_id) AS available_seats,
            MIN(s.price) AS starting_price
        FROM flights f
        JOIN airlines al ON al.airline_id = f.airline_id
        JOIN routes r ON r.route_id = f.route_id
        JOIN airports dep ON dep.airport_id = r.departure_airport_id
        JOIN airports arr ON arr.airport_id = r.arrival_airport_id
        JOIN available_seats s ON s.flight_id = f.flight_id
        WHERE dep.city = %s
          AND arr.city = %s
          AND f.departure_time >= %s::DATE
          AND f.departure_time < %s::DATE + 1
        GROUP BY f.flight_id, al.airline_id, dep.airport_id, arr.airport_id
        HAVING COUNT(s.seat_id) >= %s
        ORDER BY f.departure_time
        """,
        (departure_city, arrival_city, departure_date, departure_date, passengers),
    )
    return render_template(
        "flights.html",
        flights=found_flights,
        departure_city=departure_city,
        arrival_city=arrival_city,
        departure_date=departure_date,
        passengers=passengers,
    )


def get_flight(flight_id):
    flight = fetch_one("SELECT * FROM flight_details WHERE flight_id = %s", (flight_id,))
    if flight is None:
        abort(404)
    return flight


def get_seats(flight_id):
    """All seats of a flight. Seats from the available_seats view are free."""
    return fetch_all(
        """
        SELECT
            s.seat_id,
            s.seat_number,
            s.seat_class,
            calculate_ticket_price(f.base_price, s.seat_class) AS price,
            a.seat_id IS NOT NULL AS is_available
        FROM flight_seats s
        JOIN flights f ON f.flight_id = s.flight_id
        LEFT JOIN available_seats a ON a.seat_id = s.seat_id
        WHERE s.flight_id = %s
        ORDER BY LENGTH(s.seat_number), s.seat_number
        """,
        (flight_id,),
    )


@app.route("/flights/<int:flight_id>/seats")
@customer_required
def seats(flight_id):
    passengers = request.args.get("passengers", default=1, type=int)
    if not 1 <= passengers <= MAX_PASSENGERS:
        abort(400)
    return render_template(
        "seats.html",
        flight=get_flight(flight_id),
        seats=get_seats(flight_id),
        passengers=passengers,
    )


# ---------- Booking ----------


def get_selected_seats(flight_id, seat_ids):
    return [seat for seat in get_seats(flight_id) if seat["seat_id"] in seat_ids]


def read_passengers(selected_seats):
    """Read the passenger form. Field names end with the seat ID."""
    passengers = []
    for seat in selected_seats:
        seat_id = seat["seat_id"]
        passengers.append(
            {
                "seat_id": seat_id,
                "first_name": request.form.get(f"first_name_{seat_id}", "").strip(),
                "last_name": request.form.get(f"last_name_{seat_id}", "").strip(),
                "passport_number": request.form.get(f"passport_number_{seat_id}", "").strip().upper(),
                "date_of_birth": request.form.get(f"date_of_birth_{seat_id}", ""),
            }
        )
    return passengers


def check_passengers(passengers):
    """Return an error message or None if all passengers are correct."""
    for passenger in passengers:
        if not passenger["first_name"] or not passenger["last_name"]:
            return "Enter the first name and the last name of every passenger."
        if len(passenger["first_name"]) > 50 or len(passenger["last_name"]) > 50:
            return "A passenger name is too long."
        passport = passenger["passport_number"]
        if not (passport.isascii() and passport.isalnum() and 5 <= len(passport) <= 20):
            return "A passport number must have 5-20 letters and digits."
        try:
            if date.fromisoformat(passenger["date_of_birth"]) > date.today():
                return "The date of birth cannot be in the future."
        except ValueError:
            return "Enter a correct date of birth."
    return None


@app.route("/flights/<int:flight_id>/passengers")
@customer_required
def passenger_form(flight_id):
    seat_ids = request.args.getlist("seat", type=int)
    passengers = request.args.get("passengers", type=int)
    selected_seats = get_selected_seats(flight_id, seat_ids)

    if not selected_seats or len(selected_seats) != passengers:
        flash("Select one seat for every passenger.", "error")
        return redirect(url_for("seats", flight_id=flight_id, passengers=passengers or 1))
    return render_template(
        "booking.html", flight=get_flight(flight_id), seats=selected_seats, form={}
    )


@app.route("/flights/<int:flight_id>/review", methods=["POST"])
@customer_required
def review(flight_id):
    selected_seats = get_selected_seats(flight_id, request.form.getlist("seat", type=int))
    if not selected_seats:
        abort(400)
    passengers = read_passengers(selected_seats)
    error = check_passengers(passengers)

    # "Edit passengers" on the review page sends the same data back to the form.
    if error or "edit" in request.form:
        if error:
            flash(error, "error")
        return render_template(
            "booking.html", flight=get_flight(flight_id), seats=selected_seats, form=request.form
        )
    return render_template(
        "review.html",
        flight=get_flight(flight_id),
        rows=list(zip(selected_seats, passengers)),
        total=sum(seat["price"] for seat in selected_seats),
    )


@app.route("/flights/<int:flight_id>/book", methods=["POST"])
@customer_required
def book(flight_id):
    selected_seats = get_selected_seats(flight_id, request.form.getlist("seat", type=int))
    passengers = read_passengers(selected_seats)
    error = check_passengers(passengers)
    if error:
        flash(error, "error")
        return redirect(url_for("seats", flight_id=flight_id))

    try:
        reservation_id = booking.create_reservation(session["user_id"], flight_id, passengers)
    except BookingError as error:
        flash(str(error), "error")
        return redirect(url_for("seats", flight_id=flight_id, passengers=len(passengers) or 1))
    flash("The reservation was created. Confirm the payment to get e-tickets.", "success")
    return redirect(url_for("reservation", reservation_id=reservation_id))


# ---------- Reservations of the customer ----------


@app.route("/reservations")
@customer_required
def reservations():
    rows = fetch_all(
        """
        SELECT
            r.reservation_id,
            r.booking_date,
            r.status,
            d.flight_number,
            d.departure_city,
            d.arrival_city,
            d.departure_time,
            p.amount,
            p.status AS payment_status,
            (SELECT COUNT(*) FROM tickets t WHERE t.reservation_id = r.reservation_id) AS passengers
        FROM reservations r
        JOIN flight_details d ON d.flight_id = r.flight_id
        JOIN payments p ON p.reservation_id = r.reservation_id
        WHERE r.user_id = %s
        ORDER BY r.booking_date DESC
        """,
        (session["user_id"],),
    )
    return render_template("reservations.html", reservations=rows)


@app.route("/reservations/<int:reservation_id>")
def reservation(reservation_id):
    if "user_id" not in session:
        return redirect(url_for("login"))

    row = fetch_one(
        """
        SELECT
            r.*,
            u.full_name,
            p.amount,
            p.status AS payment_status,
            p.payment_method,
            p.payment_date,
            f.status = 'scheduled' AND f.departure_time > LOCALTIMESTAMP AS can_change
        FROM reservations r
        JOIN users u ON u.user_id = r.user_id
        JOIN payments p ON p.reservation_id = r.reservation_id
        JOIN flights f ON f.flight_id = r.flight_id
        WHERE r.reservation_id = %s
        """,
        (reservation_id,),
    )
    # The owner and the admin can see a reservation. For others it does not exist.
    if row is None or (session["role"] != "admin" and row["user_id"] != session["user_id"]):
        abort(404)

    tickets = fetch_all(
        """
        SELECT
            t.ticket_id,
            t.price,
            t.status,
            s.seat_number,
            s.seat_class,
            p.first_name,
            p.last_name,
            p.passport_number
        FROM tickets t
        JOIN flight_seats s ON s.seat_id = t.seat_id
        JOIN passengers p ON p.passenger_id = t.passenger_id
        WHERE t.reservation_id = %s
        ORDER BY LENGTH(s.seat_number), s.seat_number
        """,
        (reservation_id,),
    )
    return render_template(
        "reservation.html",
        reservation=row,
        tickets=tickets,
        flight=get_flight(row["flight_id"]),
        payment_methods=PAYMENT_METHODS,
    )


@app.route("/reservations/<int:reservation_id>/pay", methods=["POST"])
@customer_required
def pay(reservation_id):
    payment_method = request.form.get("payment_method")
    if payment_method not in PAYMENT_METHODS:
        abort(400)
    try:
        booking.pay_reservation(reservation_id, session["user_id"], payment_method)
        flash("The payment is confirmed. Your e-tickets are ready.", "success")
    except BookingError as error:
        flash(str(error), "error")
    return redirect(url_for("reservation", reservation_id=reservation_id))


@app.route("/reservations/<int:reservation_id>/cancel", methods=["POST"])
@customer_required
def cancel(reservation_id):
    try:
        booking.cancel_reservation(reservation_id, session["user_id"])
        flash("The reservation was cancelled.", "success")
    except BookingError as error:
        flash(str(error), "error")
    return redirect(url_for("reservation", reservation_id=reservation_id))


def get_own_ticket(ticket_id):
    ticket = fetch_one(
        """
        SELECT
            t.*,
            r.flight_id,
            s.seat_number,
            s.seat_class,
            p.first_name,
            p.last_name,
            pay.status AS payment_status
        FROM tickets t
        JOIN reservations r ON r.reservation_id = t.reservation_id
        JOIN flight_seats s ON s.seat_id = t.seat_id
        JOIN passengers p ON p.passenger_id = t.passenger_id
        JOIN payments pay ON pay.reservation_id = t.reservation_id
        WHERE t.ticket_id = %s AND r.user_id = %s
        """,
        (ticket_id, session["user_id"]),
    )
    if ticket is None:
        abort(404)
    return ticket


@app.route("/tickets/<int:ticket_id>")
@customer_required
def ticket(ticket_id):
    row = get_own_ticket(ticket_id)
    if row["status"] != "issued":
        flash("An e-ticket is available only for a paid reservation.", "error")
        return redirect(url_for("reservation", reservation_id=row["reservation_id"]))
    return render_template("ticket.html", ticket=row, flight=get_flight(row["flight_id"]))


@app.route("/tickets/<int:ticket_id>/change-seat", methods=["GET", "POST"])
@customer_required
def change_seat(ticket_id):
    row = get_own_ticket(ticket_id)
    if request.method == "POST":
        try:
            booking.change_seat(ticket_id, request.form.get("seat", type=int), session["user_id"])
            flash("The seat was changed.", "success")
            return redirect(url_for("reservation", reservation_id=row["reservation_id"]))
        except BookingError as error:
            flash(str(error), "error")
            return redirect(url_for("change_seat", ticket_id=ticket_id))

    seats = get_seats(row["flight_id"])
    if row["status"] == "issued":
        # A paid ticket can be moved only within the same class.
        for seat in seats:
            if seat["seat_class"] != row["seat_class"]:
                seat["is_available"] = False
    return render_template(
        "change_seat.html", ticket=row, seats=seats, flight=get_flight(row["flight_id"])
    )


@app.errorhandler(400)
@app.errorhandler(403)
@app.errorhandler(404)
def show_error(error):
    return render_template("error.html", error=error), error.code


if __name__ == "__main__":
    # Port 5000 is used by AirPlay on macOS.
    app.run(port=5001)
