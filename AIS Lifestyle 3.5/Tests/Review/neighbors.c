// Additional short distance switch trials. Compare identical generated traces.
#include "Generator.h"
int main(void){
 puts("sign,variant_deg,taught_tenths,offset_deg,actual_tenths,rest_s,joint_allowed,before,after,held,alone");
 for(int sign=-1;sign<=1;sign+=2)
 for(int d=10;d<=20;d+=2)
 for(int sec=25;sec<=35;sec+=5) {
  Trial t=openTrial();
  float *data=calloc(ais_width(),sizeof(float)); double v[15];
  ais_teach(t.counter);rest(&t,1);
  for(int i=0;i<3;i++) cycle(&t,i==2?sign*d*PI/180:0,1,i==2?sec/10.:3,0);
  if(!ais_export(t.counter,data,ais_width())) {fprintf(stderr,"declined %d %d %d\n",sign,d,sec);ais_destroy(t.counter);free(data);continue;}
  assert(ais_export_variants(t.counter,v,15));
  double spread=ais_spread(t.counter), turn=ais_turn_spread(t.counter);
  for(int shift=-5;shift<=5;shift++)
  for(int actual=24;actual<=36;actual+=2)
  for(int pause=0;pause<=2;pause+=2) {
   double axis=sign*(d+shift)*PI/180;
   Trial both=openTrial(),r=openTrial(),u=openTrial();
   assert(ais_import_variants(both.counter,data,ais_width(),spread,turn,v,15));
   assert(ais_import_variants(r.counter,data,ais_width(),spread,turn,v,15));
   assert(ais_import_variants(u.counter,data,ais_width(),spread,turn,v,15));
   ais_teach(both.counter);rest(&both,1);rest(&r,1.16);rest(&u,1.16);
   for(int i=0;i<3;i++) cycle(&both,axis,1,actual/10.,0);
   float *b=calloc(ais_width(),sizeof(float));int ok=ais_export(both.counter,b,ais_width());free(b);
   for(int i=0;i<4;i++)cycle(&r,0,1,3,0);
   int first=r.rep[0];assert(first==4);
   rest(&r,pause);
   for(int i=0;i<4;i++){cycle(&r,axis,1,actual/10.,0);cycle(&u,axis,1,actual/10.,0);}
   printf("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",sign,d,sec,shift,actual,pause,ok,first,r.rep[0]-first,r.last==-5,u.rep[0]);
   ais_destroy(r.counter);ais_destroy(u.counter);ais_destroy(both.counter);
  }
  ais_destroy(t.counter);free(data);
 }
}
