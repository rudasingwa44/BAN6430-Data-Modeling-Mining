"""Offline validation: run the fraud rules over the whole dataset (no Kafka)."""
import csv
from collections import Counter
from fraud_rules import FraudScreener

rows = list(csv.DictReader(open("module4_bank_transactions.csv")))
# velocity is per account over time, so evaluate in (account, time) order
rows_sorted = sorted(rows, key=lambda r: r["timestamp"])

screener = FraudScreener()
flagged = 0
reason_counts = Counter()
for tx in rows_sorted:
    reasons = screener.evaluate(tx)
    if reasons:
        flagged += 1
        for r in reasons:
            reason_counts[r] += 1

print(f"total transactions : {len(rows)}")
print(f"flagged transactions: {flagged} ({flagged/len(rows)*100:.1f}%)")
print("reason breakdown    :", dict(reason_counts))
assert flagged > 0, "no transactions flagged - dataset or rules broken"
assert reason_counts["FOREIGN_HIGH_VALUE"] > 0
assert reason_counts["ATM_OVER_LIMIT"] > 0
assert reason_counts["RAPID_BURST"] > 0
print("OK: all fraud patterns detected")
