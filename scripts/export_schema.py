#!/usr/bin/env python3
"""Generate a data dictionary and physical ER source from PostgreSQL metadata."""
import json, os, pathlib, subprocess
root=pathlib.Path(__file__).resolve().parents[1]
if not os.environ.get('PGDATABASE'): raise SystemExit('Set PGDATABASE.')
def query(sql):
    r=subprocess.run(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-c',sql],capture_output=True,text=True,check=True)
    return json.loads(r.stdout)
tables=query("""SELECT json_agg(x ORDER BY name) FROM (
SELECT c.relname name,
(SELECT json_agg(json_build_object('name',a.attname,'type',format_type(a.atttypid,a.atttypmod),'required',a.attnotnull,'identity',a.attidentity,'generated',a.attgenerated,'default',pg_get_expr(d.adbin,d.adrelid)) ORDER BY a.attnum)
FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped) columns,
(SELECT json_agg(json_build_object('name',co.conname,'type',co.contype,'definition',pg_get_constraintdef(co.oid),'parent',p.relname,'columns',(SELECT json_agg(a.attname ORDER BY k.ord) FROM unnest(co.conkey) WITH ORDINALITY k(num,ord) JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=k.num),'child_unique',EXISTS(SELECT 1 FROM pg_constraint u WHERE u.conrelid=c.oid AND u.contype IN ('p','u') AND u.conkey <@ co.conkey))) FROM pg_constraint co LEFT JOIN pg_class p ON p.oid=co.confrelid WHERE co.conrelid=c.oid) constraints
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='hotel' AND c.relkind='r') x;""")
functions=query("""SELECT json_agg(json_build_object('name',p.proname,'arguments',pg_get_function_arguments(p.oid),'returns',pg_get_function_result(p.oid),'hotel_app',has_function_privilege('hotel_app',p.oid,'EXECUTE'),'hotel_auth',has_function_privilege('hotel_auth',p.oid,'EXECUTE'),'hotel_portal',has_function_privilege('hotel_portal',p.oid,'EXECUTE')) ORDER BY p.proname)
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hotel' AND p.prosecdef AND left(p.proname,1)<>'_';""")
(root/'docs'/'schema-metadata.json').write_text(json.dumps({'tables':tables,'functions':functions},indent=2)+'\n')
md=['# Data dictionary','',f'Generated from the implemented database: **{len(tables)} tables** in the `hotel` schema. Migration bookkeeping is separate. No customer data is exported.','', 'Identity columns are database-generated surrogate keys. All constraints below are actual PostgreSQL definitions, not proposed rules. Cross-row lifecycle rules additionally use transaction functions and triggers.','']
er=['erDiagram']
for t in tables:
    md += ['## '+t['name'],'','| Column | Type | Required | Default / generation |','|---|---|---|---|']
    keys={}
    for c in t['constraints'] or []:
        if c['type'] in ('p','f'):
            for name in c['columns']: keys.setdefault(name,set()).add('PK' if c['type']=='p' else 'FK')
    er+=['  '+t['name']+' {']
    for c in t['columns']:
        default='identity' if c['identity'] else (('generated: ' if c['generated'] else '')+(c['default'] or '—'))
        md.append(f"| `{c['name']}` | `{c['type']}` | {'yes' if c['required'] else 'no'} | `{default.replace('|',' / ')}` |")
        typ=c['type'].split('(')[0].split()[0].replace('[]','_array')
        er.append(f"    {typ} {c['name']}"+(' '+','.join(sorted(keys[c['name']])) if c['name'] in keys else ''))
    er+=['  }']
    md+=['','Constraints:','']
    for c in t['constraints'] or []:
        md.append(f"- `{c['name']}`: `{c['definition']}`")
        if c['type']=='f':
            nullable=any(not a['required'] for a in t['columns'] if a['name'] in c['columns'])
            parent='|o' if nullable else '||'
            child='o|' if c['child_unique'] else 'o{'
            er.append(f"  {c['parent']} {parent}--{child} {t['name']} : \"{','.join(c['columns'])}\"")
    md+=['']
(root/'docs'/'data-dictionary.md').write_text('\n'.join(md))
(root/'docs'/'schema-relationships.mmd').write_text('\n'.join(er)+'\n')
ref=['# Database operation reference','','Generated from actual SECURITY DEFINER functions. Each entry names its authorized server role; hotel_auth functions are separate from hotel_app operations. None of these roles have direct table access. Helpers beginning with `_` remain private. Every function fixes its search path.','','All functions run inside the caller’s transaction. Methods with `p_key` accept a unique retry key (8–200 characters). No internal COMMIT is issued.','']
for f in functions:
    ref += ['## '+f['name'],'','Authorized roles: '+', '.join('`'+r+'`' for r in ('hotel_app','hotel_auth','hotel_portal') if f[r])+'.','','```sql',f"hotel.{f['name']}({f['arguments']})",f"-- returns {f['returns']}",'```','']
(root/'docs'/'function-reference.md').write_text('\n'.join(ref))
print(f'Exported {len(tables)} tables, {sum(f["hotel_app"] for f in functions)} hotel_app functions, and {sum(f["hotel_auth"] for f in functions)} hotel_auth functions.')
