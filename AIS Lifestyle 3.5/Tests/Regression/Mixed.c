// Fresh noise phases for each replay. An engineering challenge set only.
#include "Generator.h"
static double perturb;
static void sweep(int held) {
    int warnings=0;
    int cases=0, accepted=0;
    float *data=calloc(ais_width(),sizeof(float));
    assert(data);
    for (int d=held; d<=30; d+=held ? 2 : 1) {
        for (int factor=held ? 85 : 80; factor<=120; factor+=10) {
            for (int speed=held ? 23 : 25; speed<=(held ? 38 : 35); speed+=5) {
                double base=held ? PI/4 : 0;
                double a[]={base,base+(held ? -2*PI/180 : 0),base+d*PI/180.0};
                double b[]={held ? 0.98 : 1,held ? 1.02 : 1,factor/100.0};
                double c[]={held ? 2.9 : 3,held ? 3.1 : 3,speed/10.0};
                ++cases;
                Trial t=openTrial();
                ais_teach(t.counter);
                rest(&t,1);
                for(int k=0;k<3;++k) cycle(&t,a[k],b[k],c[k],0);
                int ok=ais_export(t.counter,data,ais_width());
#ifdef WITH_TURN
                double spread=ais_spread(t.counter), turn=ais_turn_spread(t.counter);
#ifdef BUILD31
                double variants[15];
                if(ok) assert(ais_export_variants(t.counter,variants,15));
#endif
#endif
                ais_destroy(t.counter);
                if(!ok) continue;
                ++accepted;
                warnings+=(t.last==7);
// Same two teaching grids as Transfer.c.
// Every accepted A,B,C triplet runs in all six orders twice per order.
// Stop at the first detector hold and report the other cycles as uncredited.
                int order[6][3]={{0,1,2},{0,2,1},{1,0,2},{1,2,0},{2,0,1},{2,1,0}};
                for(int pause=0;pause<=2;pause+=2) {
                    for(int j=0;j<6;j++) {
                        Trial u=openTrial();

#ifdef BUILD31
                        assert(ais_import_variants(u.counter,data,ais_width(),spread,turn,variants,15));
#else
                        assert(ais_import_turn(u.counter,data,ais_width(),spread,turn));
#endif
                        rest(&u,held ? 1.48 : 1.12);
                        int stop=0;
                        for(int i=0;i<6;i++) {
                            if(i) rest(&u,pause);
                            int k=order[j][i%3];
                            cycle(&u,a[k]+(i%2?1:-1)*perturb*PI/180,b[k],c[k],0);
                            if(u.last==-5) {stop=i+1;break;}
                        }
                        printf("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",held,d,factor,speed,
                               t.last==7,pause,j,stop,u.rep[0],u.rejected);
                        ais_destroy(u.counter);
                    }
                }

            }
        }
    }
    assert(cases==(held?240:465) && accepted==(held?144:277) && warnings==(held?8:20));
    free(data);
}
int main(int argc,char **argv) {
    if(argc==2) perturb=atof(argv[1]);
    puts("grid,offset,size,third_time_tenths,warning,extra_rest,permutation,hold_cycle,credited,rejected");
    sweep(0);sweep(1);return 0;
}
