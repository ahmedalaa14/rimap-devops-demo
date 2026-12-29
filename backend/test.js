const assert = require('assert');
const http = require('http');
const { app, evaluateSiteHealth } = require('./server');

function request(server, method, path, body = null) {
  return new Promise((resolve, reject) => {
    const addr = server.address();
    const payload = body ? JSON.stringify(body) : null;
    const req = http.request(
      {
        hostname: '127.0.0.1',
        port: addr.port,
        path,
        method,
        headers: payload
          ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) }
          : {}
      },
      (res) => {
        let data = '';
        res.on('data', (chunk) => {
          data += chunk;
        });
        res.on('end', () => resolve({ status: res.statusCode, body: data }));
      }
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

async function runTests() {
  // 1. Healthy when measurement is fresh and DB is up
  const fresh = new Date(Date.now() - 2 * 60000).toISOString();
  assert.strictEqual(evaluateSiteHealth(fresh, 10, true).status, 'Healthy');

  // 2. Needs attention when no measurements have arrived yet
  assert.strictEqual(evaluateSiteHealth(null, 10, true).status, 'Needs attention');

  // 3. Needs attention when measurement is older than threshold
  const stale = new Date(Date.now() - 12 * 60000).toISOString();
  assert.strictEqual(evaluateSiteHealth(stale, 10, true).status, 'Needs attention');

  // 4. Critical when measurement is older than 2x threshold
  const veryStale = new Date(Date.now() - 25 * 60000).toISOString();
  assert.strictEqual(evaluateSiteHealth(veryStale, 10, true).status, 'Critical');

  // 5. Critical when ArangoDB is unreachable
  assert.strictEqual(evaluateSiteHealth(fresh, 10, false).status, 'Critical');

  // 6. HTTP endpoint validation tests (Prometheus /metrics and 400 payload validation)
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });

  try {
    const metricsRes = await request(server, 'GET', '/metrics');
    assert.strictEqual(metricsRes.status, 200);
    assert.ok(metricsRes.body.includes('rimap_measurements_total'));
    assert.ok(metricsRes.body.includes('rimap_active_gateways'));

    const invalidMissing = await request(server, 'POST', '/api/measurements', { gatewayId: 'gw-1' });
    assert.strictEqual(invalidMissing.status, 400);

    const invalidNumeric = await request(server, 'POST', '/api/measurements', {
      gatewayId: 'gw-1',
      vibrationMmS: 'not-a-number',
      temperatureC: 55
    });
    assert.strictEqual(invalidNumeric.status, 400);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }

  console.log('All RIMAP backend unit & API validation tests passed.');
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
