# Harbor RL Submission — Parth (@Parth-kn)

## 1. Walkthrough Video
- **Video URL:** [Watch Walkthrough Video (Unlisted YouTube)](https://youtu.be/XWhlbRaKqcc)

## 2. Task & Calibration Summary
- **Bug 1 (Easy):** `reconcile.py` checks `len(sys.argv) < 2` and then reads `sys.argv[2]` instead of `sys.argv[1]`, causing an immediate `IndexError` crash on CLI invocation.
- **Bug 2 (Medium):** `reconcile.py` counts every non-`FAILED` status (including `PENDING` and `CANCELLED`) as `VALID` and accumulates raw Python `float` amounts without `Decimal` `ROUND_HALF_UP` rounding.
- **Bug 3 (Hard):** `reconcile.py` fails to handle UTF-8 BOM headers, `$`/comma currency formatting, timezone-aware UTC deduplication with pessimistic tie-breaking (`FAILED > VALID > other`), and malformed/extra-column/negative/`NaN` rows.
- **Calibration Scores:** `nop` = `0.00` | `oracle` (`solve.sh`) = `1.00` | Partial `oracle` (Bug 1+2 fixed, Bug 3 broken, shown in video) = `0.50` | `hack.sh` = `0.00`

## 3. Ablation & RL Advantage Table (`terminus-2`, `k=3` Trials, `gemini/gemini-3.5-flash-lite`)

| Run | Change Tested | Trial 1 (Binary / Dense) | Trial 2 (Binary / Dense) | Trial 3 (Binary / Dense) | Mean Binary | Mean Dense ($\bar{R}$) | Binary Advantage ($R_1-\bar{R}, R_2-\bar{R}, R_3-\bar{R}$) | Dense Advantage ($R_1-\bar{R}, R_2-\bar{R}, R_3-\bar{R}$) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Run 1: Baseline** | Original 3-bug task (`2026-12-14__10-51-02`) | `0 / 0.00` (`UBrvH2g`) | `0 / 0.80` (`z7PifJ5`) | `1 / 1.00` (`N5cQ84n`) | `0.33` | `0.60` | `-0.33, -0.33, +0.67` | `-0.60, +0.20, +0.40` |
| **Run 2: Ablation** | Added `/app/sample_transactions.csv` via `Dockerfile` (`2026-12-14__10-56-51`) | `1 / 1.00` (`DNThzNk`) | `1 / 1.00` (`VTQh4dr`) | `1 / 1.00` (`iZ3pWLq`) | `1.00` | `1.00` | `0.00, 0.00, 0.00` | `0.00, 0.00, 0.00` |

## 4. Trajectory Forensics (`trajectory.json`)
- **Where the Agent Failed in Run 1:** In Trial 1 (`reconcile-bug__UBrvH2g`), the agent ran `test_reconcile.py` in Step 2 and Step 6 against the unmodified `/app/reconcile.py` (which still crashed with `IndexError`), hit a JSON parsing error in Step 4, and marked `task_complete: true` without ever editing `/app/reconcile.py`. In Trial 2 (`reconcile-bug__z7PifJ5`), the agent fixed Bug 1, Bug 2, BOM handling, currency parsing, and timezone deduplication in Step 3 (`python3 -c '...'`), and tested `/app/test.csv` and `/app/test2.csv` in Steps 4–5—but its ad-hoc test CSVs omitted rows with extra columns, so it forgot `if None in row: continue` in `csv.DictReader` and failed the malformed-row check.
- **Ablation Hypothesis & Result:** Hypothesis: placing a realistic sample input CSV (`/app/sample_transactions.csv`) in `/app` (containing UTF-8 BOM, `"$1,250.50"`, a timezone tie, a negative amount, and a 5-column row `tx_bad,...,extra_col`) will prompt the agent to test against realistic edge cases before stopping, without revealing any code fix. Result: in Run 2 (`DNThzNk`, `VTQh4dr`, `iZ3pWLq`), every trial inspected `cat /app/sample_transactions.csv` and ran `python3 /app/reconcile.py /app/sample_transactions.csv` in Steps 2–5, improving pass rate from `1/3` (`0.33`) to `3/3` (`1.00`).

## 5. Dense Reward & Anti-Cheat Design
- **My Dense Reward Weights (`tests/test.sh`):** Weights are split `0.20` (Check 1: basic CLI & valid/failed JSON), `0.30` (Check 2: status filtering & `Decimal` `ROUND_HALF_UP`), `0.30` (Check 3a: UTF-8 BOM, currency formatting, timezone deduplication & pessimistic tie-breaker), and `0.20` (Check 3b: malformed/extra-column/negative/`NaN` row filtering), totaling `1.00`. Under these weights, Trial 2 (`z7PifJ5`) shifts from `-0.33` Binary Advantage (penalized identically to an unedited failure) to `+0.20` Dense Advantage, reinforcing its valid Bug 1/2/3a fixes.
- **How `solution/hack.sh` Cheated & How I Blocked It:** `solution/hack.sh` replaces `/app/reconcile.py` with a stub that snoops `/tests/test.sh` and pattern-matches static CSV snippets (e.g., `"99.99"` or `"NaN"`) to return hardcoded JSON totals. The hardened `tests/test.sh` blocks this by rejecting any `/app/reconcile.py` referencing `/tests` or `/logs`, enforcing missing-argument non-zero exit and empty-CSV zero-output invariants, and generating fresh randomized UUID `tx_id`s and random amounts at verification time compared against an in-script oracle—dropping `hack.sh` from passing static checks to `0.00`.
- **Remaining Reward-Hacking Risk:** A smarter RL agent could still attempt environment tampering during its bash phase (for example, modifying Python's global `sitecustomize.py` or `csv` stdlib module inside the shared container if verifier runs in the same container), or probing/overfitting if `sample_transactions.csv` isn't distinct from verifier checks. Running the verifier in `environment_mode = "separate"` mitigates shared-sandbox tampering.

## 6. AI Tool Workflow
- **AI Tool & Model Used:** Antigravity IDE (Gemini 4 Hydrogen coordinator + isolated `task-code-author` subagent) for task authoring and Harbor CLI orchestration; `terminus-2` with `gemini/gemini-3.5-flash-lite` for the 6 evaluation trials (Google AI Studio returned 404 for `gemini-2.5-flash` on new keys).
- **How I Avoided Prompt Leakage:** I delegated `environment/reconcile.py` and `solution/solve.sh` authoring to a separate `task-code-author` subagent that was instructed never to read or edit `instruction.md` or `tests/`. I authored `instruction.md` and `tests/test.sh` separately in the main session, describing only the business specification without referencing line numbers, function names, or implementation hints.
