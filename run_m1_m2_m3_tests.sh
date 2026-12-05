#!/bin/bash
# Runs the automated test suites for Module 1 (vision_pipeline), Module 2 (rule_engine),
# Module 3 (incident_service) and Module 4 (agent_service, the assessment service).
# Usage: bash run_m1_m2_m3_tests.sh
set -u
VG="$HOME/Desktop/VisionAIProject/visionguard"
PY="$VG/services/vision_pipeline/.venv/bin/python"

if [ ! -x "$PY" ]; then
  echo "Venv not found at $PY"; exit 1
fi

# Test tools (no-op if already installed)
"$PY" -m pip install -q pytest httpx pyyaml pillow 2>&1 | tail -2

fail=0
for svc in vision_pipeline rule_engine incident_service agent_service; do
  echo ""
  echo "===== $svc ====="
  if (cd "$VG/services/$svc" && "$PY" -m pytest -q -p no:cacheprovider); then
    echo "--> $svc: PASSED"
  else
    echo "--> $svc: FAILED"
    fail=1
  fi
done

echo ""
if [ $fail -eq 0 ]; then echo "ALL SUITES PASSED"; else echo "SOME SUITES FAILED (see above)"; fi
exit $fail
