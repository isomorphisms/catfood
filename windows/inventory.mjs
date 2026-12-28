import {execFileSync} from 'node:child_process';
import {mkdirSync,readFileSync,writeFileSync,existsSync} from 'node:fs';
import {resolve, join} from 'node:path';
import assert from 'node:assert/strict';

const rows = readFileSync('windows/sources.tsv','utf8').trim().split(/\r?\n/).slice(1).map(l=>l.split('\t'));
const inventory = readFileSync('tools.tsv','utf8').split(/\r?\n/).filter(l=>l && !l.startsWith('#')).map(l=>l.split(/\s+/));
inventory.unshift(['grease','https://github.com/dilapidated-shed/grease.git','grease','recursive']);
assert.equal(rows.length,inventory.length);
assert.equal(new Set(rows.map(r=>r[0])).size,rows.length);
assert.ok(readFileSync('bootstrap.sh','utf8').includes('grease_branch=grease'));
const transfers = new Map([['dilapidated-shed/Idric','isomorphisms/Idric'],['dilapidated-shed/ib','isomorphisms/ib'],['isomorphisms/billiard','isomorphismes/billiard']]);
mkdirSync('_inventory');
let report='product\tcommit\tstate\tentry_points\n';
for(const [name,repo,branch,sha,mode] of rows) {
  const record=inventory.find(r=>r[0]===name);
  const upstream=record[1].slice(19,-4);
  assert.deepEqual([repo,branch,mode],[transfers.get(upstream)||upstream,record[2],record[3]]);
  assert.match(sha,/^[0-9a-f]{40}$/);
  const folder=resolve('_sources',name);
  const prefix=join('_inventory',name);
  try {
    const invoke=(cmd,args)=>execFileSync(cmd,args,{encoding:'utf8',timeout:210000,maxBuffer:16*1024*1024,env:{...process.env,CATFOOD_TARGET:'container',GIT_TERMINAL_PROMPT:'0'}});
    mkdirSync(resolve('_sources'),{recursive:true});
    if(name==='grease'){
      invoke('git',['init','-q',folder]);
      invoke('git',['-C',folder,'fetch','--depth=1','--no-tags','https://github.com/'+repo+'.git',sha]);
      invoke('git',['-C',folder,'checkout','--detach',sha]);
      invoke('git',['-C',folder,'submodule','update','--init','--recursive','--depth','1']);
    } else {
      const material=invoke('./catfood',['acquire',name,sha,folder,'workbench']);
      writeFileSync(prefix+'.tsv',material);
    }
    const actual=invoke('git',['-C',folder,'rev-parse','HEAD']).trim();
    assert.equal(actual,sha);
    const paths=invoke('git',['-C',folder,'ls-files']).trim().split('\n');
    const entries=paths.filter(p=>p.split('/').length<=4&&/(^|\/)([Mm]akefile[^/]*|CMakeLists\.txt|Cargo\.toml|go\.mod|package\.json|pyproject\.toml|configure|build[^/]*\.(?:sh|cmd|ps1|bat|grease)|[^/]*\.(sln|vcxproj|ipkg|cabal|nimble|csproj)|[Ww]in(?:32|64|dows)[^/]*|[^/]*\.(bat|cmd|ps1)|(?:index|app)\.html|main\.(?:c|cpp|d|rs|go|idr))$/.test(p));
    const top=paths.filter(p=>p.split('/').length<=2&&/\.(?:c|h|idr|go|rs|d|mjs|pi|grease|nim|sh)$/.test(p));
    writeFileSync(prefix+'.txt',[...new Set([...entries,...top])].join('\n')+'\n');
    console.log('SOURCE',name,sha,JSON.stringify(entries.slice(0,45)),JSON.stringify(top.slice(0,12)));
    report+=[name,sha,'ACQUIRED',entries.length].join('\t')+'\n';
  } catch(e) {
    console.error('ACQUISITION FAILED',name,String(e.message).slice(-850));
    report+=[name,sha,'FAILED','-'].join('\t')+'\n';process.exitCode=1;
  }
  writeFileSync('_inventory/status.tsv',report);
}
