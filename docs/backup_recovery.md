# Backup and Recovery

## What is backed up

`pg_dump` saves the whole `airline_db` database: tables, data, constraints,
indexes, views, the function and the trigger. The custom format is compressed
and is restored with `pg_restore`.

Database roles are not included, because they belong to the PostgreSQL server
and not to one database.

## Create a backup

```bash
./backup/backup.sh
```

The file is saved as `backup/dumps/airline_db_<date>_<time>.dump`.
Dumps are ignored by Git.

If you see `server version mismatch`, your `pg_dump` is older than the server.
Add the correct version to PATH:

```bash
export PATH="$(brew --prefix postgresql@18)/bin:$PATH"
```

## Restore a backup

```bash
./backup/restore.sh backup/dumps/<file>.dump airline_restore_test
```

The script creates a new database. If a database with this name already exists,
it stops with an error, so the working database cannot be overwritten.

After a real failure, restore into a new database, verify it and change
`DB_NAME` in `.env`.

## Suggested frequency

| Backup | When | Keep |
| --- | --- | --- |
| Daily | every night | 7 days |
| Weekly | every Sunday | 4 weeks |
| Manual | before a schema change | until the change is verified |

At least one copy should be stored on another computer or disk. With a daily
backup, up to one day of data can be lost. A real airline would also use
continuous WAL archiving.

## Verify restored data

Run the same query in both databases and compare the results:

```sql
SELECT
    (SELECT COUNT(*) FROM users) AS users,
    (SELECT COUNT(*) FROM flights) AS flights,
    (SELECT COUNT(*) FROM flight_seats) AS seats,
    (SELECT COUNT(*) FROM reservations) AS reservations,
    (SELECT COUNT(*) FROM passengers) AS passengers,
    (SELECT COUNT(*) FROM tickets) AS tickets,
    (SELECT COUNT(*) FROM payments) AS payments,
    (SELECT SUM(amount) FROM payments WHERE status = 'paid') AS revenue;
```

Check that the double booking index was restored:

```sql
SELECT indexdef FROM pg_indexes WHERE indexname = 'unique_active_seat';
```

Delete the test database when it is not needed:

```bash
dropdb airline_restore_test
```

## Database roles

The backup is made with `--no-owner`, so all restored objects belong to the user
who runs `restore.sh`. The project does not need any special roles.

If the application uses a separate role, create it again on the new server:

```sql
CREATE ROLE airline_app LOGIN;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO airline_app;
```

Set its password with `\password airline_app` in psql. All roles of a server can
be saved with `pg_dumpall --globals-only`, but this file contains password
hashes and must not be added to Git.
