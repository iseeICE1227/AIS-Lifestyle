// Additional synthetic challenge. Same trace is run with one and two templates.
// Positive and negative interpretations are intentionally both possible.
#include "Generator.h"
typedef struct {float *v; double r, turn, items[15];} Model;
static Model calibrate(double base) {
    Trial t=openTrial(); ais_teach(t.counter); rest(&t,1.24);
    for(int k=-1;k<=1;k++) cycle(&t,base+k*PI/180,1+0.02*k,3+0.16*k,0);
    Model m={.v=calloc(ais_width(),sizeof(float)),.r=ais_spread(t.counter)};
    assert(ais_export(t.counter,m.v,ais_width()));
#ifdef CURRENT
    m.turn=ais_turn_spread(t.counter);
    assert(m.turn>=0);
#ifdef BUILD31
    assert(ais_export_variants(t.counter,m.items,15));
#endif
#endif
    ais_destroy(t.counter);
    return m;
}
static void addModel(Trial *t,Model m) {
#ifdef BUILD31
    assert(ais_import_variants(t->counter,m.v,ais_width(),m.r,m.turn,m.items,15));
#elif defined(CURRENT)
    assert(ais_import_turn(t->counter,m.v,ais_width(),m.r,m.turn));
#else
    assert(ais_import_profile(t->counter,m.v,ais_width(),m.r));
#endif
    assert(!ais_has_overlap(t->counter));
}
int main(void) {
    puts("templates,base,offset,rest_ms,speed_ms,amplitude_pct,first_A,extra_A,extra_C,hold");
    for(int base=-71;base<=73;base+=48) {
        double phi=base*PI/180;
        Model a=calibrate(phi), c=calibrate(phi+PI/2);
        for(int modes=1;modes<=2;modes++)
        for(int shift=-24;shift<=24;shift+=4)
        for(int gap=0;gap<=3;gap++)
        for(int speed=26;speed<=34;speed+=4)
        for(int mag=94;mag<=106;mag+=6) {
            Trial t=openTrial(); addModel(&t,a);
            if(modes==2) addModel(&t,c);
            rest(&t,1.32);
            for(int k=0;k<3;k++) cycle(&t,phi,1,3,0);
            assert(t.rep[0]==3 && !t.rep[1]);
            double delay=(double[]){0,0.48,1.12,3.2}[gap];
            rest(&t,delay);
            for(int k=0;k<3;k++) cycle(&t,phi+shift*PI/180,mag/100.0,speed/10.0,0);
            int held=t.last==-5;
            int extra=t.rep[0]-3,other=t.rep[1];
            if(shift==0) assert(extra==3 && other==0);
            printf("%d,%d,%d,%.0f,%d,%d,3,%d,%d,%d\n",modes,base,shift,delay*1000,speed*100,mag,extra,other,held);
            ais_destroy(t.counter);
        }
        free(a.v);free(c.v);
    }
    return 0;
}
