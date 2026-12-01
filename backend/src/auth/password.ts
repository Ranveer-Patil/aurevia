import { randomBytes, scrypt, timingSafeEqual } from 'node:crypto';

const COST = 32768;
const KEY_LENGTH = 64;
const PREFIX = `scrypt$${COST}$8$1$`;
const DUMMY_HASH = `${PREFIX}${'00'.repeat(16)}$${'00'.repeat(KEY_LENGTH)}`;
const FORMAT = /^scrypt\$32768\$8\$1\$([a-f0-9]{32})\$([a-f0-9]{128})$/;

function derive(password: string, salt: Buffer): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    scrypt(password, salt, KEY_LENGTH, { N: COST, r: 8, p: 1, maxmem: 64 * 1024 * 1024 }, (error, key) => {
      if (error) reject(error);
      else resolve(key);
    });
  });
}

export async function hashPassword(password: string): Promise<string> {
  if (password.length < 12 || password.length > 128) {
    throw new Error('Password must contain between 12 and 128 characters.');
  }
  const salt = randomBytes(16);
  const key = await derive(password, salt);
  return `${PREFIX}${salt.toString('hex')}$${key.toString('hex')}`;
}

export async function verifyPassword(password: string, encoded?: string | null): Promise<boolean> {
  const match = FORMAT.exec(encoded ?? '');
  const material = match ?? FORMAT.exec(DUMMY_HASH)!;
  const actual = await derive(password, Buffer.from(material[1]!, 'hex'));
  const expected = Buffer.from(material[2]!, 'hex');
  return timingSafeEqual(actual, expected) && match !== null;
}
