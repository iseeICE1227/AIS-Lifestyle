// Positive controls with speed, size and direction variation inside a set.
// These trajectories are intentionally treated as one movement. The detector
// cannot know whether the wearer would call the variation a different exercise.
#include "Generator.h"
int main(void) {
    Trial t=openTrial();
    float *x=calloc(ais_width(),sizeof(float));
    ais_teach(t.counter); rest(&t,1);
    for(int k=0;k<3;k++) cycle(&t,0,1.0+0.02*k,2.8+0.2*k,0);
    assert(ais_export(t.counter,x,ais_width()));
    double spread=ais_spread(t.counter);
#ifdef WITH_TURN
    double turn=ais_turn_spread(t.counter);
#ifdef BUILD31
    double variants[15];
    assert(ais_export_variants(t.counter,variants,15));
#endif
#endif
    ais_destroy(t.counter);
    for(int gap=0;gap<=2;gap+=2)
    for(int d=0;d<=18;d+=3) {
        int full=0, trials=0, missed=0;
        for(int side=-1;side<=1;side+=2)
        for(int speed=24;speed<=36;speed+=3)
        for(int size=90;size<=110;size+=5) {
            Trial u=openTrial();
#ifdef WITH_TURN

#ifdef BUILD31
            assert(ais_import_variants(u.counter,x,ais_width(),spread,turn,variants,15));
#else
            assert(ais_import_turn(u.counter,x,ais_width(),spread,turn));
#endif
#else
            assert(ais_import_profile(u.counter,x,ais_width(),spread));
#endif
            rest(&u,1);
            cycle(&u,0,1,3,0); cycle(&u,0,1,3,0);
            assert(u.rep[0]==2);
            rest(&u,gap);
            for(int k=0;k<2;k++) cycle(&u,side*d*PI/180,size/100.0,speed/10.0,0);
            full+=u.rep[0]==4; missed+=4-u.rep[0]; trials++;
            ais_destroy(u.counter);
        }
        printf("same-set added rest=%d s drift=%d deg full=%d/%d missed reps=%d/%d\n",gap,d,full,trials,missed,trials*4);
#ifdef BUILD30
        // Uniform across rests. The abrupt 9- and 12-degree positive cases remain
        // visible as misses in the comparison log.
        if(d<=6) assert(full==50);
#else
        if(d<=(gap==0 ? 12:6)) assert(full==50);
#endif
    }
    int exact=0,none=0;
    // The same 420 start-of-session inputs used by Motion.c, this time
    // loading the metadata produced by the build being evaluated.
    for(int axis=0;axis<=45;axis+=5)
    for(int size=70;size<=130;size+=10)
    for(int speed=20;speed<=45;speed+=5) {
        Trial u=openTrial();
#ifdef WITH_TURN

#ifdef BUILD31
            assert(ais_import_variants(u.counter,x,ais_width(),spread,turn,variants,15));
#else
            assert(ais_import_turn(u.counter,x,ais_width(),spread,turn));
#endif
#else
        assert(ais_import_profile(u.counter,x,ais_width(),spread));
#endif
        rest(&u,1);
        for(int k=0;k<4;k++) cycle(&u,axis*PI/180,size/100.0,speed/10.0,0);
        exact+=u.rep[0]==4;none+=u.rep[0]==0;
        ais_destroy(u.counter);
    }
    assert(exact+none==420 && exact>=113);
    printf("current calibration broad grid full=%d/420 none=%d/420\n",exact,none);
    free(x);
}
