#include "Generator.h"
// Known A-C-A transitions, unrelated turns, gradual same-set drift and reset.
int main(void) {
    int full=0,drift=0,pauses=0;
    for(int base=0;base<360;base+=30) for(int side=-1;side<=1;side+=2)
    for(int gap=0;gap<=2;gap+=2) {
        double phi=base*PI/180, psi=phi+side*PI/2;
        float *a=calloc(ais_width(),sizeof(float)),*b=calloc(ais_width(),sizeof(float));
        learn(phi,a);learn(psi,b);
        Trial u=openTrial();
        assert(ais_import(u.counter,a,ais_width()) && ais_import(u.counter,b,ais_width()));
        rest(&u,1);
        for(int j=0;j<3;j++) {
            rest(&u,gap);
            for(int k=0;k<3;k++) cycle(&u,j==1?psi:phi,1,3,0);
        }
        assert(u.rep[0]==6 && u.rep[1]==3);
        full++;
        for(int i=1;i<=6;i++) {
            rest(&u,gap);
            cycle(&u,phi+side*i*2*PI/180,1,3,0);
        }
        if(u.rep[0]==12 && u.rep[1]==3) drift++;
        rest(&u,gap);
        cycle(&u,phi-side*10*PI/180,1,3,0);
#ifdef BUILD30
        assert(u.last==-5 && u.rep[0]==12 && u.rep[1]==3);
        for(int i=0;i<3;i++) cycle(&u,phi,1,3,0);
        assert(u.rep[0]==12);
        ais_break_set(u.counter);
        rest(&u,1);
        cycle(&u,psi,1,3,0);
        assert(u.rep[1]==3);
        cycle(&u,psi,1,3,0);
        assert(u.rep[1]==5);
        pauses++;
#endif
        ais_destroy(u.counter);
        free(a);free(b);
    }
    printf("A-C-A transitions %d/48, gradual drift to 12 degrees %d/48\n",full,drift);
#ifdef BUILD30
    assert(pauses==48 && drift==48);
    printf("PASS: %d combined-mode holds stayed latched through further cycles and resumed after two fresh matches.\n",pauses);
#else
    (void)pauses;
#endif
}
