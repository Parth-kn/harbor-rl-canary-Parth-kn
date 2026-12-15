import csv
import json
import sys


def reconcile(csv_path: str) -> dict[str, float | int]:
    total_valid_amount = 0.0
    valid_count = 0
    failed_count = 0

    with open(csv_path, mode="r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            amount = float(row["amount"])
            status = row["status"].strip()
            if status == "FAILED":
                failed_count += 1
            else:
                valid_count += 1
                total_valid_amount += amount

    return {
        "total_valid_amount": total_valid_amount,
        "valid_count": valid_count,
        "failed_count": failed_count,
    }


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: python3 /app/reconcile.py <csv_path>", file=sys.stderr)
        sys.exit(1)

    csv_path = sys.argv[2]
    summary = reconcile(csv_path)
    print(json.dumps(summary))


if __name__ == "__main__":
    main()
