const express = require('express');
const cors = require('cors');
const helmet = require('helmet');

const { getRoot } = require('./controllers/health.controller');
const healthRoutes = require('./routes/health.routes');

const app = express();

app.use(helmet());
app.use(cors());
app.use(express.json({ limit: '1mb' }));

app.get('/', getRoot);
app.use('/api/health', healthRoutes);

app.use((_req, res) => {
  res.status(404).json({
    error: 'Route not found',
  });
});

app.use((err, _req, res, _next) => {
  if (err && err.type === 'entity.parse.failed') {
    return res.status(400).json({
      error: 'Invalid JSON payload',
    });
  }

  console.error('[Server Error]', err && err.message ? err.message : err);
  return res.status(err && err.status ? err.status : 500).json({
    error: 'Internal server error',
  });
});

module.exports = app;
