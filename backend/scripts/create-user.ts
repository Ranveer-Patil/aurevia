import { readFileSync } from 'node:fs';
import { Pool } from 'pg';
import { hashPassword } from '../src/auth/password';
import { databaseConnection } from '../src/database/connection';

function argumentsFrom(argv: string[]): { staffId: string; username: string } {
  const values: Record<string, string> = {};
  for (let index = 0; index < argv.length; index += 2) {
    const key = argv[index];
    const value = argv[index + 1];
    if (!key || !['--staff-id', '--username'].includes(key) || !value || values[key]) {
      throw new Error('Usage: npm run create-user -- --staff-id ID --username USERNAME');
    }
    values[key] = value;
  }
  const staffId = values['--staff-id'];
  const username = values['--username'];
  if (!staffId || !/^[1-9][0-9]{0,18}$/.test(staffId) || BigInt(staffId) > 9223372036854775807n) {
    throw new Error('Provide a valid positive staff ID.');
  }
  if (!username || !/^[A-Za-z0-9][A-Za-z0-9._@-]{0,99}$/.test(username)) {
    throw new Error('Username must be 1–100 letters, digits, dots, underscores, @ signs, or hyphens.');
  }
  return { staffId, username };
}

async function main(): Promise<void> {
  const { staffId, username } = argumentsFrom(process.argv.slice(2));
  let password = process.env.HOTEL_USER_PASSWORD;
  delete process.env.HOTEL_USER_PASSWORD;
  if (password === undefined) {
    if (process.stdin.isTTY) {
      throw new Error('Provide the password through HOTEL_USER_PASSWORD or pipe it to stdin. Never pass it as an argument.');
    }
    password = readFileSync(0, 'utf8').replace(/\r?\n$/, '');
  }
  const passwordHash = await hashPassword(password);
  password = undefined;
  // Owner credentials are required; the runtime application role has no table writes.
  const pool = new Pool({
    ...databaseConnection(process.env),
    max: 1,
    connectionTimeoutMillis: 5000,
    statement_timeout: 10000,
  });
  try {
    const result = await pool.query<{ id: string }>(
      `INSERT INTO hotel.app_user(staff_id, username, password_hash)
       SELECT id, $2::text, $3::text FROM hotel.staff WHERE id = $1::bigint AND active
       RETURNING id`,
      [staffId, username, passwordHash],
    );
    if (result.rowCount !== 1) throw new Error('No active staff record exists for this ID.');
    process.stdout.write(`Created user ${username} for staff ${staffId}.\n`);
  } catch {
    throw new Error('User creation failed. Check owner database access, active staff ID, and unique username/staff account.');
  } finally {
    await pool.end();
  }
}

main().catch((error: unknown) => {
  process.stderr.write(`${error instanceof Error ? error.message : 'User creation failed.'}\n`);
  process.exitCode = 1;
});
