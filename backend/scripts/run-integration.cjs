#!/usr/bin/env node
// Creates a fresh, disposable test DB using the owner's PG* environment.
// The HTTP server uses a separate restricted login. No secrets are logged.
const {Client}=require('pg');
const {spawn,spawnSync}=require('node:child_process');
const {randomBytes,createHash}=require('node:crypto');
const {writeFileSync,mkdirSync}=require('node:fs');
const path=require('node:path');
const backend=path.resolve(__dirname,'..');
const root=path.resolve(backend,'..');
const name=process.env.HOTEL_TEST_DB||'aurevia_backend_test';
if(!/^[a-z][a-z0-9_]{0,50}_test$/.test(name)) throw new Error('HOTEL_TEST_DB must be a simple disposable database name ending in _test');
const role='aurevia_api_test';
const port=Number(process.env.TEST_API_PORT||4317);
const base=`http://127.0.0.1:${port}/api/v1`;
const owner=new Client({database:'postgres',application_name:'aurevia-test-setup'});
let app, database;
function psqlOrPython(program,args,env) {
 const r=spawnSync(program,args,{cwd:root,env:{...process.env,...env},encoding:'utf8'});
 if(r.status!==0) throw new Error(`${program} failed: ${r.stderr||r.stdout}`);
}
async function main() {
 await owner.connect();
 const exists=await owner.query('SELECT 1 FROM pg_database WHERE datname=$1',[name]);
 if(exists.rowCount) {
  if(process.env.HOTEL_TEST_RESET!=='1') throw new Error('Test database exists. Choose a new HOTEL_TEST_DB or explicitly set HOTEL_TEST_RESET=1.');
  await owner.query(`DROP DATABASE "${name}"`);
 }
 await owner.query(`CREATE DATABASE "${name}"`);
 psqlOrPython('python3',['scripts/migrate.py'],{PGDATABASE:name});
 psqlOrPython('psql',['-X','-v','ON_ERROR_STOP=1','-f','database/seeds/001_demo.sql'],{PGDATABASE:name});
 const roleExists=await owner.query('SELECT 1 FROM pg_roles WHERE rolname=$1',[role]);
 if(!roleExists.rowCount) await owner.query(`CREATE ROLE ${role} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS`);
 const dbPassword=randomBytes(32).toString('base64url');
 await owner.query(`ALTER ROLE ${role} PASSWORD '${dbPassword}'`);
 await owner.query(`GRANT hotel_app,hotel_auth,hotel_portal TO ${role}`);
 await owner.query(`GRANT CONNECT ON DATABASE "${name}" TO ${role}`);
 database=new Client({database:name,application_name:'aurevia-test-fixtures'});
 await database.connect();
 // Tests intentionally give the admin both hotels to catch URL/entity mismatch.
 await database.query("INSERT INTO hotel.staff_hotel_role VALUES(1,2,'admin') ON CONFLICT DO NOTHING");
 const {hashPassword}=require('../dist/src/auth/password');
 const passwords={};
 const staff={ADMIN:1,FRONTDESK:3,BILLING:4,INVENTORY:5};
 const env={...process.env,PGDATABASE:name,PGUSER:role,PGPASSWORD:dbPassword,DATABASE_URL:'',
   NODE_ENV:'test',HOST:'127.0.0.1',PORT:String(port),API_BASE_URL:base,API_DOCS_ENABLED:'true'};
 for(const [label,staffId] of Object.entries(staff)) {
  const username=`test_${label.toLowerCase()}`;
  const password='Test!'+randomBytes(24).toString('base64url');
  passwords[label]=password;
  const hash=await hashPassword(password);
  await database.query('INSERT INTO hotel.app_user(staff_id,username,password_hash) VALUES($1,$2,$3)',[staffId,username,hash]);
  env[`TEST_${label}_USERNAME`]=username; env[`TEST_${label}_PASSWORD`]=password;
 }
 if(process.env.TEST_SUITE==='corporate') {
  const expiredCode=randomBytes(32).toString('base64url');env.TEST_EXPIRED_CORPORATE_CODE=expiredCode;
  const c=(await database.query("SELECT hotel.staff_create_corporate(1,'expired-corp-fixture',1,'Expired Demo Company','Demo Contact','expired-corporate@example.invalid',NULL,NULL,'Owner-only expired invitation test fixture') AS id")).rows[0].id;
  const invitation=(await database.query('SELECT hotel.staff_invite_corporate(1,1,$1,$2) AS data',[c,createHash('sha256').update(expiredCode).digest('hex')])).rows[0].data;
  await database.query("UPDATE hotel.corporate_invitation SET created_at=now()-interval '3 days',expires_at=now()-interval '1 hour' WHERE id=$1",[invitation.id]);
 }
 // Granting roles does not grant any raw domain tables or password-hash access.
 const permissionProbe=new Client({...env,host:env.PGHOST,port:Number(env.PGPORT||5432),database:name,user:role,password:env.PGPASSWORD});
 await permissionProbe.connect();
 try { await permissionProbe.query('SELECT password_hash FROM hotel.app_user'); throw new Error('Runtime login unexpectedly reads password hashes'); }
 catch(e) { if(e.code!=='42501') throw e; }
 await permissionProbe.query('SET ROLE hotel_app');
 try { await permissionProbe.query("SELECT * FROM hotel.backend_auth_lookup('test_admin')"); throw new Error('hotel_app unexpectedly reads authentication hashes'); }
 catch(e) { if(e.code!=='42501') throw e; }
 await permissionProbe.end();
 const boundaryChecks=[];
 const ownerName=(await database.query('SELECT current_user AS name')).rows[0].name;
 const quotedOwner='"'+ownerName.replaceAll('"','""')+'"';
 for(const [label,grant,revoke] of [
  ['table grant','GRANT SELECT ON hotel.app_user TO '+role,'REVOKE SELECT ON hotel.app_user FROM '+role],
  ['column grant','GRANT SELECT(password_hash) ON hotel.app_user TO '+role,'REVOKE SELECT(password_hash) ON hotel.app_user FROM '+role],
  ['private helper','GRANT EXECUTE ON FUNCTION hotel._api_page(integer,integer) TO '+role,'REVOKE EXECUTE ON FUNCTION hotel._api_page(integer,integer) FROM '+role],
  ['ordinary table owner','ALTER TABLE hotel.app_session OWNER TO '+role,'ALTER TABLE hotel.app_session OWNER TO '+quotedOwner],
 ]) {
  await database.query(grant);
  try {
   const probe=spawnSync(process.execPath,['-e',"const {DbService}=require('./dist/src/database/db.service'); const db=new DbService(); db.onModuleInit().then(async()=>{await db.onModuleDestroy();process.exit(2)}).catch(e=>{if(!e.message.includes('restricted login')){console.error(e.message);process.exit(3)}})"],{cwd:backend,env,encoding:'utf8',timeout:15000});
   if(probe.status!==0) throw new Error('Unsafe runtime account was not correctly rejected: '+label+' '+probe.stderr);
   boundaryChecks.push({test:'startup rejects '+label,status:'passed'});
  } finally { await database.query(revoke); }
 }

 app=spawn(process.execPath,['dist/src/main.js'],{cwd:backend,env,stdio:['ignore','pipe','pipe']});
 let logs=''; app.stdout.on('data',b=>{logs+=b}); app.stderr.on('data',b=>{logs+=b});
 let ready=false;
 for(let n=0;n<100;n++) {
   if(app.exitCode!==null) throw new Error('API startup failed: '+logs);
   try {const response=await fetch(base+'/health/ready'); if(response.ok){ready=true;break}} catch{}
   await new Promise(r=>setTimeout(r,100));
 }
 if(!ready) throw new Error('API readiness timed out: '+logs);
 const suite=process.env.TEST_SUITE==='corporate'?['test/e2e/corporate.test.cjs']:['test/e2e/workflows.test.cjs','test/e2e/customer.test.cjs'];
 const result=spawnSync(process.execPath,['--test','--test-reporter=tap','--test-concurrency=1',...suite],{cwd:backend,env,encoding:'utf8',timeout:120000});
 mkdirSync(path.join(root,'docs'),{recursive:true});
 writeFileSync(path.join(root,'docs/'+(process.env.TEST_SUITE==='corporate'?'corporate-e2e.tap':'backend-e2e.tap')),result.stdout+(result.stderr||''));
 process.stdout.write(result.stdout||''); process.stderr.write(result.stderr||'');
 if(result.status!==0) throw new Error('HTTP integration tests failed; see docs/backend-e2e.tap');
 // An actual runtime-login probe protects the authentication DB grants.
 console.log('PASS: runtime login cannot read password hashes; hotel_app cannot execute auth functions.');
 const token=randomBytes(32).toString('base64url');
 const hash=createHash('sha256').update(token).digest('hex');
 const user=(await database.query("SELECT id,staff_id FROM hotel.app_user WHERE username='test_admin'")).rows[0];
 async function expectSession(status,label,value=token) {
  const response=await fetch(base+'/auth/me',{headers:{Authorization:'Bearer '+value}});
  if(response.status!==status) throw new Error(label+' returned '+response.status);
  boundaryChecks.push({test:label,status:'passed'});
 }
 await expectSession(401,'unknown well-formed token');
 await database.query('SELECT hotel.backend_create_session($1,$2)',[user.id,hash]);
 await expectSession(200,'active session');
 await database.query('UPDATE hotel.app_user SET active=false WHERE id=$1',[user.id]);
 try {await expectSession(401,'disabled account session')} finally {await database.query('UPDATE hotel.app_user SET active=true WHERE id=$1',[user.id])}
 await database.query('UPDATE hotel.staff SET active=false WHERE id=$1',[user.staff_id]);
 try {await expectSession(401,'disabled staff session')} finally {await database.query('UPDATE hotel.staff SET active=true WHERE id=$1',[user.staff_id])}
 const expired=randomBytes(32).toString('base64url');
 await database.query("INSERT INTO hotel.app_session(user_id,token_hash,created_at,expires_at) VALUES($1,$2,now()-interval '9 hours',now()-interval '1 hour')",[user.id,createHash('sha256').update(expired).digest('hex')]);
 await expectSession(401,'expired session',expired);
 boundaryChecks.push({test:'runtime password table denied',status:'passed'},{test:'hotel_app auth function denied',status:'passed'});
 writeFileSync(path.join(root,'docs/backend-boundary-tests.json'),JSON.stringify({executedAt:new Date().toISOString(),results:boundaryChecks},null,2)+'\n');
 console.log('PASS: '+boundaryChecks.length+' runtime privilege and session checks.');
}
main().catch(e=>{console.error(e.message);process.exitCode=1}).finally(async()=>{
 if(app && app.exitCode===null) {app.kill('SIGTERM'); await new Promise(r=>{app.once('exit',r);setTimeout(r,5000).unref()});}
 if(database) await database.end();
 await owner.end();
});
