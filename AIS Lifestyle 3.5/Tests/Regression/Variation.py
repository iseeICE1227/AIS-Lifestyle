from pathlib import Path
import subprocess,sys,tempfile,csv
out=Path(sys.argv[1]);out.mkdir(exist_ok=True)
src=Path('Tests/Regression/Mixed.c').read_text()
src=src.replace('static double perturb;', '''#include <stdint.h>
static int scenario;
static uint32_t seed,baseSeed=914531u;
static double sym(void) {
    seed=1664525u*seed+1013904223u;
    return 2.0*(seed>>8)/16777216.0-1.0;
}''')
src=src.replace('if(argc==2) perturb=atof(argv[1]);','if(argc>1) scenario=atoi(argv[1]); if(argc>2) baseSeed=(uint32_t)strtoul(argv[2],NULL,10);')
src=src.replace('for(int pause=0;pause<=2;pause+=2)', 'for(int pause=0;pause==0;pause++)')
src=src.replace('int stop=0;', '''int stop=0;
                        seed=baseSeed+((held*40+d)*200+factor)*10000+speed*10+j;
                        double common=sym()*2.0;''')
old='cycle(&u,a[k]+(i%2?1:-1)*perturb*PI/180,b[k],c[k],0);'
assert old in src
src=src.replace(old,'''double axis=sym(),amp=sym(),length=sym();
                            double shift=scenario==1?common:scenario==2?axis:scenario==3?axis*2:scenario==4?axis*2:0;
                            double scale=(scenario==4 || scenario==5)?0.04:0;
                            cycle(&u,a[k]+shift*PI/180,b[k]*(1+scale*amp),c[k]*(1+scale*length),0);''')
g=Path('Tests/CounterTests.c').read_text().split('int main(void)')[0]
root=Path.cwd()
with tempfile.TemporaryDirectory() as td:
    tmp=Path(td)
    (tmp/'Generator.h').write_text(g)
    (tmp/'challenge.c').write_text(src)
    results={}
    seeds=[123457, 337031, 572849, 820163, 1097717]
    repeats={}
    for version,base in [('3.4',Path(sys.argv[2])),('3.5',root)]:
        # compare-motion.sh has already checked the generator in the source archive.
        w=base if version=='3.4' else base/'AIS Lifestyle Watch App'
        subprocess.run(['cc','-std=c11','-O2','-DWITH_TURN']+['-DBUILD31']+['-I'+str(w),str(w/'AISCounter.c'),str(tmp/'challenge.c'),'-lm','-o',str(tmp/'test')],check=True)
        with (out/('varied-'+version+'.csv')).open('w',newline='') as f:
            writer=csv.writer(f)
            for scenario in range(6):
                rows=list(csv.reader(subprocess.check_output([str(tmp/'test'),str(scenario)],text=True).splitlines()))
                if scenario==0:writer.writerow(['scenario']+rows[0])
                data=[tuple(map(int,r)) for r in rows[1:]]
                assert len(data)==2526
                if scenario==0:
                    with (out/('mixed-'+version+'.csv')).open() as z:
                        assert data==[tuple(map(int,r)) for r in list(csv.reader(z))[1:] if r[5]=='0']
                for r in data:writer.writerow([scenario]+list(r))
                results[version,scenario]=data
        for seed in seeds:
            lines=subprocess.check_output([str(tmp/'test'),'4',str(seed)],text=True).splitlines()
            rows=[tuple(map(int,r)) for r in list(csv.reader(lines))[1:]]
            assert len(rows)==2526
            repeats[version,seed]=rows
    for i,label in enumerate(['exact','constant yaw +/-2','cycle +/-1','cycle +/-2','joint +/-2 and 4%','size and time 4% only']):
        a,b=results['3.4',i],results['3.5',i]
        assert [r[:7] for r in a]==[r[:7] for r in b]
        if i==4:assert sum(r[8]==6 for r in b)>=sum(r[8]==6 for r in a)
        assert all(r[8]!=6 or s[8]==6 for r,s in zip(a,b))
        print(i,label,'complete 3.4',sum(r[8]==6 for r in a),'3.5',sum(r[8]==6 for r in b),'of 2526','new holds',sum(r[7]>0 for r in b),'zero credits',sum(r[8]==0 for r in b),'gained',sum(r[8]<6 and s[8]==6 for r,s in zip(a,b)),'lost',sum(r[8]==6 and s[8]<6 for r,s in zip(a,b)))


    with (out/'joint-repeat.csv').open('w',newline='') as f:
        writer=csv.writer(f)
        writer.writerow(['seed','total','full_34','full_35','gained','lost','zero_35','hold_35'])
        for seed in seeds:
            a,b=repeats['3.4',seed],repeats['3.5',seed]
            assert [r[:7] for r in a]==[r[:7] for r in b]
            full=sum(r[8]==6 for r in a),sum(r[8]==6 for r in b)
            gained=sum(r[8]<6 and s[8]==6 for r,s in zip(a,b))
            lost=sum(r[8]==6 and s[8]<6 for r,s in zip(a,b))
            writer.writerow([seed,len(a),*full,gained,lost,sum(r[8]==0 for r in b),sum(r[7]>0 for r in b)])
            print('Repeated joint challenge seed',seed,'3.4',full[0],'3.5',full[1],'of',len(a),'gained',gained,'lost',lost)
