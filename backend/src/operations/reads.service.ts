import { Injectable } from '@nestjs/common';
import { z } from 'zod';
import { DbService } from '../database/db.service';
import { id, parse } from '../common/validation';
import { readCatalogKinds, reads, reportKinds } from './reads';

@Injectable()
export class ReadsService {
  constructor(private readonly db:DbService) {}
  async read(name:string,actor:string,rawParams:Record<string,string>,rawQuery:unknown):Promise<unknown> {
    const spec=reads[name]; if(!spec) throw new Error('Unknown internal read');
    const fields:Record<string,z.ZodType>={};
    for(const [,param] of spec.route.matchAll(/:([A-Za-z]+)/g)) {
      if(param) fields[param]=param==='kind'?(name==='report'?z.enum(reportKinds):z.enum(readCatalogKinds)):id;
    }
    const params=parse(z.strictObject(fields),rawParams) as Record<string,string>;
    const query=parse(spec.query,rawQuery) as Record<string,unknown>;
    const slots=spec.casts.map((cast,i)=>`$${i+1}::${cast}`).join(',');
    const sql=spec.table?`SELECT * FROM hotel.${spec.fn}(${slots})`:`SELECT hotel.${spec.fn}(${slots}) AS data`;
    const {rows}=await this.db.query(sql,spec.args(actor,params,query));
    return spec.table?{items:rows}:rows[0]?.data;
  }
}
