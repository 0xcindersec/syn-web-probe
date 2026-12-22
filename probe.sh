#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT/fetch"
echo "### RPC PROBE START $(date -u +%FT%TZ)"
python3 - <<'PY' 2>&1 | tee "$OUT/fetch/rpc_summary.txt"
import json,urllib.request,time

ROT=[[0,36,3,41,18],[1,44,10,45,2],[62,6,43,15,61],[28,55,25,21,56],[27,20,39,8,14]]
RC=[0x0000000000000001,0x0000000000008082,0x800000000000808A,0x8000000080008000,0x000000000000808B,0x0000000080000001,0x8000000080008081,0x8000000000008009,0x000000000000008A,0x0000000000000088,0x0000000080008009,0x000000008000000A,0x000000008000808B,0x800000000000008B,0x8000000000008089,0x8000000000008003,0x8000000000008002,0x8000000000000080,0x000000000000800A,0x800000008000000A,0x8000000080008081,0x8000000000008080,0x0000000080000001,0x8000000080008008]
M=(1<<64)-1
def rol(x,n):
    n%=64
    return ((x<<n)|(x>>(64-n)))&M if n else x
def f(A):
    for rnd in range(24):
        C=[A[x][0]^A[x][1]^A[x][2]^A[x][3]^A[x][4] for x in range(5)]
        D=[C[(x-1)%5]^rol(C[(x+1)%5],1) for x in range(5)]
        for x in range(5):
            for y in range(5): A[x][y]^=D[x]
        B=[[0]*5 for _ in range(5)]
        for x in range(5):
            for y in range(5): B[y][(2*x+3*y)%5]=rol(A[x][y],ROT[x][y])
        for x in range(5):
            for y in range(5): A[x][y]=B[x][y]^((~B[(x+1)%5][y])&B[(x+2)%5][y])
        A[0][0]^=RC[rnd]
    return A
def keccak256(data):
    rate=136; data=bytearray(data); data.append(0x01)
    while len(data)%rate: data.append(0)
    data[-1]^=0x80
    A=[[0]*5 for _ in range(5)]
    for off in range(0,len(data),rate):
        blk=data[off:off+rate]
        for i in range(rate//8):
            A[i%5][i//5]^=int.from_bytes(blk[i*8:(i+1)*8],'little')
        f(A)
    return b''.join(A[i%5][i//5].to_bytes(8,'little') for i in range(4))
h=lambda s: keccak256(s.encode()).hex()

RPCS=['https://ethereum-rpc.publicnode.com','https://eth.llamarpc.com','https://eth.drpc.org','https://eth.merkle.io','https://rpc.mevblocker.io','https://eth-mainnet.public.blastapi.io','https://1rpc.io/eth','https://cloudflare-eth.com']
def _post(u,method,params,timeout=60):
    req=urllib.request.Request(u,data=json.dumps({'jsonrpc':'2.0','id':1,'method':method,'params':params}).encode(),headers={'content-type':'application/json','user-agent':'Mozilla/5.0'})
    with urllib.request.urlopen(req,timeout=timeout) as r:
        return json.load(r)
def rpc(method,params,timeout=60):
    last=None
    for u in RPCS:
        try:
            d=_post(u,method,params,timeout)
            if 'result' in d: return d['result']
            last=d.get('error')
        except Exception as e:
            last=str(e)[:200]
    raise RuntimeError(f'rpc fail {method}: {last}')
PROXY='0xD62595c3c23B690BAEE0935e107A209Cb1Dbd37B'
EV={'CollateralAdded(address)':'CollateralAdded','CollateralRemoved(address)':'CollateralRemoved','CollateralConfigUpdated(address,uint256,uint256,uint256,uint256)':'CollateralConfigUpdated','RoleGranted(bytes32,address,address)':'RoleGranted','RoleRevoked(bytes32,address,address)':'RoleRevoked','RoleAdminChanged(bytes32,bytes32,bytes32)':'RoleAdminChanged','Upgraded(address)':'Upgraded','AssetDeposited(address,address,address,uint256,uint256)':'AssetDeposited'}
T2N={h(k):v for k,v in EV.items()}
latest=int(rpc('eth_blockNumber',[]),16)
print('latest_block',latest)
# creation block binary search via eth_getCode
lo,hi=0,latest
def has_code(b):
    return rpc('eth_getCode',[PROXY,hex(b)]) not in ('0x','0x0')
if not has_code(latest): print('WARN no code at latest')
while lo<hi:
    mid=(lo+hi)//2
    if has_code(mid): hi=mid
    else: lo=mid+1
created=lo
print('creation_block',created)
# logs: try endpoints for max range, then fetch all
topics=list(T2N.keys())
def try_logs(u,fb,tb):
    try:
        d=_post(u,'eth_getLogs',[{'address':PROXY,'fromBlock':hex(fb),'toBlock':hex(tb),'topics':[topics]}],timeout=60)
        if 'result' in d: return d['result']
        return ('ERR', str(d.get('error'))[:120])
    except Exception as ex:
        return ('ERR', str(ex)[:120])
best=None
for u in RPCS:
    for rng in (100000,50000,20000,5000,800):
        r=try_logs(u,created,min(latest,created+rng-1))
        if not (isinstance(r,tuple) and r and r[0]=='ERR'):
            best=(u,rng); print('RPC OK',u,'range',rng,'firstlogs',len(r)); break
    if best: break
if not best: best=(RPCS[0],800)
u0,step=best
if step>=50000: step=100000 if step>=100000 else 50000
print('using',u0,'chunk',step)
all_logs=[]
b=created
fails=0
while b<=latest:
    e=min(latest,b+step-1)
    r=try_logs(u0,b,e)
    if isinstance(r,tuple) and r and r[0]=='ERR':
        # rotate endpoint / shrink
        ok=False
        for u2 in RPCS:
            for st2 in (step//2, 10000, 2000, 800):
                if st2<=0: continue
                e2=min(latest,b+st2-1)
                r2=try_logs(u2,b,e2)
                if not (isinstance(r2,tuple) and r2 and r2[0]=='ERR'):
                    all_logs+=r2; b=e2+1; ok=True; break
            if ok: break
        if not ok:
            fails+=1; b=e+1
            if fails>20: print('too many fails, abort'); break
    else:
        all_logs+=r; b=e+1
    time.sleep(0.05)
print('logs_total',len(all_logs))
out={'latest':latest,'creation_block':created,'logs':[],'isCollateralSupported':{},'role_getters':{}}
# role getter calls
def ethcall(data):
    return rpc('eth_call',[{'to':PROXY,'data':data},'latest'])
role_names=['OWNER_ROLE','MANAGER_ROLE','GUARDIAN_ROLE','WATCHER_ROLE','TELLER_ROLE','RELAYER_ROLE','AUTHORIZED_TRADER_ROLE','DEFAULT_ADMIN_ROLE']
role_hash_to_name={'0x'+'00'*32:'DEFAULT_ADMIN_ROLE'}
for rn in role_names:
    try:
        r=ethcall('0x'+h(rn+'()')[:8])
        val='0x'+r[-64:]
        role_hash_to_name[val]=rn
        out['role_getters'][rn]=val
    except Exception as ex:
        out['role_getters'][rn]='ERR '+str(ex)[:100]
print('role_getters:',json.dumps(out['role_getters'],indent=0))
# decode logs
granted={}; revoked={}; cols=[]; colcfg=[]; removed=[]; upgraded=[]; deposited=0
for L in all_logs:
    t0=L['topics'][0].lower(); name=T2N.get(t0,'?')
    rec={'block':int(L['blockNumber'],16),'tx':L['transactionHash'],'event':name,'topics':L['topics'],'data':L['data']}
    out['logs'].append(rec)
    if name=='RoleGranted':
        role=L['topics'][1].lower(); acct='0x'+L['topics'][2][-40:].lower(); sender='0x'+L['topics'][3][-40:].lower() if len(L['topics'])>3 else ''
        granted[(role,acct)]=(rec['block'],sender)
    elif name=='RoleRevoked':
        role=L['topics'][1].lower(); acct='0x'+L['topics'][2][-40:].lower()
        revoked[(role,acct)]=rec['block']
    elif name in ('CollateralAdded','CollateralRemoved'):
        tok='0x'+L['topics'][1][-40:].lower()
        (cols if name=='CollateralAdded' else removed).append(tok)
    elif name=='CollateralConfigUpdated':
        tok='0x'+L['topics'][1][-40:].lower()
        data=L['data'][2:]
        vals=[int(data[i:i+64],16) for i in range(0,min(len(data),320),64)]
        colcfg.append((tok,rec['block'],vals))
    elif name=='Upgraded':
        upgraded.append(('0x'+L['topics'][1][-40:].lower(),rec['block']))
    elif name=='AssetDeposited':
        deposited+=1
print('\n== ROLE GRANTS (net, resolving names) ==')
net={}
for (role,acct),(blk,sender) in granted.items():
    if (role,acct) in revoked: continue
    net.setdefault(role,[]).append((acct,blk,sender))
for role,accs in net.items():
    print('ROLE',role,role_hash_to_name.get(role,'UNKNOWN_NAME'),'count',len(accs))
    for a,blk,snd in accs: print('   ',a,'granted_block',blk,'sender',snd)
print('revoked_pairs',len(revoked),'granted_pairs',len(granted),'net_pairs',sum(len(v) for v in net.values()))
print('\n== COLLATERAL ==')
print('CollateralAdded events:',len(cols),'unique:',sorted(set(cols)))
print('CollateralRemoved events:',len(removed),'unique:',sorted(set(removed)))
for tok,blk,vals in colcfg: print(' config',tok,'block',blk,'vals',vals)
print('upgrades:',upgraded)
print('AssetDeposited logs:',deposited)
# isCollateralSupported for 6 tokens + all seen tokens
tokens={'WETH':'0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2','USDC':'0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48','DAI':'0x6B175474E89094C44Da98b954EedeAC495271d0F','SNX':'0xC011a73ee8576Fb46F5E1c5751cA3B9Fe0af2a6F','sUSDe':'0x9D39A5DE30e57443BfF2A8307A4256c8797A3497','wstETH':'0x7f39C581F595B53c5cb19bD0b3f8dA6c935E2Ca0'}
extra={}
for t in sorted(set(cols)): extra['COL_'+t]=t
tokens.update(extra)
print('\n== isCollateralSupported ==')
sel='0x'+h('isCollateralSupported(address)')[:8]
for name,tok in tokens.items():
    data=sel+tok.lower().replace('0x','').rjust(64,'0')
    try:
        r=ethcall(data); val=int(r,16)!=0 if r and r!='0x' else None
    except Exception as ex:
        val='ERR '+str(ex)[:80]
    out['isCollateralSupported'][name+' '+tok]=val
    print(' ',name,tok,'->',val)
json.dump(out,open('/tmp/out/fetch/rpc_results.json','w'),indent=1)
print('### DONE')
PY
echo "### RPC PROBE END $(date -u +%FT%TZ)"
