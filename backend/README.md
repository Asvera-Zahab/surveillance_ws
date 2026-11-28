# backend/ - analytics API (FastAPI + PostgreSQL)

Serves activity statistics to the Flutter app (flutter_app/) over HTTP on port 8000.
Not a ROS package (COLCON_IGNORE is present).

Setup (Windows PowerShell, from this folder):

    python -m venv .venv
    .venv\Scripts\activate
    pip install -r requirements.txt
    copy .env.example .env        # then edit the password
    python setup_local_db.py      # once
    uvicorn main:app --port 8000 --reload

Check: http://localhost:8000/health and http://localhost:8000/docs
