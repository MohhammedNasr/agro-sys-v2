"""Build the signed-in directory using verified Unlisted links only."""
import argparse, os, re, json, shutil, subprocess
from pathlib import Path
parser = argparse.ArgumentParser()
parser.add_argument('--merge', type=Path, help='Previous complete, private production catalog')
args = parser.parse_args()
dest=Path(os.getenv('TUTORIAL_DIR','.local/tutorials'))
order='login finder ask company employees permissions contracts project workers caravans devices attendance open-contract pivot bulk date inspection foe coico followup reports matrix finance periods warehouse inventory entry-item entry-asset entry-register entry-serial entry-labels manager-item manager-asset manager-quantity manager-edit manager-print manager-csv manager-cost manager-specs manager-pages manager-cleanup purchase journal customer supplier bank asset'.split()
mapping=json.loads((dest/'production'/'unlisted.json').read_text())
assert len(set(mapping.values()))==len(mapping)
records=[]
folder=dest/'ready'
folder.mkdir(exist_ok=True)
for slug in order:
    movie=dest/'videos'/(slug+'.mp4')
    if not movie.is_file():continue
    src=json.loads((dest/'recordings'/slug/'scene.json').read_text())
    assert src['id']==slug
    seconds=round(float(subprocess.check_output(['ffprobe','-v','error','-show_entries','format=duration','-of','csv=p=0',str(movie)])))
    assert 30<=seconds<=60
    title='AgroNova - '+src['title']
    file=folder/(title+'.mp4')
    if not file.exists() or file.stat().st_size!=movie.stat().st_size:shutil.copyfile(movie,file)
    if slug not in mapping:
        print(slug,src['title'])
        continue
    assert re.fullmatch(r'[A-Za-z0-9_-]{11}',mapping[slug])
    records.append(dict(slug=slug,video=mapping[slug],title=src['title'],keywords=src['keywords'],category=src['category'],seconds=seconds))
assert len(records)==len(mapping)
if args.merge:
    previous = json.loads(args.merge.read_text())
    combined = {r['slug']: r for r in previous}
    if len(combined) != len(previous) or set(combined) - set(order):
        raise ValueError('Unknown or duplicate published lessons')
    recorded = {f.stem for f in (dest/'videos').glob('*.mp4') if not f.name.startswith('.')}
    if recorded != set(mapping):
        raise ValueError('Every recording requires a verified unlisted ID before release')
    for new in records:
        if new['video'] in {r['video'] for r in previous}:
            raise ValueError('Replacement recordings need new, verified video links')
        combined[new['slug']] = new
    if set(combined) != set(order) or len({r['video'] for r in combined.values()}) != len(order):
        raise ValueError('Incomplete catalog or duplicate video links')
    records = [combined[slug] for slug in order]
    for entry in records:
        if not re.fullmatch(r'[A-Za-z0-9_-]{11}', entry['video']) or not 30 <= entry['seconds'] <= 60:
            raise ValueError('Invalid lesson in merged catalog')
output = dest/'production'/'catalog.json'
if not args.merge and output.exists() and len(json.loads(output.read_text())) > len(records):
    raise ValueError('Refusing to overwrite a complete catalog with a partial batch')
temp = output.with_suffix('.tmp')
temp.write_text(json.dumps(records,ensure_ascii=False,separators=(',',':')))
temp.replace(output)
print(len(records),'linked')
