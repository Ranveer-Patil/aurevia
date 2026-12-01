import { Body, Controller, Headers, HttpCode, Param, Patch, Post } from '@nestjs/common';
import { Actor } from '../auth/actor.decorator';
import { OperationsService } from './operations.service';

@Controller('hotels/:hotelId')
export class OperationsController {
  constructor(private readonly operations: OperationsService) {}

  @Post('folios')
  @HttpCode(200)
  openFolio(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('openFolio', actor, params, body, key);
  }

  @Post('reservations')
  @HttpCode(200)
  reserveRooms(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('reserveRooms', actor, params, body, key);
  }

  @Post('events')
  @HttpCode(200)
  reserveEvent(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('reserveEvent', actor, params, body, key);
  }

  @Post('bookings/:bookingId/cancellations')
  @HttpCode(200)
  cancelBooking(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('cancelBooking', actor, params, body, key);
  }

  @Post('allocations/:allocationId/upgrade')
  @HttpCode(200)
  upgradeRoom(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('upgradeRoom', actor, params, body, key);
  }

  @Post('bookings/:bookingId/catering')
  @HttpCode(200)
  catering(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('catering', actor, params, body, key);
  }

  @Post('bookings/:bookingId/services')
  @HttpCode(200)
  service(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('service', actor, params, body, key);
  }

  @Post('bookings/:bookingId/orders')
  @HttpCode(200)
  order(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('order', actor, params, body, key);
  }

  @Post('orders/:orderId/return')
  @HttpCode(200)
  returnOrder(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('returnOrder', actor, params, body, key);
  }

  @Post('folios/:folioId/payments')
  @HttpCode(200)
  payment(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('payment', actor, params, body, key);
  }

  @Post('payments/:paymentId/refunds')
  @HttpCode(200)
  refund(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('refund', actor, params, body, key);
  }

  @Post('bookings/:bookingId/guests')
  @HttpCode(200)
  registerGuest(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('registerGuest', actor, params, body, key);
  }

  @Post('bookings/:bookingId/check-in')
  @HttpCode(200)
  checkIn(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('checkIn', actor, params, body, key);
  }

  @Post('bookings/:bookingId/complete')
  @HttpCode(200)
  complete(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('complete', actor, params, body, key);
  }

  @Post('folios/:folioId/invoice')
  @HttpCode(200)
  invoice(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('invoice', actor, params, body, key);
  }

  @Post('folios/:folioId/close')
  @HttpCode(200)
  closeFolio(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('closeFolio', actor, params, body, key);
  }

  @Post('customers')
  @HttpCode(200)
  createCustomer(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('createCustomer', actor, params, body, key);
  }

  @Post('guests')
  @HttpCode(200)
  createGuest(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('createGuest', actor, params, body, key);
  }

  @Post('products')
  @HttpCode(200)
  createProduct(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('createProduct', actor, params, body, key);
  }

  @Post('inventory/:productId/configuration')
  @HttpCode(200)
  configureInventory(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('configureInventory', actor, params, body, key);
  }

  @Post('inventory/:productId/adjustments')
  @HttpCode(200)
  adjustStock(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('adjustStock', actor, params, body, key);
  }

  @Post('catalog/:kind')
  @HttpCode(200)
  createCatalog(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('createCatalog', actor, params, body, key);
  }

  @Patch('catalog/:kind/:id')
  @HttpCode(200)
  updateCatalog(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('updateCatalog', actor, params, body, key);
  }

  @Post('packages/:packageId/services')
  @HttpCode(200)
  packageService(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('packageService', actor, params, body, key);
  }

  @Post('maintenance')
  @HttpCode(200)
  block(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('block', actor, params, body, key);
  }

  @Post('maintenance/:kind/:id/release')
  @HttpCode(200)
  releaseBlock(@Actor() actor: string, @Param() params: Record<string,string>, @Body() body: unknown, @Headers('idempotency-key') key: unknown) {
    return this.operations.execute('releaseBlock', actor, params, body, key);
  }
}
