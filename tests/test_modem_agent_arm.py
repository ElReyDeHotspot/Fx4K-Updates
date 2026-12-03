"""Call the actual Go ARM parser/DER encoder under qemu, stopping before main.
No modem, network endpoint, or profile-download function is called.
"""
import socket,subprocess,time,struct,sys,json,os,tempfile,hashlib
from pathlib import Path
class RSP:
 def __init__(self,s):self.s=s;s.settimeout(10)
 def cmd(self,p):
  p=p.encode();self.s.sendall(b'$'+p+b'#'+f'{sum(p)%256:02x}'.encode())
  while self.s.recv(1)!=b'$':pass
  data=b''
  while True:
   c=self.s.recv(1)
   if c==b'#':break
   data+=c
  checksum=self.s.recv(2);assert int(checksum,16)==sum(data)%256
  self.s.sendall(b'+');return data.decode()
 def read(self,a,n):return bytes.fromhex(self.cmd(f'm{a:x},{n:x}'))
 def write(self,a,b):assert self.cmd(f'M{a:x},{len(b):x}:{b.hex()}')=='OK'
 def regs(self):return bytes.fromhex(self.cmd('g'))
 def setregs(self,r):assert self.cmd('G'+r.hex())=='OK'
 def call(self,entry,args,base,ret):
  r=bytearray(base)
  for i,a in enumerate(args):struct.pack_into('<Q',r,i*8,a)
  struct.pack_into('<Q',r,30*8,ret);struct.pack_into('<Q',r,32*8,entry)
  self.setregs(r);stop=self.cmd('c');assert stop.startswith('T05'),stop
  out=self.regs();assert struct.unpack_from('<Q',out,32*8)[0]==ret
  return struct.unpack_from('<6Q',out)
def test(binary,expect_blank):
 with socket.socket() as reserve:reserve.bind(('127.0.0.1',0));port=reserve.getsockname()[1]
 proc=subprocess.Popen(['qemu-aarch64','-g',str(port),str(binary),'--help'],env={**os.environ,'GODEBUG':'asyncpreemptoff=1'},stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)
 try:
  for i in range(100):
   try:s=socket.create_connection(('127.0.0.1',port),.1);break
   except OSError:time.sleep(.02)
  else:raise RuntimeError('qemu did not start')
  with s:
   q=RSP(s);q.cmd('?');main=0x371270
   assert q.cmd(f'Z0,{main:x},4')=='OK'
   stop=q.cmd('c');assert stop.startswith('T05'),stop
   base=q.regs();assert struct.unpack_from('<Q',base,32*8)[0]==main
   buf=q.call(0x8e7b0,[1024,0,0],base,main)[0]
   host='cust-005-v4-prod-atl2.gdsb.net'
   cases=[(f'LPA:1${host}$',expect_blank,host,''),(f'1${host}$',expect_blank,host,''),(f'LPA:1${host}$test-token',True,host,'test-token'),('LPA:1$server$test-token',True,'server','test-token'),('LPA:1$$token',False,'',''),('LPA:2$server$token',False,'',''),('LPA:1$server',False,'',''),('wrong',False,'','')]
   for code,ok,h,t in cases:
    q.write(buf,code.encode())
    a,b,c,d,e,f=q.call(0x2c7c60,[buf,len(code)],base,main)
    assert (e==0)==ok,(code,hex(e))
    if ok:assert q.read(a,b).decode()==h and (q.read(c,d).decode() if d else '')==t
   # Exercise the existing downstream DER encoder with the parser's blank value.
   a,b,c,*_=q.call(0x2c7fc0,[0x80,buf,0,0],base,main)
   assert q.read(a,b)==b'\x80\x00'
   print(json.dumps({'binary':str(binary),'blank_matching_id_accepted':expect_blank,'parser_cases':len(cases),'empty_matching_id_der':'8000','download_called':False}))
 finally:
  proc.kill();proc.communicate(timeout=5)
if __name__=='__main__':
 repo=Path(__file__).resolve().parents[1]
 sys.path.insert(0,str(repo/'tools'))
 from patch_modem_agent import patch,OFFSET,BEFORE,AFTER,ORIGINAL_SHA256
 binary=repo/'runtime/bin/modem-agent';raw=binary.read_bytes()
 meta=json.loads((repo/'runtime/modem-agent-patch.json').read_text())
 assert hashlib.sha256(raw).hexdigest()==meta['patched_sha256']
 assert raw[OFFSET:OFFSET+4]==AFTER
 original=raw[:OFFSET]+BEFORE+raw[OFFSET+4:]
 assert hashlib.sha256(original).hexdigest()==ORIGINAL_SHA256
 assert patch(original)==raw
 try:patch(raw)
 except ValueError:pass
 else:raise AssertionError('Unknown input must not be patched')
 with tempfile.TemporaryDirectory() as tmp:
  old=Path(tmp)/'original-agent';old.write_bytes(original);old.chmod(0o700)
  test(old,False)
 test(binary,True)
 print('PASS: exact four-byte patch, original rejection, patched acceptance, existing token handling, invalid codes and native empty DER encoding; no download invoked')
