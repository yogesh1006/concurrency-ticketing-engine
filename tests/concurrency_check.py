import os
import random
import time
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import mysql.connector

SHOW = 1001
CONFIG = {
    "host": os.getenv("MYSQL_HOST", "127.0.0.1"),
    "port": int(os.getenv("MYSQL_PORT", "3306")),
    "user": os.getenv("MYSQL_USER", "root"),
    "password": os.getenv("MYSQL_PASSWORD", ""),
    "database": "ticketing_assignment",
}


def transact(operation):
    for retry in range(4):
        conn = mysql.connector.connect(**CONFIG)
        cur = conn.cursor()
        try:
            conn.start_transaction(isolation_level="READ COMMITTED")
            result = operation(cur)
            conn.commit()
            return result
        except mysql.connector.Error as error:
            conn.rollback()
            if error.errno not in (1205, 1213) or retry == 3:
                raise
        finally:
            cur.close()
            conn.close()
        time.sleep(random.uniform(0.01, 0.03) * (retry + 1))


def one(cur, sql, params=()):
    cur.execute(sql, params)
    return cur.fetchone()


def lock_seats(cur, ids):
    rows = []
    for seat in sorted(ids):
        cur.execute(
            "SELECT price_minor, active_hold_no FROM show_seats "
            "WHERE show_id=%s AND seat_id=%s FOR UPDATE",
            (SHOW, seat),
        )
        rows.append((seat, cur.fetchone()))
    return rows


def create_hold(number, ids, ttl=300):
    if not ids or len(ids) != len(set(ids)):
        raise ValueError("Provide distinct seat IDs")

    def operation(cur):
        rows = lock_seats(cur, ids)
        now, = one(cur, "SELECT UTC_TIMESTAMP(6)")
        for seat, row in rows:
            if row is None or one(
                cur, "SELECT 1 FROM seat_sales WHERE show_id=%s AND seat_id=%s",
                (SHOW, seat),
            ):
                return False
            if row[1] is not None and one(
                cur, "SELECT 1 FROM holds WHERE show_id=%s AND hold_no=%s "
                "AND expires_at_utc > %s", (SHOW, row[1], now),
            ):
                return False
        cur.execute(
            "INSERT INTO holds VALUES (%s,%s,1,TIMESTAMPADD(SECOND,%s,%s))",
            (SHOW, number, ttl, now),
        )
        for seat, (price, _) in rows:
            cur.execute("INSERT INTO hold_seats VALUES (%s,%s,%s,%s)",
                        (SHOW, number, seat, price))
            cur.execute("UPDATE show_seats SET active_hold_no=%s "
                        "WHERE show_id=%s AND seat_id=%s", (number, SHOW, seat))
        return True

    return transact(operation)


def held_seats(cur, number):
    cur.execute("SELECT seat_id FROM hold_seats WHERE show_id=%s AND hold_no=%s",
                (SHOW, number))
    return [seat for (seat,) in cur.fetchall()]


def expire(number):
    def operation(cur):
        lock_seats(cur, held_seats(cur, number))
        cur.execute(
            "UPDATE show_seats ss JOIN holds h ON h.show_id=ss.show_id "
            "AND h.hold_no=ss.active_hold_no SET ss.active_hold_no=NULL "
            "WHERE h.show_id=%s AND h.hold_no=%s "
            "AND h.expires_at_utc <= UTC_TIMESTAMP(6)", (SHOW, number),
        )
    return transact(operation)


def start_payment(number, payment_id):
    def operation(cur):
        total, = one(cur, "SELECT SUM(quoted_price_minor) FROM hold_seats "
                     "WHERE show_id=%s AND hold_no=%s", (SHOW, number))
        cur.execute(
            "INSERT INTO payment_attempts VALUES "
            "('mock',%s,%s,%s,%s,'INR','PENDING')",
            (payment_id, SHOW, number, total),
        )
    transact(operation)


def payment_succeeded(payment_id, event_id, amount):
    def operation(cur):
        number, = one(cur, "SELECT hold_no FROM payment_attempts "
                      "WHERE provider='mock' AND provider_payment_id=%s "
                      "AND show_id=%s", (payment_id, SHOW))
        rows = lock_seats(cur, held_seats(cur, number))
        expected, status = one(
            cur, "SELECT amount_minor,status FROM payment_attempts "
            "WHERE provider='mock' AND provider_payment_id=%s FOR UPDATE",
            (payment_id,),
        )
        if amount != expected:
            raise ValueError("Payment amount mismatch")
        if one(cur, "SELECT 1 FROM payment_events "
               "WHERE provider='mock' AND event_id=%s", (event_id,)):
            return status
        cur.execute("INSERT INTO payment_events "
                    "VALUES ('mock',%s,%s,UTC_TIMESTAMP(6))", (event_id, payment_id))
        if status != "PENDING":
            return status

        valid = one(
            cur, "SELECT 1 FROM holds WHERE show_id=%s AND hold_no=%s "
            "AND expires_at_utc > UTC_TIMESTAMP(6)", (SHOW, number),
        )
        if valid and rows and all(row is not None and row[1] == number for _, row in rows):
            cur.execute("INSERT INTO bookings VALUES (%s,%s,UTC_TIMESTAMP(6))",
                        (SHOW, number))
            cur.executemany("INSERT INTO seat_sales VALUES (%s,%s,%s)",
                            [(SHOW, seat, number) for seat, _ in rows])
            cur.execute("UPDATE show_seats SET active_hold_no=NULL "
                        "WHERE show_id=%s AND active_hold_no=%s", (SHOW, number))
            status = "CONFIRMED"
        else:
            cur.execute("INSERT INTO refund_jobs VALUES ('mock',%s,UTC_TIMESTAMP(6))",
                        (payment_id,))
            status = "REFUND_REQUIRED"
        cur.execute("UPDATE payment_attempts SET status=%s "
                    "WHERE provider='mock' AND provider_payment_id=%s", (status, payment_id))
        return status
    return transact(operation)


def race(jobs, workers):
    gate = Barrier(workers)
    start = time.perf_counter()

    def run(item):
        index, job = item
        if index < workers:
            gate.wait(timeout=30)
        began = time.perf_counter()
        return job(), (time.perf_counter() - began) * 1000

    with ThreadPoolExecutor(max_workers=workers) as pool:
        results = list(pool.map(run, enumerate(jobs)))
    elapsed = time.perf_counter() - start
    return [result for result, _ in results], sorted(ms for _, ms in results), elapsed


def main():
    requests = max(2, int(os.getenv("TICKET_REQUESTS", "2000")))
    workers = min(requests, max(2, int(os.getenv("TICKET_WORKERS", "32"))))
    results, times, elapsed = race(
        [lambda number=number: create_hold(number, [101])
         for number in range(1, requests + 1)], workers,
    )
    assert sum(results) == 1, results
    winner = results.index(True) + 1
    assert transact(lambda cur: one(
        cur, "SELECT COUNT(*) FROM hold_seats WHERE show_id=1001 AND seat_id=101"
    )) == (1,)

    start_payment(winner, "winning-payment")
    results, _, _ = race([
        lambda: payment_succeeded("winning-payment", "winning-event", 25000),
        lambda: payment_succeeded("winning-payment", "winning-event", 25000),
        lambda: payment_succeeded("winning-payment", "another-event", 25000),
    ], 3)
    assert results == ["CONFIRMED"] * 3
    assert transact(lambda cur: one(
        cur, "SELECT hold_no FROM seat_sales WHERE show_id=1001 AND seat_id=101"
    )) == (winner,)
    assert transact(lambda cur: one(
        cur, "SELECT COUNT(*) FROM payment_events "
        "WHERE provider='mock' AND provider_payment_id='winning-payment'"
    )) == (2,)

    offset = requests + 10
    groups, _, _ = race(
        [lambda: create_hold(offset, [102, 103]),
         lambda: create_hold(offset + 1, [103, 104])], 2,
    )
    assert sum(groups) == 1
    loser = offset + (1 if groups[0] else 0)
    assert transact(lambda cur: one(
        cur, "SELECT COUNT(*) FROM hold_seats WHERE show_id=1001 AND hold_no=%s",
        (loser,),
    )) == (0,)

    old, new = offset + 2, offset + 3
    assert create_hold(old, [105], ttl=1)
    start_payment(old, "late-payment")
    time.sleep(1.1)
    outcomes, _, _ = race([
        lambda: expire(old),
        lambda: payment_succeeded("late-payment", "late-event", 25000),
        lambda: create_hold(new, [105]),
    ], 3)
    assert outcomes[1:] == ["REFUND_REQUIRED", True], outcomes
    assert payment_succeeded("late-payment", "late-event-retry", 25000) == "REFUND_REQUIRED"
    assert transact(lambda cur: one(
        cur, "SELECT active_hold_no FROM show_seats WHERE show_id=1001 AND seat_id=105"
    )) == (new,)
    assert transact(lambda cur: one(
        cur, "SELECT COUNT(*) FROM seat_sales WHERE show_id=1001 AND seat_id=105"
    )) == (0,)
    assert transact(lambda cur: one(
        cur, "SELECT COUNT(*) FROM refund_jobs "
        "WHERE provider='mock' AND provider_payment_id='late-payment'"
    )) == (1,)

    p95 = times[(len(times) * 95 + 99) // 100 - 1]
    p99 = times[(len(times) * 99 + 99) // 100 - 1]
    print(f"{requests} requests, {workers} workers, 1 winner, "
          f"{elapsed:.2f}s elapsed, p95={p95:.1f}ms, p99={p99:.1f}ms")
    print("All contention, duplicate payment and expired hold assertions passed")


if __name__ == "__main__":
    main()
