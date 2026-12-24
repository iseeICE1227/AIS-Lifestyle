from pathlib import Path
import csv,zipfile,sys,hashlib,subprocess,tempfile
e=Path(sys.argv[2])
old=Path(sys.argv[1])
assert hashlib.sha256(old.read_bytes()).hexdigest()=='ceb9c29daa59fcd7c5b495ce4dfa4555de4088ba756d5d0f4aca95c4f920e9e3'
s=Path('Tests/Regression/Mixed.c').read_text()
s=s[:s.index('// Same two teaching')]+r'''
                for(int from=0;from<3;from++)
                for(int to=0;to<3;to++) if(to!=from)
                for(int prefix=2;prefix<=4;prefix++)
                for(int direction=-1;direction<=1;++direction){
                    Trial u=openTrial();
                    assert(ais_import_variants(u.counter,data,ais_width(),spread,turn,variants,15));
                    rest(&u,held ? 1.48 : 1.12);
                    for(int i=0;i<prefix;i++) cycle(&u,a[from],b[from],c[from],0);
                    assert(u.rep[0]==prefix);
                    for(int i=0;i<2;i++) cycle(&u,a[to]+direction*1.5*PI/180,b[to],c[to],0);
                    printf("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",held,d,factor,speed,from,to,prefix,direction,u.rep[0]-prefix,u.last==-5);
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
 (tmp/'steady.c').write_text(s)
 (tmp/'Generator.h').write_text(Path('Tests/CounterTests.c').read_text().split('int main(void)')[0])
 results=[]
 for base in [tmp,src]:
  (tmp/'AISCounter.h').write_bytes((base/'AISCounter.h').read_bytes())
  subprocess.run(['cc','-O2','-std=c11','-DBUILD31','-DWITH_TURN',str(tmp/'steady.c'),str(base/'AISCounter.c'),'-lm','-o',str(tmp/'run')],check=True)
  lines=subprocess.check_output([str(tmp/'run')],text=True).splitlines()
  results.append([tuple(map(int,r)) for r in csv.reader(lines)])
 a,b=results
 assert len(a)==len(b)==421*6*3*3 and all(x[:8]==y[:8] for x,y in zip(a,b))
 with (e/'steady.csv').open('w',newline='') as f:
  w=csv.writer(f)
  w.writerow('grid,deg,pct,tenths,from,to,prior_cycles,shift_sign,extra34,held34,extra35,held35'.split(','))
  for x,y in zip(a,b):w.writerow(x+y[8:])
 for n in [2,3,4]:
  for exact in [True,False]:
   keys=[(x,y) for x,y in zip(a,b) if x[6]==n and (x[7]==0)==exact]
   print(n,'prior cycles','exact' if exact else '+/-1.5 degrees','total',len(keys),'both added 3.4',sum(x[8]==2 for x,y in keys),'3.5',sum(y[8]==2 for x,y in keys),'lost',sum(x[8]==2 and y[8]<2 for x,y in keys),'gained',sum(x[8]<2 and y[8]==2 for x,y in keys),'held35',sum(y[9] for x,y in keys))
   assert all(x[8]<=y[8]<=2 for x,y in keys)
   if exact:assert all(y[8]==2 for _,y in keys)
   if n>=3 and not exact:assert sum(y[8]==2 for _,y in keys)>=4000
