// Exercise private predicates in the same translation unit. No test ABI in the app.
#include "AISCounter.c"
#include <assert.h>
#include <stdio.h>
int main(void) {
    for(int i=0;i<3;i++){
        double t=(double[]){0,1000,10000}[i];
        assert(!pair_expired((t+22.0)-t));
        assert(!pair_expired((t+21.999999)-t));
        assert(pair_expired((t+22.000001)-t));
    }
    assert(recognizable(0.205,1));
    assert(!recognizable(0.205001,1));
    assert(recognizable(0.0,0.06));
    assert(!recognizable(0.0,0.059999));
    AISCounter *c=ais_create();
    float profile[WIDTH]={3};
    profile[3]=-1;
    for(int j=0;j<N;j++) profile[4+j*D]=(float)sin(3.141592653589793*j/(N-1));
    assert(!ais_import_profile(c,profile,WIDTH,NAN));
    assert(!ais_import_profile(c,profile,WIDTH,-0.01));
    assert(!ais_import_profile(c,profile,WIDTH,0.206));
    assert(!ais_import_turn(c,profile,WIDTH,0.04,NAN));
    assert(!ais_import_turn(c,profile,WIDTH,0.04,-0.01));
    assert(!ais_import_turn(c,profile,WIDTH,0.04,4));
    assert(ais_import(c,profile,WIDTH) && !ais_has_overlap(c));
    assert(ais_import_profile(c,profile,WIDTH,0.05) && ais_has_overlap(c));
    ais_destroy(c);
    puts("PASS: metadata bounds, legacy template and competing profile guard.");
    puts("PASS: pair cutoff +/-1 microsecond, exact score and separation predicates.");
}
