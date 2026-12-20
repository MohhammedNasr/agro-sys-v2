"""Record selected lessons in isolated Flutter tests and render as each finishes."""
import os, subprocess, sys, json, re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
root = Path(__file__).resolve().parents[2]
os.chdir(root)
dest = Path(os.environ.get('TUTORIAL_DIR','.local/tutorials'))
(dest/'tmp').mkdir(exist_ok=True)
if os.environ.get('TUTORIAL_TMP'): os.environ['TMPDIR']=os.environ['TUTORIAL_TMP']
os.environ['COPYFILE_DISABLE']='1'
src = dest/'recordings'
for path in (src,dest/'videos',dest/'production'): path.mkdir(parents=True,exist_ok=True)
def render(slug):
    directory=src/slug
    movie=dest/'videos'/f'{slug}.mp4'
    temp=dest/'production'/f'{slug}-{os.getpid()}.mp4'
    subprocess.run(['.local/render',str(directory),str(temp)],check=True)
    info=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_entries','stream=width,height,codec_name,duration,nb_frames','-of','json',str(temp)]))['streams'][0]
    assert 30<=float(info['duration'])<=60 and int(info['width'])==1920 and int(info['nb_frames'])>=900 and info['codec_name']=='h264',info
    temp.replace(movie)
    print('READY',slug,info['duration'],flush=True)
command=['flutter','test','--no-pub','-r','expanded','test/support/record_tutorials.dart','--dart-define=OUT='+str(src)]
if len(sys.argv)>1: command+=['--name','film-('+sys.argv[1]+')$']
with ThreadPoolExecutor(max_workers=1) as pool:
    jobs=[]
    with subprocess.Popen(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True) as test:
        for line in test.stdout:
            print(line,end='',flush=True)
            if match:=re.fullmatch(r'DONE ([^ ]+) (\d+)\n',line):
                jobs.append(pool.submit(render,match[1]))
    for job in jobs: job.result()
    if not jobs or test.returncode: sys.exit(1)
