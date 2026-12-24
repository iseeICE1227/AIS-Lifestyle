// Fresh noise phases for each replay. An engineering challenge set only.
#include "Generator.h"
static void sweep(int held) {
    int warnings=0, unflagged=0;
    int cases=0, accepted=0, complete=0, failedSets=0, missed[3]={0};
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
                int success=1;
                for(int k=0;k<3;++k){
                    Trial u=openTrial();
#ifdef WITH_TURN

#ifdef BUILD31
                    assert(ais_import_variants(u.counter,data,ais_width(),spread,turn,variants,15));
#else
                    assert(ais_import_turn(u.counter,data,ais_width(),spread,turn));
#endif
#else
                    assert(ais_import(u.counter,data,ais_width()));
#endif
                    rest(&u,(held ? 1.48 : 1.12)+0.12*k);
                    for(int repeat=0;repeat<4;++repeat) cycle(&u,a[k],b[k],c[k],0);
                    if(u.rep[0]!=4) {
                        if(failedSets<5) printf("replay miss: axis=%d amp=%.2f seconds=%.1f example=%d credited=%d/4\n",d,b[k],c[k],k+1,u.rep[0]);
                        unflagged+=(t.last!=7);
                        ++missed[k]; ++failedSets; success=0;
                    }
                    ais_destroy(u.counter);
                }
                complete+=success;
            }
        }
    }
    printf("transfer triples=%d learned=%d all_three_replayed=%d failed_groups=%d misses_by_example=%d,%d,%d\n",cases,accepted,complete,failedSets,missed[0],missed[1],missed[2]);
    printf("narrow=%d unflagged_misses=%d\n",warnings,unflagged);
#ifdef CHECK_CANDIDATE
    assert(complete >= (held ? 144 : 277) && complete==accepted && failedSets==0);
#endif
    assert(cases==(held ? 240 : 465) && accepted>0);
    free(data);
}
int main(void) {
    puts("Development grid");
    sweep(0);
    puts("Second grid");
    sweep(1);
    return 0;
}
