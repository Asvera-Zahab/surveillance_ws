"""Create the analytics tables (run once): python setup_local_db.py"""
from db import get_conn

SCHEMA = """
CREATE TABLE IF NOT EXISTS videos (
    video_id    SERIAL PRIMARY KEY,
    video_name  TEXT NOT NULL,
    video_date  DATE,
    fps         DOUBLE PRECISION
);
CREATE TABLE IF NOT EXISTS buildings (
    building_id   SERIAL PRIMARY KEY,
    building_name TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS persons (
    person_id  SERIAL PRIMARY KEY,
    video_id   INTEGER REFERENCES videos(video_id),
    tracker_id INTEGER
);
CREATE TABLE IF NOT EXISTS activities (
    activity_id    SERIAL PRIMARY KEY,
    person_id      INTEGER REFERENCES persons(person_id),
    building_id    INTEGER REFERENCES buildings(building_id),
    activity_type  TEXT NOT NULL,
    activity_date  DATE,
    start_time_sec DOUBLE PRECISION,
    end_time_sec   DOUBLE PRECISION,
    duration_sec   DOUBLE PRECISION
);
"""

if __name__ == "__main__":
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(SCHEMA)
    print("Tables created.")
