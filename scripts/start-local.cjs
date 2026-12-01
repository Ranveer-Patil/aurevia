const fs=require('node:fs');const path=require('node:path');const {spawn}=require('node:child_process');
const root=path.resolve(__dirname,'..');const file=path.join(root,'.local/demo-access.json');
if(!fs.existsSync(file))throw new Error('First run scripts/setup-local-demo.cjs using your PostgreSQL owner connection.');
const {database}=JSON.parse(fs.readFileSync(file,'utf8'));
const api=spawn(process.execPath,['dist/src/main.js'],{cwd:path.join(root,'backend'),env:{...process.env,...database,DATABASE_URL:'',HOST:'127.0.0.1',PORT:'3000',NODE_ENV:'development'},stdio:'inherit'});
const ui=spawn('npm',['run','dev'],{cwd:path.join(root,'frontend'),env:{...process.env,API_PROXY_TARGET:'http://127.0.0.1:3000'},stdio:'inherit'});
let stopping=false;function stop(){if(stopping)return;stopping=true;api.kill('SIGTERM');ui.kill('SIGTERM')};process.on('SIGINT',stop);process.on('SIGTERM',stop);api.on('exit',stop);ui.on('exit',stop);
console.log('Aurevia local UI: http://127.0.0.1:5173 · Private credentials: .local/demo-access.json');
