# Workspace structure

| Folder | What it is | Owner |
|---|---|---|
| src/custom_navigation/ | A*, smoothing, MPC | Ayela |
| src/vision_perception/ | YOLOv8, tracking, activity | Ayesha |
| src/surveillance_bringup/ | Shared world, launch, maps | Shared |
| flutter_app/ | Frontend: Flutter desktop app | Amna |
| backend/ | Analytics API (FastAPI + PostgreSQL), port 8000 | To be confirmed by the leader |
| ai_backend/ | AI Commander (FastAPI + Groq), port 5050 | To be confirmed by the leader |
| docs/ | Team notes, DEBUG_LOG.md | Everyone |

Folders outside src/ carry a COLCON_IGNORE file so colcon skips them.
