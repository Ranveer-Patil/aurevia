import { Controller, Get, Param, Query } from '@nestjs/common';
import { Actor } from '../auth/actor.decorator';
import { ReadsService } from './reads.service';
@Controller()
export class ReadsController {
  constructor(private readonly reads:ReadsService) {}

  @Get('hotels')
  hotels(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('hotels',actor,params,query);
  }

  @Get('hotels/:hotelId/calendar')
  calendar(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('calendar',actor,params,query);
  }

  @Get('hotels/:hotelId/dashboard')
  dashboard(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('dashboard',actor,params,query);
  }

  @Get('hotels/:hotelId/bookings')
  bookings(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('bookings',actor,params,query);
  }

  @Get('hotels/:hotelId/bookings/:id')
  booking(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('booking',actor,params,query);
  }

  @Get('hotels/:hotelId/folios')
  folios(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('folios',actor,params,query);
  }

  @Get('hotels/:hotelId/folios/:id')
  folio(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('folio',actor,params,query);
  }

  @Get('hotels/:hotelId/catalog/:kind')
  catalog(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('catalog',actor,params,query);
  }

  @Get('hotels/:hotelId/customers')
  customers(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('customers',actor,params,query);
  }

  @Get('hotels/:hotelId/guests')
  guests(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('guests',actor,params,query);
  }

  @Get('hotels/:hotelId/stock-movements')
  movements(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('movements',actor,params,query);
  }

  @Get('hotels/:hotelId/reports/:kind')
  report(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('report',actor,params,query);
  }

  @Get('hotels/:hotelId/availability/rooms')
  availableRooms(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('availableRooms',actor,params,query);
  }

  @Get('hotels/:hotelId/availability/events')
  availableEvents(@Actor() actor:string,@Param() params:Record<string,string>,@Query() query:unknown) {
    return this.reads.read('availableEvents',actor,params,query);
  }
}
