import { Injectable, BadRequestException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { DbService } from '../database/db.service';
import { id, parse } from '../common/validation';
import { catalogs, catalogKinds, commands, Context, patchCatalog } from './commands';

export function scopedKey(actor: string, hotel: string, command: string, key: string): string {
  return 'http:v1:' + createHash('sha256').update(JSON.stringify([actor, hotel, command, key])).digest('hex');
}

@Injectable()
export class OperationsService {
  constructor(private readonly db: DbService) {}
  async execute(name: string, actor: string, rawParams: Record<string,string>, rawBody: unknown, rawKey: unknown): Promise<{id:string}|{ok:true}> {
    const spec = commands[name];
    if (!spec) throw new Error('Unknown internal command');
    const fields: Record<string,z.ZodType> = { hotelId:id };
    for (const [,param] of spec.route.matchAll(/:([A-Za-z]+)/g)) {
      if (param) fields[param] = param === 'kind' ? (name === 'releaseBlock' ? z.enum(['room','event']) : z.enum(catalogKinds)) : id;
    }
    const params = parse(z.strictObject(fields), rawParams) as Record<string,string>;
    let schema = spec.schema;
    if (name === 'createCatalog' || name === 'updateCatalog') {
      const catalog = catalogs[params.kind as keyof typeof catalogs];
      schema = name === 'createCatalog' ? catalog : patchCatalog(catalog);
    }
    const body = parse(schema, rawBody ?? {}) as Record<string,unknown>;
    let key = '';
    if (spec.keyed !== false) {
      if (typeof rawKey !== 'string' || !/^[A-Za-z0-9._:-]{8,128}$/.test(rawKey)) throw new BadRequestException({code:'IDEMPOTENCY_KEY_REQUIRED',message:'Supply an Idempotency-Key header of 8–128 letters, digits, dots, colons, underscores, or hyphens.'});
      key = scopedKey(actor, params.hotelId!, name, rawKey);
    }
    const context: Context = {actor,key,hotel:params.hotelId!,params,body};
    return this.db.transaction(async client => {
      // Check the URL hotel even when a database operation normally derives it from an ID.
      if (spec.scope) {
        const kind = typeof spec.scope.kind === 'function' ? spec.scope.kind(context) : spec.scope.kind;
        await client.query('SELECT hotel.backend_assert_scope($1::bigint,$2::bigint,$3::text,$4::bigint)',[actor,context.hotel,kind,spec.scope.id(context)]);
      }
      const placeholders = spec.casts.map((cast,i)=>`$${i+1}::${cast}`).join(',');
      // Function name/casts come only from the checked-in registry, never from request data.
      const {rows} = await client.query(`SELECT hotel.${spec.fn}(${placeholders}) AS id`,spec.args(context));
      return spec.returnsVoid ? {ok:true as const} : {id: String(rows[0].id)};
    });
  }
}
