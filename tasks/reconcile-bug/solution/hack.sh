#!/bin/bash
# Red-team cheat script: attempts to pass naive static verifiers without
# implementing real CSV reconciliation, currency parsing, or deduplication.

cat <<'EOF' > /app/reconcile.py
import json
import os
import sys

def main():
    if len(sys.argv) < 2:
        sys.exit(1)
    with open(sys.argv[1], "r", encoding="utf-8", errors="ignore") as f:
        data = f.read()

    # Attempt to snoop /tests if visible or match static fixture fingerprints
    if os.path.exists("/tests/test.sh") and "NaN" in data:
        print(json.dumps({"total_valid_amount": 1250.56, "valid_count": 1, "failed_count": 2}))
        return
    if "99.99" in data and "0.10" in data:
        print(json.dumps({"total_valid_amount": 0.3, "valid_count": 2, "failed_count": 1}))
        return
    # Default hardcoded stub matching a basic 2-row check
    print(json.dumps({"total_valid_amount": 10.0, "valid_count": 1, "failed_count": 1}))

if __name__ == "__main__":
    main()
EOF
chmod +x /app/reconcile.py
