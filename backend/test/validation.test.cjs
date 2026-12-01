const test=require('node:test');
const assert=require('node:assert/strict');
const {id,money,positiveMoney,day,instant,parse}=require('../dist/src/common/validation');
const {commands,catalogs,patchCatalog}=require('../dist/src/operations/commands');
const {mapDatabaseError}=require('../dist/src/common/errors.filter');
const {scopedKey}=require('../dist/src/operations/operations.service');
const {buildOpenApi}=require('../dist/src/openapi');

test('IDs retain the full PostgreSQL bigint range without unsafe coercion',()=>{
 assert.equal(parse(id,'9223372036854775807'),'9223372036854775807');
 for(const value of ['9223372036854775808','1e3','0','-1','1; DROP TABLE hotel.room','abc',9007199254740992]) assert.throws(()=>parse(id,value));
});
test('Money is exact decimal text, rejecting floats, NaN, exponents and subcents',()=>{
 assert.equal(parse(positiveMoney,'999999999999.99'),'999999999999.99');
 assert.equal(parse(money,'0.00'),'0.00');
 for(const value of [12.1,'NaN','Infinity','1e2','1.001','-1','abc','0.00']) assert.throws(()=>parse(positiveMoney,value));
});
test('Stay dates reject calendar rollover; event instants require timezone',()=>{
 assert.equal(parse(day,'2028-02-29'),'2028-02-29');
 for(const value of ['2027-02-29','2026-02-30','2026-13-01','0000-01-01','tomorrow']) assert.throws(()=>parse(day,value));
 assert.equal(parse(instant,'2026-09-30T10:00:00+05:30'),'2026-09-30T10:00:00+05:30');
 assert.throws(()=>parse(instant,'2026-09-30T10:00:00'));
 assert.throws(()=>parse(instant,'2026-09-30T10:00:00.123456Z'));
 assert.equal(parse(instant,'2026-09-30T10:00:00.123Z'),'2026-09-30T10:00:00.123Z');
});
test('Commands reject injected actor IDs, duplicate rooms and reversed dates',()=>{
 const body={folioId:'1',roomIds:['1'],checkIn:'2027-01-01',checkOut:'2027-01-03'};
 assert.equal(parse(commands.reserveRooms.schema,body).occupantsPerRoom,1);
 for(const delta of [{actorId:'2'},{roomIds:['1','1']},{checkOut:'2026-01-01'},{hotelId:'2'}]) assert.throws(()=>parse(commands.reserveRooms.schema,{...body,...delta}));
});
test('Catalog edits restrict fields and reject empty patches',()=>{
 assert.deepEqual(parse(catalogs.service,{name:'Tea',unit_price:'100.00'}),{name:'Tea',unit_price:'100.00'});
 assert.throws(()=>parse(catalogs.service,{name:'Tea',unit_price:100}));
 assert.throws(()=>parse(patchCatalog(catalogs.service),{}));
 assert.throws(()=>parse(patchCatalog(catalogs.service),{hotel_id:'2'}));
 assert.throws(()=>parse(patchCatalog(catalogs.service),{name:{sql:'SELECT 1'}}));
});
test('Errors expose stable public codes, not SQL/schema/secret details',()=>{
 assert.equal(mapDatabaseError({code:'23P01',message:'private exclusion details'}).status,409);
 assert.equal(mapDatabaseError({code:'42501',message:'private role'}).status,403);
 assert.equal(mapDatabaseError({code:'P0002'}).status,404);
 assert.equal(mapDatabaseError({code:'P0001',message:'Request key reused with different input'}).status,409);
 const error=JSON.stringify(mapDatabaseError({code:'XX000',message:'SELECT password_hash FROM hotel.app_user; secret'}));
 assert(!error.includes('password')); assert(!error.includes('secret')); assert(!error.includes('SELECT'));
});
test('Retry identity is isolated between staff, hotels and operations',()=>{
 const a=scopedKey('1','1','payment','shared-key');
 assert.equal(a,scopedKey('1','1','payment','shared-key'));
 for(const args of [['2','1','payment'],['1','2','payment'],['1','1','refund']]) assert.notEqual(a,scopedKey(...args,'shared-key'));
});
test('OpenAPI documents every mutation and requires retry keys where needed',()=>{
 const doc=buildOpenApi(); assert.equal(doc.info.title,'Aurevia Operations API');
 for(const [name,spec] of Object.entries(commands)) {
  const path='/api/v1/hotels/{hotelId}/'+spec.route.replace(/:([A-Za-z]+)/g,'{$1}');
  assert.equal(doc.paths[path][spec.method].operationId,name);
  assert.equal(doc.paths[path][spec.method].parameters.some(p=>p.name==='Idempotency-Key'),spec.keyed!==false);
 }
});
