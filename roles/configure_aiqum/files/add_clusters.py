# Waits for Unified Manager's API, then adds each ONTAP cluster as a data source
# (POST /api/admin/datasources/clusters). Runs inside the VM, which is on the lab network.
# Clusters already added are left alone. Each cluster connects back to Unified Manager by name,
# so it needs DNS that knows the VM: clusters with no DNS get the lab's.
# A new vsim has no data aggregate: the add succeeds, but Unified Manager 9.16's discovery fails
# ("IN ( )" SQL error in ocumserver.log) until the cluster has one; it recovers on its own after.
#   env: AIQUM_UMADMIN_PASSWORD, AIQUM_CLUSTERS (JSON: [{address, username, password}]),
#        AIQUM_DNS_DOMAIN, AIQUM_DNS_SERVER, AIQUM_API_WAIT_MINUTES
import base64, json, os, ssl, sys, time, urllib.error, urllib.request

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE

def call(url, user, password, method="GET", body=None, timeout=60):
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None)
    req.add_header("Authorization", "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode())
    req.add_header("Accept", "application/json")
    if body is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, context=ctx, timeout=timeout) as r:
            text = r.read().decode()
            return r.status, json.loads(text) if text else {}
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:300]
    except OSError as e:                      # no answer, refused, timed out
        return "error", str(e)

um = "https://localhost/api/admin/datasources/clusters"
um_pass = os.environ["AIQUM_UMADMIN_PASSWORD"]

deadline = time.time() + 60 * int(os.environ.get("AIQUM_API_WAIT_MINUTES", "20"))
while True:
    status, existing = call(um, "umadmin", um_pass)
    if status == 200:
        break
    if time.time() > deadline:
        sys.exit(f"ERROR: Unified Manager's API isn't ready ({status})")
    time.sleep(30)
print("Unified Manager's API is ready")
have = {r.get("address") for r in existing.get("records", [])}

failed = 0
for c in json.loads(os.environ["AIQUM_CLUSTERS"]):
    addr, user, pw = c["address"], c.get("username", "admin"), c["password"]
    base = f"https://{addr}/api"
    status, dns = call(f"{base}/name-services/dns?fields=svm,domains,servers", user, pw)
    if status != 200:
        print(f"{addr}: can't read its DNS settings: {status} {dns}"); failed += 1; continue
    if dns.get("num_records", 0) == 0:
        status, info = call(f"{base}/cluster?fields=name", user, pw)
        status, out = call(f"{base}/name-services/dns", user, pw, "POST",
                           {"svm": {"name": info.get("name") if isinstance(info, dict) else ""},
                            "domains": [os.environ["AIQUM_DNS_DOMAIN"]], "servers": [os.environ["AIQUM_DNS_SERVER"]]})
        if status not in (200, 201):
            print(f"{addr}: can't set its DNS: {status} {out}"); failed += 1; continue
        print(f"{addr}: DNS set to {os.environ['AIQUM_DNS_SERVER']} ({os.environ['AIQUM_DNS_DOMAIN']})")
    if addr in have:
        print(f"{addr}: already added"); continue
    # Right after the install, an add can fail once ("Certificate error: self-signed certificate"
    # in server_acq.log, reported as a clock or EMS problem) or time out while Unified Manager
    # finishes it anyway; so check, then try again
    for attempt in range(1, 4):
        # Unified Manager checks the cluster before it answers: over a minute on a new install
        status, out = call(um, "umadmin", um_pass, "POST",
                           {"address": addr, "username": user, "password": pw, "port": 443, "protocol": "https"}, timeout=300)
        if status in (200, 201, 202):
            print(f"{addr}: added ({status})"); break
        time.sleep(60)
        _, now = call(um, "umadmin", um_pass)
        if isinstance(now, dict) and addr in {r.get("address") for r in now.get("records", [])}:
            print(f"{addr}: added (after {status})"); break
        print(f"{addr}: add attempt {attempt} failed: {status} {str(out)[:300]}")
    else:
        failed += 1
sys.exit(failed)
