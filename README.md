# Concurrency ticketing engine

A MySQL 8.4 submission for two tasks: model a theatre and concurrent seat booking, and list the published shows for a theatre on a local calendar date. The database rejects duplicate sales with a primary key on `(show_id, seat_id)`. The transaction test uses seat-level locks, timed holds, and simulated payment success events.

- [Submission PDF](docs/ticketing-engine-submission.pdf)
- [P1 schema](sql/01_schema.sql) and [sample data](sql/02_seed.sql)
- [P2 theatre and date query](sql/03_theatre_showtimes.sql)
- [Concurrency test](tests/concurrency_check.py)

## Run with MySQL 8.4

Run these commands from the repository root. Use a fresh MySQL instance or a disposable database where `ticketing_assignment` does not yet exist. The scripts and concurrency test use fixed fixture IDs. To repeat the test, use a fresh copy of the fixture.

```sh
mysql -h 127.0.0.1 -u root -p < sql/01_schema.sql
mysql -h 127.0.0.1 -u root -p < sql/02_seed.sql
mysql -h 127.0.0.1 -u root -p < sql/03_theatre_showtimes.sql
```

For theatre 10 on 28 November 2026 in Pune, the query should return show IDs 1001, 1002, and 1003 in that order. Show 1004 starts at the following midnight, show 1005 belongs to another theatre, and show 1006 is cancelled.

To inspect the query plan, add `EXPLAIN ANALYZE` before the listing SELECT and keep the `SET` statements. The sample catalogue is intentionally small.

## Exercise the races

Install the dependency in a virtual environment. Set `MYSQL_USER` and `MYSQL_PASSWORD` for the disposable instance. The optional `MYSQL_HOST` and `MYSQL_PORT` default to `127.0.0.1` and `3306`.

```sh
python -m pip install mysql-connector-python
python tests/concurrency_check.py
```

The default run issues 2,000 hold requests through 32 workers and checks that only one wins the hot seat. It also checks overlapping seat groups, duplicate payment success events, and a race between an expired hold, a late payment, and a replacement hold. Set `TICKET_REQUESTS` and `TICKET_WORKERS` to adjust the workload. The latency includes connection setup and database retries.

The harness tests database transactions directly. See the PDF for the production integration roles of Redis, payment webhooks, and queues.

## Observed verification

On MySQL 8.4.13, the three SQL scripts ran successfully and the P2 query returned the expected show IDs. The query plan scanned the six-row shows fixture and used primary-key lookups for the screen and movie joins.

The sample load run processed 2,000 attempts through 32 workers in 3.84 seconds. Exactly one hold won the hot seat. All concurrency assertions passed. Observed p95 and p99 were 68.6 ms and 95.2 ms for this local test.
