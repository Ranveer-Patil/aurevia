const {test}=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const base=process.env.API_BASE_URL;
const key=()=>randomUUID();
async function request(path,{token,body,retry,method}={}){
 const r=await fetch(base+path,{method:method||(body?'POST':'GET'),headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{}),...(retry?{'Idempotency-Key':retry}:{})},...(body?{body:JSON.stringify(body)}:{})});
 return {status:r.status,data:await r.json()};
}
function expect(r,status){assert.equal(r.status,status,r.data?.error?.message||'Unexpected status');return r.data}
test('verified corporate enrollment and self-service',async t=>{
 let admin,frontdesk,personal,account,code,companyToken,booking;
 const email='corporate-'+key()+'@example.invalid',password='Corporate!'+key();
 const form={company:'Meridian Research Pvt Ltd',contact:'Isha Demo',email,phone:null,taxIdentifier:'DEMO-TAX-01',verificationReference:'Demo registration checked; authority confirmed by independent company callback.',verified:true};
 const path='/hotels/1/corporate-accounts';
 await t.test('staff authentication and personal signup cannot self-assign corporate access',async()=>{
  for(const role of ['ADMIN','FRONTDESK']){
   const result=expect(await request('/auth/login',{body:{username:process.env['TEST_'+role+'_USERNAME'],password:process.env['TEST_'+role+'_PASSWORD']}}),200);
   if(role==='ADMIN')admin=result.token;else frontdesk=result.token;
  }
  expect(await request('/portal/register',{body:{name:'Normal Guest',email:'normal-'+key()+'@example.invalid',password,account_type:'corporate'}}),400);
  const r=expect(await request('/portal/register',{body:{name:'Normal Guest',email:'normal-'+key()+'@example.invalid',password}}),200);personal=r.token;assert.equal(r.user.account_type,'individual');assert.equal(r.user.corporate_verified,false);
  expect(await request(path,{token:personal}),401);expect(await request(path,{token:frontdesk}),403);
 });
 await t.test('only administrators can verify; verification is mandatory and creation is idempotent',async()=>{
  expect(await request(path,{token:frontdesk,retry:key(),body:form}),403);
  expect(await request(path,{token:admin,retry:key(),body:{...form,verified:false}}),400);
  const retry=key();account=expect(await request(path,{token:admin,retry,body:form}),200).id;
  assert.equal(expect(await request(path,{token:admin,retry,body:form}),200).id,account);
  expect(await request(path,{token:admin,retry,body:{...form,company:'Other Company'}}),409);
  expect(await request('/portal/register',{body:{name:'Impersonator',email,password}}),422);
 });
 await t.test('property scope applies even to an admin assigned to both hotels',async()=>{
  expect(await request(`/hotels/2/corporate-accounts/${account}/invitation`,{token:admin,body:{}}),404);
  expect(await request(`/hotels/2/corporate-accounts/${account}/access`,{token:admin,retry:key(),body:{enabled:false,reason:'Scope test'}}),404);
  assert(!expect(await request('/hotels/2/corporate-accounts',{token:admin}),200).items.some(x=>x.id===account));
 });
 await t.test('invitation replacement revokes old codes; email must match',async()=>{
  const old=expect(await request(`${path}/${account}/invitation`,{token:admin,body:{}}),200);
  const fresh=expect(await request(`${path}/${account}/invitation`,{token:admin,body:{}}),200);code=fresh.activationCode;
  assert.notEqual(code,old.activationCode);assert.equal(fresh.email,email);
  assert(Date.parse(fresh.expiresAt)>Date.now()+47*3600000);
  expect(await request('/portal/corporate/activate',{body:{code:old.activationCode,email,password}}),422);
  expect(await request('/portal/corporate/activate',{body:{code,email:'wrong@example.invalid',password}}),422);
  const list=expect(await request(path,{token:admin}),200);const row=list.items.find(x=>x.id===account);assert.equal(row.status,'awaiting_activation');assert(!JSON.stringify(row).includes(code));assert(!JSON.stringify(row).includes('token_hash'));
 });
 await t.test('activation binds the existing company and is single-use',async()=>{
  const r=expect(await request('/portal/corporate/activate',{body:{code,email,password}}),200);companyToken=r.token;
  assert.equal(r.user.account_type,'corporate');assert.equal(r.user.company_name,form.company);assert.equal(r.user.name,form.contact);assert.equal(r.user.corporate_verified,true);
  expect(await request('/portal/corporate/activate',{body:{code,email,password}}),422);
  expect(await request(`${path}/${account}/invitation`,{token:admin,body:{}}),422);
  const login=expect(await request('/portal/login',{body:{email,password}}),200);assert.equal(login.user.account_type,'corporate');
  expect(await request('/auth/me',{token:companyToken}),401);
 });
 await t.test('expired invitation is rejected',async()=>{
  expect(await request('/portal/corporate/activate',{body:{code:process.env.TEST_EXPIRED_CORPORATE_CODE,email:'expired-corporate@example.invalid',password}}),422);
 });
 await t.test('company bookings use corporate billing and stay private',async()=>{
  const day=n=>new Date(Date.now()+n*86400000).toISOString().slice(0,10);
  const body={hotelId:'1',checkIn:day(300),checkOut:day(302),occupants:1};
  const rooms=expect(await request('/portal/availability?'+new URLSearchParams(body),{token:companyToken}),200);
  body.roomTypeId=rooms.items[0].id;
  booking=expect(await request('/portal/bookings',{token:companyToken,retry:key(),body}),200).id;
  expect(await request('/portal/bookings/'+booking,{token:personal}),404);
  const staff=expect(await request('/hotels/1/bookings/'+booking,{token:admin}),200);
  assert.equal(staff.customer.id,account);assert.equal(staff.customer.customer_type,'corporate');
  const bill=expect(await request('/hotels/1/folios/'+staff.folio_id,{token:admin}),200);assert.equal(bill.customer.company_name,form.company);
 });
 await t.test('suspension revokes sessions; resume requires fresh sign-in and preserves stays',async()=>{
  expect(await request(`${path}/${account}/access`,{token:admin,retry:key(),body:{enabled:false,reason:'Reverification required'}}),200);
  expect(await request('/portal/me',{token:companyToken}),401);
  expect(await request('/portal/login',{body:{email,password}}),401);
  expect(await request(`${path}/${account}/access`,{token:admin,retry:key(),body:{enabled:true,reason:'Authority reconfirmed'}}),200);
  expect(await request('/portal/me',{token:companyToken}),401);
  companyToken=expect(await request('/portal/login',{body:{email,password}}),200).token;
  assert.equal(expect(await request('/portal/bookings',{token:companyToken}),200).items[0].id,booking);
  expect(await request('/portal/bookings/'+booking+'/cancel',{token:companyToken,retry:key(),body:{reason:'Company travel changed'}}),200);
  const row=expect(await request(path,{token:admin}),200).items.find(x=>x.id===account);
  assert.equal(row.status,'active');assert(row.history.some(x=>x.action==='suspended'));assert(row.history.some(x=>x.action==='activated'));
 });
 await t.test('concurrent activation can create only one company login',async()=>{
  const otherEmail='race-'+key()+'@example.invalid';
  const c=expect(await request(path,{token:admin,retry:key(),body:{...form,email:otherEmail,company:'Race Company'}}),200).id;
  const invite=expect(await request(`${path}/${c}/invitation`,{token:admin,body:{}}),200);
  const results=await Promise.all([1,2].map(()=>request('/portal/corporate/activate',{body:{code:invite.activationCode,email:otherEmail,password}})));
  assert.deepEqual(results.map(r=>r.status).sort(),[200,422]);
 });
 await t.test('suspended pending accounts cannot activate; resume needs a new invitation',async()=>{
  const pendingEmail='pending-'+key()+'@example.invalid';
  const c=expect(await request(path,{token:admin,retry:key(),body:{...form,email:pendingEmail,company:'Pending Company'}}),200).id;
  const invite=expect(await request(`${path}/${c}/invitation`,{token:admin,body:{}}),200);
  expect(await request(`${path}/${c}/access`,{token:admin,retry:key(),body:{enabled:false,reason:'Approval withdrawn'}}),200);
  expect(await request('/portal/corporate/activate',{body:{code:invite.activationCode,email:pendingEmail,password}}),422);
  expect(await request(`${path}/${c}/invitation`,{token:admin,body:{}}),422);
 });
});
