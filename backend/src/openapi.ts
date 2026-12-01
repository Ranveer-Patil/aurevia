import {corporateCreate,corporateAccess} from './portal/corporate.controller';
import { OpenAPIObject } from '@nestjs/swagger';
import { z } from 'zod';
import { commands, catalogKinds } from './operations/commands';
import { reads, readCatalogKinds, reportKinds } from './operations/reads';

function jsonSchema(schema:z.ZodType):Record<string,unknown> {
 const result=z.toJSONSchema(schema,{target:'openapi-3.0',io:'input',unrepresentable:'any'}) as Record<string,unknown>;
 delete result.$schema; return result;
}
function pathParameters(route:string,operation:string) {
 return Array.from(route.matchAll(/:([A-Za-z]+)/g),([,name])=>({name,in:'path',required:true,schema:name==='kind'?{type:'string',enum:operation==='releaseBlock'?['room','event']:operation==='report'?reportKinds:operation==='catalog'?readCatalogKinds:catalogKinds}:{type:'string',pattern:'^[1-9][0-9]{0,18}$'}}));
}
const errors={
 '400':{description:'Invalid input or missing retry key'},'401':{description:'Missing, expired, or revoked session'},
 '403':{description:'Insufficient hotel/role access'},'404':{description:'Resource not in this hotel'},
 '409':{description:'Booking conflict, duplicate record, or changed idempotency payload'},
 '422':{description:'Business rule prevents this operation'},'429':{description:'Rate limit exceeded'},
 '503':{description:'Temporary database contention or unavailability; retry with the same key'},
};
export function buildOpenApi():OpenAPIObject {
 const paths:Record<string,unknown>={};
 for(const [name,spec] of Object.entries(commands)) {
   const route='/api/v1/hotels/{hotelId}/'+spec.route.replace(/:([A-Za-z]+)/g,'{$1}');
   const parameters:unknown[]=[{name:'hotelId',in:'path',required:true,schema:{type:'string'}},...pathParameters(spec.route,name)];
   if(spec.keyed!==false) parameters.push({name:'Idempotency-Key',in:'header',required:true,schema:{type:'string',minLength:8,maxLength:128},description:'Reuse exactly this key and body after a network failure. Scoped to staff, hotel, and operation.'});
   const current=(paths[route]??{}) as Record<string,unknown>;
   current[spec.method]={operationId:name,summary:spec.summary,tags:['Operations'],security:[{bearerAuth:[]}],parameters,
     requestBody:{required:true,content:{'application/json':{schema:jsonSchema(spec.schema)}}},
     responses:{'200':{description:'Committed result, or original result of an identical retry',content:{'application/json':{schema:spec.returnsVoid?{type:'object',properties:{ok:{type:'boolean',enum:[true]}}}:{type:'object',properties:{id:{type:'string'}},required:['id']}}}},...errors}};
   paths[route]=current;
 }
 for(const [name,spec] of Object.entries(reads)) {
   const route='/api/v1/'+spec.route.replace(/:([A-Za-z]+)/g,'{$1}');
   const schema=jsonSchema(spec.query);
   const props=(schema.properties??{}) as Record<string,unknown>;
   const required=(schema.required??[]) as string[];
   const parameters:unknown[]=[...pathParameters(spec.route,name),...Object.entries(props).map(([key,value])=>({name:key,in:'query',required:required.includes(key),schema:value}))];
   const current=(paths[route]??{}) as Record<string,unknown>;
   current.get={operationId:name,summary:spec.summary,tags:['Read models'],security:[{bearerAuth:[]}],parameters,responses:{'200':{description:'Scoped result. IDs and exact money are strings; lists include pagination metadata.'},...errors}};
   paths[route]=current;
 }
 paths['/api/v1/auth/login']={post:{operationId:'login',tags:['Authentication'],summary:'Create an eight-hour opaque session',requestBody:{required:true,content:{'application/json':{schema:{type:'object',additionalProperties:false,required:['username','password'],properties:{username:{type:'string'},password:{type:'string',format:'password'}}}}}},responses:{'200':{description:'Bearer token, expiration, and authenticated user'},'401':errors['401'],'429':errors['429']}}};
 paths['/api/v1/auth/me']={get:{operationId:'me',tags:['Authentication'],security:[{bearerAuth:[]}],responses:{'200':{description:'Current active staff account and hotel roles'},'401':errors['401']}}};
 paths['/api/v1/auth/logout']={post:{operationId:'logout',tags:['Authentication'],security:[{bearerAuth:[]}],responses:{'200':{description:'Session revoked'},'401':errors['401']}}};
 for(const kind of ['live','ready']) paths['/api/v1/health/'+kind]={get:{operationId:'health'+kind,tags:['Health'],responses:{'200':{description:'Healthy'},'503':errors['503']}}};
 const portalBody=(properties:Record<string,unknown>,required=Object.keys(properties))=>({required:true,content:{'application/json':{schema:{type:'object',additionalProperties:false,properties,required}}}});
 const text={type:'string'}; const identifier={type:'string',pattern:'^[1-9][0-9]{0,18}$'};
 const date={type:'string',format:'date'};
 const retry={name:'Idempotency-Key',in:'header',required:true,schema:{type:'string',minLength:8,maxLength:128},description:'Reuse this key and the same payload after a failed response. Scoped to the authenticated customer.'};
 const bookingId={name:'id',in:'path',required:true,schema:identifier};
 const customerSecurity=[{customerBearer:[]}];
 const portal=(route:string,method:string,summary:string,extra:Record<string,unknown>={})=>{
   const path='/api/v1/portal/'+route;
   paths[path]={...(paths[path] as object||{}),[method]:{operationId:'portal_'+method+'_'+route.replaceAll('/','_').replace(/[{}]/g,''),tags:['Customer portal'],summary,security:customerSecurity,responses:{'200':{description:'Customer-scoped result. IDs and exact money are decimal strings.'},...errors},...extra}};
 };
 portal('register','post','Create a separate guest account and eight-hour session',{security:[],requestBody:portalBody({name:{...text,minLength:1,maxLength:200},email:{...text,format:'email',maxLength:254},password:{...text,format:'password',minLength:12,maxLength:128}})});
 portal('login','post','Sign in to a guest account',{security:[],requestBody:portalBody({email:{...text,format:'email'},password:{...text,format:'password'}})});
 portal('me','get','Read the current guest profile'); portal('logout','post','Revoke the guest session');
 portal('hotels','get','Browse active properties and indicative rates',{security:[]});
 portal('availability','get','Find available room categories',{parameters:Object.entries({hotelId:identifier,checkIn:date,checkOut:date,occupants:{type:'integer',minimum:1,maximum:100}}).map(([name,schema])=>({name,in:'query',required:true,schema}))});
 portal('bookings','get','List only the signed-in guest’s stays',{parameters:[{name:'limit',in:'query',schema:{type:'integer',minimum:1,maximum:100,default:25}},{name:'offset',in:'query',schema:{type:'integer',minimum:0,default:0}}]});
 portal('bookings','post','Atomically reserve one room with a new folio',{parameters:[retry],requestBody:portalBody({hotelId:identifier,roomTypeId:identifier,checkIn:date,checkOut:date,occupants:{type:'integer',minimum:1,maximum:100}})});
 portal('bookings/{id}','get','View an owned stay and its bill',{parameters:[bookingId]});
 portal('bookings/{id}/cancel','post','Cancel an owned future stay under the property policy',{parameters:[bookingId,retry],requestBody:portalBody({reason:{...text,minLength:1,maxLength:1000}})});
 portal('corporate/activate','post','Activate a staff-approved corporate account using a single-use 48-hour invitation',{security:[],requestBody:portalBody({code:{type:'string',pattern:'^[A-Za-z0-9_-]{43}$'},email:{type:'string',format:'email'},password:{type:'string',format:'password',minLength:12,maxLength:128}})});
 const corporateBase='/api/v1/hotels/{hotelId}/corporate-accounts';
 const property={name:'hotelId',in:'path',required:true,schema:identifier};
 const corporateResponse={'200':{description:'Property-scoped corporate access result; authorization requires the property admin role'},...errors};
 paths[corporateBase]={
  get:{operationId:'corporateAccounts',tags:['Corporate access'],summary:'List corporate accounts approved by this property',security:[{bearerAuth:[]}],parameters:[property,{name:'limit',in:'query',schema:{type:'integer',minimum:1,maximum:100,default:25}},{name:'offset',in:'query',schema:{type:'integer',minimum:0,default:0}}],responses:corporateResponse},
  post:{operationId:'createCorporateAccount',tags:['Corporate access'],summary:'Create a corporate billing account with recorded administrator verification',security:[{bearerAuth:[]}],parameters:[property,{...retry,description:'Idempotent enrollment scoped to staff and property'}],requestBody:{required:true,content:{'application/json':{schema:jsonSchema(corporateCreate)}}},responses:corporateResponse}
 };
 paths[corporateBase+'/{id}/invitation']={post:{operationId:'inviteCorporateRepresentative',tags:['Corporate access'],summary:'Issue a new 48-hour code; atomically revoke the previous unused invitation',description:'Returns activationCode once. Only its hash is stored. A retry issues a replacement code. No email is sent.',security:[{bearerAuth:[]}],parameters:[property,bookingId],requestBody:portalBody({}),responses:corporateResponse}};
 paths[corporateBase+'/{id}/access']={post:{operationId:'setCorporateAccess',tags:['Corporate access'],summary:'Suspend or resume corporate portal access with an audit reason',security:[{bearerAuth:[]}],parameters:[property,bookingId,{...retry,description:'Idempotent access change scoped to staff and property'}],requestBody:{required:true,content:{'application/json':{schema:jsonSchema(corporateAccess)}}},responses:corporateResponse}};
 return {openapi:'3.0.3',info:{title:'Aurevia Operations API',version:'0.1.0',description:'Staff and guest APIs for Aurevia Hotels & Resorts. BIGINT IDs and monetary amounts use decimal strings. No payment gateway is connected.'},paths,components:{securitySchemes:{customerBearer:{type:'http',scheme:'bearer',description:'Separate opaque guest token from /portal/login or /portal/register'},bearerAuth:{type:'http',scheme:'bearer',description:'Opaque token returned by /auth/login'}}}} as OpenAPIObject;
}
