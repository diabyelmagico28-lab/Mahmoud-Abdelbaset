"""Inventory declared provenance only. Never contacts a media source."""
import collections
import csv
import hashlib
import json
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlsplit

def library(locale=''):
    return json.loads((Path('assets/data')/locale/'shadowing_library.json').read_text())

def records(locale=''):
    for unit in library(locale):
        parts=[unit] if 'audioUrl' in unit else unit['cues']
        for clip in parts:
            yield (unit['id'],clip['audioUrl'],clip['sourceUrl'],clip['speaker'],
                   clip.get('speakerUrl',''),clip.get('license',unit['license']),unit['licenseUrl'])

def main():
    rows=list(records())
    errors=[]
    for lang in ['en','tr','fr']:
        localized=list(records(lang))
        if [r[:3]+r[4:] for r in rows]!=[r[:3]+r[4:] for r in localized]:
            errors.append('source or license mismatch '+lang)
        if any(not r[3].strip() for r in localized):
            errors.append('missing speaker '+lang)
    counts=collections.Counter()
    local=set()
    def digest(p):
        return hashlib.sha256(p.read_bytes()).hexdigest()
    with Path(sys.argv[1]).open('w',encoding='utf-8-sig') as out:
        writer=csv.writer(out)
        writer.writerow(['id','audio','source','speaker','profile','declared_license','license_url','file','sha256','verification'])
        for row in rows:
            code,url,source,speaker,profile,license_name,license_url=row
            if not speaker.strip() or any(urlsplit(u).scheme!='https' for u in [url,source,license_url]):
                errors.append('missing metadata '+code)
            if license_name=='CC BY 4.0' and urlsplit(profile).hostname!='tatoeba.org':
                errors.append('missing attribution '+code)
            counts[license_name]+=1
            path=urlsplit(url).path
            if '/shadowing/' in path:
                p=Path('docs/shadowing')/path.split('/shadowing/',1)[1]
                if not p.is_file() or '..' in p.parts:
                    errors.append('missing '+str(p))
                    continue
                local.add(p)
                writer.writerow([*row,p,digest(p),'declaration only'])
            else:
                writer.writerow([*row,'','','remote - not fetched'])
        files=[Path(p) for p in subprocess.check_output(['git','ls-files'],text=True).splitlines() if Path(p).suffix.lower() in {'.jpg','.png','.mp3','.wav','.webp','.mp4','.jpeg'}]
        for p in sorted(set(files)-local):
            writer.writerow(['']*7+[p,digest(p),'no linked license in shadowing catalog'])
        for p in files:
            if p.suffix in {'.wav','.mp3'}:
                check=subprocess.run(['ffmpeg','-nostdin','-v','error','-xerror','-i',str(p),'-f','null','-'],capture_output=True)
                if check.returncode:
                    errors.append('decode '+str(p))
    print('local media',len(files),'matched',len(local),'outside catalog',len(set(files)-local))
    print('declared audio records',len(rows),dict(counts),'local audio decode attempts',sum(p.suffix in {'.wav','.mp3'} for p in files))
    print('metadata and decoding issues',errors)
    return int(bool(errors))

if __name__=='__main__':
    sys.exit(main())
