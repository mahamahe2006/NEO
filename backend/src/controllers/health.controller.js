const { checkDatabaseConnection } = require('../config/database');

/**
 * Basic root endpoint confirming the Express server is reachable.
 */
function getRoot(_req, res) {
  res.status(200).json({
    service: 'NEO AI Backend',
    status: 'running',
  });
}

/**
 * Health check endpoint verifying Express responsiveness and MySQL connectivity.
 */
async function getHealth(_req, res) {
  try {
    await checkDatabaseConnection();
    return res.status(200).json({
      server: 'healthy',
      database: 'connected',
    });
  } catch (error) {
    const reason = error && (error.code || error.message)
      ? `${error.code || 'DB_ERROR'}: ${error.message || 'Connection failed'}`
      : 'Unknown database error';
    console.error(`[Health Check] Database check failed (${reason})`);

    return res.status(503).json({
      server: 'healthy',
      database: 'disconnected',
      error: 'Database connection unavailable',
    });
  }
}

module.exports = {
  getRoot,
  getHealth,
};
