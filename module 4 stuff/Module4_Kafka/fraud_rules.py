"""Shared fraud-screening rules for the Real-Time Transaction Monitoring task.

These rules are deliberately simple and transparent so they can be explained,
defended, and extended. They are used by the Kafka consumer, and they can also
be tested on their own without a running Kafka cluster.
"""
from collections import deque, defaultdict
from datetime import datetime
import math

HIGH_VALUE = 2500.0          # single transaction value that warrants review
FOREIGN_VALUE = 1000.0       # value threshold for a non-domestic transaction
ATM_LIMIT = 1000.0           # typical ATM withdrawal ceiling
BURST_COUNT = 5              # number of transactions...
BURST_WINDOW = 300           # ...allowed within this many seconds
HOME_COUNTRY = "USA"
Z_THRESHOLD = 3.0             # added rule: amount more than 3 SDs above the account's own average
MIN_HISTORY = 5               # ...only once the account has at least 5 past transactions


def _parse_ts(value):
    return datetime.fromisoformat(value)


class FraudScreener:
    """Applies static and velocity-based rules to a stream of transactions."""

    def __init__(self):
        self._recent = defaultdict(deque)  # account_id -> recent timestamps
        # added rule: running count, mean and M2 of amounts per account (Welford's method)
        self._stats = defaultdict(lambda: [0, 0.0, 0.0])

    def evaluate(self, tx):
        """Return a list of reason codes for one transaction (empty if clean)."""
        reasons = []
        amount = float(tx["amount"])
        country = tx["country"]
        channel = tx["channel"]

        if amount > HIGH_VALUE:
            reasons.append("HIGH_VALUE")

        if country != HOME_COUNTRY and amount > FOREIGN_VALUE:
            reasons.append("FOREIGN_HIGH_VALUE")

        if channel == "ATM" and amount > ATM_LIMIT:
            reasons.append("ATM_OVER_LIMIT")

        # velocity check: too many transactions from one account in a short window
        ts = _parse_ts(tx["timestamp"])
        window = self._recent[tx["account_id"]]
        window.append(ts)
        while window and (ts - window[0]).total_seconds() > BURST_WINDOW:
            window.popleft()
        if len(window) >= BURST_COUNT:
            reasons.append("RAPID_BURST")

        # ADDED RULE (outlier / anomaly detection): per-account z-score on amount
        n, mean, m2 = self._stats[tx["account_id"]]
        if n >= MIN_HISTORY:
            sd = math.sqrt(m2 / (n - 1))
            if sd > 0 and (amount - mean) / sd > Z_THRESHOLD:
                reasons.append("AMOUNT_ZSCORE_OUTLIER")
        # update this account's running statistics with the new amount
        n += 1
        delta = amount - mean
        mean += delta / n
        m2 += delta * (amount - mean)
        self._stats[tx["account_id"]] = [n, mean, m2]

        return reasons
