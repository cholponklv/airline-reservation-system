# ER Diagram

The same diagram as an image: [er_diagram.svg](er_diagram.svg).

```mermaid
erDiagram
    users ||--o{ reservations : makes
    airports ||--o{ routes : "is departure of"
    airports ||--o{ routes : "is arrival of"
    airlines ||--o{ flights : operates
    routes ||--o{ flights : "is used by"
    flights ||--o{ flight_seats : has
    flights ||--o{ reservations : "is booked in"
    reservations ||--|{ tickets : contains
    reservations ||--|| payments : "is paid by"
    passengers ||--o{ tickets : "travels with"
    flight_seats ||--o{ tickets : "is sold in"

    users {
        integer user_id PK
        varchar(100) full_name
        varchar(100) email UK
        varchar(255) password_hash
        varchar(10) role
        timestamp created_at
    }
    airports {
        integer airport_id PK
        varchar(100) name
        varchar(50) city
        varchar(50) country
        char(3) iata_code UK
    }
    airlines {
        integer airline_id PK
        varchar(100) name
        char(2) airline_code UK
    }
    routes {
        integer route_id PK
        integer departure_airport_id FK
        integer arrival_airport_id FK
    }
    flights {
        integer flight_id PK
        integer airline_id FK
        integer route_id FK
        varchar(4) flight_number
        timestamp departure_time
        timestamp arrival_time
        numeric(10-2) base_price
        varchar(10) status
    }
    flight_seats {
        integer seat_id PK
        integer flight_id FK
        varchar(3) seat_number
        varchar(10) seat_class
    }
    reservations {
        integer reservation_id PK
        integer user_id FK
        integer flight_id FK
        timestamp booking_date
        varchar(10) status
    }
    passengers {
        integer passenger_id PK
        varchar(50) first_name
        varchar(50) last_name
        varchar(20) passport_number UK
        date date_of_birth
    }
    tickets {
        integer ticket_id PK
        integer reservation_id FK
        integer passenger_id FK
        integer seat_id FK
        numeric(10-2) price
        varchar(10) status
    }
    payments {
        integer payment_id PK
        integer reservation_id FK, UK
        numeric(10-2) amount
        timestamp payment_date
        varchar(20) payment_method
        varchar(10) status
    }
```

`numeric(10-2)` means `NUMERIC(10,2)`: Mermaid does not allow a comma in a type.

Unique constraints on several columns are not shown on the diagram:

| Table | Unique columns |
| --- | --- |
| routes | departure_airport_id, arrival_airport_id |
| flights | airline_id, flight_number, departure_time |
| flight_seats | flight_id, seat_number |
| tickets | reservation_id, passenger_id |
| tickets | seat_id, only for active tickets (`unique_active_seat`) |

A reservation always has at least one ticket and exactly one payment, because
the application creates all of them in one transaction.
