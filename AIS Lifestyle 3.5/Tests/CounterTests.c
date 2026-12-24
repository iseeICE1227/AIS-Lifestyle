#include "AISCounter.h"
#include <math.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define PI 3.141592653589793
typedef struct {
    AISCounter *counter;
    int rep[6], last, rejected, interrupted, tentative, overlap;
    double time;
} Trial;
static Trial openTrial(void) {
    Trial a={.counter=ais_create()};
    assert(a.counter); return a;
}
static void tick(Trial *a, double theta, double speed, double axis, double noise, double dt) {
    double t=(a->time+=dt);
    double jitter=noise*sin(91*t);
    int code=ais_feed(a->counter,t, sin(theta)*cos(axis)+jitter, sin(theta)*sin(axis), -cos(theta),
                      speed*sin(axis),-speed*cos(axis)+jitter,0, 0.015*speed, jitter, 0);
    if (code==6) {
        assert(ais_label(a->counter)>=0 && ais_label(a->counter)<6);
        a->rep[ais_label(a->counter)]+=ais_increment(a->counter);
    } else assert(ais_increment(a->counter)==0);
    if (code==-1) a->rejected++;
    if (code==-2) a->interrupted++;
    if (code==-3) a->overlap++;
    if (code==5) a->tentative++;
    if (code!=1 && code!=0) a->last=code;
}
static void rest(Trial *a,double seconds) {
    for(int i=0;i<(int)round(seconds*25);++i) tick(a,0,0,0,0.002,0.04);
}
static void cycle(Trial *a,double axis,double amp,double seconds,int gap) {
    int n=(int)round(seconds*25);
    for(int i=0;i<=n;++i) {
        double x=2*PI*i/n;
        tick(a,amp*(1-cos(x))/2,amp*PI*sin(x)/seconds,axis,0.007,
             gap && i==n/2 ? 0.41 : 0.04+0.002*sin(i));
    }
    rest(a,0.68);
}
static void learn(double axis,float *out) {
    Trial t=openTrial();
    ais_teach(t.counter);
    rest(&t,1);
    for(int i=0;i<3;++i) cycle(&t,axis,1.0+0.02*i,2.8+0.2*i,0);
    assert(ais_examples(t.counter)==3 && t.last==4);
    assert(ais_export(t.counter,out,ais_width()));
    ais_destroy(t.counter);
}
int main(void) {
    float *x=calloc(ais_width(),sizeof(float)),*y=calloc(ais_width(),sizeof(float));
    assert(x && y); learn(0,x); learn(PI/2,y);
    Trial t=openTrial();
    assert(!ais_import(t.counter,x,ais_width()-1));
    assert(ais_import(t.counter,x,ais_width()) && ais_import(t.counter,y,ais_width()));
    rest(&t,1); cycle(&t,0,1,3,0);
    assert(t.tentative==1 && t.rep[0]==0);
    cycle(&t,0,0.95,2.4,0); assert(t.rep[0]==2);
    cycle(&t,0,1.07,3.7,0); assert(t.rep[0]==3);
    for(int i=0;i<5;++i) cycle(&t,PI/2,1,3,0);
    assert(t.rep[0]==3 && t.rep[1]==5);
    rest(&t,30); cycle(&t,PI/2,1,3,0);
    assert(t.rep[1]==5);
    for(int i=0;i<5;++i) cycle(&t,-PI/2,1,3,0);
    for(int i=0;i<4;++i) cycle(&t,0,0.28,3,0);
    for(int i=0;i<4;++i) cycle(&t,0,0.6,3,0);
    for(int i=0;i<4;++i) cycle(&t,0,1,0.6,0);
    assert(t.rep[0]==3 && t.rep[1]==5 && t.rejected>0);
    cycle(&t,0,1,3,1); assert(t.interrupted>0 && t.rep[0]==3);
    assert(ais_feed(t.counter,NAN,0,0,-1,0,0,0,0,0,0)==-2);
    rest(&t,1);
    for(int i=0;i<1500;++i) tick(&t,0,0,0,0.009,0.04);
    assert(t.rep[0]==3 && t.rep[1]==5);
    for(int i=0;i<450;++i) tick(&t,1.1,0,0,0.002,0.04);
    assert(t.rep[0]==3 && t.rep[1]==5);
    ais_destroy(t.counter);
    Trial negative=openTrial();
    assert(ais_import(negative.counter,x,ais_width()));
    rest(&negative,1);
    // Continuous arm swing with no stationary return, rapid shaking and a gap.
    for(int i=0;i<1500;++i) {
        double phase=2*PI*i/25.0;
        tick(&negative,0.48*sin(phase),0.96*PI*cos(phase),0,0.01,0.04);
    }
    rest(&negative,2);
    for(int i=0;i<250;++i) tick(&negative,0.2*sin(i),5.9*cos(i),0,0.004,0.04);
    rest(&negative,1);
    cycle(&negative,0,1,3,0);
    assert(negative.rep[0]==0);
    tick(&negative,0,0,0,0,0.42);
    rest(&negative,1);
    cycle(&negative,0,1,3,0);
    assert(negative.rep[0]==0 && negative.tentative==2);
    cycle(&negative,0,1,3,0);
    assert(negative.rep[0]==2);
    ais_destroy(negative.counter);
    // Pause mid-streak and mid-cycle. No samples on the other side of a break
    // may finish a set. The trained template should still be usable.
    Trial paused=openTrial();
    assert(ais_import(paused.counter,x,ais_width()));
    rest(&paused,1);
    cycle(&paused,0,1,3,0);
    ais_break_set(paused.counter);
    rest(&paused,1);
    cycle(&paused,0,1,3,0);
    assert(paused.rep[0]==0 && paused.tentative==2);
    cycle(&paused,0,1,3,0);
    assert(paused.rep[0]==2);
    tick(&paused,0.5,1,0,0,0.04);
    ais_break_set(paused.counter);
    assert(ais_increment(paused.counter)==0);
    rest(&paused,1);
    cycle(&paused,0,1,3,0);
    assert(paused.rep[0]==2);
    cycle(&paused,0,1,3,0);
    assert(paused.rep[0]==4);
    ais_destroy(paused.counter);
    puts("PASS: pause discards pending matches and partial cycles, preserving templates.");
    Trial dupe=openTrial();
    assert(ais_import(dupe.counter,x,ais_width()));
    ais_teach(dupe.counter); rest(&dupe,1); cycle(&dupe,0,1,3,0);
    assert(dupe.overlap==1 && ais_examples(dupe.counter)==0);
    ais_destroy(dupe.counter);
    Trial tie=openTrial();
    assert(ais_import(tie.counter,x,ais_width()) && ais_import(tie.counter,x,ais_width()));
    rest(&tie,1); for(int i=0;i<3;++i) cycle(&tie,0,1,3,0);
    assert(tie.rep[0]+tie.rep[1]==0 && tie.rejected==3);
    ais_destroy(tie.counter);
    Trial mixed=openTrial();
    ais_teach(mixed.counter); rest(&mixed,1); cycle(&mixed,0,1,3,0); cycle(&mixed,PI/2,1,3,0);
    assert(ais_examples(mixed.counter)==1 && !ais_export(mixed.counter,y,ais_width()));
    ais_destroy(mixed.counter);
    Trial sweep=openTrial();
    assert(ais_import(sweep.counter,x,ais_width()) && ais_import(sweep.counter,y,ais_width()));
    rest(&sweep,1);
    for (int i=0;i<100;++i) cycle(&sweep,(i/10)%2*PI/2,1.02+0.05*sin(i),3+0.55*cos(i),0);
    assert(sweep.rep[0]==50 && sweep.rep[1]==50);
    printf("PASS: 100 synthetic reps, %d + %d. Rejection, interruptions, rest and learning checks passed.\n",sweep.rep[0],sweep.rep[1]);
    ais_destroy(sweep.counter); free(x); free(y);
}
