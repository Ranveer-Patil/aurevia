export type Row = Record<string, any>;
export type User = {id:string;staffId:string;username:string;staffName:string;hotelRoles:{hotelId:string;hotelName:string;role:string}[]};
export class ApiError extends Error {constructor(public status:number, public code:string,message:string,public requestId?:string,public details?:{path:string;message:string}[]){super(message)}}
let token='';
let guestToken='';
export function setGuestToken(value:string){guestToken=value}
export function setToken(value:string){token=value}
export async function api<T=Row>(path:string,options:RequestInit={}):Promise<T>{
 const activeToken=path.startsWith('/portal')?guestToken:token;
 let response:Response;
 try {response=await fetch((import.meta.env?.VITE_API_BASE||'/api/v1')+path,{...options,headers:{'Content-Type':'application/json',...(activeToken?{Authorization:`Bearer ${activeToken}`} : {}),...options.headers},signal:options.signal||AbortSignal.timeout(15000)})}
 catch(e){if((e as Error).name==='AbortError')throw e;throw new ApiError(0,'CONNECTION_ERROR','We couldn’t reach Aurevia. Check your connection and retry here with the same details.')}
 const data=await response.json();
 if(!response.ok){if(response.status===401 && !['/auth/login','/portal/login','/portal/register','/portal/corporate/activate'].includes(path))window.dispatchEvent(new Event(path.startsWith('/portal')?'customer-session-expired':'session-expired'));throw new ApiError(response.status,data.error?.code||'REQUEST_FAILED',data.error?.message||'The request could not be completed.',data.error?.requestId,data.error?.details)}
 return data;
}
export class CommandClient {
 private attempts=new Map<string,string>();
 async send(path:string,body:Row={},method='POST'):Promise<Row>{
  const signature=JSON.stringify([method,path,body]);let key=this.attempts.get(signature);if(!key){key=crypto.randomUUID();this.attempts.set(signature,key)}
  const result=await api(path,{method,body:JSON.stringify(body),headers:{'Idempotency-Key':key}});this.attempts.delete(signature);return result;
 }
}
export const human=(value:unknown)=>String(value??'—').replaceAll('_',' ').replace(/^\w/,c=>c.toUpperCase());
export function cents(value:string):bigint {if(!/^-?\d+(\.\d{1,2})?$/.test(value))throw new Error('Invalid money');const negative=value.startsWith('-');const [whole,fraction='']=value.replace('-','').split('.');return (BigInt(whole)*100n+BigInt(fraction.padEnd(2,'0')))*(negative?-1n:1n)}
export function money(value:unknown,currency='INR'){if(value==null)return '—';try {const v=cents(String(value));const abs=v<0n?-v:v;return `${v<0n?'−':''}${currency==='INR'?'₹':currency+' '}${new Intl.NumberFormat('en-IN').format(abs/100n)}.${String(abs%100n).padStart(2,'0')}`}catch{return '—'}}
export function dateAdd(day:string,amount:number){const d=new Date(day+'T12:00:00Z');d.setUTCDate(d.getUTCDate()+amount);return d.toISOString().slice(0,10)}
export function today(zone='Asia/Kolkata'){return new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date())}
export function dayLabel(value?:string){if(!value)return '—';return new Intl.DateTimeFormat('en-IN',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}).format(new Date(value.slice(0,10)+'T12:00:00Z'))}
export function zonedISO(local:string,zone:string){
 const target=new Date(local+'Z').valueOf();if(!Number.isFinite(target))throw new Error('Choose a valid date and time.');
 let guess=target;const parts=(ms:number)=>Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}).formatToParts(new Date(ms)).map(p=>[p.type,p.value]));
 for(let i=0;i<3;i++){const p=parts(guess);const displayed=Date.parse(`${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}:${p.second}Z`);guess+=target-displayed;}
 const p=parts(guess);if(`${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}`!==local.slice(0,16))throw new Error('This local time does not exist in the property timezone.');
 return new Date(guess).toISOString();
}
export async function allPages(path:string,signal?:AbortSignal):Promise<Row[]>{let items:Row[]=[];for(let offset=0;offset<=100000;offset+=100){const p=await api(`${path}${path.includes('?')?'&':'?'}limit=100&offset=${offset}`,{signal});items=items.concat(p.items);if(items.length>=p.total||p.items.length===0)return items;}throw new Error('This directory is too large to load. Narrow the operation before continuing.')}
