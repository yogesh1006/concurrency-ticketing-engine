USE ticketing_assignment;
START TRANSACTION;

INSERT INTO theatres VALUES
  (10, 'Deccan Cinema', 'Asia/Kolkata'),
  (20, 'Riverside Cinema', 'Asia/Kolkata');
INSERT INTO screens VALUES
  (11, 10, 'Screen 1'), (12, 10, 'Screen 2'), (21, 20, 'Screen 1');
INSERT INTO seats VALUES
  (101, 11, 'A', 1), (102, 11, 'A', 2), (103, 11, 'A', 3),
  (104, 11, 'A', 4), (105, 11, 'A', 5),
  (201, 12, 'B', 1), (301, 21, 'A', 1);
INSERT INTO movies VALUES
  (1, 'Midnight Express', 120), (2, 'The Last Horizon', 120);
INSERT INTO customers VALUES
  (1, 'asha@example.test'), (2, 'ravi@example.test');
INSERT INTO shows VALUES
  (1001, 11, 1, '2026-11-28 07:30:00', '2026-11-28 09:30:00', 'PUBLISHED'),
  (1002, 11, 1, '2026-11-28 13:00:00', '2026-11-28 15:00:00', 'PUBLISHED'),
  (1003, 12, 2, '2026-11-28 10:30:00', '2026-11-28 12:30:00', 'PUBLISHED'),
  (1004, 12, 2, '2026-11-28 18:30:00', '2026-11-28 20:30:00', 'PUBLISHED'),
  (1005, 21, 1, '2026-11-28 13:00:00', '2026-11-28 15:00:00', 'PUBLISHED'),
  (1006, 12, 2, '2026-11-28 13:00:00', '2026-11-28 15:00:00', 'CANCELLED');
INSERT INTO show_seats (show_id, seat_id, price_minor)
SELECT s.show_id, se.seat_id, 25000
FROM shows s JOIN seats se ON se.screen_id = s.screen_id;
INSERT INTO holds VALUES (1002, 1, 1, '2026-11-28 12:05:00');
INSERT INTO hold_seats VALUES (1002, 1, 101, 25000);
INSERT INTO bookings VALUES (1002, 1, '2026-11-28 12:02:00');
INSERT INTO seat_sales VALUES (1002, 101, 1);
INSERT INTO payment_attempts VALUES
  ('mock', 'seed-payment', 1002, 1, 25000, 'INR', 'CONFIRMED');
INSERT INTO payment_events VALUES
  ('mock', 'seed-event', 'seed-payment', '2026-11-28 12:02:00');

COMMIT;
