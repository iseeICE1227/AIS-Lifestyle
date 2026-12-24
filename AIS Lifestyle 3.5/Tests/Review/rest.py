from pathlib import Path
import subprocess,tempfile,csv
e=Path(__file__).resolve().parent
base=Path('Tests/CounterTests.c').read_text().split('int main(void)')[0]
assert base.count('rest(a,0.68);')==1
s=Path('Tests/Regression/Mixed.c').read_text()
s=s.replace('for(int pause=0;pause<=2;pause+=2)','for(int pause=0;pause<=0;pause++)')
assert 'for(int j=0;j<6;j++)' in s
s=s.replace('Trial t=openTrial();','dwell=0.68; Trial t=openTrial();').replace('Trial u=openTrial();','dwell=perturb; Trial u=openTrial();')
s=s.replace('(i%2?1:-1)*perturb*PI/180','0')
s=s.replace("if(i) rest(&u,pause);","if(i) rest(&u,pause); if(i==5) dwell=finish;")
s=s.replace("if(argc==2) perturb=atof(argv[1]);","assert(argc==3); perturb=atof(argv[1]); finish=atof(argv[2]);")
assert 'dwell=finish;' in s
watch=Path('AIS Lifestyle Watch App')
with tempfile.TemporaryDirectory() as td, (e/'rest.csv').open('w',newline='') as f:
 tmp=Path(td)
 (tmp/'Generator.h').write_text('static double dwell,finish;\n'+base.replace('rest(a,0.68);','rest(a,dwell);'))
 (tmp/'duration.c').write_text(s)
 subprocess.run(['cc','-std=c11','-O2','-DWITH_TURN','-DBUILD31','-I'+str(watch),str(tmp/'duration.c'),str(watch/'AISCounter.c'),'-lm','-o',str(tmp/'try')],check=True)
 w=csv.writer(f);w.writerow(['inter_ms','last_ms','trials','full','zero','hold','excess','credits'])
 grid=[0,2,4,5,6,8,10,13,17,25]
 for n,m in [(k,k) for k in grid]+[(k,17) for k in grid if k!=17]+[(17,k) for k in grid if k!=17]:
  raw=subprocess.check_output([str(tmp/'try'),str(n/25),str(m/25)],text=True)
  rows=[tuple(map(int,r)) for r in list(csv.reader(raw.splitlines()))[1:]]
  assert len(rows)==2526
  if n==m==17:assert rows==[tuple(map(int,r)) for r in list(csv.reader(open(e/'mixed-3.5.csv')))[1:] if r[5]=='0']
  result=[n*40,m*40,len(rows),sum(r[8]==6 for r in rows),sum(r[8]==0 for r in rows),sum(r[7]>0 for r in rows),sum(r[8]>6 for r in rows),sum(r[8] for r in rows)]
  w.writerow(result);print(*result)
