const {test}=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const base=process.env.API_BASE_URL;
async function request(path,{token,body,key,method}={}) {
 const r=await fetch(base+path,{method:method||(body?'POST':'GET'),headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{}),...(key?{'Idempotency-Key':key}:{})},...(body?{body:JSON.stringify(body)}:{})});
 return {status:r.status,data:await r.json()};
}
test('customer booking ownership and lifecycle',async t=>{
 const password='Guest!'+randomUUID();const email='guest-'+randomUUID()+'@example.invalid';let a,b,booking,room,hotel,body;
 await t.test('public hotel discovery and private bookings',async()=>{
  const r=await request('/portal/hotels');assert.equal(r.status,200);hotel=r.data.items[0];assert.ok(hotel.id);
  assert.equal((await request('/portal/bookings')).status,401);
 });
 await t.test('registration creates isolated identities',async()=>{
  const r=await request('/portal/register',{body:{name:'Portal Test Guest',email,password}});assert.equal(r.status,200,JSON.stringify(r.data));a=r.data.token;
  const s=await request('/portal/register',{body:{name:'Other Guest',email:'other-'+randomUUID()+'@example.invalid',password}});assert.equal(s.status,200);b=s.data.token;
  assert.equal((await request('/portal/me',{token:a})).data.email,email);
  assert.equal((await request('/auth/me',{token:a})).status,401);
 });
 await t.test('login rejects wrong password and accepts normalized email',async()=>{
  assert.equal((await request('/portal/login',{body:{email,password:'incorrect'}})).status,401);
  assert.equal((await request('/portal/login',{body:{email:email.toUpperCase(),password}})).status,200);
 });
 await t.test('availability and strict input validation',async()=>{
  const day=n=>new Date(Date.now()+n*86400000).toISOString().slice(0,10);
  body={hotelId:hotel.id,checkIn:day(240),checkOut:day(242),occupants:2};
  const q=new URLSearchParams(body).toString();
  assert.equal((await request('/portal/availability?'+q)).status,401);
  const r=await request('/portal/availability?'+q,{token:a});assert.equal(r.status,200,JSON.stringify(r.data));room=r.data.items[0];assert.ok(room.id);body.roomTypeId=room.id;
  assert.equal((await request('/portal/bookings',{token:a,key:randomUUID(),body:{...body,customerId:'1'}})).status,400);
 });
 await t.test('booking retries return the same stay',async()=>{
  const key=randomUUID();const r=await request('/portal/bookings',{token:a,key,body});assert.equal(r.status,200,JSON.stringify(r.data));booking=r.data.id;
  assert.equal((await request('/portal/bookings',{token:a,key,body})).data.id,booking);
  assert.equal((await request('/portal/bookings',{token:a,key,body:{...body,occupants:1}})).status,409);
  assert.equal((await request('/portal/bookings',{token:a})).data.items.length,1);
 });
 await t.test('other guests cannot list, read, or cancel this stay',async()=>{
  assert.equal((await request('/portal/bookings',{token:b})).data.items.length,0);
  assert.equal((await request('/portal/bookings/'+booking,{token:b})).status,404);
  assert.equal((await request('/portal/bookings/'+booking+'/cancel',{token:b,key:randomUUID(),body:{reason:'Unauthorized test'}})).status,404);
 });
 await t.test('own cancellation is idempotent',async()=>{
  const detail=await request('/portal/bookings/'+booking,{token:a});assert.equal(detail.status,200);assert.equal(detail.data.can_cancel,true);
  const key=randomUUID();const r=await request('/portal/bookings/'+booking+'/cancel',{token:a,key,body:{reason:'Plans changed'}});assert.equal(r.status,200,JSON.stringify(r.data));
  assert.deepEqual((await request('/portal/bookings/'+booking+'/cancel',{token:a,key,body:{reason:'Plans changed'}})).data,r.data);
  const after=await request('/portal/bookings/'+booking,{token:a});assert.equal(after.data.status,'cancelled');assert.equal(after.data.can_cancel,false);
 });
 await t.test('logout revokes customer access',async()=>{
  assert.equal((await request('/portal/logout',{token:a,body:{}})).status,200);
  assert.equal((await request('/portal/me',{token:a})).status,401);
  assert.equal((await request('/portal/bookings',{token:a})).status,401);
 });
});
