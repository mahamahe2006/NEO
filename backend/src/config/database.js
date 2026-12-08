const mysql = require('mysql2/promise');

const dbPort = Number.parseInt(process.env.DB_PORT || '3306', 10);

const pool = mysql.createPool({
  host: process.env.DB_HOST || 'localhost',
  port: Number.isNaN(dbPort) ? 3306 : dbPort,
  user: process.env.DB_USER || 'root',
  password: process.env.DB_PASSWORD || '',
  database: process.env.DB_NAME || 'neo_ai_db',
  waitForConnections: true,
  connectionLimit: 10,
  queueLimit: 0,
  enableKeepAlive: true,
  keepAliveInitialDelay: 0,
});

/**
 * Verifies MySQL connectivity by executing a lightweight SELECT 1 query.
 * Throws if the database cannot be reached or the query fails.
 */
async function checkDatabaseConnection() {
  await pool.query('SELECT 1');
}

module.exports = {
  pool,
  checkDatabaseConnection,
};
