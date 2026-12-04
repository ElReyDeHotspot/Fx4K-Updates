"""Build the vendored Go SSH gateway; requires an existing Go 1.27+ toolchain."""
import argparse,hashlib,json,os,subprocess
from pathlib import Path
BASE=Path(__file__).resolve().parent
def main():
 p=argparse.ArgumentParser();p.add_argument('--go',required=True);p.add_argument('--work',required=True,type=Path);p.add_argument('--test',action='store_true');a=p.parse_args()
 source=BASE/'tools/ssh-web';work=a.work.resolve();work.mkdir(parents=True,exist_ok=True)
 env=os.environ|{'CGO_ENABLED':'0','GOTOOLCHAIN':'local','GOCACHE':str(work/'cache'),'GOMODCACHE':str(work/'modules'),'GOPATH':str(work/'gopath')}
 if a.test:subprocess.run([a.go,'test','-mod=vendor','-timeout','50s','./...'],cwd=source,env=env,check=True)
 env.update(GOOS='linux',GOARCH='arm64')
 binary=BASE/'runtime/bin/ssh-web';subprocess.run([a.go,'build','-mod=vendor','-trimpath','-ldflags=-s -w -buildid=','-o',str(binary),'.'],cwd=source,env=env,check=True)
 path=BASE/'runtime/ssh-web.json';meta=json.loads(path.read_text());meta['sha256']=hashlib.sha256(binary.read_bytes()).hexdigest();meta['source_sha256']=hashlib.sha256((source/'main.go').read_bytes()).hexdigest();meta['go_mod_sha256']=hashlib.sha256((source/'go.mod').read_bytes()).hexdigest();meta['go_sum_sha256']=hashlib.sha256((source/'go.sum').read_bytes()).hexdigest();meta['compiler']=subprocess.check_output([a.go,'version'],text=True).split()[2];path.write_text(json.dumps(meta,indent=2)+'\n',encoding='utf-8',newline='\n');print(meta['sha256'])
if __name__=='__main__':main()
