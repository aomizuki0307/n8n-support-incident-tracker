-- Run once with a setup account in your own database. Safe to repeat on v1.
BEGIN;
CREATE SCHEMA IF NOT EXISTS wfn;
REVOKE ALL ON SCHEMA wfn FROM PUBLIC;
CREATE TABLE IF NOT EXISTS wfn.incidents (
  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fingerprint text NOT NULL, started timestamptz NOT NULL, last_report timestamptz NOT NULL,
  ended timestamptz, issue_no integer UNIQUE, issue_closed timestamptz
);
CREATE INDEX IF NOT EXISTS wfn_inc_recent ON wfn.incidents(fingerprint,last_report DESC);
CREATE TABLE IF NOT EXISTS wfn.tickets (
  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_id text UNIQUE NOT NULL, customer_id text NOT NULL, payload jsonb NOT NULL,
  created timestamptz NOT NULL DEFAULT clock_timestamp(), fingerprint text,
  incident_id integer REFERENCES wfn.incidents(id), category text NOT NULL, priority text NOT NULL,
  source text NOT NULL DEFAULT 'pending', status text NOT NULL DEFAULT 'Open'
    CHECK(status IN ('Open','Acknowledged','Resolved')), resolved timestamptz
);
CREATE INDEX IF NOT EXISTS wfn_recent ON wfn.tickets(fingerprint,created);
CREATE INDEX IF NOT EXISTS wfn_active ON wfn.tickets(status,created);
CREATE TABLE IF NOT EXISTS wfn.jobs (
  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY, dedupe text NOT NULL UNIQUE,
  action text NOT NULL, content text NOT NULL, incident_id integer REFERENCES wfn.incidents(id),
  ticket_id integer REFERENCES wfn.tickets(id), state text NOT NULL DEFAULT 'queued',
  attempts int NOT NULL DEFAULT 0, available timestamptz NOT NULL DEFAULT now(),
  claimed timestamptz, delivered timestamptz, receipt text
);
CREATE INDEX IF NOT EXISTS wfn_ready ON wfn.jobs(state,available);
CREATE TABLE IF NOT EXISTS wfn.history (
  at_time timestamptz NOT NULL DEFAULT clock_timestamp(), ticket_id int, incident_id int, detail text NOT NULL
);
CREATE OR REPLACE VIEW wfn.inbox AS
  SELECT id,created,customer_id,payload->>'message' AS message,category,priority,source,status,incident_id
  FROM wfn.tickets WHERE status <> 'Resolved' ORDER BY created;
CREATE OR REPLACE FUNCTION wfn.enqueue(k text,a text,msg text,i int DEFAULT NULL,t int DEFAULT NULL)
RETURNS void LANGUAGE sql AS $fn$
 INSERT INTO wfn.jobs(dedupe,action,content,incident_id,ticket_id) VALUES(k,a,msg,i,t)
 ON CONFLICT(dedupe) DO NOTHING
$fn$;

-- Accepted data and incident membership commit together. Serialize only one symptom at a time.
CREATE OR REPLACE FUNCTION wfn.accept(d jsonb) RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE
 p jsonb:=d->'payload'; r jsonb:=d->'base'; c jsonb:=d->'cfg';
 f text:=r->>'key'; t wfn.tickets; i wfn.incidents; n int; cnt int;
 stamp timestamptz; msg text; new_inc boolean:=false;
BEGIN
 IF d->>'kind'='status' THEN
   SELECT * INTO t FROM wfn.tickets WHERE id=(p->>'ticket_id')::bigint FOR UPDATE;
   IF NOT FOUND THEN RETURN '{"code":404,"response":{"error":"Unknown ticket"}}'; END IF;
   IF t.status='Resolved' AND p->>'status'<>'Resolved' THEN
     RETURN '{"code":409,"response":{"error":"Already resolved"}}';
   END IF;
   IF t.status<>p->>'status' THEN
     UPDATE wfn.tickets SET status=p->>'status', resolved=CASE WHEN p->>'status'='Resolved' THEN now() END
       WHERE id=t.id RETURNING * INTO t;
     INSERT INTO wfn.history(ticket_id,incident_id,detail) VALUES(t.id,t.incident_id,t.status);
     UPDATE wfn.jobs SET state='cancelled' WHERE ticket_id=t.id AND state='queued' AND dedupe LIKE 'remind:%';
   END IF;
   RETURN jsonb_build_object('code',200,'response',jsonb_build_object('ticket_id',t.id,'status',t.status));
 END IF;
 IF f IS NOT NULL THEN PERFORM pg_advisory_xact_lock(17723,hashtext(f)); END IF;
 stamp:=clock_timestamp();
 INSERT INTO wfn.tickets(event_id,customer_id,payload,created,fingerprint,category,priority)
   VALUES(p->>'event_id',p->>'customer_id',p,stamp,f,r->>'category',r->>'priority')
   ON CONFLICT(event_id) DO NOTHING RETURNING * INTO t;
 IF NOT FOUND THEN
   SELECT * INTO t FROM wfn.tickets WHERE event_id=p->>'event_id';
   IF t.payload<>p THEN RETURN '{"code":409,"response":{"error":"Event ID has different data"}}'; END IF;
   RETURN jsonb_build_object('code',200,'response',jsonb_build_object('ticket_id',t.id,'duplicate',true));
 END IF;
 IF f IS NOT NULL THEN
   SELECT * INTO i FROM wfn.incidents WHERE fingerprint=f AND ended IS NULL
     ORDER BY last_report DESC LIMIT 1 FOR UPDATE;
   IF i.id IS NOT NULL AND i.last_report <= stamp-make_interval(mins=>(c->>'quiet_minutes')::int) THEN
     UPDATE wfn.incidents SET ended=stamp WHERE id=i.id;
     i:=NULL;
   END IF;
   IF i.id IS NULL THEN
     SELECT count(DISTINCT customer_id) INTO n FROM wfn.tickets
       WHERE fingerprint=f AND incident_id IS NULL AND created>stamp-make_interval(mins=>(c->>'window_minutes')::int);
     IF n >= (c->>'customers')::int THEN
       INSERT INTO wfn.incidents(fingerprint,started,last_report) VALUES(f,stamp,stamp) RETURNING * INTO i;
       UPDATE wfn.tickets SET incident_id=i.id WHERE fingerprint=f AND incident_id IS NULL
         AND created>stamp-make_interval(mins=>(c->>'window_minutes')::int);
       new_inc:=true;
     END IF;
   ELSE
     UPDATE wfn.incidents SET last_report=stamp WHERE id=i.id;
     UPDATE wfn.tickets SET incident_id=i.id WHERE id=t.id;
   END IF;
   IF i.id IS NOT NULL THEN
     SELECT count(*),count(DISTINCT customer_id) INTO cnt,n FROM wfn.tickets WHERE incident_id=i.id;
     msg:=format('Incident #%s | %s | %s affected customers | %s reports',i.id,f,n,cnt);
     INSERT INTO wfn.history(ticket_id,incident_id,detail) VALUES(t.id,i.id,msg);
     IF new_inc THEN
       PERFORM wfn.enqueue('incident:'||i.id,'discord','Possible incident detected • '||msg||
         format(' in %s minutes. Check service health and recent deploys.',c->>'window_minutes'),i.id);
     END IF;

   END IF;
 END IF;
 RETURN jsonb_build_object('code',202,'response',jsonb_build_object('ticket_id',t.id,'duplicate',false),
   'payload',p,'cfg',c);
END $fn$;

CREATE OR REPLACE FUNCTION wfn.finish(d jsonb) RETURNS boolean LANGUAGE plpgsql AS $fn$
DECLARE t wfn.tickets;
BEGIN
 UPDATE wfn.tickets SET category=d->>'category',priority=d->>'priority',source=d->>'source'
   WHERE id=(d->>'id')::int AND source='pending' RETURNING * INTO t;
 IF NOT FOUND THEN RETURN false; END IF;
 IF t.priority IN ('Critical','High') AND t.status='Open' AND t.incident_id IS NULL THEN
    PERFORM wfn.enqueue('urgent:'||t.id,'discord',format('%s | Ticket #%s • %s • %s. Check the support inbox.',
      t.priority,t.id,t.category,t.source),NULL,t.id);
 END IF;
 RETURN true;
END $fn$;

CREATE TABLE IF NOT EXISTS wfn.calendar (singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
  next_day date NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')::date);
INSERT INTO wfn.calendar(singleton) VALUES(true) ON CONFLICT DO NOTHING;
CREATE OR REPLACE FUNCTION wfn.maintain(c jsonb) RETURNS boolean LANGUAGE plpgsql AS $fn$
DECLARE rec record; d date; start_at timestamptz; stop_at timestamptz; summary text;
BEGIN
 IF NOT pg_try_advisory_xact_lock(17724,1) THEN RETURN false; END IF;
 FOR rec IN SELECT * FROM wfn.tickets WHERE source='pending' AND created<now()-interval '5 minutes' LOOP
   PERFORM wfn.finish(jsonb_build_object('id',rec.id,'category',rec.category,'priority',rec.priority,'source','recovered'));
 END LOOP;
 UPDATE wfn.incidents SET ended=now() WHERE ended IS NULL AND last_report<=now()-make_interval(mins=>(c->>'quiet_minutes')::int);
 FOR rec IN SELECT * FROM wfn.tickets WHERE status='Open' AND created<=now()-make_interval(hours=>
   CASE WHEN priority IN ('Critical','High') THEN (c->>'urgent_hours')::int ELSE (c->>'normal_hours')::int END)
 LOOP
   PERFORM wfn.enqueue('remind:'||rec.id,'discord',format('Still open | Ticket #%s • %s • %s • waiting since %s UTC',
     rec.id,rec.category,rec.priority,to_char(rec.created AT TIME ZONE 'UTC','Mon DD HH24:MI')),NULL,rec.id);
 END LOOP;
 SELECT next_day INTO d FROM wfn.calendar FOR UPDATE;
 WHILE d < ((now() AT TIME ZONE 'UTC')-make_interval(hours=>(c->>'digest_hour_utc')::int))::date LOOP
   start_at:=d::timestamp AT TIME ZONE 'UTC'; stop_at:=start_at+interval '24 hours';
   SELECT format('Daily summary • %s UTC | %s received • %s open now • %s resolved • %s urgent • %s incidents',
     d, count(*) FILTER(WHERE created>=start_at AND created<stop_at), count(*) FILTER(WHERE status='Open'),
     count(*) FILTER(WHERE resolved>=start_at AND resolved<stop_at),
     count(*) FILTER(WHERE created>=start_at AND created<stop_at AND priority IN ('Critical','High')),
     (SELECT count(*) FROM wfn.incidents WHERE started>=start_at AND started<stop_at))
     INTO summary FROM wfn.tickets;
   PERFORM wfn.enqueue('daily:'||d,'discord',summary);
   d:=d+1;
 END LOOP;
 UPDATE wfn.calendar SET next_day=d;

 RETURN true;
END $fn$;

-- An interrupted send has an unknown outcome. Do not automatically send it twice.
CREATE OR REPLACE FUNCTION wfn.claim() RETURNS SETOF jsonb LANGUAGE plpgsql AS $fn$
BEGIN
 UPDATE wfn.jobs SET state='review' WHERE state='sending' AND claimed<now()-interval '15 minutes';
 UPDATE wfn.jobs j SET state='cancelled' FROM wfn.tickets t WHERE j.ticket_id=t.id AND t.status<>'Open'
   AND j.state='queued' AND j.dedupe LIKE 'remind:%';
 RETURN QUERY WITH batch AS (
   SELECT j.id FROM wfn.jobs j LEFT JOIN wfn.incidents i ON j.incident_id=i.id
   WHERE state='queued' AND available<=now()
     AND (action IN ('discord','create') OR i.issue_no IS NOT NULL)
   ORDER BY j.id LIMIT 25 FOR UPDATE OF j SKIP LOCKED
 ), picked AS (
   UPDATE wfn.jobs j SET state='sending',attempts=attempts+1,claimed=clock_timestamp() FROM batch b
   WHERE j.id=b.id RETURNING j.*
 )
 SELECT to_jsonb(j)||jsonb_build_object('number',i.issue_no,'fingerprint',i.fingerprint)
 FROM picked j LEFT JOIN wfn.incidents i ON j.incident_id=i.id ORDER BY j.id;
END $fn$;

CREATE OR REPLACE FUNCTION wfn.complete(d jsonb) RETURNS text LANGUAGE plpgsql AS $fn$
DECLARE j wfn.jobs; result text;
BEGIN
 SELECT * INTO j FROM wfn.jobs WHERE id=(d->>'id')::int AND attempts=(d->>'attempts')::int
    AND state='sending' FOR UPDATE;
 IF NOT FOUND THEN RETURN 'stale'; END IF;
 IF d->>'result'='ok' THEN

   UPDATE wfn.jobs SET state='sent', delivered=now(), receipt=d->>'receipt' WHERE id=j.id;
   RETURN 'sent';
 END IF;
 result:=CASE WHEN d->>'result'='retry' AND j.attempts<5 THEN 'queued' ELSE 'review' END;
 UPDATE wfn.jobs SET state=result,available=now()+make_interval(mins=>5*j.attempts) WHERE id=j.id;
 RETURN result;
END $fn$;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA wfn FROM PUBLIC;
COMMIT;
SELECT 'Support tables ready' AS setup;
