import { PortalModule } from './portal/portal.controller';
import { Module } from '@nestjs/common';
import { APP_GUARD } from '@nestjs/core';
import { ThrottlerGuard, ThrottlerModule } from '@nestjs/throttler';
import { AuthModule } from './auth/auth.module';
import { AuthGuard } from './auth/auth.guard';
import { DatabaseModule } from './database/database.module';
import { OperationsModule } from './operations/operations.module';
import { HealthController } from './health.controller';
@Module({
 imports:[PortalModule,DatabaseModule,AuthModule,OperationsModule,ThrottlerModule.forRoot([{name:'default',ttl:60000,limit:200}])],
 controllers:[HealthController],
 providers:[{provide:APP_GUARD,useClass:ThrottlerGuard},{provide:APP_GUARD,useClass:AuthGuard}],
})
export class AppModule {}
