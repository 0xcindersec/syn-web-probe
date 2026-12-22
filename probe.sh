#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT/fetch"
F="$OUT/fetch"
echo "### SC SOURCE FETCH START $(date -u +%FT%TZ)"
ADDRS="0xD62595c3c23B690BAEE0935e107A209Cb1Dbd37B 0x45F91031b33Da2585932c8f1cdFF0faa6cD329ae 0x99E61877aF9Bc6805BCc3813F655D94Ed5f3782A 0xff6611190b48Cc920EF3c5DCbD356bF2C20D731F 0xf06e7b50a214d8437221baadd04e0878f232db5e 0xD62595c3c23B690baee0935e107a209cb1dbd37b 0x45F91031b33Da2585932c8f1cdFF0faa6cD329ae 0x99E61877aF9Bc6805BCc3813F655D94Ed5f3782A"
for a in $ADDRS; do
  d="$F/$a"; mkdir -p "$d"
  low=$(echo "$a" | tr 'A-F' 'a-f')
  echo "### $a"
  # Sourcify repo (checksummed) and lower
  for base in "https://repo.sourcify.dev/contracts/full_match/1/$a" "https://repo.sourcify.dev/contracts/partial_match/1/$a" "https://repo.sourcify.dev/contracts/full_match/1/$low" "https://repo.sourcify.dev/contracts/partial_match/1/$low"; do
    tag=$(echo "$base" | sed 's#https://repo.sourcify.dev/contracts/##; s#/#_#g')
    curl -sS -m 40 -D "$d/$tag.hdr" -o "$d/$tag.body" -w "$tag code=%{http_code} size=%{size_download} ctype=%{content_type}\n" "$base/metadata.json" || true
    curl -sS -m 30 -D "$d/$tag.listing.hdr" -o "$d/$tag.listing" -w "$tag.listing code=%{http_code} size=%{size_download}\n" "$base/" || true
  done
  # Sourcify API v2
  curl -sS -m 40 -D "$d/sourcify_v2.hdr" -o "$d/sourcify_v2.body" -w "sourcify_v2 code=%{http_code} size=%{size_download}\n" "https://sourcify.dev/server/v2/contract/1/$a?fields=all" || true
  curl -sS -m 40 -D "$d/sourcify_v2_files.hdr" -o "$d/sourcify_v2_files.body" -w "sourcify_v2_files code=%{http_code} size=%{size_download}\n" "https://sourcify.dev/server/v2/contract/1/$a?fields=sources,compilation" || true
  # Blockscout
  curl -sS -m 40 -D "$d/blockscout.hdr" -o "$d/blockscout.body" -w "blockscout code=%{http_code} size=%{size_download}\n" "https://eth.blockscout.com/api/v2/smart-contracts/$a" || true
  # Etherscan v1/v2 + html
  curl -sS -m 40 -D "$d/etherscan_v1.hdr" -o "$d/etherscan_v1.body" -w "etherscan_v1 code=%{http_code} size=%{size_download}\n" "https://api.etherscan.io/api?module=contract&action=getsourcecode&address=$a" || true
  curl -sS -m 40 -D "$d/etherscan_v2.hdr" -o "$d/etherscan_v2.body" -w "etherscan_v2 code=%{http_code} size=%{size_download}\n" "https://api.etherscan.io/v2/api?chainid=1&module=contract&action=getsourcecode&address=$a" || true
  curl -sS -m 40 -L -A 'Mozilla/5.0' -D "$d/etherscan_html.hdr" -o "$d/etherscan_html.body" -w "etherscan_html code=%{http_code} size=%{size_download}\n" "https://etherscan.io/address/$a#code" || true
  # Routescan etherscan-compatible
  curl -sS -m 40 -D "$d/routescan.hdr" -o "$d/routescan.body" -w "routescan code=%{http_code} size=%{size_download}\n" "https://api.routescan.io/v2/network/mainnet/evm/1/etherscan/api?module=contract&action=getsourcecode&address=$a" || true
done
echo "### summary of non-404"
for f in $(find "$F" -name '*.hdr' | sort); do c=$(head -1 "$f" | tr -d '\r'); b="${f%.hdr}.body"; s=$(wc -c < "$b" 2>/dev/null || echo 0); echo "$c | $s | ${f#$F/}"; done | head -120
echo "### SC SOURCE FETCH DONE $(date -u +%FT%TZ)"
