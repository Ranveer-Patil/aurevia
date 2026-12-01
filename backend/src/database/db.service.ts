import {databaseConnection} from './connection';
import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { Pool, PoolClient, QueryResult, QueryResultRow } from 'pg';

@Injectable()
export class DbService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(DbService.name);
  readonly pool: Pool;

  constructor() {
    this.pool = new Pool({
      ...databaseConnection(), connectionTimeoutMillis: 5000, idleTimeoutMillis: 30000,
      statement_timeout: 10000, lock_timeout: 3000,
      idle_in_transaction_session_timeout: 15000,
      options: '-c timezone=UTC',
      application_name: 'aurevia-operations-api',
    });
    this.pool.on('error', () => this.logger.error('Idle PostgreSQL connection failed'));
  }

  async onModuleInit(): Promise<void> {
    const { rows } = await this.query<{ elevated: boolean; app_role: boolean; auth_role: boolean; portal_role: boolean; unsafe_access: boolean }>(`
      SELECT (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb) AS elevated,
        pg_has_role(current_user, 'hotel_app', 'USAGE') AS app_role,
        pg_has_role(current_user, 'hotel_auth', 'USAGE') AS auth_role,
        pg_has_role(current_user, 'hotel_portal', 'USAGE') AS portal_role,
        (has_schema_privilege(current_user,'hotel','CREATE') OR
         EXISTS(SELECT 1 FROM pg_namespace n WHERE n.nspname='hotel' AND pg_has_role(current_user,n.nspowner,'USAGE')) OR
         EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname='hotel' AND (pg_has_role(current_user,c.relowner,'USAGE') OR
             (c.relkind IN ('r','p','v','m','f') AND (has_table_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
               OR has_any_column_privilege(current_user,c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))))) OR
         EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='hotel' AND (pg_has_role(current_user,p.proowner,'USAGE') OR
             (left(p.proname,1)='_' AND has_function_privilege(current_user,p.oid,'EXECUTE'))))) AS unsafe_access
      FROM pg_roles WHERE rolname=current_user`);
    const role = rows[0];
    if (!role || role.elevated || role.unsafe_access || !role.app_role || !role.auth_role || !role.portal_role) {
      await this.pool.end();
      throw new Error('API requires a restricted login inheriting hotel_app, hotel_auth, and hotel_portal; owner/superuser connections are rejected.');
    }
  }

  query<T extends QueryResultRow = QueryResultRow>(text: string, values: unknown[] = []): Promise<QueryResult<T>> {
    return this.pool.query<T>(text, values);
  }

  async transaction<T>(work: (client: PoolClient) => Promise<T>): Promise<T> {
    for (let attempt = 0; ; attempt++) {
      const client = await this.pool.connect();
      let retry = false;
      let broken = false;
      try {
        await client.query('BEGIN');
        const value = await work(client);
        await client.query('COMMIT');
        return value;
      } catch (error) {
        try { await client.query('ROLLBACK'); } catch { broken = true; }
        const code = (error as { code?: string }).code;
        retry = attempt < 2 && (code === '40001' || code === '40P01');
        if (!retry) throw error;
      } finally {
        client.release(broken);
      }
      if (retry) await new Promise((resolve) => setTimeout(resolve, 30 * (attempt + 1)));
    }
  }

  async onModuleDestroy(): Promise<void> { await this.pool.end(); }
}
