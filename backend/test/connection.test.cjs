const {test}=require('node:test');
const assert=require('node:assert/strict');
const {databaseConnection}=require('../dist/src/database/connection');
test('database connection preserves local socket behavior and bounds pool size',()=>{
 assert.deepEqual(databaseConnection({}),{max:10});
 assert.equal(databaseConnection({DB_POOL_MAX:'5'}).max,5);
 for(const DB_POOL_MAX of ['0','-1','NaN','31','1.5'])assert.throws(()=>databaseConnection({DB_POOL_MAX}));
});
test('provider CA enforces certificate verification and overrides conflicting URL SSL flags',()=>{
 const c=databaseConnection({DATABASE_URL:'postgresql://api:example@db.example.invalid/db?sslmode=require',DATABASE_SSL_CA:'line1\\nline2'});
 assert.equal(c.ssl.rejectUnauthorized,true);assert.equal(c.ssl.ca,'line1\nline2');assert(!c.connectionString.includes('sslmode'));
 assert.equal(databaseConnection({DATABASE_URL:'postgresql://db/db?sslmode=verify-full'}).connectionString,'postgresql://db/db?sslmode=verify-full');
});
