"""Compare identical traces in one- and two-pattern configurations."""
import csv,sys
def check(path,label,current):
    with open(path) as f: rows=[{k:int(v) for k,v in r.items()} for r in csv.DictReader(f)]
    left,right=([r for r in rows if r['templates']==m] for m in (1,2))
    def key(r): return tuple(r[k] for k in ('base','offset','rest_ms','speed_ms','amplitude_pct'))
    def outcome(r):return (r['extra_A'],r['extra_C'],r['hold'])
    assert len(left)==len(right)==1872 and list(map(key,left))==list(map(key,right))
    assert all(r['first_A']==3 and r['extra_C']==0 for r in rows)
    mismatch=sum(outcome(a)!=outcome(b) for a,b in zip(left,right))
    bypass=sum(a['hold'] and b['extra_A']>0 for a,b in zip(left,right))
    print(label,'paired traces',len(left),'outcome differences',mismatch,'single held while dual credited',bypass)
    if current: assert mismatch==0
    else: assert bypass==574
    for arr in [left,right]:
        print('label count',arr[0]['templates'],'nonzero offsets with A credit',sum(r['offset']!=0 and r['extra_A']>0 for r in arr),'of 1728')
        for d in [0,4,8,12,16,20,24]:
            q=[r for r in arr if abs(r['offset'])==d]
            counts=[sum(r['extra_A']>0 and r['rest_ms']==v for r in q) for v in [0,480,1120,3200]]
            print('offset',d,'A credit by added rest [0, 480, 1120, 3200 ms]',counts,'of',len(q)//4)
            if current and d<=16: assert len(set(counts))==1
            if current and d<=8: assert all(r['extra_A']==3 for r in q)
    return list(map(key,left))
keys=check(sys.argv[1],'3.5',True)
if len(sys.argv)>2: assert keys==check(sys.argv[2],'3.4',True)
