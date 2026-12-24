#ifndef AIS_COUNTER_H
#define AIS_COUNTER_H
// Watch-only streaming recognizer. Caller owns one instance per capture.
typedef struct AISCounter AISCounter;
AISCounter *ais_create(void);
void ais_destroy(AISCounter *counter);
int ais_width(void);
int ais_import(AISCounter *counter, const float *values, int width);
// Spread is the largest training distance. Missing metadata uses ais_import.
int ais_import_profile(AISCounter *counter,const float *values,int width,double spread);
// Optional angular spread (radians) for patterns taught in 2.9 and later.
// A negative export means the training arc had no stable turn axis.
double ais_turn_spread(const AISCounter *counter);
int ais_import_turn(AISCounter *counter,const float *values,int width,double spread,double turn);
// Three local descriptors: unit rotation axis, duration and peak excursion.
// No raw samples. Older patterns still use the original entry points.
int ais_variant_width(void);
int ais_export_variants(const AISCounter *counter, double *out, int count);
int ais_import_variants(AISCounter *counter, const float *values, int width,
                        double spread, double turn, const double *variants, int count);
int ais_has_overlap(const AISCounter *counter);
double ais_spread(const AISCounter *counter);
int ais_export(const AISCounter *counter, float *values, int width);
// Discard partial motion and streak state. Learned templates survive.
void ais_break_set(AISCounter *counter);
void ais_teach(AISCounter *counter);
int ais_examples(const AISCounter *counter);
int ais_label(const AISCounter *counter);
int ais_increment(const AISCounter *counter);
// t in monotonic seconds, gravity and user acceleration in g, angular rates in rad/s.
// 0 settling, 1 ready, 2 moving, 3 example, 4 learned, 5 tentative,
// 6 accepted, 7 learned with a narrow margin, -1 unrecognized, -2 interrupted, -3 indistinguishable profile,
// -4 calibration failed the live recognition rule,
// -5 winning pattern direction changed. No credit until ais_break_set or restart.
int ais_feed(AISCounter *counter, double t, double gx, double gy, double gz,
             double rx, double ry, double rz, double ax, double ay, double az);
#endif
