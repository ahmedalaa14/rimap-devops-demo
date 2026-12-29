const express = require('express');

const app = express();
app.use(express.json());

const PORT = Number(process.env.PORT || 3000);
const SITE_ID = process.env.SITE_ID || 'plant-cairo-01';
const SITE_NAME = process.env.SITE_NAME || 'Cairo Cement Plant - Kiln Line 2';
const ARANGO_URL = process.env.ARANGO_URL || 'http://arangodb:8529';
const ARANGO_DB = process.env.ARANGO_DB || 'rimap';
const ARANGO_USER = process.env.ARANGO_USER || 'root';
const ARANGO_PASSWORD = process.env.ARANGO_PASSWORD || 'rimapdev123';
const STALE_MINUTES = Number(process.env.MEASUREMENT_STALE_MINUTES || 10);

const authHeader = 'Basic ' + Buffer.from(`${ARANGO_USER}:${ARANGO_PASSWORD}`).toString('base64');

// In-memory counters for Prometheus /metrics endpoint
const stats = {
  measurementsIngested: 0,
  dbErrors: 0,
  lastMeasurementAt: null,
  gateways: {}
};

async function arangoRequest(path, method = 'GET', body = null, useSystemDb = false) {
  const base = useSystemDb ? `${ARANGO_URL}/_db/_system` : `${ARANGO_URL}/_db/${ARANGO_DB}`;
  const res = await fetch(`${base}${path}`, {
    method,
    headers: {
      Authorization: authHeader,
      'Content-Type': 'application/json'
    },
    body: body ? JSON.stringify(body) : undefined
  });
  if (!res.ok) {
    const text = await res.text();
    throw new Error(`ArangoDB ${method} ${path} failed (${res.status}): ${text}`);
  }
  return res.json();
}

async function initDatabase(maxRetries = 10, delayMs = 2000) {
  for (let attempt = 1; attempt <= maxRetries; attempt += 1) {
    try {
      const dbs = await arangoRequest('/_api/database', 'GET', null, true);
      if (!dbs.result.includes(ARANGO_DB)) {
        await arangoRequest('/_api/database', 'POST', { name: ARANGO_DB }, true);
        console.log(`[init] Created ArangoDB database: ${ARANGO_DB}`);
      }
      for (const col of ['measurements', 'gateways']) {
        try {
          await arangoRequest(`/_api/collection/${col}`);
        } catch {
          await arangoRequest('/_api/collection', 'POST', { name: col });
          console.log(`[init] Created ArangoDB collection: ${col}`);
        }
      }
      return true;
    } catch (err) {
      stats.dbErrors += 1;
      console.error(`[init] ArangoDB init attempt ${attempt}/${maxRetries} failed:`, err.message);
      if (attempt < maxRetries) {
        await new Promise((resolve) => setTimeout(resolve, delayMs));
      }
    }
  }
  return false;
}

function evaluateSiteHealth(lastMeasurementIso, staleMinutes = STALE_MINUTES, dbReachable = true) {
  if (!dbReachable) {
    return { status: 'Critical', reason: 'ArangoDB unreachable' };
  }
  if (!lastMeasurementIso) {
    return { status: 'Needs attention', reason: 'No measurements received yet' };
  }
  const ageMinutes = (Date.now() - new Date(lastMeasurementIso).getTime()) / 60000;
  if (ageMinutes > staleMinutes * 2) {
    return { status: 'Critical', reason: `No measurements for ${ageMinutes.toFixed(1)} min` };
  }
  if (ageMinutes > staleMinutes) {
    return { status: 'Needs attention', reason: `Measurements delayed (${ageMinutes.toFixed(1)} min)` };
  }
  return { status: 'Healthy', reason: 'All telemetry streams active' };
}

app.get('/health', async (req, res) => {
  try {
    await arangoRequest('/_api/version');
    res.json({
      status: 'ok',
      siteId: SITE_ID,
      database: 'connected',
      uptimeSeconds: Math.floor(process.uptime())
    });
  } catch (err) {
    stats.dbErrors += 1;
    res.status(503).json({
      status: 'degraded',
      siteId: SITE_ID,
      database: 'unreachable',
      error: err.message
    });
  }
});

app.post('/api/measurements', async (req, res) => {
  const { gatewayId, asset, vibrationMmS, temperatureC, rpm } = req.body || {};
  if (!gatewayId || vibrationMmS === undefined || temperatureC === undefined) {
    return res.status(400).json({ error: 'gatewayId, vibrationMmS, and temperatureC are required' });
  }
  if (Number.isNaN(Number(vibrationMmS)) || Number.isNaN(Number(temperatureC))) {
    return res.status(400).json({ error: 'vibrationMmS and temperatureC must be numeric' });
  }

  const timestamp = new Date().toISOString();
  const doc = {
    siteId: SITE_ID,
    gatewayId,
    asset: asset || 'kiln-main-bearing',
    vibrationMmS: Number(vibrationMmS),
    temperatureC: Number(temperatureC),
    rpm: Number(rpm || 1480),
    timestamp
  };

  try {
    await arangoRequest('/_api/document/measurements', 'POST', doc);
    stats.measurementsIngested += 1;
    stats.lastMeasurementAt = timestamp;
    stats.gateways[gatewayId] = {
      gatewayId,
      lastSeen: timestamp,
      lastVibrationMmS: doc.vibrationMmS,
      lastTemperatureC: doc.temperatureC
    };
    res.status(201).json({ stored: true, doc });
  } catch (err) {
    stats.dbErrors += 1;
    res.status(500).json({ error: err.message });
  }
});

app.get('/api/measurements', async (req, res) => {
  try {
    const query = {
      query: 'FOR m IN measurements SORT m.timestamp DESC LIMIT 20 RETURN m'
    };
    const data = await arangoRequest('/_api/cursor', 'POST', query);
    res.json({ siteId: SITE_ID, count: data.result.length, items: data.result });
  } catch (err) {
    stats.dbErrors += 1;
    res.status(500).json({ error: err.message });
  }
});

app.get('/api/site-status', async (req, res) => {
  let dbReachable = true;
  try {
    await arangoRequest('/_api/version');
  } catch {
    dbReachable = false;
  }
  const health = evaluateSiteHealth(stats.lastMeasurementAt, STALE_MINUTES, dbReachable);
  res.json({
    siteId: SITE_ID,
    siteName: SITE_NAME,
    status: health.status,
    reason: health.reason,
    lastMeasurementAt: stats.lastMeasurementAt,
    measurementsIngested: stats.measurementsIngested,
    gateways: Object.values(stats.gateways)
  });
});

app.get('/metrics', (req, res) => {
  const ageSec = stats.lastMeasurementAt
    ? Math.floor((Date.now() - new Date(stats.lastMeasurementAt).getTime()) / 1000)
    : -1;
  const lines = [
    '# HELP rimap_measurements_total Total sensor measurements ingested',
    '# TYPE rimap_measurements_total counter',
    `rimap_measurements_total{site="${SITE_ID}"} ${stats.measurementsIngested}`,
    '# HELP rimap_db_errors_total Total ArangoDB request errors',
    '# TYPE rimap_db_errors_total counter',
    `rimap_db_errors_total{site="${SITE_ID}"} ${stats.dbErrors}`,
    '# HELP rimap_last_measurement_age_seconds Seconds since last sensor measurement',
    '# TYPE rimap_last_measurement_age_seconds gauge',
    `rimap_last_measurement_age_seconds{site="${SITE_ID}"} ${ageSec}`,
    '# HELP rimap_active_gateways Number of active IoT gateways reporting',
    '# TYPE rimap_active_gateways gauge',
    `rimap_active_gateways{site="${SITE_ID}"} ${Object.keys(stats.gateways).length}`
  ];
  res.set('Content-Type', 'text/plain; version=0.0.4');
  res.send(lines.join('\n') + '\n');
});

if (require.main === module) {
  initDatabase().then(() => {
    app.listen(PORT, () => {
      console.log(`[rimap-backend] Listening on port ${PORT} for site ${SITE_ID}`);
    });
  });
}

module.exports = { app, evaluateSiteHealth };
