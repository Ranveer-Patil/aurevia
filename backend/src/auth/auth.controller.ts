import { BadRequestException, Body, Controller, Get, Header, HttpCode, Post, Req, UnauthorizedException } from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { AuthService } from './auth.service';
import { AuthRequest } from './auth.types';
import { Public } from './public.decorator';

const loginSchema = z.object({
  username: z.string().trim().min(1).max(100),
  password: z.string().min(1).max(128),
}).strict();

@Controller('auth')
export class AuthController {
  constructor(private readonly service: AuthService) {}

  @Public()
  @Post('login')
  @HttpCode(200)
  @Header('Cache-Control', 'no-store')
  @Throttle({ default: { limit: 5, ttl: 60000 } })
  login(@Body() body: unknown) {
    const parsed = loginSchema.safeParse(body);
    if (!parsed.success) throw new BadRequestException('Provide only username and password with valid lengths.');
    return this.service.login(parsed.data.username, parsed.data.password);
  }

  @Get('me')
  @Header('Cache-Control', 'no-store')
  me(@Req() request: AuthRequest) {
    if (!request.auth) throw new UnauthorizedException('Authentication required.');
    return request.auth.user;
  }

  @Post('logout')
  @HttpCode(200)
  @Header('Cache-Control', 'no-store')
  async logout(@Req() request: AuthRequest) {
    if (!request.auth) throw new UnauthorizedException('Authentication required.');
    await this.service.logout(request.auth.tokenHash);
    return { ok: true };
  }
}
