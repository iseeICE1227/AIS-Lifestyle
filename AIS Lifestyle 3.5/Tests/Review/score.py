import csv,collections
from pathlib import Path
e=Path(__file__).resolve().parent
def read(n):
 with (e/('near-'+n+'.csv')).open() as f:return [tuple(map(int,r)) for r in list(csv.reader(f))[1:]]
a,b=read('3.4'),read('3.5')
assert len(a)==len(b)==4928 and all(x[:8]==y[:8] for x,y in zip(a,b))
assert len(set(r[:3] for r in a))==32
for t in (0,2):
 pairs=[(x,y) for x,y in zip(a,b) if x[5]==t]
 for name,sub in [('all',pairs),('joint allowed',[p for p in pairs if p[0][6]]),('joint declined',[p for p in pairs if not p[0][6]]),('offset 1-2',[p for p in pairs if 1<=abs(p[0][3])<=2]),('outside 2',[p for p in pairs if abs(p[0][3])>2])]:
  print('rest',t,name,len(sub),'with credit',sum(x[8]>0 for x,y in sub),sum(y[8]>0 for x,y in sub),'gained',sum(x[8]==0 and y[8]>0 for x,y in sub),'lost',sum(x[8]>0 and y[8]==0 for x,y in sub),'isolated',sum(x[10]>0 for x,y in sub),sum(y[10]>0 for x,y in sub))
 assert sum(x[8]>0 for x,y in pairs)==338
 assert sum(y[8]>0 for x,y in pairs)<=338
 assert all(y[8]<=x[8] for x,y in pairs)
 assert all(x[10]==y[10] for x,y in pairs)
print('Continuations withheld by offset, zero extra rest',collections.Counter(x[3] for x,y in zip(a,b) if x[8]>0 and y[8]==0 and x[5]==0))
