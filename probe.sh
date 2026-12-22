#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT"
fetch() { # url outfile
  local url="$1" of="$2"
  curl -sS -m 30 -L --compressed -D "${of}.hdr" -o "$of" -w "code=%{http_code} size=%{size_download} final=%{url_effective} ctype=%{content_type} redirs=%{num_redirects}\n" "$url" 2>&1 | sed "s|^|$url |"
}
HOSTS="exchange.synthetix.io governance.synthetix.io synthetix.io www.synthetix.io"
echo "### START $(date -u +%FT%TZ)"
for h in $HOSTS; do
  d="$OUT/$h"; mkdir -p "$d"
  echo "### $h /"; fetch "https://$h/" "$d/index.html"
  for p in robots.txt manifest.json site.webmanifest sitemap.xml .well-known/security.txt favicon.ico; do
    fetch "https://$h/$p" "$d/$(echo "$p" | tr '/' '_')"
  done
done
echo "### no-follow root headers"
for h in $HOSTS; do echo "-- $h"; curl -sS -m 20 -D - -o /dev/null "https://$h/" 2>&1 | head -45; done
echo "### asset download"
python3 - <<'PY'
import re,os,subprocess,urllib.parse,json
OUT='/tmp/out'
HOSTS=['exchange.synthetix.io','governance.synthetix.io','synthetix.io','www.synthetix.io']
seen=set()
def dl(url, path):
    if url in seen: return
    seen.add(url)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    r=subprocess.run(['curl','-sS','-m','40','-L','--compressed','-D',path+'.hdr','-o',path,'-w','%{http_code} %{size_download} %{content_type}',url],capture_output=True,text=True)
    print(url,'->',path,r.stdout.strip(), r.stderr.strip()[:120])
for host in HOSTS:
    idx=f'{OUT}/{host}/index.html'
    if not os.path.exists(idx): continue
    html=open(idx,errors='ignore').read()
    urls=set(re.findall(r'(?:src|href)\s*=\s*["\']([^"\']+)["\']', html))
    urls|=set(re.findall(r'["\'](/[A-Za-z0-9_./-]+\.(?:js|css|json|mjs))["\']', html))
    urls|=set(re.findall(r'["\'](https?://[^"\']+\.(?:js|css|json|mjs))["\']', html))
    n=0
    for u in sorted(urls):
        full=urllib.parse.urljoin(f'https://{host}/', u)
        pu=urllib.parse.urlparse(full)
        path=pu.path or '/x'
        ext=os.path.splitext(path)[1].lower()
        if ext not in ('.js','.css','.json','.mjs'): continue
        if pu.netloc.endswith('synthetix.io') or host.endswith(pu.netloc) or pu.netloc in ('www.synthetix.io','exchange.synthetix.io','governance.synthetix.io'):
            safe=re.sub(r'[^A-Za-z0-9_.-]','_',pu.netloc)+'/'+re.sub(r'[^A-Za-z0-9_./-]','_',path.lstrip('/'))
        else:
            safe='ext/'+re.sub(r'[^A-Za-z0-9_.-]','_',pu.netloc)+'/'+re.sub(r'[^A-Za-z0-9_./-]','_',path.lstrip('/'))
        outp=f'{OUT}/{host}/assets/{safe}'
        dl(full, outp); n+=1
        if n>80: break
        if ext in ('.js','.mjs'):
            dl(full+'.map', outp+'.map')
PY
echo "### sourcemaps found"
find "$OUT" -name '*.map' -size +0c | head -30
echo "### dns DoH"
for n in exchange.synthetix.io www.exchange.synthetix.io governance.synthetix.io www.governance.synthetix.io synthetix.io www.synthetix.io app.synthetix.io api.synthetix.io docs.synthetix.io matrix.synthetix.io staking.synthetix.io; do
  for t in A CNAME TXT; do
    echo "-- $n $t"; curl -sS -m 15 -H 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=$n&type=$t" | head -c 600; echo
  done
done
echo "### crt.sh subdomains"
curl -sS -m 60 "https://crt.sh/?q=%25.synthetix.io&output=json" -o "$OUT/crt.json" -w 'crt code=%{http_code} size=%{size_download}\n' || true
echo "### DONE $(date -u +%FT%TZ)"
