"""Analytics API for the Flutter app.  Run: uvicorn main:app --port 8000 --reload"""
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from db import query

app = FastAPI(title="Surveillance analytics API")
app.add_middleware(
    CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"]
)

ACTIVITY_COLUMNS = """
    a.activity_id, a.person_id, b.building_name, a.activity_type,
    a.activity_date, a.start_time_sec, a.end_time_sec, a.duration_sec
"""
ACTIVITY_FROM = """
    FROM activities a LEFT JOIN buildings b ON b.building_id = a.building_id
"""


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/api/people/by-date")
def people_by_date(date: str):
    rows = query(
        "SELECT COUNT(DISTINCT person_id) AS count FROM activities WHERE activity_date = %s",
        (date,),
    )
    return {"count": rows[0]["count"]}


@app.get("/api/activities/bydate")
def activities_by_date(date: str):
    return query(
        """SELECT activity_type, COUNT(*) AS count,
                  COALESCE(SUM(duration_sec), 0) AS total_duration_sec
           FROM activities WHERE activity_date = %s GROUP BY activity_type""",
        (date,),
    )


@app.get("/api/activities/recent")
def activities_recent(limit: int = 20):
    return query(
        f"SELECT {ACTIVITY_COLUMNS} {ACTIVITY_FROM} ORDER BY a.activity_id DESC LIMIT %s",
        (min(limit, 200),),
    )


@app.get("/api/activities/all")
def activities_all():
    return query(
        f"SELECT {ACTIVITY_COLUMNS} {ACTIVITY_FROM} ORDER BY a.activity_id DESC LIMIT 1000"
    )
