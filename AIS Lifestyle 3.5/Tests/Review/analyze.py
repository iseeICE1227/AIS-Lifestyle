from pathlib import Path
import csv,collections,sys
p=Path(__file__).resolve().parent
def data(name):
 with (p/name).open() as f:return list(csv.DictReader(f))
r=data('dual.csv')
assert len(r)==48==len({(x['mode'],x['gap']) for x in r})
for name in ['normal','primary','receipt','both']:
 q=[x for x in r if x['mode'].startswith(name)]
 assert len(q)==12
 print(name,len(q),'phone initially reported problem',sum(x['initialProblem']=='true' for x in q),'returned rows',sum(int(x['afterReply']) for x in q),'eventual correction',sum(x['corrected']=='true' for x in q))
bad=[x for x in r if int(x['afterReply']) or int(x['queuedRows'])]
print('E01 restored set cases',len(bad))
for row in bad:print('FAIL',row['mode'],row['gap'],'warning',row['warning'],'review',row['review'])
assert all(x['corrected']=='true' for x in r)
a=data('end.csv')
assert len(a)==99
for n in [1,2,6]:
 for mode in ['now','finish','cancel']:
  g=[x for x in a if x['action']==mode and int(x['cycles'])==n]
  print(n,mode,'final counts',[int(x['final']) for x in g],'full',sum(int(x['final'])==n for x in g),'of',len(g))
print('No row yet text implies save',sum(int(x['newRows'])==0 and 'saved automatically' in x['detail'] for x in a))
if bad:sys.exit(1)
assert all(x['review']==x['warning']=='true' for x in r if x['mode'] in ('both-restart-old','both-restart-edit'))
assert not any(int(x['newRows'])==0 and 'saved automatically' in x['detail'] for x in a)
assert sum(int(x['cycles'])>1 and x['final']==x['cycles'] and x['action']=='finish' for x in a)>=17
assert all(x['action']=='finish' or x['final']==x['prior'] for x in a)
assert all(x['final']=='0' and x['newRows']=='0' for x in a if x['cycles']=='1')
print('PASS: all 48 histories converged. 99 ending trials checked. No empty save claims.')
