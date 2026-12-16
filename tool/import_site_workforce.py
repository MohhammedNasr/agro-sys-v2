"""Prepare a transactional PostgreSQL import from the three site registers. Run with openpyxl and python-docx."""
import argparse
import json
import re
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path
from uuid import UUID, uuid5
from docx import Document
from openpyxl import load_workbook

def normalized(value):
    text = unicodedata.normalize('NFKD', str(value))
    text = ''.join(c for c in text if not unicodedata.combining(c))
    return ' '.join(text.replace('ى', 'ي').replace('ـ', '').split())

def records(book, column):
    rows = [r for r in book.values if re.fullmatch(r'ST-(?:[A-Z]+-)?\d+', str(r[column]).strip())]
    if len({r[column] for r in rows}) != len(rows):
        raise ValueError('Duplicate employee code in source register')
    return {r[column]: r for r in rows}

def prepare(company, site_name, roster_path, attendance_path, housing_path):
    book = load_workbook(roster_path, data_only=True)
    roster = records(book['قائمة العاملين'], 1)
    rotations = records(book['اجازات'], 1)
    attendance = records(load_workbook(attendance_path, data_only=True).active, 3)
    if roster.keys()!=rotations.keys() or {v[2] for v in roster.values()}!=attendance.keys():
        raise ValueError('The codes in the three registers do not reconcile')
    site = uuid5(company, 'site:'+site_name)
    people, units, lines = [], {}, []
    names = defaultdict(set)
    for code,row in roster.items():
        serial = int(code[3:])
        category = row[2].split('-')[1]
        if row[2] != f'ST-{category}-{serial:04d}' or rotations[code][2] != row[2]:
            raise ValueError('Inconsistent classification code')
        worker = str(uuid5(company,'staff:'+code))
        for name in (row[3],attendance[row[2]][4]):
            names[normalized(name)].add(worker)
        people.append(dict(id=worker,serial=serial,category=category,name=row[3],job=row[4],
                           work=int(rotations[code][5]),rest=int(rotations[code][6])))
    for table in Document(housing_path).tables:
        for row in table.rows[1:]:
            mattress,bed,description,job,name,number=[c.text.strip() for c in row.cells]
            n = int(number)
            # The same numbered caravan appears with different spacing in the Word file.
            match = re.search(r'ترقيم\s*\(([^)]*)\)',description)
            if not match: raise ValueError(f'Unknown housing description at row {n}')
            key = normalized(match.group(1))
            size = re.search(r'/\s*(\d+)\s*م',description)
            label=('كرفان '+key if key.isdigit() else key)+(' · مطبخ' if 'مطبخ' in description else '')+(f' · {size[1]} م' if size else '')
            unit = str(uuid5(site,'unit:'+key))
            units[unit] = dict(
                id=unit, name=label, code=key if key.isdigit() else None,
                length_m=int(size[1]) if size else None,
                use_kind='kitchen' if 'مطبخ' in description else 'residential',
                location=key if key.startswith('خارج ') else None,
            )
            candidates=names[normalized(name)]
            lines.append(dict(id=str(uuid5(site,'housing:'+str(n))),source_row=n,source_name=name,source_job=job,
                              unit_id=unit,bed=bed=='1',mattress=mattress=='1',
                              worker=next(iter(candidates)) if len(candidates)==1 else None))
    counts=Counter(r['worker'] for r in lines)
    for row in lines:
        if counts[row['worker']]!=1: row['worker']=None
    return dict(company=str(company),site=str(site),site_name=site_name,workers=people,units=list(units.values()),lines=lines)

def transaction(data):
    # Literal quoting also handles apostrophes in employee and site names.
    payload=json.dumps(data,ensure_ascii=False).replace("'","''")
    return """begin;
set local standard_conforming_strings=on;
create temporary table wf_import(data jsonb) on commit drop;
insert into wf_import values ('""" + payload + """'::jsonb);
do $import$
declare d jsonb:=(select data from wf_import); c uuid:=(d->>'company')::uuid; s uuid:=(d->>'site')::uuid; r jsonb; hid uuid;
begin
 perform 1 from public.companies where id=c for update;
 if not found then raise exception 'Unknown company'; end if;
 insert into public.wf_sites values(s,c,d->>'site_name') on conflict(id) do nothing;
 for r in select value from jsonb_array_elements(d->'workers') loop
  insert into public.wf_workers(id,company_id,site_id,serial,category,name,job,work_days,rest_days)
  values((r->>'id')::uuid,c,s,(r->>'serial')::int,r->>'category',r->>'name',r->>'job',(r->>'work')::int,(r->>'rest')::int) on conflict(id) do nothing;
 end loop;
 for r in select value from jsonb_array_elements(d->'units') loop
  insert into public.wf_units(id,company_id,site_id,name,code,length_m,use_kind,capacity,location)
  values((r->>'id')::uuid,c,s,r->>'name',r->>'code',(r->>'length_m')::int,r->>'use_kind',case when r->>'use_kind'='kitchen' then 0 end,r->>'location') on conflict(id) do nothing;
 end loop;
 for r in select value from jsonb_array_elements(d->'lines') loop
  hid:=(r->>'id')::uuid;
  insert into public.wf_housing_source(id,company_id,site_id,unit_id,source_row,source_name,source_job,bed,mattress)
  values(hid,c,s,(r->>'unit_id')::uuid,(r->>'source_row')::int,r->>'source_name',r->>'source_job',(r->>'bed')::bool,(r->>'mattress')::bool) on conflict(id) do nothing;
  if found and r->>'worker' is not null and exists(select 1 from public.wf_units where id=(r->>'unit_id')::uuid and use_kind='residential' and archived_at is null) and not exists(select 1 from public.wf_stays where worker_id=(r->>'worker')::uuid and exited is null) then
   insert into public.wf_stays(id,company_id,site_id,worker_id,unit_id,bed,mattress,source) values(hid,c,s,(r->>'worker')::uuid,(r->>'unit_id')::uuid,(r->>'bed')::bool,(r->>'mattress')::bool,'document');
   update public.wf_housing_source set resolved_id=hid where id=hid;
  end if;
 end loop;
end $import$;
commit;
"""
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for key in ('company','site','roster','attendance','housing'): p.add_argument('--'+key, required=True)
    p.add_argument('--sql',action='store_true',help='emit SQL to stdout for a trusted database operator')
    a=p.parse_args()
    result=prepare(UUID(a.company),a.site,Path(a.roster),Path(a.attendance),Path(a.housing))
    print(transaction(result) if a.sql else json.dumps(dict(workers=len(result['workers']),units=len(result['units']),source_rows=len(result['lines']),matched=sum(bool(r['worker']) for r in result['lines'])),indent=2))
