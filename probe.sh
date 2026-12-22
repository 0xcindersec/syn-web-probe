#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT/subs" "$OUT/dns" "$OUT/api"
echo "### START $(date -u +%FT%TZ)"
cp /tmp/crt.json "$OUT/" 2>/dev/null || true
python3 - <<'PY'
import json,subprocess,os,concurrent.futures,urllib.parse
OUT='/tmp/out'
# subdomain list embedded (from crt.json probe1)
names="""420.synthetix.io alpha-exchange.synthetix.io alpha.mintr.synthetix.io ambassador.synthetix.io ambassadors-blog.synthetix.io analytics.synthetix.io api.synthetix.io api.test.synthetix.io argocd.synthetix.io armada.synthetix.io assets.synthetix.io base-rebates.synthetix.io beta.mintr.synthetix.io blog.synthetix.io contracts.synthetix.io council.synthetix.io dashboard.synthetix.io delegate.synthetix.io delegatr.synthetix.io dev.api.book.synthetix.io dev.mintr.synthetix.io dev.staking.synthetix.io dev.stats.synthetix.io dev.watcher.synthetix.io dev.ws.book.synthetix.io developer.synthetix.io developers.synthetix.io dispersed-staking.synthetix.io docs.synthetix.io erc7412.synthetix.io eth-archive-eu.synthetix.io eth-full-eu-2.synthetix.io eth-full-eu.synthetix.io ethnode.synthetix.io exchange.synthetix.io feedback.synthetix.io fleek.synthetix.io gdao.synthetix.io gitlab.synthetix.io gov.synthetix.io governance.synthetix.io grafana.synthetix.io grants-perps.synthetix.io grants.synthetix.io help.synthetix.io ipfs.synthetix.io kwenta-migration.synthetix.io l2-dev.mintr.synthetix.io l2.mintr.synthetix.io leaderboard.synthetix.io legacy-liquidity.synthetix.io legacy-staking.synthetix.io let-me-in.synthetix.io leverage.synthetix.io lilstaging.mintr.synthetix.io liquidity.grants.synthetix.io liquidity.synthetix.io loans.synthetix.io matrix.synthetix.io metabase.synthetix.io mintr.synthetix.io mm.synthetix.io modular-exchange.synthetix.io monitoring.synthetix.io nft.synthetix.io node.synthetix.io oracle-manager.synthetix.io papi.synthetix.io pr.synthetix.io predeposit.synthetix.io private.synthetix.io privmx.synthetix.io rad.synthetix.io radicle.synthetix.io research.synthetix.io shop.synthetix.io sips.synthetix.io snaxchain-testnet-explorer.synthetix.io snaxchain-testnet.synthetix.io stage.mintr.synthetix.io staging.dashboard.synthetix.io staging.governance.synthetix.io staging.mintr.synthetix.io staging.staking.synthetix.io staging.stats.synthetix.io staging.synthetix.io staging.v1.mintr.synthetix.io staking.synthetix.io stats.synthetix.io status.synthetix.io support.synthetix.io susd.synthetix.io synthetix.io synthetixjs.synthetix.io tlx-migration.synthetix.io tokenvest.synthetix.io tools.synthetix.io us-west.ethnode.synthetix.io us-west.rpc.synthetix.io us-west.ws.rpc.synthetix.io v1.mintr.synthetix.io v3.synthetix.io vaults.synthetix.io watcher.synthetix.io wrappers.synthetix.io ws.ethnode.synthetix.io www.api.synthetix.io www.eth-archive-eu.synthetix.io www.eth-full-eu-2.synthetix.io www.eth-full-eu.synthetix.io www.ethnode.synthetix.io www.feedback.synthetix.io www.governance.synthetix.io www.grafana.synthetix.io www.ipfs.synthetix.io www.privmx.synthetix.io www.rad.synthetix.io www.radicle.synthetix.io www.ws.ethnode.synthetix.io www.synthetix.io""".split()
def doh(name):
    res={}
    for t in ('A','CNAME','TXT'):
        try:
            r=subprocess.run(['curl','-sS','-m','12','-H','accept: application/dns-json',f'https://cloudflare-dns.com/dns-query?name={name}&type={t}'],capture_output=True,text=True)
            res[t]=json.loads(r.stdout)
        except Exception as e:
            res[t]={'err':str(e)}
    return name,res
with concurrent.futures.ThreadPoolExecutor(max_workers=10) as ex:
    for name,res in ex.map(doh,names):
        json.dump(res,open(f'{OUT}/dns/{name}.json','w'))
print('dns done')
def http(name):
    try:
        r=subprocess.run(['curl','-sS','-m','15','-L','--compressed','-D',f'{OUT}/subs/{name}.hdr','-o',f'{OUT}/subs/{name}.body','-w','%{http_code} %{url_effective} %{content_type} %{size_download}',f'https://{name}/'],capture_output=True,text=True)
        return name,r.stdout.strip(),r.stderr.strip()[:100]
    except Exception as e:
        return name,'ERR',str(e)[:100]
with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
    for name,out,err in ex.map(http,names):
        open(f'{OUT}/subs/{name}.status','w').write(out+' | '+err+'\n')
print('http done')
PY
echo "### twitter auth progression"
i=0
B=https://exchange.synthetix.io
for q in "address=0x0000000000000000000000000000000000000000" "address=0x0000000000000000000000000000000000000000&nonce=1" "address=0x0000000000000000000000000000000000000000&nonce=1&redirect_uri=https%3A%2F%2Fexample.org%2Fcb" "address=0x0000000000000000000000000000000000000000&nonce=1&signature_r=0x01&signature_s=0x01&signature_v=27&expires_after=9999999999&redirect_uri=https%3A%2F%2Fexample.org%2Fcb"; do
  i=$((i+1)); echo "-- q$i: $q"; curl -sS -m 20 -D "$OUT/api/tw$i.hdr" -o "$OUT/api/tw$i.body" -w 'code=%{http_code} redir=%{redirect_url}\n' "$B/api/twitter/auth?$q"; head -c 400 "$OUT/api/tw$i.body"; echo
done
echo "### share-card param probes"
for s in "imageId=https%3A%2F%2Fexample.org%2Fx.png" "timestamp=notadate" "leverage=999999999" "variant=desktop"; do
  echo "-- $s"; curl -sS -m 20 -o /dev/null -w 'code=%{http_code} size=%{size_download} ctype=%{content_type} time=%{time_total}\n' "$B/api/share-card?symbol=BTC-USDT&side=long&leverage=10&pnlPercent=5&entryPrice=1&priceValue=2&isPositive=true&variant=mobile&timestamp=2026-01-01&$s"
done
echo "### DONE $(date -u +%FT%TZ)"
