import {CorporateController} from './corporate.controller';
import {BadRequestException,Body,Controller,Get,Headers,HttpCode,Module,Param,Post,Query,UnauthorizedException} from '@nestjs/common';
import {Throttle} from '@nestjs/throttler';
import {createHash,randomBytes} from 'node:crypto';
import {z} from 'zod';
import {Public} from '../auth/public.decorator';
import {hashPassword,verifyPassword} from '../auth/password';
import {DbService} from '../database/db.service';
import {day,id,pagination,parse,reason} from '../common/validation';
const email=z.email().max(254).transform(s=>s.trim().toLowerCase());
const login=z.strictObject({email,password:z.string().min(1).max(128)});
const register=z.strictObject({email,name:z.string().trim().min(1).max(200),password:z.string().min(12).max(128)});
const stay=z.strictObject({hotelId:id,roomTypeId:id,checkIn:day,checkOut:day,occupants:z.number().int().min(1).max(100)}).refine(v=>v.checkOut>v.checkIn&&Date.parse(v.checkOut)-Date.parse(v.checkIn)<=365*86400000,'Choose a stay of 1–365 nights');
function tokenHash(header?:string){const token=/^Bearer ([A-Za-z0-9_-]{43})$/i.exec(header||'')?.[1];if(!token)throw new UnauthorizedException('Customer sign-in required.');return createHash('sha256').update(token).digest('hex')}
function key(value?:string){if(!value||!/^[A-Za-z0-9._:-]{8,128}$/.test(value))throw new BadRequestException('A valid Idempotency-Key is required.');return value}
@Public()
@Controller('portal')
export class PortalController {
 constructor(private readonly db:DbService){}
 private async session(user:string){const token=randomBytes(32).toString('base64url');const hash=createHash('sha256').update(token).digest('hex');const r=await this.db.query('SELECT hotel.portal_create_session($1::bigint,$2::text) AS expiry',[user,hash]);const p=await this.db.query('SELECT hotel.portal_session($1::text) AS data',[hash]);return{token,tokenType:'Bearer',expiresAt:r.rows[0]!.expiry,user:p.rows[0]!.data}}
 @Post('register') @HttpCode(200) @Throttle({default:{limit:5,ttl:60000}})
 async register(@Body() input:unknown){const b=parse(register,input);const hash=await hashPassword(b.password);const r=await this.db.query('SELECT hotel.portal_register($1,$2,$3) AS id',[b.email,b.name,hash]);return this.session(r.rows[0]!.id)}
 @Post('corporate/activate') @HttpCode(200) @Throttle({default:{limit:10,ttl:60000}})
 async activate(@Body() input:unknown){const b=parse(z.strictObject({code:z.string().regex(/^[A-Za-z0-9_-]{43}$/),email,password:z.string().min(12).max(128)}),input);const hash=await hashPassword(b.password);const token=createHash('sha256').update(b.code).digest('hex');const r=await this.db.transaction(async c=>c.query('SELECT hotel.portal_accept_corporate($1,$2,$3) AS id',[token,b.email,hash]));return this.session(r.rows[0]!.id)}
 @Post('login') @HttpCode(200) @Throttle({default:{limit:5,ttl:60000}})
 async login(@Body() input:unknown){const b=parse(login,input);const r=await this.db.query('SELECT * FROM hotel.portal_login_lookup($1)',[b.email]);const account=r.rows[0]!;if(!await verifyPassword(b.password,account?.password_hash)||!account)throw new UnauthorizedException('Invalid email or password.');return this.session(account.id)}
 @Get('me') async me(@Headers('authorization') auth?:string){const r=await this.db.query('SELECT hotel.portal_session($1) AS data',[tokenHash(auth)]);return r.rows[0]!.data}
 @Post('logout') @HttpCode(200) async logout(@Headers('authorization') auth?:string){await this.db.query('SELECT hotel.portal_logout($1)',[tokenHash(auth)]);return{ok:true}}
 @Get('hotels') async hotels(){return(await this.db.query('SELECT hotel.portal_hotels() AS data')).rows[0]!.data}
 @Get('availability') async availability(@Headers('authorization') auth:string,@Query() input:unknown){const q=parse(z.strictObject({hotelId:id,checkIn:day,checkOut:day,occupants:z.string().regex(/^\d{1,3}$/).transform(Number).pipe(z.number().int().min(1).max(100))}),input);return(await this.db.query('SELECT hotel.portal_availability($1,$2::bigint,$3::date,$4::date,$5::integer) AS data',[tokenHash(auth),q.hotelId,q.checkIn,q.checkOut,q.occupants])).rows[0]!.data}
 @Get('bookings') async bookings(@Headers('authorization') auth:string,@Query() input:unknown){const q=parse(pagination,input);return(await this.db.query('SELECT hotel.portal_bookings($1,$2::integer,$3::integer) AS data',[tokenHash(auth),q.limit,q.offset])).rows[0]!.data}
 @Get('bookings/:id') async booking(@Headers('authorization') auth:string,@Param('id') value:string){return(await this.db.query('SELECT hotel.portal_booking($1,$2::bigint) AS data',[tokenHash(auth),parse(id,value)])).rows[0]!.data}
 @Post('bookings') @HttpCode(200) async book(@Headers('authorization') auth:string,@Headers('idempotency-key') retry:string,@Body() input:unknown){const b=parse(stay,input);return this.db.transaction(async c=>(await c.query('SELECT hotel.portal_book($1,$2,$3::bigint,$4::bigint,$5::date,$6::date,$7::integer)::text AS id',[tokenHash(auth),key(retry),b.hotelId,b.roomTypeId,b.checkIn,b.checkOut,b.occupants])).rows[0]!)}
 @Post('bookings/:id/cancel') @HttpCode(200) async cancel(@Headers('authorization') auth:string,@Headers('idempotency-key') retry:string,@Param('id') value:string,@Body() input:unknown){const b=parse(z.strictObject({reason}),input);return this.db.transaction(async c=>(await c.query('SELECT hotel.portal_cancel($1,$2,$3::bigint,$4)::text AS id',[tokenHash(auth),key(retry),parse(id,value),b.reason])).rows[0]!)}
}
@Module({controllers:[PortalController,CorporateController]})
export class PortalModule {}
