import {cpSync,readFileSync,writeFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import assert from 'node:assert/strict';
const all=new Map();
for(const folder of ['first','second']){
  cpSync(folder,'_out',{recursive:true});
  for(const row of JSON.parse(readFileSync(folder+'/compile.json','utf8')))all.set(row.exe,row);
}
assert.equal(all.size,92);
const j8=all.get('oils-j8-libc-test');
assert.equal(j8.sha256,'c1ded27ee738ed2c4ccbf98e49074d38d09dfc5f7b679c80c911568c1cc48150');
assert.equal(j8.expected,'6 passed, 0 failed');
j8.expected='Pass: 6, fail: 0, skip: 0.';
writeFileSync('_out/compile.json',JSON.stringify([...all.values()],null,2)+'\n');
execFileSync(process.execPath,['windows/components.mjs','test'],{stdio:'inherit'});
