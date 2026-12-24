"""Check recovery before any approval separately from later convergence."""
import csv,itertools
from pathlib import Path
e=Path(__file__).resolve().parent
def data(file):
 with (e/file).open() as f:return list(csv.DictReader(f))
keys=set(itertools.product(['fresh','plan','emptyRevision','existing'],['set','session','correction'],
     ['neither','history','receipt','both'],['false','true'],['clean','old','edited']))
for file in ('first.csv','tagged.csv'):
 rows=data(file)
 assert len(rows)==288 and {tuple(x[k] for k in ('baseline','kind','fault','restart','reply')) for x in rows}==keys
 assert all((x['hadError']=='true')==(x['fault']!='neither') for x in rows)
 assert all(x['oldOnDisk']=='false' and x['corrected']=='true' for x in rows)
 failed=[x for x in rows if x['baseline'] in ('fresh','plan') and x['fault']=='both' and x['restart']=='true' and x['reply']!='clean']
 assert len(failed)==12 and all(x['review']==x['warning']=='true' for x in failed)
 print(file,'288 corrected, 0 obsolete writes, 12 previous failures held for review')
q=data('routine.csv')
assert len(q)==12 and all(x['converged']=='true' for x in q)
assert sum(x['review']=='true' for x in q if x['restart']=='true')==5
assert all(x['automatic']=='true' for x in q if x['restart']=='false')
r=data('live.csv')
assert len(r)==72 and all(x['finalMatch']=='true' for x in r)
for route in ['callback','resume']:
 subset=[x for x in r if x['path']==route and x['contact']=='same']
 assert len(subset)==6 and all(x['automatic']=='true' and x['review']=='false' for x in subset)
 print(route,'same verified Watch run, all six routine updates automatic')
held=[x for x in r if x['contact']!='same' and x['change']!='remove']
assert len(held)==50 and all(x['review']=='true' and x['automatic']=='false' for x in held)
print('50 uncertain changes held. 10 removal-only updates applied. All 72 histories converged.')
p=data('privacy.csv')
assert len(p)==48 and all(all(x[k]=='true' for k in ['hiddenWest','otherKept','periodErased','staleBlocked','expired']) for x in p)
print('48 zone and calendar privacy cases passed, including stale edits and hidden-day erasure.')
