import { ArgumentsHost, Catch, ExceptionFilter, HttpException, Logger } from '@nestjs/common';
import { Request, Response } from 'express';
import { ZodError } from 'zod';

export function mapDatabaseError(error: { code?: string; message?: string }): { status: number; code: string; message: string } {
  const code = error.code;
  if (code === '28000') return { status:401, code:'UNAUTHORIZED', message:'Your customer session has ended. Please sign in again.' };
  if (code === '23P01') return { status: 409, code: 'RESOURCE_CONFLICT', message: 'The selected room or event space is no longer available for that period.' };
  if (code === '23505') return { status: 409, code: 'DUPLICATE_RECORD', message: 'This record or transaction reference already exists.' };
  if (code === '42501') return { status: 403, code: 'FORBIDDEN', message: 'You do not have permission for this hotel or operation.' };
  if (code === 'P0002') return { status: 404, code: 'NOT_FOUND', message: 'The requested resource was not found in this hotel.' };
  if (code === '23503' || code === '23514' || code === '23502' || code?.startsWith('22')) return { status: 422, code: 'INVALID_OPERATION', message: 'The supplied values or references do not satisfy this operation.' };
  if (code === 'P0001') {
    if (error.message === 'Request key reused with different input') return { status: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This retry key has already been used with different input.' };
    const messages: Record<string, string> = {
      'Invitation invalid or expired': 'This invitation is invalid, expired, already used, or does not match your work email. Ask your property contact for help.',
      'Use your corporate invitation': 'This email is reserved for an approved corporate account. Use your invitation to activate it.',
      'Corporate account cannot be invited': 'Invitations require an enabled corporate account that has not been activated.',
      'Insufficient stock': 'There is not enough stock to fulfill this order.',
      'Cancellation is permitted only before the start date/time': 'Cancellation is available only before your arrival date. Please contact the property for help.',
      'Only confirmed bookings can be cancelled': 'Only a confirmed booking can be cancelled.',
      'Folio is not open': 'This billing account is no longer open for changes.',
      'All bookings must finish or be cancelled before invoicing': 'Finish or cancel every linked booking before issuing the invoice.',
      'Closing requires an invoice and a zero balance': 'Issue the invoice and settle the balance or remaining credit before closing.',
      'Refund exceeds original payment or available folio credit, or folio is closed': 'The refund exceeds the remaining payment or account credit, or the account is closed.',
      'Order already returned': 'This order has already been returned.',
      'Room capacity exceeded': 'The selected room cannot accommodate that many guests.',
    };
    return { status: 422, code: 'BUSINESS_RULE', message: messages[error.message ?? ''] ?? 'This action is not permitted with the supplied values or current record state.' };
  }
  if (code === '40001' || code === '40P01' || code === '55P03' || code === '57014' || code?.startsWith('08') || code === 'ECONNREFUSED' || code === '57P01') {
    return { status: 503, code: 'TEMPORARILY_UNAVAILABLE', message: 'The service is busy or unavailable. Retry using the same request key.' };
  }
  return { status: 500, code: 'INTERNAL_ERROR', message: 'The request could not be completed.' };
}

@Catch()
export class ErrorsFilter implements ExceptionFilter {
  private readonly logger = new Logger(ErrorsFilter.name);
  catch(exception: unknown, host: ArgumentsHost): void {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse<Response>();
    const request = ctx.getRequest<Request & { requestId?: string }>();
    let mapped = mapDatabaseError((exception ?? {}) as { code?: string; message?: string });
    let details: unknown;
    if (exception instanceof HttpException) {
      const status = exception.getStatus();
      const body = exception.getResponse();
      const payload = typeof body === 'object' ? body as Record<string, unknown> : {};
      mapped = { status, code: String(payload.code ?? ({ 400: 'BAD_REQUEST', 401: 'UNAUTHORIZED', 403: 'FORBIDDEN', 404: 'NOT_FOUND', 429: 'RATE_LIMITED' } as Record<number, string>)[status] ?? 'HTTP_ERROR'),
        message: typeof payload.message === 'string' ? payload.message : 'The request was rejected.' };
      details = payload.details;
    } else if (exception instanceof ZodError) {
      mapped = { status: 400, code: 'VALIDATION_ERROR', message: 'Check the request fields.' };
      details = exception.issues.map((issue) => ({ path: issue.path.join('.'), message: issue.message }));
    } else if ((exception as { type?: string })?.type === 'entity.too.large') {
      mapped = { status: 413, code: 'BODY_TOO_LARGE', message: 'The request body exceeds the supported size.' };
    } else if ((exception as { type?: string })?.type === 'entity.parse.failed') {
      mapped = { status: 400, code: 'INVALID_JSON', message: 'The request body must contain valid JSON.' };
    }
    // Log no bodies, credentials, raw SQL errors, or customer data.
    if (mapped.status >= 500) this.logger.error(JSON.stringify({ event: 'request_failed', requestId: request.requestId, code: mapped.code }));
    if (mapped.status === 503) response.setHeader('Retry-After', '1');
    response.status(mapped.status).json({ error: { code: mapped.code, message: mapped.message, requestId: request.requestId, ...(details ? { details } : {}) } });
  }
}
