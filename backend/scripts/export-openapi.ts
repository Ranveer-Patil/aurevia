import { writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { buildOpenApi } from '../src/openapi';
writeFileSync(resolve(__dirname,'../../../docs/openapi.json'),JSON.stringify(buildOpenApi(),null,2)+'\n');
console.log('Exported docs/openapi.json');
