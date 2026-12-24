"""Challenge the excursion rule with both matching and competing sizes."""
from pathlib import Path
import subprocess,sys,tempfile,csv
out,old=map(Path,sys.argv[1:])
source=r'''
#include "Generator.h"
int main(void) {
 for(int d=-20;d<=20;d+=2) {
  if(abs(d)<10)continue;
  for(int size=80;size<=120;size+=10) {
   Trial t=openTrial();
   ais_teach(t.counter);rest(&t,1);
   for(int i=0;i<3;i++) cycle(&t,i==2?d*PI/180:0,i==2?size/100.:1,3,0);
   float *data=calloc(ais_width(),sizeof(float));double variants[15];
   if(ais_export(t.counter,data,ais_width())) {
    assert(ais_export_variants(t.counter,variants,15));
    for(int actual=76;actual<=124;actual+=4)
    for(int shift=-5;shift<=5;shift++) {
     Trial r=openTrial();
     assert(ais_import_variants(r.counter,data,ais_width(),ais_spread(t.counter),ais_turn_spread(t.counter),variants,15));
     rest(&r,1.12);
     for(int i=0;i<4;i++)cycle(&r,0,1,3,0);
     assert(r.rep[0]==4);
     for(int i=0;i<2;i++)cycle(&r,(d+shift)*PI/180.,actual/100.,3,0);
     printf("%d,%d,%d,%d,%d,%d\n",d,size,actual,shift,r.rep[0]-4,r.last==-5);
     ais_destroy(r.counter);
    }
   }
   ais_destroy(t.counter);free(data);
  }
 }
}
'''
with tempfile.TemporaryDirectory() as td:
 tmp=Path(td)
 (tmp/'Generator.h').write_text(Path('Tests/CounterTests.c').read_text().split('int main(void)')[0])
 (tmp/'probe.c').write_text(source)
 scores=[]
 for folder in [old,Path('AIS Lifestyle Watch App')]:
  subprocess.run(['cc','-O2','-std=c11','-I'+str(folder),str(tmp/'probe.c'),str(folder/'AISCounter.c'),'-lm','-o',str(tmp/'run')],check=True)
  scores.append([tuple(map(int,row)) for row in csv.reader(subprocess.check_output([str(tmp/'run')],text=True).splitlines())])
 a,b=scores
 assert len(a)==6864 and [x[:4] for x in a]==[x[:4] for x in b]
 with (out/'size-probe.csv').open('w',newline='') as f:
  w=csv.writer(f)
  w.writerow('turn,taught_pct,actual_pct,offset,extra34,held34,extra35,held35'.split(','))
  w.writerows(x+y[4:] for x,y in zip(a,b))
 assert all(y[4]<=2 and x[4]<=y[4] for x,y in zip(a,b))
 assert all(abs(x[2]-x[1])<=4 for x,y in zip(a,b) if y[4]>x[4])
 for name,test in [('all',lambda x:True),('near original size',lambda x:abs(x[2]-100)<=4),('outside 2 degrees',lambda x:abs(x[3])>2),('near target size',lambda x:abs(x[2]-x[1])<=4)]:
  rows=[(x,y) for x,y in zip(a,b) if test(x)]
  gained=sum(x[4]==0 and y[4]>0 for x,y in rows)
  print('Size probe',name,len(rows),'with credit',sum(x[4]>0 for x,y in rows),sum(y[4]>0 for x,y in rows),'new',gained,'lost',sum(x[4]>0 and y[4]==0 for x,y in rows))
  if name in ['near original size','outside 2 degrees']:assert gained==0
