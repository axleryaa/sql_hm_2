SELECT
    rs.station_id,
    s.name AS station_name,
    rs.route_id,
    rs.arrival_time
FROM route_stop rs
JOIN station s ON s.station_id = rs.station_id
WHERE rs.arrival_time >= TIME '14:00'
  AND rs.arrival_time <  TIME '15:00'
ORDER BY
    rs.station_id ASC,
    rs.arrival_time DESC;
