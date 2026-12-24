// Reuse only the sample generator and cycle counters from the vendor suite.
#include "Generator.h"

static void gap(double t) {
    AISCounter *a=ais_create();
    ais_feed(a,t,0,0,-1,0,0,0,0,0,0);
    int code=ais_feed(a,t+0.2,0,0,-1,0,0,0,0,0,0);
    printf("gap start=%.0f actual=%.16f event=%d\n",t,t+0.2-t,code);
    assert(code==0);
    assert(ais_feed(a,t+0.400001,0,0,-1,0,0,0,0,0,0)==-2);
    ais_destroy(a);
}

int main(void) {
    gap(0); gap(1000); gap(10000);
    float *x=calloc(ais_width(),sizeof(float));
    learn(0,x);
    int trials=0, exact=0, zeros=0, other=0;
    for(int axis=0;axis<=45;axis+=5) {
        int perfect=0;
        for(int magnitude=70;magnitude<=130;magnitude+=10) {
            for(int duration=20;duration<=45;duration+=5) {
                Trial a=openTrial(); assert(ais_import(a.counter,x,ais_width()));
                rest(&a,1);
                for (int n=0;n<4;n++) cycle(&a,axis*PI/180.0,magnitude/100.0,duration/10.0,0);
                trials++;
                if (a.rep[0]==4) {exact++;perfect++;}
                else if(a.rep[0]==0) zeros++; else other++;
                ais_destroy(a.counter);
            }
        }
        printf("axis=%d deg, four credited in %d/42 runs\n",axis,perfect);
    }
    printf("sensitivity runs=%d all_four=%d none=%d partial=%d\n",trials,exact,zeros,other);
    int learned=0, miss=0;
    for (int deg=0;deg<=40;deg++){
        Trial a=openTrial(); ais_teach(a.counter);rest(&a,1);
        cycle(&a,0,1,3,0);cycle(&a,0,1,3,0);cycle(&a,deg*PI/180.0,1,3,0);
        int ok=ais_export(a.counter,x,ais_width());
        if (deg>=21 && deg<=23) assert(!ok && ais_examples(a.counter)==0);
        if (ok) {
            learned++;
            Trial b=openTrial(); assert(ais_import(b.counter,x,ais_width()));rest(&b,1);
            for (int i=0;i<4;i++) cycle(&b,deg*PI/180.0,1,3,0);
            if (b.rep[0]!=4) {
                printf("accepted training axes 0/0/%d, fresh trial at %d counted %d/4 (rejected %d)\n",deg,deg,b.rep[0],b.rejected);
                miss++;
            }
            ais_destroy(b.counter);
        }
        ais_destroy(a.counter);
    }
    printf("training sets accepted=%d, did not fully recognize third trajectory=%d\n",learned,miss);
    // Re-order label and time conditions with exact timestamps on stationary tails.
    for (int extra=0;extra<2;extra++) {
        Trial a=openTrial();assert(ais_import(a.counter,x,ais_width()));
        rest(&a,1);cycle(&a,0,1,3,0);rest(&a,18.24+0.08*extra);cycle(&a,0,1,3,0);
        printf("roughly %.2f s between matched cycles: reps=%d\n",18.24+0.08*extra+3.72,a.rep[0]);
        ais_destroy(a.counter);
    }
    assert(learned > 0 && miss == 0 && trials == 420 && exact >= 139);
    // Duplicate templates must abstain, even on a perfectly repeated motion.
    Trial ambiguous=openTrial();
    for (int i=0;i<6;i++) assert(ais_import(ambiguous.counter,x,ais_width()));
    assert(!ais_import(ambiguous.counter,x,ais_width()));
    rest(&ambiguous,1);
    for (int i=0;i<8;++i) cycle(&ambiguous,0,1,3,0);
    for (int i=0;i<6;++i) assert(ambiguous.rep[i]==0);
    assert(ambiguous.rejected>=8);
    ais_destroy(ambiguous.counter);
    puts("PASS: calibration, 200 ms boundary, capacity and ambiguous profiles.");
    free(x);return 0;
}
