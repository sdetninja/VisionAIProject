# End-to-end test with the LLM panel (M1 to M7)

Runs the whole system on the demo clip with both Claude features on: the fire/smoke judge panel (Opus 5.5 + Sonnet 5.5)
and Claude-written explanations. Costs about $0.12 per run (about $0.06 per fire/smoke incident).

## Before you start
1. Judge checkpoints present and training finished (`milestone0/runs/judge/*/best.pt`, Swin-T `train.log` not on an epoch step).
2. `milestone0/runs/judge/thresholds.yaml` regenerated after training (`milestone0/scripts/12_eval_vit_judges.py`).
3. Automated suites pass on your Mac:
   ```bash
   bash ~/Desktop/VisionAIProject/run_m1_m2_m3_tests.sh
   bash ~/Desktop/VisionAIProject/run_m6_m7_tests.sh
   ```
4. Your Anthropic API key ready. Do not paste it into chats or files.

## Steps

**1. Set the variables** (same Terminal window for every step below):
```bash
export VG=~/Desktop/VisionAIProject/visionguard PY=~/Desktop/VisionAIProject/visionguard/services/vision_pipeline/.venv/bin/python
export ANTHROPIC_API_KEY="sk-ant-..."     # your own key
export JUDGE_PANEL=anthropic              # Opus 5.5 + Sonnet 5.5 judge fire/smoke
export LLM_KIND=anthropic                 # Claude writes the explanations
```

**2. Clear old data** (M1 frame ids restart at 1 each run, so old data would collide):
```bash
$VG/scripts/dev_stack.sh reset
```

**3. Start the full stack on the clip:**
```bash
$VG/scripts/dev_stack.sh start clip
$VG/scripts/dev_stack.sh status        # every service should be up
```

**4. Get a login token** and copy the printed value:
```bash
$VG/scripts/dev_stack.sh token
```

**5. Confirm the LLM is on:**
```bash
curl -s http://127.0.0.1:8004/health   # llm_panel should list opus and sonnet (not null)
$VG/scripts/dev_stack.sh logs m4       # HTTP 200 lines for fire/smoke; opus: and sonnet: verdicts
```
If `llm_panel` is null, the key or `JUDGE_PANEL` was not set in this shell. Stop the stack (step 7) and repeat steps 1 to 3.

**6. Check the UI.** Open http://localhost:3000, paste the token and sign in.

| Check | Expected |
|---|---|
| Incident list | About 8 incidents within about 40 s |
| INC-000001 (fire) | CONFIRMED, CRITICAL (85); both Claude judges CONFIRMED |
| INC-000002 (smoke) | Judged by ViT and both Claude judges; UNSURE if Sonnet disagrees on the full frame. Read both reasons. |
| Explanation text | Written by Claude, not the template (`explanation_mode` shows the LLM) |
| Review form | Confirm or Reject with a comment; reviewer name comes from the token |
| Admin page (admin token) | Audit log `chain_valid` is true |
| Viewer token (`--role viewer`) | Review actions return 403 |

**7. Stop and keep the logs:**
```bash
$VG/scripts/dev_stack.sh stop
```
Logs are in `visionguard/.dev/logs/`. Keep them to compare runs.

## If something fails
| Symptom | Fix |
|---|---|
| `llm_panel` is null | Variables not set in this shell: redo steps 1 to 3. |
| `ANTHROPIC_API_KEY not set` in the log | Same as above. |
| 401 / 403 from Anthropic | Key is wrong or expired. |
| 404 model not found | The model name in `agent_service/agent_service/judge/panel.py` is not available to your account. |
| Fire/smoke says `stopped: refusal` or `max_tokens` | Shown as UNSURE with the reason in the log. |
| `upstream unavailable` in the UI | `dev_stack.sh status`, then `dev_stack.sh logs <service>`. |
| Old incidents mixed in | Run step 2 again. |
