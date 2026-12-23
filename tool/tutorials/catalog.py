"""Build the signed-in directory using verified Unlisted links only."""
import os, re, json, shutil, subprocess
from pathlib import Path
dest=Path(os.getenv('TUTORIAL_DIR','.local/tutorials'))
order='login finder ask company employees permissions contracts project workers caravans devices attendance open-contract pivot bulk date inspection foe coico followup reports matrix finance periods warehouse inventory entry-item entry-asset entry-register entry-serial entry-labels manager-item manager-asset manager-edit manager-print manager-csv manager-cost manager-specs purchase journal customer supplier bank asset'.split()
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
(dest/'production'/'catalog.json').write_text(json.dumps(records,ensure_ascii=False,separators=(',',':')))
print(len(records),'linked')
