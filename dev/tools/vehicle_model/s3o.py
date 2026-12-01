import struct, numpy as np
def load(path):
    d=open(path,'rb').read()
    if d[:11]!=b'Spring unit': raise ValueError('not s3o')
    ver,radius,height,mx,my,mz,root,coll,t1,t2=struct.unpack_from('<iffffiiii',d,12) if False else struct.unpack_from('<i f f f f f i i i i',d,12)
    def cstr(o):
        e=d.index(b'\0',o); return d[o:e].decode('latin1')
    pieces=[]
    def piece(off,parent,origin):
        name,nch,ch,nv,vo,vt,pt,ts,to,cd,xo,yo,zo=struct.unpack_from('<10i3f',d,off)
        org=origin+np.array([xo,yo,zo])
        v=np.frombuffer(d,dtype='<f4',count=nv*8,offset=vo).reshape(nv,8)[:,:3].astype(float)+org if nv else np.zeros((0,3))
        idx=np.frombuffer(d,dtype='<i4',count=ts,offset=to).copy() if ts else np.zeros(0,int)
        p={'name':cstr(name),'parent':parent,'origin':org,'v':v,'idx':idx,'prim':pt}
        pieces.append(p); me=len(pieces)-1
        for i in range(nch): piece(struct.unpack_from('<i',d,ch+4*i)[0],me,org)
    piece(root,-1,np.zeros(3))
    return {'radius':radius,'height':height,'mid':(mx,my,mz),'pieces':pieces}
if __name__=='__main__':
    import sys
    m=load(sys.argv[1])
    for p in m['pieces']:
        v=p['v']; print(f"{p['name']:18s} parent={m['pieces'][p['parent']]['name'] if p['parent']>=0 else '-':10s} nv={len(v):4d}", (v.min(0).round(1), v.max(0).round(1)) if len(v) else '')
