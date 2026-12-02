import struct,sys
exec(open('sdump.py').read().split("path=sys.argv[1]")[0])
path=sys.argv[1]; start=int(sys.argv[2],0)
d,loads,secs=elf(path); va,off,size=secs['.data']; base=va+8; o=va2off(loads,base)
def rd(off_):
    return struct.unpack_from('<II',d,o+off_)
n=0
while True:
    w0,w1=rd(start+8*n)
    if w0==0 and w1==0: break
    n+=1
    if n>2000: break
print('entries=%d  array 0x%x..0x%x'%(n,start,start+8*n))
tail=start+8*n
for i in range(0,64,16):
    ws=struct.unpack_from('<4I',d,o+tail+i)
    print('+0x%05x: '%(tail+i)+' '.join('%08x'%w for w in ws))
