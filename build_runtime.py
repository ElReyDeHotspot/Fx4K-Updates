"""Overlay reviewed runtime sources and a static web export on an exact baseline.

Existing assets are retained because delta updates never remove runtime files.
The output is a private build intermediate; publish the signed IPK from build_feed.
"""
import argparse,gzip,hashlib,io,json,tarfile
from pathlib import Path,PurePosixPath
def build(baseline,manifest,overlay,web,output,fork):
    meta=json.loads(manifest.read_text())
    if hashlib.sha256(baseline.read_bytes()).hexdigest()!=meta['sha256']:raise ValueError('Baseline checksum mismatch')
    files={}
    with tarfile.open(baseline) as t:
        for m in t:
            p=PurePosixPath(m.name)
            if not m.isfile() or p.is_absolute() or '..' in p.parts:raise ValueError('Unsafe baseline member')
            files[m.name]=(t.extractfile(m).read(),m.mode)
    for p in overlay.rglob('*'):
        if p.is_file():
            name=p.relative_to(overlay).as_posix()
            files[name]=(p.read_bytes(),0o755 if name.startswith('www/cgi-bin/') or name.startswith('bin/') else 0o700 if name.endswith('.sh') else 0o644)
    if web:
        for p in web.rglob('*'):
            if p.is_file():
                name='www/'+p.relative_to(web).as_posix()
                # Exported public files must not replace device-specific CGI or health routes.
                if name.startswith('www/cgi-bin/') or name=='www/health.txt':continue
                files[name]=(p.read_bytes(),0o644)
    output.mkdir(parents=True,exist_ok=True)
    runtime=output/'qmanager-inseego.tar.gz'
    with runtime.open('wb') as raw,gzip.GzipFile(fileobj=raw,mode='wb',mtime=0) as g,tarfile.open(fileobj=g,mode='w') as t:
        for name,(data,mode) in sorted(files.items()):
            m=tarfile.TarInfo(name);m.size=len(data);m.mode=mode;t.addfile(m,io.BytesIO(data))
    meta.update(fork=fork,sha256=hashlib.sha256(runtime.read_bytes()).hexdigest(),files=len(files))
    (output/'qmanager-inseego.manifest.json').write_text(json.dumps(meta,indent=2)+'\n',newline='\n')
    print(json.dumps(meta))
if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__)
    for n in ['baseline','manifest','overlay','output']:a.add_argument('--'+n,type=Path,required=True)
    a.add_argument('--web-root',type=Path);a.add_argument('--fork',required=True)
    v=a.parse_args();build(v.baseline,v.manifest,v.overlay,v.web_root,v.output,v.fork)
