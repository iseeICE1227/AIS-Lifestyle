// A shifted turn should need another distinguishing feature.
#include "Generator.h"
static void replay(int sign,double seconds,double actual,int shouldAccept) {
    Trial teach=openTrial();
    float *data=calloc(ais_width(),sizeof(float)); double variants[15];
    assert(data);
    ais_teach(teach.counter);rest(&teach,1);
    cycle(&teach,0,1,3,0); cycle(&teach,0,1,3,0);
    cycle(&teach,sign*14*PI/180,1,seconds,0);
    assert(ais_export(teach.counter,data,ais_width()));
    assert(ais_export_variants(teach.counter,variants,15));
    Trial test=openTrial();
    assert(ais_import_variants(test.counter,data,ais_width(),ais_spread(teach.counter),
                               ais_turn_spread(teach.counter),variants,15));
    rest(&test,1.16);
    cycle(&test,0,1,3,0);cycle(&test,0,1,3,0);
    assert(test.rep[0]==2);
    cycle(&test,sign*12.7*PI/180,1,actual,0);
    assert(shouldAccept ? test.rep[0]==3 : (test.rep[0]==2 && test.last==-5));
    ais_destroy(test.counter);ais_destroy(teach.counter);free(data);
}
int main(void) {
    for(int sign=-1;sign<=1;sign+=2) {
        replay(sign,3,3,0);
        replay(sign,2.5,3,0);
        replay(sign,2.5,2.5,1);
        replay(sign,3.5,3.5,1);
    }
    puts("PASS: shifted turns in both directions needed a distinguishing duration. Ambiguous turns stayed held.");
}
