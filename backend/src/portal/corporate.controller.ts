import {Body,Controller,Get,Headers,HttpCode,Param,Post,Query} from '@nestjs/common';
import {createHash,randomBytes} from 'node:crypto';
import {z} from 'zod';
import {Actor} from '../auth/actor.decorator';
import {DbService} from '../database/db.service';
import {id,nullableText,pagination,parse,reason,shortText} from '../common/validation';
import {scopedKey} from '../operations/operations.service';

export const corporateCreate=z.strictObject({
 company:shortText,contact:shortText,email:z.email().max(254).transform(s=>s.toLowerCase()),
 phone:nullableText,taxIdentifier:nullableText,
 verificationReference:z.string().trim().min(5).max(1000),
 verified:z.literal(true),
});
export const corporateAccess=z.strictObject({enabled:z.boolean(),reason});
const retry=z.string().regex(/^[A-Za-z0-9._:-]{8,128}$/);

// This controller uses the global staff guard. It is deliberately separate
// from the public portal controller; SQL also enforces property-admin access.
@Controller('hotels/:hotelId/corporate-accounts')
export class CorporateController {
 constructor(private readonly db:DbService){}
 @Get()
 async list(@Actor() actor:string,@Param('hotelId') hotel:string,@Query() input:unknown){
  const q=parse(pagination,input);
  return(await this.db.query('SELECT hotel.staff_corporate_accounts($1::bigint,$2::bigint,$3::integer,$4::integer) AS data',[actor,parse(id,hotel),q.limit,q.offset])).rows[0]!.data;
 }
 @Post() @HttpCode(200)
 async create(@Actor() actor:string,@Param('hotelId') hotel:string,@Headers('idempotency-key') rawKey:unknown,@Body() input:unknown){
  const h=parse(id,hotel),b=parse(corporateCreate,input),key=scopedKey(actor,h,'corporateCreate',parse(retry,rawKey));
  return this.db.transaction(async c=>(await c.query('SELECT hotel.staff_create_corporate($1::bigint,$2,$3::bigint,$4,$5,$6,$7,$8,$9)::text AS id',[actor,key,h,b.company,b.contact,b.email,b.phone??null,b.taxIdentifier??null,b.verificationReference])).rows[0]!);
 }
 @Post(':id/invitation') @HttpCode(200)
 async invite(@Actor() actor:string,@Param('hotelId') hotel:string,@Param('id') customer:string,@Body() input:unknown){
  parse(z.strictObject({}),input??{});
  const token=randomBytes(32).toString('base64url');
  const hash=createHash('sha256').update(token).digest('hex');
  const result=await this.db.transaction(async c=>(await c.query('SELECT hotel.staff_invite_corporate($1::bigint,$2::bigint,$3::bigint,$4) AS data',[actor,parse(id,hotel),parse(id,customer),hash])).rows[0]!.data);
  // Returned once; only the hash is persisted. Reissuing revokes the old code.
  return {...result,activationCode:token};
 }
 @Post(':id/access') @HttpCode(200)
 async access(@Actor() actor:string,@Param('hotelId') hotel:string,@Param('id') customer:string,@Headers('idempotency-key') rawKey:unknown,@Body() input:unknown){
  const h=parse(id,hotel),b=parse(corporateAccess,input),key=scopedKey(actor,h,'corporateAccess',parse(retry,rawKey));
  return this.db.transaction(async c=>(await c.query('SELECT hotel.staff_set_corporate_access($1::bigint,$2,$3::bigint,$4::bigint,$5::boolean,$6)::text AS id',[actor,key,h,parse(id,customer),b.enabled,b.reason])).rows[0]!);
 }
}
