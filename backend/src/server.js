require('dotenv').config();

const app = require('./app');
const { pool } = require('./config/database');

const parsedPort = Number.parseInt(process.env.PORT || '5000', 10);
const PORT = Number.isNaN(parsedPort) ? 5000 : parsedPort;

const server = app.listen(PORT, () => {
  console.log(`NEO AI backend listening on port ${PORT}`);
});

server.on('error', (error) => {
  console.error(`Failed to start server on port ${PORT}:`, error.message);
  process.exit(1);
});

async function shutdown(signal) {
  console.log(`Received ${signal}. Shutting down gracefully...`);
  server.close(async () => {
    try {
      await pool.end();
    } catch (error) {
      console.error('Error closing MySQL pool:', error.message);
    }
    process.exit(0);
  });
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
