"""Paired synthetic challenge. Compile each original detector on one fixed generator."""
from pathlib import Path
import csv,zipfile,sys,hashlib,subprocess,tempfile
e=Path(sys.argv[2])
old=Path(sys.argv[1])
assert hashlib.sha256(old.read_bytes()).hexdigest()=='ceb9c29daa59fcd7c5b495ce4dfa4555de4088ba756d5d0f4aca95c4f920e9e3'
s=Path('Tests/Regression/Mixed.c').read_text()
s=s.replace('static double perturb;',r'''
#include <stdint.h>
static uint32_t seed;
static double jitter(void) {
 seed=1664525u*seed+1013904223u;
 return 2.*(seed>>8)/16777216.-1.;
}''')
s=s[:s.index('// Same two teaching')]+r'''
                for(int from=0;from<3;from++)
                for(int to=0;to<3;to++) if(to!=from)
                for(int n=3;n<=6;n+=3)
                for(int step=-9;step<=9;step+=2) {
                    if(abs(step)<5)continue;
                    seed=924167u+100000u*held+900u*d+200u*factor+11u*speed+7u*from+to;
                    Trial u=openTrial();
                    assert(ais_import_variants(u.counter,data,ais_width(),spread,turn,variants,15));
                    rest(&u,held ? 1.48 : 1.12);
                    for(int i=0;i<n;i++)cycle(&u,a[from],b[from],c[from],0);
                    assert(u.rep[0]==n);
                    for(int i=0;i<2;i++){
                      double scale=1+.03*jitter();
                      double time=1+.05*jitter();
                      cycle(&u,a[to]+step*.25*PI/180,b[to]*scale,c[to]*time,0);
                    }
                    printf("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",held,d,factor,speed,from,to,n,step,u.rep[0]-n,u.last==-5);
                    ais_destroy(u.counter);
                }
'''+s[s.index('            }\n        }\n    }\n    assert(cases'):]
s=s[:s.index('int main(')]+'int main(void) {sweep(0);sweep(1);return 0;}'
with tempfile.TemporaryDirectory() as td:
 tmp=Path(td)
 src=Path('AIS Lifestyle Watch App')
 with zipfile.ZipFile(old) as z:
  for name in ['AISCounter.c','AISCounter.h']:(tmp/name).write_bytes(z.read('AIS Lifestyle/AIS Lifestyle Watch App/'+name))
  assert z.read('AIS Lifestyle/Tests/CounterTests.c')==Path('Tests/CounterTests.c').read_bytes()
 (tmp/'trial.c').write_text(s)
 (tmp/'Generator.h').write_text(Path('Tests/CounterTests.c').read_text().split('int main(void)')[0])
 results=[]
 for base in [tmp,src]:
  (tmp/'AISCounter.h').write_bytes((base/'AISCounter.h').read_bytes())
  subprocess.run(['cc','-O2','-std=c11','-DBUILD31','-DWITH_TURN',str(tmp/'trial.c'),str(base/'AISCounter.c'),'-lm','-o',str(tmp/'run')],check=True)
  lines=subprocess.check_output([str(tmp/'run')],text=True).splitlines()
  results.append([tuple(map(int,r)) for r in csv.reader(lines)])
 a,b=results
 assert len(a)==len(b)==421*6*2*6 and all(x[:8]==y[:8] for x,y in zip(a,b))
 assert a==b, "3.5 retains the 3.4 counter and should match trial by trial"
 assert len(set(x[:8] for x in a))==len(a)
 with (e/'vary.csv').open('w',newline='') as f:
  w=csv.writer(f)
  w.writerow('grid,deg,pct,tenths,from,to,prefix,quarterDegrees,extra34,held34,extra35,held35'.split(','))
  for x,y in zip(a,b):w.writerow(x+y[8:])
 for n in [3,6,0]:
  for angle in [5,7,9,0]:
   keys=[(x,y) for x,y in zip(a,b) if (not n or x[6]==n) and (not angle or abs(x[7])==angle)]
   print('prefix',n,'degrees',angle/4,'n',len(keys),'both 3.4',sum(x[8]==2 for x,y in keys),'3.5',sum(y[8]==2 for x,y in keys),'lost',sum(x[8]==2 and y[8]<2 for x,y in keys),'gained',sum(x[8]<2 and y[8]==2 for x,y in keys),'excess',sum(y[8]>2 for x,y in keys))
