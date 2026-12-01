import { BadRequestException } from '@nestjs/common';
import { z } from 'zod';

export const id = z.string().regex(/^[1-9]\d{0,18}$/, 'Use a positive decimal ID string')
  .refine((value) => /^[1-9]\d{0,18}$/.test(value) && BigInt(value) <= 9223372036854775807n, 'ID is outside the supported range');
export const money = z.string().regex(/^(0|[1-9]\d{0,11})(\.\d{1,2})?$/, 'Use a nonnegative decimal string with at most 2 decimal places');
export const positiveMoney = money.refine((value) => /^(0|[1-9]\d{0,11})(\.\d{1,2})?$/.test(value) && BigInt(value.replace('.', '').replace(/^0+/, '') || '0') > 0n, 'Amount must be positive');
export const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Use YYYY-MM-DD')
  .refine((value) => {
    const date = new Date(value + 'T00:00:00.000Z');
    return value.slice(0, 4) !== '0000' && Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === value;
  }, 'Invalid calendar date');
export const instant = z.iso.datetime({ offset: true }).refine((value) => /(?:Z|[+-]\d{2}:\d{2})$/.test(value), 'Timezone offset is required').refine((value) => !/\.\d{4,}/.test(value), 'Use at most 3 fractional second digits');
export const shortText = z.string().trim().min(1).max(200);
export const reason = z.string().trim().min(1).max(1000);
export const nullableText = z.string().trim().max(200).nullable().optional();
export const positiveInt = z.number().int().min(1).max(1000000);
export const empty = z.strictObject({});
export const pagination = z.strictObject({
  limit: z.string().regex(/^\d{1,3}$/).transform(Number).pipe(z.number().int().min(1).max(100)).optional().default(25),
  offset: z.string().regex(/^\d{1,6}$/).transform(Number).pipe(z.number().int().min(0).max(100000)).optional().default(0),
});

export function parse<T>(schema: z.ZodType<T>, input: unknown): T {
  const result = schema.safeParse(input);
  if (!result.success) throw new BadRequestException({
    code: 'VALIDATION_ERROR', message: 'Check the request fields.',
    details: result.error.issues.map((issue) => ({ path: issue.path.join('.'), message: issue.message })),
  });
  return result.data;
}
