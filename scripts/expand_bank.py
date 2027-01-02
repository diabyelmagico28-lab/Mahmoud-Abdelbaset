"""Deterministic cloze, listening and morphology tasks from the course assets."""
import json
from pathlib import Path
from random import Random

def read(path):
    return json.loads(Path('assets/'+path+'.json').read_text())

rng=Random(76054)
bank=[]
words=read('course/context')
advanced=read('course/advanced')
plus=read('exams/plus')
def task(level,cat,prompt,correct,others,why,audio=''):
    distractors=list(dict.fromkeys(w for w in others if w.casefold()!=correct.casefold()))
    opts=[correct,*rng.sample(distractors,3)]
    rng.shuffle(opts)
    bank.append([level,cat,prompt,opts,correct,why,audio])

groups={}
for level,w,s,*translations in words:
    groups.setdefault((level,w[0].isupper()),[]).append(w)
for level,w,s,*translations in words:
    pool=groups[level,w[0].isupper()]
    gap=s.replace(w,'___',1)
    # Unique initial and length clues make every keyed answer unambiguous.
    candidates=[o for o in pool if o[0].lower()!=w[0].lower() or len(o)!=len(w)]
    candidates.sort(key=lambda o:abs(len(w)-len(o)))
    task(level,'wortschatz',f'{gap}  ({w[0]}… · {len(w)})',w,candidates[:30],s)
    similar=sorted((o for o in pool if o.lower()!=w.lower() and o.lower() not in s.lower()),key=lambda o:(o[:1].lower()!=w[0].lower(),abs(len(o)-len(w))))[:10]
    # Count the token containing the match, including quotes or a hyphen.
    position=len(s[:s.index(w)+len(w)].split())
    label='Welches Wort oder welchen Wortteil' if '-' in s.split()[position-1] else 'Welches Wort'
    task(level,'hoeren',s+f'\n{label} hören Sie an Position {position}?',w,similar,s,s)
for level,block in plus.items():
    for j,(prompt,answer) in enumerate(block['verbs']):
        start=j//5*5
        candidates=[v[1] for v in block['verbs'][start:start+5]]
        candidates.append(prompt.split(' · ')[0])
        task(level,'verben',prompt+' · ___',answer,candidates,prompt+' → '+answer)
for level,units in advanced.items():
    for unit in units:
        for term in unit['terms']:
            full=term[0]
            article,noun=full.split(' ',1)
            ex=term[-1]
            pool=[v[0].split(' ',1)[1] for v in unit['terms']]
            task(level,'wortschatz',ex.replace(noun,'___')+' ('+noun[0]+'…)',noun,pool,ex)
            forms=['den','dem','des','der','das','die']
            task(level,'artikel',f'Bestimmter Artikel im Nominativ Singular · ___ {noun}',article,forms,full)
for l,n in zip(['A1','A2','B1','B2'],[70,70,69,69]):
    pool=[v for u in read('data/curriculum_'+l.lower())['units'] for v in u['vocabulary']]
    used=set()
    for v in pool:
        w=v['word']
        ex=v['exampleDe']
        if w in used or not w.isalpha() or len(w)<3 or ex.count(w)!=1:continue
        others=[x['word'] for x in pool if x['word'].isalpha() and x['word'].lower() not in ex.lower() and x['word'][0].isupper()==w[0].isupper() and sorted(x['word'])!=sorted(w)]
        task(l,'wortschatz',ex.replace(w,'___')+' · '+' '.join(sorted(w)),w,others,ex)
        used.add(w)
        if len(used)==n:break
    assert len(used)==n,(l,len(used))
assert len(bank)==5000
from collections import Counter
duplicates=[p for p,n in Counter(r[2] for r in bank).items() if n>1]
assert not duplicates,duplicates[:3]
Path('assets/course/questions.json').write_text('[\n'+',\n'.join(json.dumps(row,ensure_ascii=False) for row in bank)+'\n]\n')
