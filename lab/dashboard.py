import sys,json,time,secrets,base64,os,urllib.request as req,urllib.parse as parse
from pathlib import Path
from playwright.sync_api import sync_playwright
stage=sys.argv[1]
g='http://127.0.0.1:3000'
p='http://127.0.0.1:9090/api/v1/'
cfg=json.loads((Path(__file__).parent/'monitoring/dashboard.json').read_text())
root=Path(os.environ['RUNNER_TEMP'])
out=Path(os.environ['GITHUB_WORKSPACE'])/'evidence'
out.mkdir(exist_ok=True)
def http(url,body=None,pw=None,method=None):
 h={'Content-Type':'application/json'}
 if pw:h['Authorization']='Basic '+base64.b64encode(('admin:'+pw).encode()).decode()
 with req.urlopen(req.Request(url,json.dumps(body).encode() if body else None,h,method=method),timeout=15) as r:
  return json.load(r)
def until(url):
 for i in range(60):
  try:return http(url)
  except Exception:time.sleep(2)
 raise RuntimeError(url)
def query(q):
 return http(p+'query?'+parse.urlencode({'query':q}))['data']['result']
until(g+'/api/health')
until(p+'targets')
pwfile=root/'grafana-password'
if not pwfile.exists():
 pw=secrets.token_urlsafe(27)
 http(g+'/api/user/password',dict(oldPassword='admin',newPassword=pw,confirmNew=pw),'admin','PUT')
 pwfile.write_text(pw)
 print('Grafana password rotated')
 http(g+'/api/dashboards/db',dict(dashboard=cfg,overwrite=True),pw)
pw=pwfile.read_text()
doc=http(g+'/api/dashboards/uid/'+cfg['uid'],pw=pw)
(out/'dashboard.json').write_text(json.dumps(doc['dashboard'],ensure_ascii=False,indent=2))
print(stage,doc['dashboard']['title'],len(doc['dashboard']['panels']),'panels')
for x in http(p+'targets')['data']['activeTargets']:
 print(x['labels']['job'],x['health'],x['lastError'])
print('UP',[(s['metric']['job'],s['value'][1]) for s in query('up')])
for panel in cfg['panels']:
 if panel['title']=='Targets':continue
 data=query(panel['targets'][0]['expr'])
 print(panel['title'],[(v['metric'].get('name',v['metric'].get('pod','VM')),round(float(v['value'][1]),3)) for v in data if v['metric'].get('name','monitoring-demo')=='monitoring-demo'])
if stage=='restart':
 print('Historical samples',query('min_over_time(up{job="node"}[15m])'))
if stage in ['before','after','restored','restart']:
 with sync_playwright() as pl:
  b=pl.chromium.launch(channel='chrome',headless=True)
  c=b.new_context(viewport={'width':1800,'height':1320})
  login=c.request.post(g+'/login',data={'user':'admin','password':pw})
  assert login.ok
  page=c.new_page()
  page.goto(g+doc['meta']['url']+'?from=now-15m&to=now&kiosk&theme=light')
  page.wait_for_timeout(12000)
  page.screenshot(path=str(out/(stage+'.png')))
  print(page.locator('body').inner_text()[:250])
  b.close()
