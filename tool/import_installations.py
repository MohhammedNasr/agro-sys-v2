"""Generate an atomic, repeatable opening import for the AgroNova installation contract.

Run with a Status report workbook and a private SQL output path. The generated
SQL requires a database administrator. An existing pivot is never overwritten.
"""
import argparse
import hashlib
import json
import re
import uuid
from datetime import date, datetime
from pathlib import Path

from openpyxl import load_workbook


CONTRACT_ID = uuid.UUID('69e6f728-847d-58fa-837c-c14f66e7980d')
# These three contractors have their own named columns in the Excel handover sheet.
DIRECT_GROUPS = {'Tanta': 'tanta', 'Al - Deeb': 'eldeeb', 'Dawlya': 'international'}
MONTHS = {name: i for i, name in enumerate(
    ('jan feb mar apr may jun jul aug sep oct nov dec').split(), 1)}
COLUMNS = {'A': 'number', 'B': 'contractor', 'C': 'zone', 'D': 'sector',
           'E': 'pad', 'F': 'code', 'G': 'serial', 'H': 'prepared',
           'I': 'installed', 'J': 'electrical', 'K': 'installed_on',
           'L': 'checklist', 'M': 'checklist_on', 'N': 'supervisor',
           'O': 'zimmatic', 'P': 'zimmatic_on', 'Q': 'foe_on',
           'R': 'dry_on', 'S': 'wet_on', 'T': 'coico_status',
           'U': 'irrigating', 'V': 'greased_on', 'W': 'wheels_on',
           'X': 'sprinklers_on', 'Y': 'remarks'}
TYPED = ('code','zone','contractor','sector','pad','serial','installed','installed_on',
         'installed_contractor','electrical','held','foe_on','dry_on','wet_on',
         'coico_status','prepared','checklist','checklist_on','supervisor',
         'zimmatic','zimmatic_on','remarks','data')


def raw_value(value):
    if isinstance(value, datetime):
        return value.date().isoformat()
    return value


def day(value):
    if isinstance(value, (date, datetime)):
        return raw_value(value)
    text = str(value or '').strip().lower()
    match = re.fullmatch(r'(\d{1,2})\.?([a-z]+)[;.,]+(\d{4})', text)
    if not match:
        return None
    d, month, year = match.groups()
    try:
        return date(int(year), MONTHS[month[:3]], int(d)).isoformat()
    except (KeyError, ValueError):
        return None


def read_rows(path):
    workbook = load_workbook(path, read_only=True, data_only=True)
    try:
        sheet = workbook['Status report']
        header = next(sheet.iter_rows(min_row=4, max_row=4,max_col=25,values_only=True))
        if not all(word in str(header[i]).lower() for i, word in
                   {1:'contractor',5:'pivot',8:'installation',16:'foe',19:'coico',24:'remarks'}.items()):
            raise ValueError('Unexpected Status report layout')
        seen = set()
        for number, row in enumerate(sheet.iter_rows(min_row=5,max_col=25,values_only=True),5):
            code = str(row[5] or '').strip()
            if str(row[0]).strip().lower()=='total':
                break
            if not code:
                continue
            if not re.fullmatch(r'[A-Za-z][A-Za-z0-9 .-]*\d\*?',code) or code.casefold() in seen:
                raise ValueError(f'Invalid or repeated pivot code at row {number}')
            seen.add(code.casefold())
            fields = {k: v for k,v in zip(COLUMNS.values(),row)}
            details = {k:raw_value(v) for k,v in zip(COLUMNS,row) if v is not None}
            rec = {k:str(fields[k] or '').strip() for k in
                   ('code','contractor','sector','pad','zone','serial','checklist','supervisor','zimmatic','coico_status','remarks')}
            if re.fullmatch(r'O[123]\.', rec['zone']):
                rec['zone'] = rec['zone'][:-1]
            for k in ('installed','prepared','electrical'):
                value=str(fields[k] or '').strip().lower()
                if value not in ('','done'):
                    raise ValueError(f'Unexpected {k} value at row {number}')
                rec[k]=value=='done'
            invalid = {}
            for k in ('installed_on','checklist_on','zimmatic_on','dry_on','wet_on','foe_on'):
                value=fields[k]
                rec[k]=day(value)
                if str(value or '').strip() and str(value).lower()!='inprogress' and rec[k] is None:
                    invalid[k]=raw_value(value)
            rec['held']='not to install by foe' in rec['remarks'].lower()
            rec['installed_contractor']=rec['contractor'] if rec['installed'] else None
            rec['data']={'raw':details,'source_row':number,'source_file':path.name,'source_sheet':'Status report',
                         'dry_recorded':bool(str(fields['dry_on'] or '').strip()),'wet_recorded':bool(str(fields['wet_on'] or '').strip()),
                         'install_date_review':'installed_on' in invalid,'date_review':invalid,
                         'out_of_scope':'by another supplier' in rec['remarks'].lower()}
            yield rec
    finally:
        workbook.close()


def render(rows):
    direct_groups = json.dumps({name: group for name, group in DIRECT_GROUPS.items()
                              if any(r['contractor'] == name for r in rows)})
    goal_id = uuid.uuid5(CONTRACT_ID, 'mechanical-installation-target')
    history_id = uuid.uuid5(CONTRACT_ID, 'opening-status-report')
    source = rows[0]['data']['source_file'].replace("'", "''")
    names=', '.join(TYPED)
    booleans={'installed','electrical','held','prepared'}
    defs=', '.join(f'{k} '+('boolean' if k in booleans else 'jsonb' if k=='data' else 'date' if k.endswith('_on') else 'text') for k in TYPED)
    content = '[' + ',\n'.join(json.dumps(r, ensure_ascii=False, separators=(',', ':')) for r in rows) + ']'
    delimiter = '$installation_rows$'
    if delimiter in content or '$import$' in content:
        raise ValueError('Reserved SQL delimiter in source')
    return f"""begin;
do $import$
declare
  company_key uuid; contract_key uuid; assigned uuid;
begin
  select id into strict company_key from public.companies where upper(code)='AGRONOVA';
  select id into contract_key from public.contracts where company_id=company_key and reference='INSTALL-1700';
  if contract_key is null then
    select (select id from public.contracts where company_id=company_key and kind='installation' and title='تركيبات الاجهزه') into contract_key;
    contract_key := coalesce(contract_key,'{CONTRACT_ID}'::uuid);
    insert into public.contracts(id,company_id,reference,title,kind,status,client,scope)
    values(contract_key,company_key,'INSTALL-1700','تركيبات الاجهزه','installation','active','غير محدد','تركيب الأجهزة المحورية ومتابعة الفحص والتسليم')
    on conflict(id) do nothing;
  end if;
  if not exists(select 1 from public.contracts where id=contract_key and company_id=company_key and kind='installation' and title='تركيبات الاجهزه') then
    raise exception 'Contract identity mismatch';
  end if;
  select case when count(*)=1 then min(id::text)::uuid end into assigned from public.employees
    where company_id=company_key and active and user_id is not null and lower(trim(name)) in ('fatma safwat','فاطمة صفوت','فاطمه صفوت');
  insert into agronova_private.install_settings(company_id,contract_id,operator_id,target,contractor_groups)
    values(company_key,contract_key,assigned,1700,'{direct_groups}'::jsonb) on conflict(contract_id) do nothing;
  insert into agronova_private.install_pivots(company_id,contract_id,{names})
    select company_key,contract_key,{names} from jsonb_to_recordset({delimiter}{content}{delimiter}::jsonb) as src({defs})
    on conflict(contract_id,code) do nothing;
  insert into public.contract_goals(id,company_id,contract_id,title,notes)
    values('{goal_id}',company_key,contract_key,'تركيب ١٧٠٠ جهاز محوري','يُحتسب الجهاز بعد تأكيد الموقع اكتمال التركيب الميكانيكي. يظهر تقدم العقد وتقدم النقاط المستلمة في ملخص التركيبات.')
    on conflict(id) do nothing;
  insert into public.contract_history(id,company_id,contract_id,title,notes,event_date,source)
    values('{history_id}',company_key,contract_key,'استيراد الرصيد الافتتاحي للتركيبات','إدراج {len(rows)} نقطة من ورقة Status report. التاريخ هنا هو يوم الاستيراد. تواريخ تنفيذ الأعمال محفوظة لكل نقطة حسب الكشف.',
           (current_timestamp at time zone 'Africa/Cairo')::date,'{source}')
    on conflict(id) do nothing;
end;
$import$;
commit;
"""


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('workbook',type=Path)
    parser.add_argument('output',type=Path)
    args=parser.parse_args()
    rows=list(read_rows(args.workbook))
    if not rows:
        raise SystemExit('No pivot rows found')
    args.output.write_text(render(rows))
    args.output.chmod(0o600)
    print('Source SHA-256',hashlib.sha256(args.workbook.read_bytes()).hexdigest())
    print('Registered:',len(rows),'installed:',sum(r['installed'] for r in rows),
          'missing dates:',sum(r['installed'] and not r['installed_on'] and not r['data']['install_date_review'] for r in rows),
          'partial dates:',sum(r['data']['install_date_review'] for r in rows),
          'signed FOE:',sum(bool(r['foe_on']) for r in rows),'FOE holds:',sum(r['held'] for r in rows))
