SELECT
    r.route_id,
    r.route_name,
    COUNT(*) AS stations_count
FROM route r
JOIN (
    SELECT route_id, station_id FROM route_stop
    UNION
    SELECT route_id, station_id FROM route_nonstop
) x ON x.route_id = r.route_id
GROUP BY r.route_id, r.route_name
ORDER BY stations_count DESC, r.route_id ASC;
