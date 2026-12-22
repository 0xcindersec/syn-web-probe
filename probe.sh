#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT"
B=https://exchange.synthetix.io
D="$OUT/exchange"; mkdir -p "$D/assets"
echo "### START $(date -u +%FT%TZ)"
dl() { curl -sS -m 40 --compressed -D "$2.hdr" -o "$2" -w "%{http_code} %{size_download} $1\n" "$1" 2>&1; }
python3 - <<'PY'
import re,os,subprocess
OUT='/tmp/out/exchange'; B='https://exchange.synthetix.io/'
seen=set()
def dl(rel):
    if rel in seen: return
    seen.add(rel)
    path=os.path.join(OUT,'assets',rel.replace('/','_'))
    r=subprocess.run(['curl','-sS','-m','40','--compressed','-D',path+'.hdr','-o',path,'-w','%{http_code} %{size_download}',B+'assets/'+rel],capture_output=True,text=True)
    print(rel, r.stdout.strip(), r.stderr.strip()[:80])
    try: data=open(path,errors='ignore').read()
    except: return
    for m in re.findall(r'assets/([A-Za-z0-9_.-]+\.(?:js|css))', data):
        if m not in seen: dl(m)
seed=os.environ.get('SEED','')
r=subprocess.run(['curl','-sS','-m','30',B+'assets/index-CtULfiAR.js'],capture_output=True,text=True)
data=r.stdout
for m in re.findall(r'assets/([A-Za-z0-9_.-]+\.(?:js|css))', data): dl(m)
print('total assets',len(seen))
PY
echo "### routes"
for p in /account /markets /portfolio /trade /leaderboard /api /api/health /api/handoff /api/session /api/auth /api/me /api/config /.env /config.json /version.json; do
  echo "-- $p"; curl -sS -m 20 -D "$D/route$(echo $p|tr '/' '_').hdr" -o "$D/route$(echo $p|tr '/' '_')" -w 'code=%{http_code} size=%{size_download} ctype=%{content_type}\n' "$B$p"
done
echo "### governance assets"
mkdir -p "$OUT/governance"
for f in main.js main.js.map manifest.json; do curl -sS -m 40 -D "$OUT/governance/$f.hdr" -o "$OUT/governance/$f" -w "gov $f %{http_code} %{size_download}\n" "https://governance.synthetix.io/$f"; done
echo "### synthetix.io sitemap + routes"
mkdir -p "$OUT/marketing"
for p in sitemap-index.xml sitemap-0.xml /; do curl -sS -m 30 -D "$OUT/marketing/$(echo $p | tr '/' '_').hdr" -o "$OUT/marketing/$(echo $p | tr '/' '_')" -w "mkt $p %{http_code} %{size_download}\n" "https://synthetix.io$p"; done
echo "### DONE $(date -u +%FT%TZ)"
