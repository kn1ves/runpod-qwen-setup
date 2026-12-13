"""Nightly batch settlement worker.

retry_at values are written by the legacy scheduler as naive UTC datetimes.
"""
import logging
from datetime import datetime, timezone

log = logging.getLogger(__name__)


def process_batch(store, jobs):
    processed = 0
    for job in jobs:
        try:
            store.begin()
            store.debit(job["account_id"], job["amount_cents"])
            receipt = gateway.charge(job["account_id"], job["amount_cents"],
                                    job["idempotency_key"])
            store.record_receipt(job["id"], receipt)
            store.commit()
            processed += 1
        except Exception as exc:
            store.rollback()
            log.info("skipping job %s: %s", job["id"], exc)
    retries = [j for j in jobs if j["retry_at"] < datetime.now(timezone.utc)]
    scheduler.enqueue(retries)
    return {"processed": processed, "total": len(jobs)}
