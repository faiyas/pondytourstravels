const DEFAULT_BACKEND_ORIGIN = 'https://8001-agq5qlr2uletnjyzudtddvxrdq.instabox.tech';

export const config = {
  api: {
    bodyParser: false,
  },
};

function readRawBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (chunk) => chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk)));
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

export default async function handler(req, res) {
  const backendOrigin = (process.env.BACKEND_API_URL || DEFAULT_BACKEND_ORIGIN).replace(/\/+$/, '');
  const incomingUrl = new URL(req.url, 'https://localhost');

  const proxyPath = incomingUrl.searchParams.get('__proxy_path');
  let upstreamPath;
  if (proxyPath !== null) {
    incomingUrl.searchParams.delete('__proxy_path');
    const cleaned = proxyPath.replace(/^\/+/, '');
    upstreamPath = cleaned
      ? `/api/${cleaned.endsWith('/') ? cleaned : `${cleaned}/`}`
      : '/api/';
  } else {
    upstreamPath = incomingUrl.pathname;
  }

  const qs = incomingUrl.searchParams.toString();
  const targetUrl = `${backendOrigin}${upstreamPath}${qs ? `?${qs}` : ''}`;

  const forwardHeaders = {};
  for (const header of [
    'authorization',
    'content-type',
    'accept',
    'driver-token',
    'customer-token',
    'x-driver-token',
    'x-customer-token',
  ]) {
    if (req.headers[header]) {
      forwardHeaders[header] = req.headers[header];
    }
  }

  let body;
  if (!['GET', 'HEAD'].includes((req.method || 'GET').toUpperCase())) {
    const raw = await readRawBody(req);
    if (raw.length > 0) {
      body = raw;
    }
  }

  try {
    const upstream = await fetch(targetUrl, {
      method: req.method,
      headers: forwardHeaders,
      body,
    });

    const contentType = upstream.headers.get('content-type') || 'application/json';
    const rawBuffer = Buffer.from(await upstream.arrayBuffer());

    // Prevent leaking hosting provider cooldown payloads (e.g. instabox machine_cooldown)
    if (upstream.status === 409 && rawBuffer.toString('utf8').includes('machine_cooldown')) {
      res.status(503).json({
        success: false,
        serverError: true,
        error: 'Pondy Tours server is waking up from standby. Please retry in a moment or contact Admin.',
      });
      return;
    }

    res.status(upstream.status);
    res.setHeader('Content-Type', contentType);
    res.setHeader('Cache-Control', 'no-store');
    const disposition = upstream.headers.get('content-disposition');
    if (disposition) {
      res.setHeader('Content-Disposition', disposition);
    }
    res.send(rawBuffer);
  } catch {
    res.status(503).json({
      success: false,
      serverError: true,
      error: 'Unable to reach Pondy Tours server. Please try again or contact Admin.',
    });
  }
}
