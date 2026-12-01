// Owner-only, local development setup. Creates a named demo DB once; never drops data.
const {Client}=require('../backend/node_modules/pg');
const {hashPassword}=require('../backend/dist/src/auth/password');
const {randomBytes}=require('node:crypto');
const {spawnSync}=require('node:child_process');
const fs=require('node:fs');const path=require('node:path');
const root=path.resolve(__dirname,'..');const dir=path.join(root,'.local');const file=path.join(dir,'demo-access.json');
const dbname='aurevia_local_demo';const role='aurevia_local_api';
async function main(){
 if(fs.existsSync(file)){console.log('Local demo is already configured. Existing data and credentials are preserved.');return}
 const owner=new Client({database:'postgres'});await owner.connect();
 try{
 if((await owner.query('SELECT 1 FROM pg_database WHERE datname=$1',[dbname])).rowCount)throw new Error('Demo database already exists without the local access file. Restore that file or provision access manually; no data was changed.');
 await owner.query(`CREATE DATABASE ${dbname}`);
 for(const [bin,args] of [['python3',['scripts/migrate.py']],['psql',['-X','-v','ON_ERROR_STOP=1','-f','database/seeds/001_demo.sql']]]){const r=spawnSync(bin,args,{cwd:root,env:{...process.env,PGDATABASE:dbname},encoding:'utf8'});if(r.status!==0)throw new Error(r.stderr)}
 if(!(await owner.query('SELECT 1 FROM pg_roles WHERE rolname=$1',[role])).rowCount)await owner.query(`CREATE ROLE ${role} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS IN ROLE hotel_app,hotel_auth,hotel_portal`);
 const databasePassword=randomBytes(32).toString('base64url');await owner.query(`ALTER ROLE ${role} PASSWORD '${databasePassword}'`);
 const db=new Client({database:dbname});await db.connect();
 try{
 await db.query("INSERT INTO hotel.staff_hotel_role VALUES(1,2,'admin') ON CONFLICT DO NOTHING");
 const accounts={};
 for(const [username,staffId] of [['admin',1],['frontdesk',3],['billing',4],['inventory',5]]){const password='Aurevia!'+randomBytes(18).toString('base64url');await db.query('INSERT INTO hotel.app_user(staff_id,username,password_hash) VALUES($1,$2,$3)',[staffId,username,await hashPassword(password)]);accounts[username]={username,password}}
 await db.query("UPDATE hotel.staff SET full_name='Aurevia Administrator' WHERE id=1");
 await db.query("SELECT hotel.create_customer(1,'local-customer-3',1,'individual','Ananya Rao','ananya@example.test'); SELECT hotel.create_customer(1,'local-customer-4',1,'corporate','Kabir Mehta','kabir@example.test',NULL,'Cedar Creative Studio');");
 await db.query("SELECT hotel.open_folio(1,'local-folio-1',1,1); SELECT hotel.open_folio(1,'local-folio-2',1,3); SELECT hotel.open_folio(1,'local-folio-3',1,4);");
 await db.query("SET timezone='Asia/Kolkata'; SELECT hotel.reserve_rooms(1,'local-stay-1',1,ARRAY[1]::bigint[],CURRENT_DATE,CURRENT_DATE+2,1); SELECT hotel.reserve_rooms(1,'local-stay-2',2,ARRAY[3]::bigint[],CURRENT_DATE+1,CURRENT_DATE+4,2); SELECT hotel.reserve_event(1,'local-event-1',3,1,'Cedar Studio Gathering',(CURRENT_DATE+1)::timestamp AT TIME ZONE 'Asia/Kolkata'+interval '10 hours',(CURRENT_DATE+1)::timestamp AT TIME ZONE 'Asia/Kolkata'+interval '13 hours',40);");
 await db.query("SELECT hotel.register_guest(1,1,1); SELECT hotel.check_in(1,1); SELECT hotel.record_payment(1,'local-payment-1',1,5000,'cash');");
 fs.mkdirSync(dir,{recursive:true,mode:0o700});fs.writeFileSync(file,JSON.stringify({database:{PGHOST:process.env.PGHOST||'localhost',PGPORT:process.env.PGPORT||'5432',PGDATABASE:dbname,PGUSER:role,PGPASSWORD:databasePassword},accounts},null,2)+'\n',{mode:0o600});
 console.log('Created fictional demo data. Private local login details: .local/demo-access.json');
 }finally{await db.end()}
 }finally{await owner.end()}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
