"""AI Commander: turns a typed request into an app screen.
Run: uvicorn ai_server:app --port 5050 --reload
"""
import json
import os
from pathlib import Path

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from groq import Groq

load_dotenv()

SCHEMA = json.loads((Path(__file__).parent / "app_schema.json").read_text())
MODEL = "llama-3.3-70b-versatile"

app = FastAPI(title="AI Commander")
app.add_middleware(
    CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"]
)


def run_agent(query: str) -> dict:
    key = os.environ.get("GROQ_API_KEY")
    if not key:
        raise HTTPException(500, "GROQ_API_KEY is not set in ai_backend/.env")
    client = Groq(api_key=key)
    system = (
        "You route requests to app screens. Screens: "
        + json.dumps(SCHEMA["screens"])
        + ' Reply with JSON only: {"screen": "<screen key or null>", "fields": {}}'
    )
    resp = client.chat.completions.create(
        model=MODEL,
        messages=[
            {"role": "system", "content": system},
            {"role": "user", "content": query},
        ],
        response_format={"type": "json_object"},
        temperature=0,
    )
    return json.loads(resp.choices[0].message.content)


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/ai")
def ai_command(data: dict):
    query = (data.get("query") or "").strip()
    if not query:
        raise HTTPException(400, "Missing 'query'")
    result = run_agent(query)
    return {
        "success": True,
        "screen": result.get("screen"),
        "fields": result.get("fields", {}),
    }
