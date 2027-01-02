# follow.py SECS: the guest walks after the host's V
import importlib.util,sys,time
sp=importlib.util.spec_from_file_location('sp','tools/story-play.py'); m=importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
h,g=m.Game('a'),m.Game('c'); m.ask([h,g],{},0); end=time.time()+float(sys.argv[1])
while time.time()<end:
    a,b=m.place(h),m.place(g)
    if a and b and abs(a[0]-b[0])+abs(a[1]-b[1])>3 and abs(a[2]-b[2])<4: m.walk(g,*a,within=2.5,limit=6)
    else: time.sleep(1)
