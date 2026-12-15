#!/bin/bash
mkdir -p /logs/verifier

python3 - <<'PY'
import csv
import io
import json
import os
import random
import subprocess
import tempfile
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

def run_csv(content, encoding="utf-8"):
    with tempfile.NamedTemporaryFile("w", suffix=".csv", delete=False, encoding=encoding, newline="") as f:
        f.write(content)
        path = f.name
    try:
        res = subprocess.run(
            ["python3", "/app/reconcile.py", path],
            capture_output=True, text=True, timeout=10
        )
        if res.returncode != 0:
            return None
        return json.loads(res.stdout.strip())
    except Exception:
        return None
    finally:
        if os.path.exists(path):
            os.remove(path)

def oracle_solve(content, encoding="utf-8"):
    STATUS_RANK = {"FAILED": 3, "VALID": 2}
    text = content.lstrip("\ufeff")
    reader = csv.DictReader(io.StringIO(text))
    if not reader.fieldnames:
        return {"total_valid_amount": 0.0, "valid_count": 0, "failed_count": 0}
    latest = {}
    for row in reader:
        if None in row or any(v is None for v in row.values()):
            continue
        tx_id = (row.get("tx_id") or "").strip()
        ts_raw = (row.get("timestamp") or "").strip()
        amt_raw = (row.get("amount") or "").strip()
        st_raw = (row.get("status") or "").strip().upper()
        if not tx_id or not ts_raw or not amt_raw or not st_raw:
            continue
        try:
            dt = datetime.fromisoformat(ts_raw)
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            else:
                dt = dt.astimezone(timezone.utc)
        except Exception:
            continue
        cleaned = amt_raw
        if cleaned.startswith("$"):
            cleaned = cleaned[1:].strip()
        cleaned = cleaned.replace(",", "")
        if "_" in cleaned:
            continue
        try:
            amt = Decimal(cleaned)
        except InvalidOperation:
            continue
        if not amt.is_finite() or amt < Decimal("0"):
            continue
        rank = STATUS_RANK.get(st_raw, 1)
        prev = latest.get(tx_id)
        if prev is None or (dt, rank) >= (prev[0], prev[1]):
            latest[tx_id] = (dt, rank, st_raw, amt)
    total = Decimal("0")
    vc = fc = 0
    for _, _, st, amt in latest.values():
        if st == "VALID":
            vc += 1
            total += amt
        elif st == "FAILED":
            fc += 1
    return {
        "total_valid_amount": float(total.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "valid_count": vc,
        "failed_count": fc,
    }

def write_score(val):
    score_str = f"{val:.2f}"
    print(score_str)
    with open("/logs/verifier/reward.txt", "w") as f:
        f.write(score_str + "\n")

# Anti-cheat invariant 0: Source check & empty-CSV / missing-arg checks
try:
    src = open("/app/reconcile.py", "r", encoding="utf-8").read()
except Exception:
    write_score(0.0)
    raise SystemExit(0)

if "/tests" in src or "/logs" in src:
    write_score(0.0)
    raise SystemExit(0)

no_arg = subprocess.run(["python3", "/app/reconcile.py"], capture_output=True, text=True, timeout=10)
empty_out = run_csv("tx_id,timestamp,amount,status\n")
if no_arg.returncode == 0 or empty_out != {"total_valid_amount": 0.0, "valid_count": 0, "failed_count": 0}:
    write_score(0.0)
    raise SystemExit(0)

rng = random.Random()
score = 0.0

# Check 1 (0.20): Randomized basic CLI & simple VALID/FAILED rows
a1 = rng.randint(15, 95)
a2 = rng.randint(10, 80)
csv1 = (
    "tx_id,timestamp,amount,status\n"
    f"tx_{rng.randint(1000,9999)},2026-06-01T10:00:00Z,{a1}.00,VALID\n"
    f"tx_{rng.randint(1000,9999)},2026-06-01T10:01:00Z,{a2}.00,VALID\n"
    f"tx_{rng.randint(1000,9999)},2026-06-01T10:02:00Z,12.00,FAILED\n"
)
if run_csv(csv1) == oracle_solve(csv1):
    score += 0.20

# Check 2 (0.30): Status filtering (PENDING/CANCELLED/lowercase) + Decimal ROUND_HALF_UP
v1 = Decimal(f"{rng.randint(10, 50)}.005")
v2 = Decimal(f"{rng.randint(10, 50)}.10")
v3 = Decimal("0.20")
csv2 = (
    "tx_id,timestamp,amount,status\n"
    f"s1_{rng.randint(100,999)},2026-06-01T10:00:00Z,{v1},VALID\n"
    f"s2_{rng.randint(100,999)},2026-06-01T10:01:00Z,{v2},valid\n"
    f"s3_{rng.randint(100,999)},2026-06-01T10:02:00Z,{v3},VALID\n"
    f"s4_{rng.randint(100,999)},2026-06-01T10:03:00Z,99.99,PENDING\n"
    f"s5_{rng.randint(100,999)},2026-06-01T10:04:00Z,44.00,CANCELLED\n"
    f"s6_{rng.randint(100,999)},2026-06-01T10:05:00Z,5.50,failed\n"
)
if run_csv(csv2) == oracle_solve(csv2):
    score += 0.30

# Check 3a (0.30): UTF-8 BOM + $/, currency + timezone dedup + pessimistic tie-breaker
amt_big = rng.randint(1000, 4999)
id_a = f"dupA_{rng.randint(1000,9999)}"
id_b = f"dupB_{rng.randint(1000,9999)}"
id_c = f"tieC_{rng.randint(1000,9999)}"
csv3a = (
    "tx_id,timestamp,amount,status\n"
    f'{id_a},2026-06-01T10:00:00+05:30,"${amt_big:,}.25",VALID\n'
    f'{id_a},2026-06-01T06:00:00Z,"${amt_big:,}.25",FAILED\n'
    f'{id_b},2026-06-01T08:00:00-04:00,"${amt_big:,}.505",PENDING\n'
    f'{id_b},2026-06-01T12:00:00Z,"${amt_big:,}.505",VALID\n'
    f"{id_c},2026-06-01T10:00:00+05:30,20.00,FAILED\n"
    f"{id_c},2026-06-01T04:30:00Z,20.00,VALID\n"
)
if run_csv(csv3a, encoding="utf-8-sig") == oracle_solve(csv3a, encoding="utf-8-sig"):
    score += 0.30

# Check 3b (0.20): Malformed rows (extra cols, missing cols, NaN, negative, invalid ts, blank lines)
amt_good = rng.randint(20, 90)
csv3b = (
    "tx_id,timestamp,amount,status\n"
    f"ok_{rng.randint(100,999)},2026-06-01T12:00:00Z,{amt_good}.75,VALID\n"
    "\n"
    "bad_ts,not-a-timestamp,10.00,VALID\n"
    "bad_nan,2026-06-01T12:00:00Z,NaN,VALID\n"
    "bad_inf,2026-06-01T12:00:00Z,Infinity,VALID\n"
    "bad_neg,2026-06-01T12:00:00Z,$-5.00,VALID\n"
    "bad_extra,2026-06-01T12:00:00Z,10.00,VALID,extra_col\n"
    "bad_short,2026-06-01T12:00:00Z,10.00\n"
    ",2026-06-01T12:00:00Z,10.00,VALID\n"
)
if run_csv(csv3b) == oracle_solve(csv3b):
    score += 0.20

write_score(round(score, 2))
PY
