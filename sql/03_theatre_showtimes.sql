USE ticketing_assignment;
SET @theatre_id = 10;
-- Local day 2026-11-28 in Asia/Kolkata.
SET @day_start_utc = '2026-11-27 18:30:00';
SET @next_day_start_utc = '2026-11-28 18:30:00';

SELECT m.movie_id, m.title, s.show_id, sc.name AS screen_name,
       s.starts_at_utc
FROM screens sc
JOIN shows s ON s.screen_id = sc.screen_id
JOIN movies m ON m.movie_id = s.movie_id
WHERE sc.theatre_id = @theatre_id
  AND s.status = 'PUBLISHED'
  AND s.starts_at_utc >= @day_start_utc
  AND s.starts_at_utc < @next_day_start_utc
ORDER BY m.title, m.movie_id, s.starts_at_utc, s.show_id;
