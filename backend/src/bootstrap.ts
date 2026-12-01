import 'reflect-metadata';
import { NestFactory } from '@nestjs/core';
import { NestExpressApplication } from '@nestjs/platform-express';
import { SwaggerModule } from '@nestjs/swagger';
import helmet from 'helmet';
import { randomUUID } from 'node:crypto';
import { Request,Response,NextFunction,json } from 'express';
import { AppModule } from './app.module';
import { ErrorsFilter } from './common/errors.filter';
import { buildOpenApi } from './openapi';

export async function createApp() {
 const app=await NestFactory.create<NestExpressApplication>(AppModule,{bodyParser:false,abortOnError:false});
 app.disable('x-powered-by');
 // Only trust the configured number of platform proxy hops, never all senders.
 const hops=Number(process.env.TRUST_PROXY_HOPS||0);
 if(!Number.isInteger(hops)||hops<0||hops>2)throw new Error('TRUST_PROXY_HOPS must be 0, 1, or 2.');
 app.set('trust proxy',hops===0?false:hops);
 app.use((req:Request & {requestId?:string},res:Response,next:NextFunction)=>{
   req.requestId=randomUUID(); res.setHeader('X-Request-Id',req.requestId); res.setHeader('Cache-Control','no-store'); next();
 });
 app.use((req:Request,res:Response,next:NextFunction)=>helmet({contentSecurityPolicy:req.path.startsWith('/docs')?false:undefined})(req,res,next));
 app.use(json({limit:'64kb',strict:true}));
 app.enableCors({origin:(process.env.CORS_ORIGINS??'http://localhost:5173,http://127.0.0.1:5173').split(',').map(x=>x.trim()).filter(Boolean),
   methods:['GET','POST','PATCH','OPTIONS'],allowedHeaders:['Content-Type','Authorization','Idempotency-Key'],exposedHeaders:['X-Request-Id'],credentials:false});
 app.setGlobalPrefix('api/v1');
 app.useGlobalFilters(new ErrorsFilter());
 app.enableShutdownHooks();
 if(process.env.API_DOCS_ENABLED==='true' || (process.env.API_DOCS_ENABLED!== 'false' && process.env.NODE_ENV!=='production')) {
   SwaggerModule.setup('docs',app,buildOpenApi(),{jsonDocumentUrl:'openapi.json',swaggerOptions:{persistAuthorization:false}});
 }
 return app;
}
