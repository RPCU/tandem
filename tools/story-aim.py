# aim.py: the host at a camera: finds what the scanner frames in gold, aims at it, until the goal changes or a choice shows
import importlib.util,sys,time,subprocess
sp=importlib.util.spec_from_file_location('sp','tools/story-play.py'); m=importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
h=m.Game('a'); m.ask([h],{},0)
def now():
    s=m.ask([h],{'a':['test story goal','test story state']},0.2)['a']
    return m.last(s,'goal: ').split('*')[0], 'hubs [' in m.last(s,'state: ')
x=lambda *a: m.run('tools/instance.sh','xdo','a',*a,check=False)
def blob():
    h.sh('shot','aim',check=False)
    W,H=320,180
    raw=subprocess.run(['magick','.cache/instances/a/shots/aim.png','-resize',f'{W}x{H}!','-depth','8','rgb:-'],capture_output=True).stdout
    pts=[]
    for j in range(24,H-8):
        for i in range(8,W-8):
            if i>228 and j<62 or i<58 and 78<j<104 or 76<i<245 and j<32: continue
            r,g,b=raw[3*(j*W+i):3*(j*W+i)+3]
            if r>105 and g>80 and b<0.68*r and g>0.62*r and g<0.97*r: pts.append((i,j))
    if len(pts)<8: return None
    # the densest spot
    best=max(pts,key=lambda p:sum(abs(p[0]-q[0])<9 and abs(p[1]-q[1])<9 for q in pts))
    near=[q for q in pts if abs(best[0]-q[0])<12 and abs(best[1]-q[1])<12]
    if len(near)<8: return None
    return (sum(q[0] for q in near)/len(near)*4-640, sum(q[1] for q in near)/len(near)*4-360, len(near))
g0,hub=now(); x('keydown','23')
try:
    yaw=0
    path=[(0,0)]+[(260,0)]*9+[(-4600,0)]+[(260,0)]*9+[(-2400,-350)]+[(300,0)]*16+[(-4600,700)]+[(300,0)]*16
    for d in path:
        x('mousemove_relative','--',str(d[0]),str(d[1]),'sleep','0.5')
        for k in range(5):
            b=blob()
            if not b: break
            print('gold at',[round(v) for v in b],flush=True)
            x('mousemove_relative','--',str(int(1.28*b[0])),str(int(1.6*b[1])),'sleep','1.6')
            g,hub=now()
            if hub and g==g0: print('choice taken',g); x('key','41','sleep','4'); raise SystemExit
            if g!=g0: print('found',g); raise SystemExit
    print('nothing')
finally: x('keyup','23')
