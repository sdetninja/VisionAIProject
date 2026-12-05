#!/bin/bash
# Automated tests for Module 6 (backend_api, the gateway) and Module 7 (dashboard, the UI).
# Usage: bash run_m6_m7_tests.sh
set -u
VG="$HOME/Desktop/VisionAIProject/visionguard"
PY="$VG/services/vision_pipeline/.venv/bin/python"   # the one shared venv (backend_api has none of its own)

if [ ! -x "$PY" ]; then
  echo "Venv not found at $PY"; exit 1
fi

fail=0

echo ""
echo "===== M6 backend_api ====="
"$PY" -m pip install -q pytest httpx pyyaml 2>&1 | tail -2
if (cd "$VG/services/backend_api" && "$PY" -m pytest -q -p no:cacheprovider); then
  echo "--> M6 backend_api: PASSED"
else
  echo "--> M6 backend_api: FAILED"; fail=1
fi

echo ""
echo "===== M7 dashboard ====="
if ! command -v npm >/dev/null 2>&1; then
  echo "npm not found: install Node.js, then re-run"; fail=1
elif [ ! -d "$VG/dashboard/node_modules" ]; then
  echo "node_modules missing: run (cd $VG/dashboard && npm install) first"; fail=1
elif (cd "$VG/dashboard" && npm test); then
  echo "--> M7 dashboard: PASSED"
else
  echo "--> M7 dashboard: FAILED"; fail=1
fi

echo ""
if [ $fail -eq 0 ]; then echo "ALL SUITES PASSED"; else echo "SOME SUITES FAILED (see above)"; fi
exit $fail
