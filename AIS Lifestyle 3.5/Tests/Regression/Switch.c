// Replays the 2.8 readiness challenge with one loaded profile. The extra
// two-second rest is the original condition. Also test immediate switches.
// Each isolated replay and switch sequence starts from a new detector.
#include "Generator.h"

#ifdef CHECK_CANDIDATE
static double radius[2];
#ifdef BUILD31
static double examples[2][15], angleRange[2];
#endif
#ifdef WITH_TURN
static double turn[2];
static int fresh;
#endif
#endif
static int add(AISCounter *c,const float *x,int index) {
#ifdef CHECK_CANDIDATE
#ifdef BUILD31
    if(fresh) return ais_import_variants(c,x,ais_width(),radius[index],angleRange[index],examples[index],15);
#endif
#ifdef WITH_TURN
    if(fresh) return ais_import_turn(c,x,ais_width(),radius[index],turn[index]);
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
#ifdef WITH_TURN
    if(ok) turn[prior!=NULL]=ais_turn_spread(t.counter);
#endif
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
static void run(int csv,double restSeconds) {
    int complete=0,declined=0,wrong[2]={0},switched[2]={0},alt[2]={0},affected[2]={0};
    float *a=calloc(ais_width(),sizeof(float)),*b=calloc(ais_width(),sizeof(float));
    assert(a && b);
    int pairs=0; if(csv) puts("direction,angle_deg,third_tenths,order,combined_accepted,group,intended,credits,before_switch,after_switch");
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

        int extra=0;
        declined+=!ok;
        for(int k=0;k<3;++k) {
            int label=k==2 ? order : 1-order;
            Trial u=openTrial();
            assert(add(u.counter,a,0));
            rest(&u,1.28+0.12*k);
            for(int i=0;i<4;++i) {
                cycle(&u,k==2?other:(k==1?direction*19*PI/180:0),1,k==1?duration:3,0);
                if(i==0) assert(u.rep[0]==0);
            }
            int alone=u.rep[0];
            ais_destroy(u.counter);
            int before=-1,after=-1;
            if(label!=0){
                Trial v=openTrial();
                assert(add(v.counter,a,0));
                rest(&v,1.28+0.12*k);
                for(int i=0;i<4;i++) cycle(&v,order==0?other:0,1,3,0);
                before=v.rep[0];
                rest(&v,restSeconds);
                for(int i=0;i<4;i++) cycle(&v,k==2?other:(k==1?direction*19*PI/180:0),1,k==1?duration:3,0);
                after=v.rep[0]-before;
                ais_destroy(v.counter);
            }
            if(label==0) complete+=(alone==4);
            else {
                assert(before==4);
                ++alt[ok];
                wrong[ok]+=alone>0;
                switched[ok]+=after>0;
                extra|=(after>0);
            }
            if(csv) printf("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",direction,angle,speed,order,ok,k,label==0,alone,before,after);
        }
        affected[ok]+=extra;
    }
    assert(pairs==204);
    free(a);free(b);
    if(!csv) {
        printf("added rest %.1f s, single label: selected full=%d/306, declined combinations=%d/204\n",restSeconds,complete,declined);
        for(int j=0;j<2;j++)
            printf("%s: trials=%d wrong start=%d switch credits in %d trials, %d configurations affected\n",
                j?"admitted":"declined",alt[j],wrong[j],switched[j],affected[j]);
    }
    assert(complete==306 && declined==92 && alt[0]==138 && alt[1]==168);
    assert(wrong[1]==0 && switched[1]==0);
#ifdef WITH_TURN
#ifdef BUILD30
    assert(switched[0]<=9);
#endif
    assert(switched[0]<=(restSeconds==2 ? 9 : 27) && (fresh ? wrong[0]<=37 : wrong[0]==52));
#else
    if(restSeconds==2) assert(switched[0]==52 && wrong[0]==52 && affected[0]==43);
#endif
}
int main(int argc,char **argv) {
#ifdef WITH_TURN
    fresh=argc>1 && !strcmp(argv[1],"new");
    if(argc>1) {run(1,2);return 0;}
    puts("Existing profiles");
    run(0,2);run(0,0);
    fresh=1;
    puts("New profiles");
    run(0,2);run(0,0);
#else
    (void)argv;
    run(argc>1,2); if(argc==1) run(0,0);
#endif
    return 0;
}
