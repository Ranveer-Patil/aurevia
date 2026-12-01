import { createParamDecorator, ExecutionContext, UnauthorizedException } from '@nestjs/common';
import { AuthRequest } from './auth.types';

export const Actor = createParamDecorator((_data: unknown, context: ExecutionContext): string => {
  const auth = context.switchToHttp().getRequest<AuthRequest>().auth;
  if (!auth) throw new UnauthorizedException('Authentication required.');
  return auth.staffId;
});
