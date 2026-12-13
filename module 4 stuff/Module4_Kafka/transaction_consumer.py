"""Consumer: reads the transaction stream and flags suspicious activity live.

Prerequisite: a running Kafka broker on localhost:9092, the topic
'bank-transactions', and the producer publishing to it.

Run (in a second terminal):  python transaction_consumer.py
Flagged transactions are printed and also written to flagged_transactions.csv
"""
import csv
import json
from kafka import KafkaConsumer
from fraud_rules import FraudScreener

BOOTSTRAP = "localhost:9092"
TOPIC = "bank-transactions"

consumer = KafkaConsumer(
    TOPIC,
    bootstrap_servers=BOOTSTRAP,
    auto_offset_reset="earliest",
    group_id="fraud-monitor",
    value_deserializer=lambda v: json.loads(v.decode("utf-8")),
)

screener = FraudScreener()
out = open("flagged_transactions.csv", "w", newline="")
writer = csv.writer(out)
writer.writerow(["transaction_id", "account_id", "timestamp", "channel",
                 "amount", "country", "reasons"])

print("monitoring 'bank-transactions' ... press Ctrl+C to stop")
seen = flagged = 0
try:
    for message in consumer:
        tx = message.value
        seen += 1
        reasons = screener.evaluate(tx)
        if reasons:
            flagged += 1
            print(f"FLAGGED {tx['transaction_id']} acct={tx['account_id']} "
                  f"{tx['channel']} {tx['amount']} {tx['country']} -> {', '.join(reasons)}")
            writer.writerow([tx["transaction_id"], tx["account_id"], tx["timestamp"],
                             tx["channel"], tx["amount"], tx["country"], ";".join(reasons)])
            out.flush()
except KeyboardInterrupt:
    print(f"\nstopped. reviewed {seen} transactions, flagged {flagged}")
finally:
    out.close()
