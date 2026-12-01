import { Module } from '@nestjs/common';
import { OperationsController } from './operations.controller';
import { OperationsService } from './operations.service';
import { ReadsController } from './reads.controller';
import { ReadsService } from './reads.service';
@Module({ controllers:[OperationsController,ReadsController], providers:[OperationsService,ReadsService] })
export class OperationsModule {}
