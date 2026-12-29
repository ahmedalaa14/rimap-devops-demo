import json
import os
import random
import time
import urllib.request

BACKEND_URL = os.getenv("BACKEND_URL", "http://backend:3000")
GATEWAY_ID = os.getenv("GATEWAY_ID", "gw-kiln2-vib-01")
INTERVAL = int(os.getenv("INTERVAL_SECONDS", "10"))

print(f"[gateway-sim] Starting {GATEWAY_ID} -> {BACKEND_URL}/api/measurements every {INTERVAL}s", flush=True)

while True:
    payload = {
        "gatewayId": GATEWAY_ID,
        "asset": "kiln-main-bearing-02",
        "vibrationMmS": round(random.uniform(1.8, 4.6), 2),
        "temperatureC": round(random.uniform(52.0, 68.5), 1),
        "rpm": random.randint(1465, 1495),
    }
    req = urllib.request.Request(
        f"{BACKEND_URL}/api/measurements",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            print(f"[gateway-sim] Sent telemetry ({resp.status}): vib={payload['vibrationMmS']} mm/s, temp={payload['temperatureC']} C", flush=True)
    except Exception as exc:
        print(f"[gateway-sim] Failed to send telemetry: {exc}", flush=True)
    time.sleep(INTERVAL)
