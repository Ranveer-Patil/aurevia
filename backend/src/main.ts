import 'dotenv/config';
import { createApp } from './bootstrap';
async function main() {
 const port=Number(process.env.PORT??3000);
 if(!Number.isInteger(port)||port<1||port>65535) throw new Error('PORT must be between 1 and 65535');
 const app=await createApp();
 await app.listen(port,process.env.HOST??'127.0.0.1');
}
main().catch(()=>{ console.error('Backend startup failed. Check the database role, migrations, and environment configuration.'); process.exitCode=1; });
