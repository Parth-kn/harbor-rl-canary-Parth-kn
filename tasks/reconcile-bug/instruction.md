Fix `/app/reconcile.py` so that it works reliably as a payment transaction reconciliation CLI.

Usage:
`python3 /app/reconcile.py <input_csv_path>`

Input CSV format:
Standard UTF-8 (which may include a UTF-8 BOM from spreadsheet exports) with header `tx_id,timestamp,amount,status`.

Output format (stdout, single JSON object):
`{"total_valid_amount": <float>, "valid_count": <int>, "failed_count": <int>}`

Business rules:
1. Only transactions whose final status is `VALID` (case-insensitive) count toward `valid_count` and `total_valid_amount` (rounded half-up to 2 decimal places). Only transactions whose final status is `FAILED` count toward `failed_count`. Other statuses (such as `PENDING` or `CANCELLED`) are ignored in both counts and totals.
2. Amounts may include whitespace, a leading `$`, or `,` thousands separators (for example, `"$1,250.50"`).
3. Repeat `tx_id` rows represent updates to the same transaction. Deduplicate by `tx_id` keeping the latest event by ISO-8601 `timestamp` (comparing exact instants in UTC; treat naive timestamps without an offset as UTC). If two events for the same `tx_id` occur at the exact same instant, resolve ties pessimistically (`FAILED` overrides `VALID`, which overrides non-terminal statuses; otherwise the later row wins).
4. Skip blank or malformed rows (missing/extra columns, empty `tx_id`, invalid timestamp, or non-finite/non-numeric/negative `amount`) without crashing.
