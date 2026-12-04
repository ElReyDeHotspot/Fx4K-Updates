"""Build the bundled client from the included unmodified MPL source archive."""
import argparse,hashlib,json,shlex,shutil,subprocess,tarfile
from pathlib import Path
BASE=Path(__file__).resolve().parent
def main():
 p=argparse.ArgumentParser();p.add_argument('--zig',required=True);p.add_argument('--work',type=Path,required=True);p.add_argument('--strip',default='aarch64-linux-gnu-strip');p.add_argument('--jobs',type=int,default=4);a=p.parse_args()
 meta_path=BASE/'runtime/zerotier.json';meta=json.loads(meta_path.read_text());archive=BASE/meta['source_archive']
 assert hashlib.sha256(archive.read_bytes()).hexdigest()==meta['source_archive_sha256']
 a.work.mkdir(parents=True,exist_ok=True)
 with tarfile.open(archive) as t:t.extractall(a.work,filter='data')
 source=a.work/('ZeroTierOne-'+meta['version']);zig=shlex.quote(str(Path(a.zig).resolve()))
 subprocess.run(['make','-B','-j'+str(a.jobs),'CC='+zig+' cc -target aarch64-linux-musl','CXX='+zig+' c++ -target aarch64-linux-musl','CFLAGS=-O2 -fstack-protector-strong','CXXFLAGS=-O2 -fstack-protector-strong','LDFLAGS=-static -Wl,-z,relro,-z,now',*[k+'='+str(v) for k,v in meta['build_flags'].items()],'one'],cwd=source,check=True)
 binary=source/'zerotier-one';subprocess.run([a.strip,'--strip-debug',str(binary)],check=True)
 target=BASE/'runtime/bin/zerotier-one';shutil.copyfile(binary,target);target.chmod(0o755)
 meta['sha256']=hashlib.sha256(target.read_bytes()).hexdigest();meta_path.write_text(json.dumps(meta,indent=2)+'\n',encoding='utf-8',newline='\n');print(meta['sha256'])
if __name__=='__main__':main()
