import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
if(process.env.VERCEL==='1'&&!/^https:\/\/[^/]+\/api\/v1$/.test(process.env.VITE_API_BASE||'')){throw new Error('Set VITE_API_BASE to the deployed HTTPS API URL ending in /api/v1.')}
export default defineConfig({plugins:[react()],server:{port:5173,strictPort:true,proxy:{'/api':{target:process.env.API_PROXY_TARGET||'http://127.0.0.1:3000',changeOrigin:false}}},preview:{port:4173}});
