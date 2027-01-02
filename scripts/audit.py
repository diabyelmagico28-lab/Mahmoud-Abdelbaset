"""Offline checks. No network, no credential values in findings."""
import json
import re
import subprocess
import sys
from pathlib import Path

def git(*args):
    return subprocess.check_output(['git', *args])

paths = git('ls-files','-z').decode().strip('\0').split('\0')
def load(name):
    return json.loads(Path(name).read_text(encoding='utf8'))

def secrets():
    rules = {
      'private-key':rb'-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----',
      'google':rb'AIza[\w-]{35}',
      'github':rb'(?:gh[pousr]_[a-zA-Z0-9]{36,}|github_pat_[a-zA-Z0-9_]{60,})',
      'cloud':rb'(?:AKIA|ASIA)[A-Z0-9]{16}',
      'provider':rb'(?:sk-(?:proj-|or-v1-)?|gsk_|xox[baprs]-)[a-zA-Z0-9_-]{24,}',
      'assigned':rb'''(?i)(?:secret|api[_-]?key|password|bearer|token)\s*["']?\s*[:=]\s*["'][\w/+.-]{20,}["']''',
      'jwt':rb'eyJ[\w-]{15,}\.eyJ[\w-]{15,}\.[\w-]{18,}',
      'url-userinfo':rb'https?://[^\s/:@]{2,64}:[^\s/@]{5,64}@'
    }
    hits=0
    seen=set()
    for sha in git('rev-list','HEAD').decode().splitlines():
        for entry in git('ls-tree','-r',sha).splitlines():
            meta,path=entry.split(b'\t',1)
            blob=meta.split()[-1]
            if blob in seen:
                continue
            seen.add(blob)
            data=git('cat-file','blob',blob.decode())
            if re.search(rb'(?i)(?:\.jks|\.p12|\.keystore|/\.env|^\.env)$',path):
                hits+=1
                print('sensitive filename',path)
            for name,rule in rules.items():
                if re.search(rule,data):
                    hits+=1
                    print(name,path,blob.decode()[:12],'[redacted]')
    print('signature rules',len(rules),'unique blobs',len(seen),'matches',hits)
    return int(hits!=0)

def contract():
    assert 'version: 7.6.0+54' in Path('pubspec.yaml').read_text()
    assert '127.0.0.1' not in Path('pubspec.lock').read_text()
    js=[p for p in paths if p.endswith('.json')]
    for p in js:
        load(p)
    print('parsed JSON',len(js))
    for p in paths:
        if p.startswith(('assets/','lib/')) and p.endswith(('.dart','.json','.txt')):
            assert not re.search('goe'+'the|te'+'lc|جو'+'ته|غو'+'ته|تي'+'لك', Path(p).read_text(),re.I),p
    print('restricted brand text in app and assets: 0')
    d='assets/data/'
    levels=['A1','A2','B1','B2']
    words=[v['word'].lower() for l in levels for u in load(d+'curriculum_'+l.lower()+'.json')['units'] for v in u['vocabulary']]
    vb=load(d+'verb_blitz_400.json')
    print('core vocab records / unique',len(words),len(set(words)),'verb records / lemmas',len(vb),len({x['inf'] for x in vb}))
    for name in ['question_bank','stories','mock_exams']:
        arr=load(d+name+'.json')
        print(name,len(arr),'unique IDs',len({r['id'] for r in arr}))
        for lang in ['en','tr','fr']:
            assert [r['id'] for r in arr]==[r['id'] for r in load(d+lang+'/'+name+'.json')]
    bank=load('assets/exams/papers4.json')
    audio=[g for p in bank.values() for g in p['Hören']]
    assert all(' '.join(g['turns'])==g['text'] and g['plays'] in (1,2) and g['pause']>0 for g in audio)
    assert all(len({g['title'] for g in p['Hören']})==len(p['Hören']) for p in bank.values())
    print('full simulations',len(bank),'audio groups',len(audio))
    ext=load('assets/exams/plus.json')
    assert list(ext)==levels+['C1','C2']
    forms=set()
    prompts=set()
    stories=set()
    exams=set()
    for l,e in ext.items():
        print(l,{k:len(v) for k,v in e.items()})
        for w,s in e['words']:
            assert s.count(w)==1 and w.lower() not in forms and w.lower() not in words
            forms.add(w.lower())
        for prompt,answer in e['verbs']:
            assert prompt not in prompts and answer.isalpha()
            prompts.add(prompt)
        for t,s,q,a,b,*lesson in e['stories']:
            if l.startswith('C'):
                assert len(lesson)==7 and all(lesson) and lesson[3]!=lesson[4]
            else:
                assert not lesson
            assert t not in stories and a!=b and q.endswith('?')
            stories.add(t)
        for row in e['tests']:
            assert len(row)==10 and row[0] not in exams and row[2]!=row[3] and row[6]!=row[7]
            exams.add(row[0])
    print('unique forms',len(forms),'generated mode tasks',len(forms)*3,'verb tasks',len(prompts),'stories',len(stories),'short tests',len(exams))
    assert (len(forms),len(prompts),len(stories),len(exams))==(2462,600,48,12)
    return 0

def notebooks():
    files=[p for p in paths if p.endswith('.ipynb')]
    servers=[p for p in paths if re.search(r'(^|/)(backend|server|openapi|contracts)(/|\.)',p)]
    print('tracked notebooks',files,'server or contract paths',servers)
    if not files:
        print('NOT RUN: no notebook in this repository')
        return 2
    for p in files:
        assert isinstance(load(p)['cells'],list)
    return 0

if __name__=='__main__':
    if not __debug__:
        raise RuntimeError('Assertions required')
    sys.exit({'secrets':secrets,'contract':contract,'notebooks':notebooks}[sys.argv[1]]())
