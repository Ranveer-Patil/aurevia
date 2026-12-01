import { Injectable, UnauthorizedException } from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { QueryResultRow } from 'pg';
import { DbService } from '../database/db.service';
import { AuthContext, AuthUser, HotelRole } from './auth.types';
import { verifyPassword } from './password';

interface LoginRow extends QueryResultRow {
  id: string;
  staff_id: string;
  password_hash: string;
}

interface SessionRow extends QueryResultRow {
  id: string;
  staff_id: string;
  username: string;
  staff_name: string;
  hotel_roles: HotelRole[];
}

function userFromRow(row: SessionRow): AuthUser {
  return {
    id: row.id,
    staffId: row.staff_id,
    username: row.username,
    staffName: row.staff_name,
    hotelRoles: row.hotel_roles,
  };
}

@Injectable()
export class AuthService {
  constructor(private readonly db: DbService) {}

  async login(username: string, password: string) {
    const lookup = await this.db.query<LoginRow>(
      'SELECT * FROM hotel.backend_auth_lookup($1::text)', [username],
    );
    const account = lookup.rows[0];
    // Unknown usernames perform the same expensive password derivation.
    const valid = await verifyPassword(password, account?.password_hash);
    if (!valid || !account) throw new UnauthorizedException('Invalid username or password.');
    const token = randomBytes(32).toString('base64url');
    const tokenHash = this.hashToken(token);
    const created = await this.db.query<{ expires_at: Date | string | null }>(
      'SELECT hotel.backend_create_session($1::bigint, $2::text) AS expires_at',
      [account.id, tokenHash],
    );
    const expiry = created.rows[0]?.expires_at;
    if (!expiry) throw new UnauthorizedException('Invalid username or password.');
    const auth = await this.authenticateHash(tokenHash);
    return {
      token,
      tokenType: 'Bearer' as const,
      expiresAt: new Date(expiry).toISOString(),
      user: auth.user,
    };
  }

  async authenticate(token: string): Promise<AuthContext> {
    return this.authenticateHash(this.hashToken(token));
  }

  async logout(tokenHash: string): Promise<void> {
    await this.db.query('SELECT hotel.backend_revoke_session($1::text)', [tokenHash]);
  }

  private async authenticateHash(tokenHash: string): Promise<AuthContext> {
    const result = await this.db.query<SessionRow>(
      'SELECT * FROM hotel.backend_session($1::text)', [tokenHash],
    );
    const row = result.rows[0];
    if (!row) throw new UnauthorizedException('Session is invalid or expired.');
    return { user: userFromRow(row), staffId: row.staff_id, tokenHash };
  }

  private hashToken(token: string): string {
    return createHash('sha256').update(token).digest('hex');
  }
}
