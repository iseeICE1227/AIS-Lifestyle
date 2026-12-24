#include "AISCounter.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

// Resampled trajectory = gravity displacement, phase-scaled rotation,
// and user acceleration. The initial orientation and duration are retained.
enum { N = 32, D = 9, MAX_SAMPLES = 440, WIDTH = 4 + N*D, LABELS = 6 };
typedef struct { double t; float v[D]; } Sample;
typedef struct { float x[WIDTH]; } Pattern;
struct AISCounter {
    Sample last, anchor, trace[MAX_SAMPLES];
    Pattern bank[LABELS], teaching[3];
    int profiles, learning, examples, initialized, ready, size;
    double settled, returned, lastMatch;
    double spread[LABELS], learnedSpread;
    int overlap;
    // Direction references live only in this detector. One pair per label.
    double turnLimit[LABELS], learnedTurn, initialTurn[LABELS][3], recentTurn[LABELS][3];
    double learnedVariants[15], variants[LABELS][15];
    int hasVariants[LABELS], startedKnown[LABELS], previousKnown[LABELS];
    int hasTurn[LABELS], held;
    int streak, label, increment;
    // Last three uninterrupted turn directions, isolated from the template.
    double run[3][3];
};

AISCounter *ais_create(void) { return calloc(1, sizeof(AISCounter)); }
void ais_destroy(AISCounter *c) { free(c); }
int ais_width(void) { return WIDTH; }
int ais_label(const AISCounter *c) { return c->label; }
int ais_increment(const AISCounter *c) { return c->increment; }
int ais_examples(const AISCounter *c) { return c->examples; }
void ais_teach(AISCounter *c) { c->learning = 1; c->examples = 0; }
static int separated(const Pattern *,double,const Pattern *,double);

int ais_has_overlap(const AISCounter *c) { return c->overlap; }
double ais_spread(const AISCounter *c) {
    return c->learning && c->examples==3 ? c->learnedSpread : -1;
}

int ais_import(AISCounter *c, const float *v, int width) {
    // Old records have no observed spread. Reserve the full recognition range.
    return ais_import_profile(c,v,width,0.205);
}
int ais_import_profile(AISCounter *c,const float *v,int width,double spread) {
    if (!isfinite(spread) || spread<0 || spread>0.205) return 0;
    if (!v || width != WIDTH || c->profiles >= LABELS || v[0]<1 || v[0]>14) return 0;
    for (int i=0; i<width; ++i) if (!isfinite(v[i]) || fabsf(v[i])>150) return 0;
    int index=c->profiles;
    memcpy(c->bank[index].x, v, sizeof(Pattern));
    c->spread[index]=spread;
    c->turnLimit[index]=-1;
    for (int i=0;i<index;++i) {
        if (!separated(&c->bank[index],spread,&c->bank[i],c->spread[i])) c->overlap=1;
    }
    ++c->profiles;
    return 1;
}
double ais_turn_spread(const AISCounter *c) {
    return c->learning && c->examples==3 ? c->learnedTurn : -1;
}
int ais_import_turn(AISCounter *c,const float *v,int width,double spread,double turn) {
    if (!isfinite(turn) || turn<0 || turn>3.141592653589794) return 0;
    if (!ais_import_profile(c,v,width,spread)) return 0;
    c->turnLimit[c->profiles-1]=turn;
    return 1;
}
int ais_export(const AISCounter *c, float *v, int width) {
    if (!v || width != WIDTH || !c->learning || c->examples != 3) return 0;
    memcpy(v,c->teaching[0].x,sizeof(Pattern));
    return 1;
}
static double sq(double a) { return a*a; }
static double norm(const float *v) { return sqrt(sq(v[0])+sq(v[1])+sq(v[2])); }
static double delta(const float *a,const float *b) {
    return sqrt(sq(a[0]-b[0])+sq(a[1]-b[1])+sq(a[2]-b[2]));
}
static void reset(AISCounter *c) {
    c->size = c->ready = c->initialized = 0;
    c->returned = c->settled = 0;
}
void ais_break_set(AISCounter *c) {
    if (!c) return;
    reset(c);
    c->streak=0;
    c->held=0;
    memset(c->hasTurn,0,sizeof(c->hasTurn));
    memset(c->startedKnown,0,sizeof(c->startedKnown));
    memset(c->previousKnown,0,sizeof(c->previousKnown));
    memset(c->recentTurn,0,sizeof(c->recentTurn));
    memset(c->initialTurn,0,sizeof(c->initialTurn));
    memset(c->run,0,sizeof(c->run));
    c->label=-1;
    c->lastMatch=0;
    c->increment=0;
    memset(c->trace,0,sizeof(c->trace));
    memset(&c->last,0,sizeof(c->last));
    memset(&c->anchor,0,sizeof(c->anchor));
}
static int makePattern(const AISCounter *c, Pattern *p) {
    const Sample *s = c->trace;
    double length = s[c->size-1].t - s[0].t;
    if (length<1 || length>14 || c->size<16) return 0;
    p->x[0]=(float)length;
    for (int d=0;d<3;++d) p->x[1+d]=c->anchor.v[d];
    int k=1, apex=0;
    double peak=0, path=0;
    for (int i=0;i<N;++i) {
        double t=s[0].t + length*i/(N-1);
        while (k<c->size-1 && s[k].t<t) ++k;
        double f=(t-s[k-1].t)/(s[k].t-s[k-1].t);
        float *point=p->x+4+i*D;
        for (int d=0;d<D;++d) {
            double value=s[k-1].v[d]+f*(s[k].v[d]-s[k-1].v[d]);
            if (d<3) value-=c->anchor.v[d];
            else if (d<6) value*=length*0.105;
            else value*=0.55;
            point[d]=(float)value;
        }
        if (norm(point)>peak) { peak=norm(point); apex=i; }
        if (i) path+=delta(point,point-D);
    }
    // Require a full, smooth excursion and a return. Reject small shakes,
    // impacts, many oscillations, and partial cycles.
    return peak>=0.36 && apex>=4 && apex<=N-5 && path<=3.9*peak;
}

// Banded dynamic time warping. The band limits the amount of phase drift
// that can be hidden by alignment. Scores are distances, not probabilities.
static double distance(const Pattern *a,const Pattern *b) {
    double ratio=a->x[0]/b->x[0];
    double start=delta(a->x+1,b->x+1);
    if (ratio<0.55 || ratio>1.82 || start>0.45) return 100;
    double peakA=0,peakB=0;
    double cost[N+1][N+1];
    for (int i=0;i<=N;++i) for (int j=0;j<=N;++j) cost[i][j]=1e6;
    cost[0][0]=0;
    for (int i=1;i<=N;++i) {
        const float *x=a->x+4+(i-1)*D;
        peakA=fmax(peakA,norm(x));
        peakB=fmax(peakB,norm(b->x+4+(i-1)*D));
        for (int j=1;j<=N;++j) {
            if (abs(i-j)>5) continue;
            const float *y=b->x+4+(j-1)*D;
            double loss=0;
            for (int d=0;d<D;++d) loss+=sq(x[d]-y[d]);
            cost[i][j]=loss+fmin(cost[i-1][j-1],0.003+fmin(cost[i-1][j],cost[i][j-1]));
        }
    }
    if (peakA<0.68*peakB || peakB<0.68*peakA || peakA<0.35) return 100;
    return sqrt(cost[N][N]/N)/(0.45+0.55*fmax(peakA,peakB))+0.18*start+0.07*fabs(log(ratio));
}
// Heuristic, not a metric guarantee. Allow room for the most variable
// member of either class, the inference margin and 0.010 of drift.
static int separated(const Pattern *a,double sa,const Pattern *b,double sb) {
    double floor=fmax(0.23,2*fmax(sa,sb)+0.07);
    return distance(a,b)>=floor && distance(b,a)>=floor;
}
static int pair_expired(double elapsed) {
    return round(elapsed*1e6)>22000000.0;
}
static int recognizable(double cost, double alternative) {
    return cost <= 0.205 && alternative - cost >= 0.06;
}
// Calibrations that pass only narrowly are especially sensitive to small
// changes in phase. For such a triplet, try a small move toward its center.
// The three series already share 32 phase samples. Keep duration and resting
// orientation from the medoid. No extra profiles or raw traces are stored.
static int center_if_safe(const AISCounter *c, Pattern *candidate) {
    for (int i=4;i<WIDTH;++i) {
        double mean=(c->teaching[0].x[i]+c->teaching[1].x[i]+c->teaching[2].x[i])/3.0;
        candidate->x[i]=(float)(0.75*candidate->x[i]+0.25*mean);
    }
    for (int k=0;k<c->profiles;++k) {
        // Preserve separation in both directions, including the old template.
        if (distance(candidate,&c->bank[k])<0.23 ||
            distance(&c->bank[k],candidate)<0.23) return 0;
    }
    for (int j=0;j<3;++j) {
        double own=distance(&c->teaching[j],candidate);
        double other=100;
        for (int k=0;k<c->profiles;++k)
            other=fmin(other,distance(&c->teaching[j],&c->bank[k]));
        if (!recognizable(own+0.010,other)) return 0;
    }
    return 1;
}

// Opposite signs on the outward and return phases avoid cancelling the
// rotation of a complete cycle. Skip this heuristic for weak or complex arcs.
// The direction is a Watch-frame feature, never an anatomical measurement.
static int turn_axis(const Pattern *p, double axis[3]) {
    double path=0;
    axis[0]=axis[1]=axis[2]=0;
    for (int i=0;i<N;++i) {
        const float *rate=p->x+4+i*D+3;
        path+=norm(rate);
        for (int j=0;j<3;++j) axis[j]+=(i<N/2 ? 1 : -1)*rate[j];
    }
    double n=sqrt(sq(axis[0])+sq(axis[1])+sq(axis[2]));
    if (n<0.5 || n<0.65*path) return 0;
    for(int j=0;j<3;++j) axis[j]/=n;
    return 1;
}
static double turn_gap(const double a[3],const double b[3]) {
    double dot=a[0]*b[0]+a[1]*b[1]+a[2]*b[2];
    return acos(fmin(1.0,fmax(-1.0,dot)));
}
int ais_variant_width(void) { return 15; }
static double excursion(const Pattern *p) {
    double peak=0;
    for(int k=0;k<N;k++) peak=fmax(peak,norm(p->x+4+k*D));
    return peak;
}
int ais_export_variants(const AISCounter *c,double *out,int count) {
    if(!c || !out || count!=15 || ais_turn_spread(c)<0) return 0;
    memcpy(out,c->learnedVariants,sizeof(c->learnedVariants));
    return 1;
}
int ais_import_variants(AISCounter *c,const float *v,int width,double spread,double turn,
                        const double *items,int count) {
    if(!c || !items || count!=15 || !v || width!=WIDTH) return 0;
    Pattern p;
    memcpy(p.x,v,sizeof(p.x));
    double base[3],observed=0;
    if(!turn_axis(&p,base)) return 0;
    for(int k=0;k<15;k++) if(!isfinite(items[k])) return 0;
    for(int i=0;i<3;i++) {
        const double *a=items+5*i;
        if(fabs(sq(a[0])+sq(a[1])+sq(a[2])-1)>1e-6 ||
           a[3]<1 || a[3]>14 || a[4]<=0 || a[4]>2.31) return 0;
        observed=fmax(observed,turn_gap(base,a));
    }
    if(fabs(observed-turn)>1e-6 || !ais_import_turn(c,v,width,spread,turn)) return 0;
    int index=c->profiles-1;
    memcpy(c->variants[index],items,sizeof(c->variants[index]));
    c->hasVariants[index]=1;
    return 1;
}
// The ordinary score and runner-up margin must already pass. An exception
// for a large turn requires a close match to a discrete teaching example.
static int known_variant(const AISCounter *c,int label,const Pattern *p,const double axis[3],int strict) {
    if(!c->hasVariants[label]) return 0;
    const double peak=excursion(p);
    for(int i=0;i<3;i++) {
        const double *a=c->variants[label]+5*i;
        const double deg=3.141592653589793/180.0;
        const double angle=turn_gap(axis,a);
        double fit=fmax(fabs(p->x[0]/a[3]-1),fabs(peak/a[4]-1));
        if(fit>0.08 || angle>2.0*deg) continue;
        if(angle<=0.75*deg) return 1;

        // A wider directional match needs independent evidence. Duration
        // or excursion must distinguish this example from every distant
        // direction in the same calibration, with a six-point margin.
        int distinct=0, supported=1;
        for(int k=0;k<3;k++) {
            const double *b=c->variants[label]+5*k;
            if(turn_gap(a,b)<=8.5*deg) continue;
            distinct=1;
            double alternative=fmax(fabs(p->x[0]/b[3]-1),fabs(peak/b[4]-1));
            if(alternative<0.10 || alternative<fit+0.06) supported=0;
            // After a steady run, a timing difference alone is ambiguous.
            // Require the measured excursion to favor this taught turn over
            // each distant example independently of the duration score.
            if(strict) {
                double sizeError=fabs(peak/a[4]-1);
                double otherSizeError=fabs(peak/b[4]-1);
                if(sizeError>0.04 || otherSizeError<0.10 || otherSizeError<sizeError+0.06) supported=0;
            }
        }
        if(distinct && supported) return 1;
    }
    return 0;
}
static double training_turn(const AISCounter *c,const Pattern *selected) {
    double base[3],x[3],limit=0;
    if(!turn_axis(selected,base)) return -1;
    for(int j=0;j<3;++j) {
        if(!turn_axis(&c->teaching[j],x)) return -1;
        limit=fmax(limit,turn_gap(base,x));
    }
    return limit;
}
// Compare each winning label with its own recent direction and fixed first
// reference. A gradual change may track the recent mean within a bounded arc.
// An abrupt change pauses unless the sequence matches the taught variants.
// Neither mode nor rest duration changes this rule. No online template updates.
static int check_direction(AISCounter *c,const Pattern *p,int label) {
    const double rad=3.141592653589793/180.0;
    double axis[3],base[3];
    if(!turn_axis(p,axis)) { c->previousKnown[label]=0; memset(c->run,0,sizeof(c->run)); return 1; }
    // A sudden change after a steady run needs a close taught direction
    // or a taught excursion that clearly separates the two directions.
    int continuing=c->label==label && c->streak>0 &&
        !pair_expired(c->trace[c->size-1].t-c->lastMatch);
    int steady=continuing && c->streak>=3 &&
        turn_gap(c->run[0],c->run[1])<=4*rad &&
        turn_gap(c->run[1],c->run[2])<=4*rad &&
        turn_gap(c->run[0],c->run[2])<=4*rad;
    int known=known_variant(c,label,p,axis,steady);
    if(!continuing) memset(c->run,0,sizeof(c->run));
    memmove(c->run[0],c->run[1],2*sizeof(c->run[0]));
    memcpy(c->run[2],axis,sizeof(axis));
    if(c->turnLimit[label]>=0 && turn_axis(&c->bank[label],base) &&
       turn_gap(base,axis)>fmax(13*rad,c->turnLimit[label]+3*rad)) return 0;
    double *first=c->initialTurn[label], *recent=c->recentTurn[label];
    if(!c->hasTurn[label]) {
        memcpy(first,axis,sizeof(axis));
        memcpy(recent,axis,sizeof(axis));
        c->startedKnown[label]=c->previousKnown[label]=known;
        c->hasTurn[label]=1;
        return 1;
    }
    int anchored=known && c->startedKnown[label] && c->previousKnown[label];
    c->previousKnown[label]=known;
    if(turn_gap(first,axis)>13*rad || turn_gap(recent,axis)>8.5*rad) {
        if(!anchored) return 0;
        // Never expand the normal range for the next unfamiliar movement.
        return 1;
    }
    // Only a continuing, confirmed streak can update the short-term reference.
    if(c->streak>0 && c->label==label && !pair_expired(c->trace[c->size-1].t-c->lastMatch)) {
        for(int j=0;j<3;++j) recent[j]=0.75*recent[j]+0.25*axis[j];
        double n=sqrt(sq(recent[0])+sq(recent[1])+sq(recent[2]));
        for(int j=0;j<3;++j) recent[j]/=n;
    }
    return 1;
}

static int process(AISCounter *c, double t) {
    Pattern p;
    if (!makePattern(c,&p)) return -1;
    if (c->overlap) return c->learning ? -3 : -1;
    double best=100, runner=100;
    int which=-1;
    for (int j=0;j<c->profiles;++j) {
        double e=distance(&p,&c->bank[j]);
        if (e<best) { runner=best; best=e; which=j; }
        else if (e<runner) runner=e;
    }
    if (c->learning) {
        if (best<0.23) return -3;
        if (c->examples>=3) return -1;
        for (int j=0;j<c->examples;++j) {
            if (distance(&p,&c->teaching[j])>0.24) return -1;
        }
        c->teaching[c->examples++]=p;
        if (c->examples<3) return 3;
        // Use the medoid to retain a physically observed trajectory.
        double min=1e6;
        int representative=0;
        for (int j=0;j<3;++j) {
            double sum=0;
            for (int k=0;k<3;++k) sum+=distance(&c->teaching[j],&c->teaching[k]);
            if (sum<min) { min=sum; representative=j; }
        }
        int borderline=0;
        // Match every example to the selected template under the same
        // score and competition rules used during live recognition.
        for (int j=0;j<3;++j) {
            double own=distance(&c->teaching[j],&c->teaching[representative]);
            double other=100;
            for (int k=0;k<c->profiles;++k)
                other=fmin(other,distance(&c->teaching[j],&c->bank[k]));
            // A narrow pass is disclosed, never used to relax live scoring.
            if (!recognizable(own+0.010,other)) borderline=1;
            if (!recognizable(own,other)) {
                c->examples=0;
                memset(c->teaching,0,sizeof(c->teaching));
                return -4;
            }
        }
        // Only already-admissible triplets reach here. Fail closed if the
        // revised template cannot reserve the margin for all three examples.
        Pattern selected=c->teaching[representative];
        if (borderline && !center_if_safe(c,&selected)) {
            c->examples=0;
            memset(c->teaching,0,sizeof(c->teaching));
            return -4;
        }
        c->learnedSpread=0;
        for (int j=0;j<3;++j)
            c->learnedSpread=fmax(c->learnedSpread,distance(&c->teaching[j],&selected));
        for (int k=0;k<c->profiles;++k) {
            if (!separated(&selected,c->learnedSpread,&c->bank[k],c->spread[k])) {
                c->examples=0;
                memset(c->teaching,0,sizeof(c->teaching));
                return -3;
            }
        }
        c->learnedTurn=training_turn(c,&selected);
        if(c->learnedTurn>=0) {
            for(int i=0;i<3;i++) {
                double *a=c->learnedVariants+5*i;
                turn_axis(&c->teaching[i],a);
                a[3]=c->teaching[i].x[0];
                a[4]=excursion(&c->teaching[i]);
            }
        }
        c->teaching[0]=selected;
        return borderline ? 7 : 4;
    }
    if (which<0 || !recognizable(best,runner)) return -1;
    if (!check_direction(c,&p,which)) {
        c->held=1;
        return -5;
    }
    if (which!=c->label || pair_expired(t-c->lastMatch)) c->streak=0;
    c->label=which;
    c->lastMatch=t;
    if (c->streak<3) ++c->streak;
    if (c->streak<2) return 5;
    c->increment=c->streak==2 ? 2 : 1;
    return 6;
}

int ais_feed(AISCounter *c, double t, double gx, double gy, double gz,
             double rx, double ry, double rz, double ax, double ay, double az) {
    c->increment=0;
    if (c->held) return -5;
    double values[D]={gx,gy,gz,rx,ry,rz,ax,ay,az};
    Sample s={.t=t};
    int bad=!isfinite(t);
    for (int j=0;j<D;++j) {
        if (!isfinite(values[j]) || fabs(values[j])>20) bad=1;
        else s.v[j]=(float)values[j];
    }
    // Compare the inclusive 200 ms limit at nearest-microsecond precision.
    double dt=t-c->last.t;
    if (bad || norm(s.v)<0.85 || norm(s.v)>1.15 || norm(s.v+3)>5.5 || norm(s.v+6)>1.4 ||
        (c->initialized && (dt<=0 || round(dt*1e6)>200000.0))) {
        reset(c); c->streak=0; return -2;
    }
    if (!c->initialized) {
        c->initialized=1; c->last=s; c->anchor=s; return 0;
    }
    double alpha=1-exp(-dt/0.065);
    for (int j=0;j<D;++j) s.v[j]=(float)(c->last.v[j]+alpha*(s.v[j]-c->last.v[j]));
    Sample prev=c->last;
    c->last=s;
    double speed=norm(s.v+3), acceleration=norm(s.v+6);
    int still=speed<0.26 && acceleration<0.12;
    double excursion=delta(s.v,c->anchor.v);
    if (!c->ready) {
        if (!still || excursion>0.07) { c->anchor=s; c->settled=0; }
        else c->settled+=dt;
        if (c->settled<0.48) return 0;
        c->anchor=s; c->ready=1; return 1;
    }
    if (!c->size) {
        if (excursion<0.09 && speed<0.30 && acceleration<0.16) {
            if (still && excursion<0.04) c->anchor=s;
            return 1;
        }
        c->trace[c->size++]=prev;
    }
    if (c->size>=MAX_SAMPLES || t-c->trace[0].t>14) {
        reset(c); c->streak=0; return -1;
    }
    c->trace[c->size++]=s;
    c->returned=(excursion<0.15 && still) ? c->returned+dt : 0;
    if (c->returned<0.23) return 2;
    int result=process(c,t);
    if (result<0) c->streak=0;
    c->size=0; c->returned=0; c->anchor=s;
    return result;
}
