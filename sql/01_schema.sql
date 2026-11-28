CREATE DATABASE IF NOT EXISTS ticketing_assignment
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ticketing_assignment;

CREATE TABLE theatres (
  theatre_id BIGINT UNSIGNED PRIMARY KEY,
  name VARCHAR(120) NOT NULL,
  time_zone VARCHAR(64) NOT NULL
) ENGINE=InnoDB;

CREATE TABLE screens (
  screen_id BIGINT UNSIGNED PRIMARY KEY,
  theatre_id BIGINT UNSIGNED NOT NULL,
  name VARCHAR(80) NOT NULL,
  UNIQUE (theatre_id, name),
  INDEX ix_screen_theatre (theatre_id, screen_id),
  FOREIGN KEY (theatre_id) REFERENCES theatres(theatre_id)
) ENGINE=InnoDB;

CREATE TABLE seats (
  seat_id BIGINT UNSIGNED PRIMARY KEY,
  screen_id BIGINT UNSIGNED NOT NULL,
  row_label VARCHAR(8) NOT NULL,
  seat_number SMALLINT UNSIGNED NOT NULL,
  UNIQUE (screen_id, row_label, seat_number),
  FOREIGN KEY (screen_id) REFERENCES screens(screen_id)
) ENGINE=InnoDB;

CREATE TABLE movies (
  movie_id BIGINT UNSIGNED PRIMARY KEY,
  title VARCHAR(180) NOT NULL,
  runtime_minutes SMALLINT UNSIGNED NOT NULL,
  CHECK (runtime_minutes > 0)
) ENGINE=InnoDB;

CREATE TABLE shows (
  show_id BIGINT UNSIGNED PRIMARY KEY,
  screen_id BIGINT UNSIGNED NOT NULL,
  movie_id BIGINT UNSIGNED NOT NULL,
  starts_at_utc DATETIME(6) NOT NULL,
  ends_at_utc DATETIME(6) NOT NULL,
  status ENUM('DRAFT','PUBLISHED','CANCELLED') NOT NULL,
  UNIQUE (screen_id, starts_at_utc),
  INDEX ix_show_listing (screen_id, status, starts_at_utc),
  FOREIGN KEY (screen_id) REFERENCES screens(screen_id),
  FOREIGN KEY (movie_id) REFERENCES movies(movie_id),
  CHECK (ends_at_utc > starts_at_utc)
) ENGINE=InnoDB;

CREATE TABLE customers (
  customer_id BIGINT UNSIGNED PRIMARY KEY,
  email VARCHAR(254) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE holds (
  show_id BIGINT UNSIGNED NOT NULL,
  hold_no BIGINT UNSIGNED NOT NULL,
  customer_id BIGINT UNSIGNED NOT NULL,
  expires_at_utc DATETIME(6) NOT NULL,
  PRIMARY KEY (show_id, hold_no),
  INDEX ix_hold_expiry (expires_at_utc, show_id, hold_no),
  FOREIGN KEY (show_id) REFERENCES shows(show_id),
  FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
) ENGINE=InnoDB;

CREATE TABLE show_seats (
  show_id BIGINT UNSIGNED NOT NULL,
  seat_id BIGINT UNSIGNED NOT NULL,
  price_minor INT UNSIGNED NOT NULL,
  active_hold_no BIGINT UNSIGNED NULL,
  PRIMARY KEY (show_id, seat_id),
  INDEX ix_active_hold (show_id, active_hold_no, seat_id),
  FOREIGN KEY (show_id) REFERENCES shows(show_id),
  FOREIGN KEY (seat_id) REFERENCES seats(seat_id),
  FOREIGN KEY (show_id, active_hold_no) REFERENCES holds(show_id, hold_no)
) ENGINE=InnoDB;

CREATE TABLE hold_seats (
  show_id BIGINT UNSIGNED NOT NULL,
  hold_no BIGINT UNSIGNED NOT NULL,
  seat_id BIGINT UNSIGNED NOT NULL,
  quoted_price_minor INT UNSIGNED NOT NULL,
  PRIMARY KEY (show_id, hold_no, seat_id),
  FOREIGN KEY (show_id, hold_no) REFERENCES holds(show_id, hold_no),
  FOREIGN KEY (show_id, seat_id) REFERENCES show_seats(show_id, seat_id)
) ENGINE=InnoDB;

CREATE TABLE bookings (
  show_id BIGINT UNSIGNED NOT NULL,
  hold_no BIGINT UNSIGNED NOT NULL,
  confirmed_at_utc DATETIME(6) NOT NULL,
  PRIMARY KEY (show_id, hold_no),
  FOREIGN KEY (show_id, hold_no) REFERENCES holds(show_id, hold_no)
) ENGINE=InnoDB;

CREATE TABLE seat_sales (
  show_id BIGINT UNSIGNED NOT NULL,
  seat_id BIGINT UNSIGNED NOT NULL,
  hold_no BIGINT UNSIGNED NOT NULL,
  PRIMARY KEY (show_id, seat_id),
  FOREIGN KEY (show_id, hold_no) REFERENCES bookings(show_id, hold_no),
  FOREIGN KEY (show_id, hold_no, seat_id)
    REFERENCES hold_seats(show_id, hold_no, seat_id)
) ENGINE=InnoDB;

CREATE TABLE payment_attempts (
  provider VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  provider_payment_id VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  show_id BIGINT UNSIGNED NOT NULL,
  hold_no BIGINT UNSIGNED NOT NULL,
  amount_minor INT UNSIGNED NOT NULL,
  currency CHAR(3) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  status ENUM('PENDING','CONFIRMED','REFUND_REQUIRED','REFUNDED') NOT NULL,
  PRIMARY KEY (provider, provider_payment_id),
  FOREIGN KEY (show_id, hold_no) REFERENCES holds(show_id, hold_no)
) ENGINE=InnoDB;

CREATE TABLE payment_events (
  provider VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  event_id VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  provider_payment_id VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  processed_at_utc DATETIME(6) NOT NULL,
  PRIMARY KEY (provider, event_id),
  FOREIGN KEY (provider, provider_payment_id)
    REFERENCES payment_attempts(provider, provider_payment_id)
) ENGINE=InnoDB;

CREATE TABLE refund_jobs (
  provider VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  provider_payment_id VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  created_at_utc DATETIME(6) NOT NULL,
  PRIMARY KEY (provider, provider_payment_id),
  FOREIGN KEY (provider, provider_payment_id)
    REFERENCES payment_attempts(provider, provider_payment_id)
) ENGINE=InnoDB;

DELIMITER //
CREATE TRIGGER show_seats_screen_guard
BEFORE INSERT ON show_seats
FOR EACH ROW
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM shows s
    JOIN seats se ON se.screen_id = s.screen_id
    WHERE s.show_id = NEW.show_id AND se.seat_id = NEW.seat_id
  ) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Seat must belong to the show screen';
  END IF;
END//
DELIMITER ;
