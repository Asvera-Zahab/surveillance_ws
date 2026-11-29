# ai_backend/ - AI Commander (FastAPI + Groq)

Maps a typed request ("show me the map") to a screen in the Flutter app.
Port 5050. Not a ROS package (COLCON_IGNORE is present).
Voice input (/ai/listen) is a later step.

Setup (Windows PowerShell, from this folder):

    python -m venv .venv
    .venv\Scripts\activate
    pip install -r requirements.txt
    copy .env.example .env        # add your own Groq key; never commit it
    uvicorn ai_server:app --port 5050 --reload
