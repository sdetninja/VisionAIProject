   # VisionGuard: End-to-End Testing Wiki

This page walks through testing the whole VisionGuard stack on one Mac, from the demo video to the dashboard. It is written for the state of the project on 2026-12-05 (architecture v3: M1 vision, M2 rules, M3 incidents, M4 assessment service with the judge, M6 gateway, M7 dashboard). The notification service (M5) was removed and is not part of any test.

Read this page with two companion docs in `visionguard/`: `TESTING_M1_M2_M3.md` (service-by-service detail and troubleshooting) and `MANUAL_TESTING.md` (dashboard and UI steps). This wiki is the single path through all of them.

## 0. Status of this page

Everything below was checked against the project files, and the expected numbers were checked against the run saved on 2026-11-16 (12 events, 8 incidents, 12 bus messages, the judge verdicts in section 6). The live run itself has not been repeated since then, because the build sandbox used for this wiki cannot download Python or Node packages. Run section 2 on your Mac once, and record the result in section 9. Where a step has not been seen working end to end (the dashboard login and the Anthropic LLM panel), it is marked **not yet verified**.

## 1. What you need

- macOS, with the repo at `~/Desktop/VisionAIProject`.
- The project's Python virtualenv at `visionguard/services/vision_pipeline/.venv`. It must have every service's dependencies (see `requirements.txt` in each `services/*` folder). It is built for macOS, so do not copy it from another machine.
- Node.js for the dashboard (`visionguard/dashboard`, run `npm install` once if `node_modules` is missing).
- Model weights present on disk: `runs/detect/runs/combined-yolo-v2/weights/best.pt` at the project root, the ViT judges in `milestone0/runs/judge/` (`vit_s/`, `dinov2_s/`, `swin_t/`, plus `thresholds.yaml`), and `visionguard/services/vision_pipeline/yolo11n.pt`.
- The demo clip `visionguard/services/vision_pipeline/samples/combined_demo.mp4` (36 seconds).
- Optional: an Anthropic API key, only for the fire/smoke LLM panel (section 8).
- Ports 3000, 8000, 8001, 8003 and 8004 free. If something holds one, run `visionguard/scripts/dev_stack.sh stop` first.

Paths in this wiki use `$VG` for `~/Desktop/VisionAIProject/visionguard` and `$PY` for the venv Python. Set them in every new terminal:

```bash
export VG=~/Desktop/VisionAIProject/visionguard PY=~/Desktop/VisionAIProject/visionguard/services/vision_pipeline/.venv/bin/python
```

## 2. Quick path: one command

This is the fastest route and runs the same commands as section 3, each in the background with a log file.

1. Reset to a clean state. This moves old runtime data to a timestamped backup folder under `visionguard/.dev/`:
   ```bash
   $VG/scripts/dev_stack.sh reset
   ```
2. Start the stack on the demo clip:
   ```bash
   $VG/scripts/dev_stack.sh start clip
   ```
   The script starts M2, M3 ingester, M3 API, M4 assessment service, M6 gateway, M7 dashboard, and M1 last, so the clip starts when everything is listening.
3. Check that every port answers:
   ```bash
   $VG/scripts/dev_stack.sh status
   ```
   Expect `up` for M6 (8000), M1 (8001), M3 (8003), M4 (8004), and the dashboard (3000), and `running` for the m2, m3 and m4 workers.
4. Wait about 40 seconds for the clip to finish, then go to section 4 (module checks) and section 5 (review workflow). If a log shows an error, read it with `$VG/scripts/dev_stack.sh logs m1` (or `m2`, `m3`, `m3api`, `m4`, `m6`, `m7`).
5. Stop everything when you are done:
   ```bash
   $VG/scripts/dev_stack.sh stop
   ```

## 3. Manual path: seven terminals

Use this when you want to see each service's output in its own window, or when the script fails. Start the terminals in this order, because each reader waits for the file its upstream writes.

Terminal 1, M3 API (port 8003):
```bash
cd $VG/services/incident_service && INCIDENT_CONFIG=configs/incident.dev.yaml INCIDENT_OUTBOX=0 $PY -m uvicorn incident_service.app:create_app --factory --port 8003
```

Terminal 2, M3 ingester (turns M2 events into incidents, fetches evidence from M1):
```bash
cd $VG/services/incident_service && $PY -m incident_service --config configs/incident.dev.yaml --input ../rule_engine/out/events.jsonl --follow
```

Terminal 3, M2 rule engine (reads M1 results):
```bash
cd $VG/services/rule_engine && $PY -m rule_engine --config configs/rules.combined.yaml --input ../vision_pipeline/out/results/CAM_001.jsonl --output out/events.jsonl --follow
```

Terminal 4, M4 assessment service (worker plus API on 8004; the three ViT models load in about 3 seconds):
```bash
cd $VG/services/agent_service && $PY -m agent_service --bus ../incident_service/data/bus/events.jsonl --m3-url http://127.0.0.1:8003 --kb knowledge_base --risk-config configs/risk.example.yaml --judge $VG/../milestone0/runs/judge/thresholds.yaml --port 8004 --follow
```

Terminal 5, M6 gateway (port 8000):
```bash
cd $VG/services/backend_api && $PY -m uvicorn backend_api.app:create_app --factory --port 8000
```

Terminal 6, M7 dashboard (port 3000):
```bash
cd $VG/dashboard && npm run dev
```

Terminal 7, M1 vision service (port 8001). Start it last, because the clip begins playing as soon as it is up:
```bash
cd $VG/services/vision_pipeline && CONFIG_PATH=configs/pipeline.combined.clip.yaml $PY -m uvicorn vision_pipeline.app:app --port 8001
```

For a live webcam test, use `CONFIG_PATH=configs/pipeline.combined.yaml` in terminal 7 instead. macOS asks the terminal app for camera permission the first time. See the troubleshooting table in section 10.

Before starting, clear old data so incident numbers start at 1. Run `$VG/scripts/dev_stack.sh reset` first, or move these folders aside by hand: `services/incident_service/data`, `services/rule_engine/out`, `services/vision_pipeline/out`, `services/agent_service/data`.

## 4. Module checks

Run each check once the stack is up. Every command is read-only.

**M1 is processing the clip.**
```bash
curl -s http://127.0.0.1:8001/cameras
```
Expect `"state":"running"` during the clip and `"finished"` after about 36 seconds. `processed` should rise, `dropped` should stay near 0, and `fps` should be about 5. Once the clip finishes, `/health` reports `degraded`. That is normal for a file source.

**M1 results file.** The 36-second clip should give about 180 frame results:
```bash
wc -l $VG/services/vision_pipeline/out/results/CAM_001.jsonl
```

**M2 produced events.** The clip should produce 12 events (2 hazard: fire and smoke; 10 PPE: helmet and vest):
```bash
wc -l $VG/services/rule_engine/out/events.jsonl
```

**M3 created incidents.** The clip should produce 8 incidents, each with `ok 3 img` or `ok 6 img` evidence:
```bash
$PY $VG/scripts/show_incidents.py
```
The expected list is in section 6.

**Detail of one incident** (events, decision, evidence paths, history):
```bash
$PY $VG/scripts/show_incidents.py INC-000005
```

**Evidence images.** Open the folder and look at the person boxed in red with the rule id on it:
```bash
open $VG/services/incident_service/data/evidence/CAM_001
```
Expect 12 incident folders, one for each event.

**The bus carries one message per incident version.** For the clip it is 12 lines, before any review:
```bash
wc -l $VG/services/incident_service/data/bus/events.jsonl
```

**Health endpoints.** Each service should answer its health check:
```bash
for p in 8000 8001 8003 8004; do echo -n "$p: "; curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:$p/health; done
```
Expect `200` on all four.

## 5. Review workflow (M3)

The review rules are: `start_review` moves OPEN to UNDER_REVIEW, `confirm` moves OPEN or UNDER_REVIEW to CONFIRMED, `reject` moves OPEN or UNDER_REVIEW to FALSE_POSITIVE, and `resolve` moves CONFIRMED to RESOLVED.

Run these three calls:
```bash
curl -s -X POST http://127.0.0.1:8003/incidents/INC-000003/review -H 'Content-Type: application/json' -d '{"action":"confirm","actor":"alice","comment":"No helmet, confirmed on the images"}'
curl -s -X POST http://127.0.0.1:8003/incidents/INC-000002/review -H 'Content-Type: application/json' -d '{"action":"reject","actor":"alice","comment":"Not smoke"}'
curl -s -o /dev/null -w "%{http_code}\n" -X POST http://127.0.0.1:8003/incidents/INC-000001/review -H 'Content-Type: application/json' -d '{"action":"resolve","actor":"alice"}'
```

Expect INC-000003 to end as `CONFIRMED`, INC-000002 as `FALSE_POSITIVE`, and the last call to return `409` (an OPEN incident cannot be resolved before it is confirmed).

Then check the history and the labels:
```bash
$PY $VG/scripts/show_incidents.py INC-000003
curl -s http://127.0.0.1:8003/labels
```
The history for INC-000003 should show `system: OPEN` followed by `alice: OPEN to CONFIRMED`. The labels call should list two reviewer verdicts (one true positive, one false positive). These labels are the training data for M8.

Note: the review actor comes from the request body in this direct M3 test. In the full system it comes from the login token through M6.

## 6. Assessment and the judge (M4)

Terminal 4, or `dev_stack.sh logs m4`, prints one line per bus message, with the incident version, whether it was `[judged]` (new, posted to M3) or `[cached]` (already judged, nothing posted), the verdict, severity and reason. Example: `09:11:37 INC-000003 v2026-11-16T08:16:34.350Z [judged]: judge CONFIRMED (vit) | HIGH (71) grounded=True | helmet: P(missing) 0.73 -> CONFIRMED`. The clip gives 12 lines (8 created, 4 updated after a merge). A restart prints `[cached]` lines and judges nothing. Forced re-judges through the API are logged as `(api, force)`.

Check one incident with its assessment (judge scores per model, risk factors, summary, actions, SOP citations):
```bash
curl -s http://127.0.0.1:8003/incidents/INC-000003 | $PY -c "import json,sys;print(json.dumps(json.load(sys.stdin)['assessment'],indent=2))"
```

Check the review queue in priority order. Risk comes first, PPE the judge calls a likely false alarm goes last, and fire is never moved down:
```bash
curl -s "http://127.0.0.1:8003/incidents?sort=priority" | $PY -c "import json,sys;[print(i['incident_id'],i['severity'],i['risk_score'],i['judge_verdict']) for i in json.load(sys.stdin)['items']]"
```

Re-judge one incident on demand, and search the knowledge base:
```bash
curl -s -X POST "http://127.0.0.1:8004/assess/INC-000005?force=true"
curl -s "http://127.0.0.1:8004/search?q=helmet"
```

**Expected results for the clip.** These come from the M4 log of the 2026-11-16 run (`.dev/logs/m4.log`). Scores can move a few points with the order of events.

| Incident | What | Judge verdict | Severity (score) |
|---|---|---|---|
| INC-000001 | fire | UNSURE (ViT P 0.99, but no LLM panel, so UNSURE) | CRITICAL (85) |
| INC-000002 | smoke | UNSURE (ViT P 0.95, same reason) | HIGH (79) |
| INC-000003 | missing helmet | CONFIRMED (helmet P 0.73) | HIGH (71) |
| INC-000004 | missing helmet + vest | CONFIRMED (helmet P 0.87; vest UNSURE) | HIGH (69) |
| INC-000005 | missing helmet + vest | UNSURE in the log (helmet P 0.53, vest P 0.65) | HIGH (69) |
| INC-000006 | missing helmet + vest | CONFIRMED (both P 0.97) | HIGH (76) |
| INC-000007 | missing helmet + vest | CONFIRMED (helmet P 0.95, vest P 0.80) | HIGH (76) |
| INC-000008 | missing vest | UNSURE (vest P 0.50, the weakest check) | MEDIUM (54) |

Two things to know. First, the fire and smoke verdicts are UNSURE by design when no API key is set; a person decides, and their `judge_mode` is `vit` (it shows `vit+llm` only when the LLM panel is on). Second, INC-000005 is UNSURE in the 2026-11-16 log, but the database holds a later CONFIRMED assessment for a newer version of the same incident (helmet P 0.66). The most likely source is a manual re-judge through the API (`force=true`, as in section 6), which the old service did not log. This is an inference, not confirmed. On a new run, the M4 log now shows both judgements with their versions, so the two should match. Compare `show_incidents.py INC-000005` with the M4 log to confirm.

## 7. Idempotency and failure checks

These checks show that the system does not double-count and degrades correctly.

**Re-delivery never creates a second incident.** Stop the M3 ingester (Ctrl+C in terminal 2) and start it again with the same command. (With the script there is no per-service restart, so run the manual path for this check.) It re-reads every event from the start. The incident count must stay at 8, and the M3 log should report the events as duplicates.
```bash
$PY $VG/scripts/show_incidents.py | tail -3
```

**Restarting the assessment service does not re-judge.** Stop and restart terminal 4 (manual path). It re-reads the bus, and M3 already has each version, so the number of assessments in the database must not grow. You can check the count in `services/incident_service/data/incidents.db` with any SQLite viewer; the `assessments` table has one row per incident version.

**Missing evidence is shown, not hidden.** Stop M1 (terminal 7) before M3 has fetched the evidence for a new event. That incident gets `evidence_status: missing`, because frames live only 30 seconds in M1's memory. This is a negative test: it must show `missing`, not fail silently. Use a live webcam run for this, since the clip finishes first.

**A broken LLM does not block an incident.** Set a fake key (`ANTHROPIC_API_KEY=invalid`) and restart the assessment service with `JUDGE_PANEL=anthropic`. Fire and smoke incidents must still be created and must show `UNSURE` with a reason, not an error. **Not yet verified.**

## 8. Optional: the LLM panel and Claude-written text

Only do this when you have an API key. Each fire or smoke incident then costs about $0.06 and sends its frames to the Anthropic API. PPE images never leave the machine.

1. Install the SDK once in the venv: `$PY -m pip install "anthropic>=2.6"`.
2. Export the key in the terminal that runs the assessment service: `export ANTHROPIC_API_KEY=...`.
3. Restart the assessment service with `--panel anthropic` (fire and smoke judges) and/or `--llm anthropic` (explanation text). With the script, use `JUDGE_PANEL=anthropic dev_stack.sh start clip` after `dev_stack.sh stop`.
4. Check that the fire incident (INC-000001) now has `judge_mode: vit+llm`, with one verdict per model in its assessment. A fire is CONFIRMED only when both models say so.

**Not yet verified.** The LLM panel has only been tested with stubbed responses. The model IDs in the code are `claude-opus-5-5` and `claude-sonnet-5-5`. Confirm they are valid for your key before relying on this step.

## 9. Dashboard and login (M6 and M7)

The dashboard needs a login token. Create one for each role:
```bash
$VG/scripts/dev_stack.sh token admin
$VG/scripts/dev_stack.sh token reviewer
$VG/scripts/dev_stack.sh token viewer
```

Open **http://localhost:3000** and log in with a token. Check the following:

1. The incident list shows 8 incidents.
2. The queue order matches section 6: the fire and smoke incidents (CRITICAL and HIGH) are near the top, and INC-000008 (MEDIUM, judge UNSURE) is lower. Confirm the order against the `sort=priority` output from section 6.
3. Open INC-000003. The page should show the judge verdict, the per-model scores, the risk factors, and the SOP citations, as described in `ARCHITECTURE_V3_ASSESSMENT.md` (section 6, M7).
4. Role check: a `viewer` should not be able to review, and a `reviewer` should be able to confirm or reject. Verify this in the UI; the exact button behaviour was not checked for this wiki.
5. The notifications panel should be gone (M5 was removed). If it is still there, the build is out of date.

**Not yet verified.** The dashboard has 11 unit tests from November, but the browser login and the role behaviour in steps 1 to 4 were not re-run for this wiki. Record what you see in the run log.

## 10. Troubleshooting

| Symptom | Fix |
|---|---|
| `address already in use` | Something holds a port. Run `$VG/scripts/dev_stack.sh stop`, then start again. |
| Incidents have no images (`missing`) | M1 was started with `--show` (no API), or stopped before M3 fetched the frames. Start M1 with the uvicorn command, and keep it running. |
| No incidents, but M2 printed events | Terminal 2 (the M3 ingester) is not running, or it was started from another folder. It reads `../rule_engine/out/events.jsonl`. |
| `show_incidents.py` says M3 API is not reachable | Terminal 1 (port 8003) is not running. |
| Old incidents mixed in | Run `dev_stack.sh reset` before every test. |
| `cannot open 0` (webcam) | Grant camera access to the terminal app (System Settings, Privacy and Security, Camera), restart it, and close Zoom or Teams. |
| Judges missing, PPE shows `NO_JUDGE` | `milestone0/runs/judge/thresholds.yaml` or the checkpoints are missing. Check section 1. |
| Assessment service fails on start | Check the `--judge` path. The default in `dev_stack.sh` is `milestone0/runs/judge/thresholds.yaml`. |
| Token rejected by M6 | The token was made with a different `VG_JWT_SECRET`. Use `dev_stack.sh token` after `dev_stack.sh start`, so both use `visionguard/.dev/env.sh`. |

## 11. Pass/fail checklist

Mark each line when it passes on your run.

- [ ] Section 2 or 3 starts all services, and `dev_stack.sh status` shows every port up.
- [ ] M1 reaches `finished` after about 36 seconds, with `dropped` near 0.
- [ ] M2 writes 12 events (2 hazard, 10 PPE).
- [ ] M3 creates 8 incidents, each with evidence, and the list matches section 6.
- [ ] The bus has 12 messages before any review.
- [ ] Review: INC-000003 CONFIRMED, INC-000002 FALSE_POSITIVE, resolve on OPEN returns 409.
- [ ] Labels endpoint lists the two reviewer verdicts.
- [ ] Assessment verdicts match the table in section 6.
- [ ] Restarting the M3 ingester leaves the count at 8.
- [ ] Restarting the assessment service does not add assessments.
- [ ] Dashboard login works for admin, reviewer and viewer, and the queue order is right.
- [ ] (Optional) The LLM panel gives `vit+llm` on the fire incident.

Record the date, your Mac model, and any line that failed in a note at the bottom of this page, so the next run can compare.

## 12. Known gaps and notes

- The live run has not been repeated since 2026-11-16. The numbers in section 6 come from that saved run.
- The M1 config points to the detector weights with an absolute path, `/Users/raj/Desktop/VisionAIProject/runs/detect/runs/combined-yolo-v2/weights/best.pt`. This works on the Mac but not on another machine. Move the path to a setting before sharing the repo.
- No judge exists for gloves, goggles or mask yet, so those violations stay with human review (verdict `NO_JUDGE`).
- The ViT judge is weakest on the vest check (about 90% of real claims confirmed). INC-000008 is the example.
- The judge thresholds were tuned on crops from the dataset, not on the detector's own mistakes. Re-measure once there are a few hundred reviewed incidents.
- The `labels` table is empty in the saved run, so the review workflow in section 5 has not been exercised on that data.
- The MLOps README says `dvc.yaml` has not been verified and MLflow is not integrated, although the YOLO training runs log to `milestone0/mlflow.db`.

## 13. Run log

| Date | Mac | Result | Notes |
|---|---|---|---|
| 2026-11-16 | (saved run) | 12 events, 8 incidents, 12 bus messages, verdicts as in section 6 | Source of the expected values |
| 2026-12-05 | Linux sandbox (partial, offline) | M2 replay: 12 events, same event ids as 2026-11-16. M3 ingest: 8 incidents, 4 merged, 12 bus messages, re-run gives 0 new (idempotent). Review: confirm, reject, 409 on resolve from OPEN, no re-confirm after RESOLVED; 2 labels written. Risk severities match all 8 (scores differ, see note). | Not run: M1 (YOLO, no ultralytics/torch), HTTP APIs (no fastapi), M4 judges, M6, M7, LLM panel. Evidence is `missing` because M1 was not running. |

**Notes from the 2026-12-05 partial run:**
- The M2 replay shows 5 helmet and 5 vest events, not "4 missing helmet, 6 missing vest" as `TESTING_M1_M2_M3.md` says. Total is still 12. Fix that line in the testing doc.
- Risk scores in the replay (72, 55, 55, ...) are lower than the saved run (79, 71, 69, ...). The replay has no judge verdict and no evidence, which the scorer appears to use, so this is expected. Severity labels still match.
- The M1 config's detector path is absolute (`/Users/raj/Desktop/...`). It was kept as is, as requested.
