import { readFileSync } from "node:fs";
import pg from "pg";
import { config } from "./config.js";

// Set RDS_CA_PATH to the Amazon RDS CA bundle to verify the server certificate.
// Without it the connection is encrypted but the server certificate is not verified.
const caPath = process.env.RDS_CA_PATH;
export const pool = new pg.Pool({
  connectionString: config.databaseUrl,
  ssl: caPath ? { rejectUnauthorized: true, ca: readFileSync(caPath, "utf8") } : { rejectUnauthorized: false },
  max: 5,
});
