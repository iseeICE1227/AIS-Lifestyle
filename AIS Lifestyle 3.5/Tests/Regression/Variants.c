// Validate malformed metadata and ensure previously unseen changes still hold.
#include "Generator.h"
int main(void) {
    Trial t=openTrial();
    double v[15];float *x=calloc(ais_width(),sizeof(float));
    assert(x && ais_variant_width()==15);
    ais_teach(t.counter); rest(&t,1);
    assert(!ais_export_variants(t.counter,v,15));
    for(int i=0;i<3;i++)cycle(&t,i==2?16*PI/180:0,1,3,0);
    assert(ais_export(t.counter,x,ais_width()) && ais_export_variants(t.counter,v,15));
    double spread=ais_spread(t.counter),turn=ais_turn_spread(t.counter);
    ais_destroy(t.counter);
    for(int k=0;k<4;k++) {
        Trial a=openTrial();
        double bad[15];memcpy(bad,v,sizeof(bad));bad[0]=NAN;
        assert(!ais_import_variants(a.counter,x,ais_width(),spread,turn,bad,15));
        assert(!ais_import_variants(a.counter,x,ais_width(),spread,turn,v,14));
        assert(!ais_import_variants(a.counter,x,ais_width(),spread,turn/2,v,15));
        assert(ais_import_variants(a.counter,x,ais_width(),spread,turn,v,15));
        rest(&a,1);
        cycle(&a,0,1,3,0);cycle(&a,0,1,3,0);
        assert(a.rep[0]==2);
        double angle=k==0?-16:k==1?12:16;
        cycle(&a,angle*PI/180,1,k==2?3.5:3,0);
        if(k==3) assert(a.rep[0]==3);
        else {
            assert(a.rep[0]==2 && a.last==-5);
            cycle(&a,0,1,3,0);
            assert(a.rep[0]==2);
        }
        ais_destroy(a.counter);
    }
    free(x);
    puts("PASS: descriptor validation, mirrored, intermediate and mistimed variants, taught direction and latched hold.");
}
