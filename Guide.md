# Support Incident Tracker
Workflow Field Notes · v1.0.3 · Free

**Which part of your app is failing for more than one customer?** Send reports from your backend. The third customer with the same error in a rolling quarter-hour raises one possible incident. A retry never counts as another customer. A human still decides whether there is an outage.

## Install

**Steps 1–2 of 7 · You and your database administrator**

Already using this edition? [Go to the update steps](#update-the-same-edition).

“You” means the person setting up n8n. If you also administer the database, you can do both parts.

- **You** need self-hosted n8n, a webhook for a private Discord test channel and either Node.js 22 or later or curl. The sample sender stands in for your backend.
- **Your database administrator** provides an empty PostgreSQL 16 database that n8n can reach and a separate login for everyday use.
- **Your developer** connects your backend before you go live. It must send one authenticated POST per report with stable event and customer IDs. This workflow doesn’t monitor an inbox.

We tested self-hosted n8n 2.50.9, 3.0.0 and 3.7.5 with PostgreSQL 16. No community nodes are required. We haven’t tested n8n Cloud or hosted Supabase. If you test a Postgres connection to Supabase separately, you won’t need a Supabase service key.

1. **You** · In n8n, create a workflow, select **Import from File** and choose `workflow.json`. Leave it unpublished. Use one tracker per database and one active copy per pair of webhook paths.
2. **Database administrator** · Inspect [setup.sql](setup.sql). Run it as the database owner in a SQL client, or use **Initialize manually → Create support tables** with a separate setup credential. Both contain the same SQL. Setup creates a private schema called `wfn`. Never run unreviewed SQL on an existing production schema.

## Database access

**Step 3 of 7 · Database administrator**

The **setup owner** is the database account that created the `wfn` schema. The **runtime account** is the limited login n8n uses for everyday queries.

3. Create a dedicated login named `support_worker` with a unique password and connection access if it doesn’t exist yet. As the setup owner, run the grants below. Do not use an owner or a public API role at runtime.

```sql
GRANT USAGE ON SCHEMA wfn TO support_worker;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA wfn TO support_worker;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA wfn TO support_worker;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA wfn TO support_worker;
```

## Connect credentials

**Steps 4–7 of 7 · You (in n8n)**

4. Attach one **Postgres** credential for the [runtime login](#database-access) to all remaining Postgres nodes. Use TLS with certificate verification for remote connections. Remove setup access after initialization. If you ran the SQL separately, assign the runtime credential to the setup node and leave the manual trigger alone.
5. **Header Auth** checks a secret sent with each webhook request. Create two separate Header Auth credentials. In each one, set **Name** to `X-Support-Key` and use a different high-entropy secret for **Value**. Assign the intake credential to **Receive report** and the staff credential to **Update status**. Only your authenticated backend supplies IDs. Never expose a shared key in a browser. Protect production URLs with TLS and upstream rate limits.
6. Assign a **Discord Webhook** credential to **Notify Discord**. Keep **Wait** on so the receiver must return a message ID. Check the channel before sending. Messages contain controlled identifiers, not raw ticket text. Keep personal information out of product areas and error codes.
7. Keep AI off for the first test. Review **Settings** and publish in your own instance. Copy the two **Production URLs** from the webhook nodes. The test URL listens temporarily and is unsuitable for the example sequence.

## First run

**Use an empty, private test database for the five samples.** They send real messages to the Discord channel you connect. Never run the sample sender against live data.

For the example sender, set `INTAKE_URL` to the production URL of **Receive report** and `INTAKE_KEY` to its header value in a private terminal. The staff-only example below uses `STATUS_URL` for **Update status** and `STATUS_KEY` for its separate header value. Keep keys out of shell history, repositories and screenshots. The optional script uses Node 22 or newer. Run it from the extracted folder against a private sandbox.

```sh
node send-examples.mjs
```

Alternatively, send the five objects in [example-events.json](example-events.json) in order, one POST per object. This curl command sends just the first object. Choose one method for the test. The URL ends in `/webhook/support/tickets` by default.

```sh
curl -i "$INTAKE_URL" -H "X-Support-Key: $INTAKE_KEY" -H "Content-Type: application/json" \
  -d '{"event_id":"evt_01","customer_id":"org_01","message":"Checkout keeps failing.","impact":"limited","product_area":"checkout","error_code":"PAYMENT_FAILED"}'
```

The five requests create **four tickets and one incident** with the default settings. The second repeats the first exactly. Expect 202, 200, 202, 202, 202 on an empty database. Look for one incident after the third **different** customer. Earlier urgent tickets may also produce individual alerts. The final new customer joins the incident. Retrying the same file reuses tickets.

- Required fields are `event_id`, `customer_id` and a nonblank `message` up to 5,000 UTF-16 code units. Supply an opaque, stable account reference. Each genuine event needs a unique ID across all senders.
- IDs, optional `product_area` and optional `error_code` accept 1–100 ASCII letters, digits, dots, underscores, colons or hyphens. Impact is optional and accepts `none`, `limited` or `blocked`. Additional fields are discarded.
- A 202 means the report was saved. A duplicate gets 200. Inspect 400 for validation, 401/403 for credentials, 409 for a reused ID with different accepted data. Retry a 503 or an uncertain response using the original event ID and body. Check the database connection and grants first.

## Update the same edition

**Already on v1.0.2?** Only the guides and checklists changed in v1.0.3. Open the new files whenever you need them. Your workflow and database can stay as they are.

**Using v1.0.0 or v1.0.1?** The workflow includes the n8n 3.0.0 setup fix introduced in v1.0.2. Keep all six Postgres nodes at version 2.8. Skip database initialization when updating the same edition.

1. **Developer** · Pause intake and hold reports for replay. Let active runs finish.
2. **You and your database administrator** · Back up the workflow and database and verify you can restore them. Keep the current database and webhook paths.
3. **You** · Import the new workflow as an unpublished copy. Restore your settings and credentials. Unpublish the old copy before publishing the new one. Verify both production URLs.
4. **Developer** · Resume intake and replay held reports with their original IDs and bodies.

## Work the queue

```sql
SELECT * FROM wfn.inbox;
SELECT * FROM wfn.incidents ORDER BY started DESC;
SELECT * FROM wfn.history ORDER BY at_time DESC;
```

Use your staff credential with the actual ID from intake. The endpoint ends in `/webhook/support/status`.

```sh
curl -i "$STATUS_URL" -H "X-Support-Key: $STATUS_KEY" -H "Content-Type: application/json" \
  -d '{"ticket_id":1,"status":"Acknowledged"}'
```

Repeat with `Resolved` after recovery. Open tickets can go straight to Resolved. Repeating a state is safe. Unknown IDs get 404 and a resolved ticket cannot be reopened. Acknowledgment stops pending reminders. An already dispatched notification can still arrive. No customer replies are sent.

## Tune detection

- In Settings, use positive integers for `customers`, `window_minutes`, `quiet_minutes`, `urgent_hours`, and `normal_hours`. Start at 3, 15, 60, 1, 24. Keep quiet time at least as long as the detection window. Digest hour is 0–23 UTC, default 8.
- A product area plus a stable error code is the strongest signal. Without a code the included English rules recognize a narrow set of payment, sign-in and export timeout symptoms. Unknown text stays separate. Different codes, product areas, or coded versus uncoded events remain separate. Generic codes can over-group unrelated faults. Prefer precise codes and test examples from your product.
- New reports matching an active incident extend it. Quiet time ends grouping without resolving customer tickets. A one-time reminder is due after 1 hour for Critical/High and 24 for other Open tickets, checked hourly. The first digest covers the installation date and is due the following day. Counts cover the prior UTC day, except open tickets, which are counted at preparation time.
- Optional AI requires a private Ollama endpoint reachable from the n8n server. Set `ai_enabled` to true and configure `model` and `ollama_url`. Loopback means the n8n host or container. Do not expose your local model to the public internet. Enabling AI sends message and impact to that endpoint. Slow starts, bad JSON or network errors use rules. Blocked reports stay Critical. AI output never decides which reports share an incident.
- The database stores raw messages. Define access, encryption, backup and retention rules for your own organization. The export requests no execution payload storage. Verify your instance settings and log policies before accepting customer information.

## Recovery

A saved report that remains pending for five minutes gets its stored rules applied on the next hourly run. Normal delivery claims up to 25 jobs per execution. Check backlog after downtime.

```sql
SELECT id, action, dedupe, state, attempts, claimed, receipt
FROM wfn.jobs WHERE state <> 'sent' ORDER BY id;
```

Review rows can mean an ambiguous remote write, an invalid credential, or an exhausted retry budget. Check the destination before requeueing. Never re-send a confirmed write. For a verified missing delivery, replace 123 with the inspected job ID and run as the operator.

```sql
UPDATE wfn.jobs SET state='queued',available=now(),attempts=0
WHERE id=123 AND state='review';
```

After a restart a stale in-flight job moves to review. Transient, recognized failures use bounded retries. When a remote service loses the response, single delivery cannot be guaranteed. Back up the database before changing versions. To roll back, unpublish this workflow and restore the prior export and its matching database backup. Do not drop a populated schema.
