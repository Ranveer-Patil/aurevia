import { Controller, Get, ServiceUnavailableException } from '@nestjs/common';
import { Public } from './auth/public.decorator';
import { DbService } from './database/db.service';
@Controller('health')
export class HealthController {
  constructor(private readonly db:DbService) {}
  @Public() @Get('live') live() { return {status:'ok',service:'aurevia-operations-api'}; }
  @Public() @Get('ready') async ready() {
    try { await this.db.query('SELECT 1'); return {status:'ready'}; }
    catch { throw new ServiceUnavailableException('Database is unavailable.'); }
  }
}
