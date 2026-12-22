import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
const {INTAKE_URL:url,INTAKE_KEY:key}=process.env;
if(!url||!key) throw Error('Set INTAKE_URL and INTAKE_KEY for your own test instance.');
const target=new URL(url);
assert.ok(target.protocol==='https:'||['localhost','127.0.0.1'].includes(target.hostname),'Use HTTPS or loopback');
for(const body of JSON.parse(await readFile(new URL('example-events.json',import.meta.url)))) {
 const res=await fetch(url,{method:'POST',redirect:'error',headers:{'X-Support-Key':key,'Content-Type':'application/json'},body:JSON.stringify(body)});
 console.log(body.event_id,res.status,await res.text());
 if(!res.ok)throw Error('Stopped after failure');
}
