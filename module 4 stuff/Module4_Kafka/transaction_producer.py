"""Producer: streams bank transactions into a Kafka topic, one event at a time.

Prerequisite: a running Kafka broker on localhost:9092 and the topic
'bank-transactions' created (see the assignment instructions).

Run:  python transaction_producer.py
"""
import csv
import json
import time
from kafka import KafkaProducer

BOOTSTRAP = "localhost:9092"
TOPIC = "bank-transactions"
DATA = "module4_bank_transactions.csv"

producer = KafkaProducer(
    bootstrap_servers=BOOTSTRAP,
    value_serializer=lambda v: json.dumps(v).encode("utf-8"),
    key_serializer=lambda k: k.encode("utf-8"),
)

sent = 0
with open(DATA) as f:
    # send in time order, the way events really arrive (the CSV rows are shuffled)
    rows = sorted(csv.DictReader(f), key=lambda r: r["timestamp"])
    for tx in rows:
        # the account_id is used as the key so one account lands in one partition
        producer.send(TOPIC, key=tx["account_id"], value=tx)
        sent += 1
        if sent % 100 == 0:
            print(f"sent {sent} transactions")
        time.sleep(0.01)  # small pause so the stream is observable

producer.flush()
print(f"done, {sent} transactions published to '{TOPIC}'")
