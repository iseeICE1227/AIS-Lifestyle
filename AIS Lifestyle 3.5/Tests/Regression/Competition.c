// Independent extension. Vary which movement is taught first, mirror the
// narrow example and sweep neighboring angles. Old templates stay frozen.
#include "Generator.h"

#ifdef CHECK_CANDIDATE
static double radius[2];
#ifdef BUILD31
static double examples[2][15], angleRange[2];
#endif
#endif
static int add(AISCounter *c,const float *x,int index) {
#ifdef CHECK_CANDIDATE
#ifdef BUILD31
    return ais_import_variants(c,x,ais_width(),radius[index],angleRange[index],examples[index],15);
#endif
    return ais_import_profile(c,x,ais_width(),radius[index]);
#else
    (void)index;
    return ais_import(c,x,ais_width());
#endif
}
static int neighbor(const float *prior, double base, int spread, double duration, float *out) {
    Trial t=openTrial();
    if (prior) assert(add(t.counter,prior,0));
    ais_teach(t.counter);
    rest(&t,1);
    for (int k=0;k<3;k++) cycle(&t,base+(k==2?spread*PI/180:0),1,k==2?duration:3,0);
    int ok=ais_export(t.counter,out,ais_width());
#ifdef CHECK_CANDIDATE
    if(ok) radius[prior!=NULL]=ais_spread(t.counter);
#ifdef BUILD31
    if(ok) {
        angleRange[prior!=NULL]=ais_turn_spread(t.counter);
        assert(ais_export_variants(t.counter,examples[prior!=NULL],15));
    }
#endif
#endif
    ais_destroy(t.counter);
    return ok;
}
int main(void) {
    float *a=calloc(ais_width(),sizeof(float)),*b=calloc(ais_width(),sizeof(float));
    assert(a && b);
    int pairs=0, rejected=0, full=0, wrong=0, partial=0, single=0;
    for (int direction=-1;direction<=1;direction+=2)
    for (int angle=10;angle<=90;angle+=5)
    for (int speed=25;speed<=35;speed+=5)
    for (int order=0;order<=1;order++) {
        double other=angle*PI/180;
        double duration=speed/10.0;
        ++pairs;
        if (order==0) assert(neighbor(NULL,other,0,3,a));
        else assert(neighbor(NULL,0,direction*19,duration,a));
        int ok=order==0 ? neighbor(a,0,direction*19,duration,b) : neighbor(a,other,0,3,b);
        if (!ok) { ++rejected; continue; }
        for (int k=0;k<3;k++) {
            int label=k==2 ? order : 1-order;
            Trial u=openTrial();
            assert(add(u.counter,a,0));
            assert(add(u.counter,b,1));
#ifdef CHECK_CANDIDATE
            assert(!ais_has_overlap(u.counter));
#endif
            rest(&u,1.28+0.12*k);
            for (int i=0;i<4;i++) {
                cycle(&u,k==2?other:(k==1?direction*19*PI/180:0),1,k==1?duration:3,0);
                if(i==0 && (u.rep[0]+u.rep[1])>0) ++single;
            }
            if(u.rep[1-label]) { ++wrong; if(wrong<=8) printf("wrong: %d %d %d %d %d\n",direction,angle,speed,order,k); }
            else if(u.rep[label]==4) ++full;
            else ++partial;
            ais_destroy(u.counter);
        }
    }
    printf("pair attempts=%d declined=%d replay groups=%d full=%d ambiguous or missed=%d wrong label=%d singleton credits=%d\n",
           pairs,rejected,3*(pairs-rejected),full,partial,wrong,single);
    assert(pairs==204 && full>0 && rejected>0 && single==0);
#ifdef CHECK_CANDIDATE
    assert(wrong==0 && partial==0 && full>=336);
#endif
    free(a);free(b);
    return 0;
}
