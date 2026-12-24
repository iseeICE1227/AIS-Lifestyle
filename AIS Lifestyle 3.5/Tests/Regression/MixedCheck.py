"""Score uninterrupted counting only. Never treat a hold as six attempted cycles."""
from pathlib import Path
from collections import Counter,defaultdict
import sys,csv
def read(file):
    with open(file) as f:
        return [tuple(map(int,row)) for row in list(csv.reader(f))[1:]]
def score(file,label,expected):
    data=read(file)
    assert len(data)==5052 and len({r[:7] for r in data})==5052
    for rest in (0,2):
        rows=[r for r in data if r[5]==rest]
        groups=defaultdict(list)
        for r in rows:groups[r[:5]].append(r)
        assert len(groups)==421 and all(sorted(x[6] for x in g)==list(range(6)) for g in groups.values())
        counts=Counter(x[8] for x in rows)
        held=sum(x[7]>0 for x in rows)
        complete=sum(all(x[8]==6 for x in group) for group in groups.values())
        print(label,'added rest',rest,'full',counts[6],'/ 2526, all orders',complete,'/ 421, held',held,'zero',counts[0])
        if expected is not None:assert counts[6]==expected
        if expected==2526:assert held==0 and complete==421
    return [r[:7] for r in data]
p=Path(sys.argv[1])
keys=score(p/'mixed-3.5.csv','3.5 new profiles',2526)
assert keys==score(p/'mixed-legacy.csv','3.5 without variant descriptors',1146)
for shift in ('0.5','1','3'):
    assert keys==score(p/('shift-'+shift+'.csv'),'3.5 alternating +/-'+shift+' degrees',None)
if (p/'mixed-3.4.csv').exists():
    assert keys==score(p/'mixed-3.4.csv','3.4 baseline',2526)
