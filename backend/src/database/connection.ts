import {PoolConfig} from 'pg';

export function databaseConnection(env:NodeJS.ProcessEnv=process.env):PoolConfig {
 const result:PoolConfig={};
 if(env.DATABASE_URL) result.connectionString=env.DATABASE_URL;
 const size=Number(env.DB_POOL_MAX||10);
 if(!Number.isInteger(size)||size<1||size>30) throw new Error('DB_POOL_MAX must be between 1 and 30.');
 result.max=size;
 if(env.DATABASE_SSL_CA){
  if(result.connectionString){
   const url=new URL(result.connectionString);
   for(const key of ['sslmode','sslcert','sslkey','sslrootcert'])url.searchParams.delete(key);
   result.connectionString=url.toString();
  }
  result.ssl={ca:env.DATABASE_SSL_CA.replace(/\\n/g,'\n'),rejectUnauthorized:true};
 }
 return result;
}
