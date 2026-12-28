'use strict';
const {spawnSync}=require('node:child_process');
const {join}=require('node:path');
const {existsSync,mkdtempSync,readFileSync,rmSync,writeFileSync}=require('node:fs');
const {tmpdir}=require('node:os');
const assert=require('node:assert/strict');
const root=__dirname,work=mkdtempSync(join(tmpdir(),'Cat Food '));
let pass=0,fail=0;
function test(label,path,args,pattern,verify){
  try {
    const exe=join(root,path);
    const result=spawnSync(exe,args,{cwd:work,timeout:45000,encoding:'utf8',windowsHide:true});
    if(result.error)throw result.error;
    assert.equal(result.status,0,result.stderr||label+' status '+result.status);
    assert.match(result.stdout+result.stderr,pattern);
    if(verify)verify();
    console.log('PASS  '+label);pass++;
  }catch(e){console.error('FAIL  '+label+'  '+e.message.slice(0,260));fail++}
}
try{
  const node='languages/node/node.exe',py='python/ithon/runtime/python.exe';
  test('Fieldmouse 6 * 7',node,[join(root,'languages/fieldmouse/fieldmouse.cjs'),'-e','var x = 6 * 7; console.log(x);'],/^42\s*$/);
  test('ICKY parser v3',node,[join(root,'languages/icky-pr4/icky-parser.cjs'),'--identity-v3'],/ICKY-LOCATED\s+3/);
  test('Idric-Net offline SMS',node,[join(root,'languages/idric-net/idric-net-sms-tests.cjs')],/fake transport returns a receipt/);
  test('Lua arithmetic','lua/lua.exe',['-e','print(6*7)'],/^42\s*$/);
  test('Ithon',py,['-B','-X','utf8',join(root,'python/ithon/ithon_host.py'),join(root,'python/ithon/examples/optiplex.pi')],/^24\s*$/);
  test('Signed gaps',py,['-B','-X','utf8',join(root,'python/ithon/ithon_host.py'),join(root,'python/computer-science/signed-gaps/check_signed_gaps.pi')],/PASS signed gaps/);
  test('IRK to R',py,['-B','-X','utf8',join(root,'python/irk/irk.py'),join(root,'python/irk/examples/downsize_image.irk'),'-o','out.R'],/Image/i,()=>assert.deepEqual(readFileSync(join(work,'out.R')),readFileSync(join(root,'python/irk/downsize.R'))));
  test('Internet Archive version',py,['-B','-X','utf8','-m','internetarchive.cli.ia','--version'],/1\.8\.2/);
  writeFileSync(join(work,'in.csv'),'a,b\n1,2\n');
  test('CSV column',py,['-B','-X','utf8','-m','csvkit.utilities.csvcut','-c','b','in.csv'],/^b\r?\n2\s*$/);
  test('Miller CSV projection','apps/miller/mlr.exe',['--csv','cut','-f','b','in.csv'],/^b\r?\n2\s*$/);
  test('jq sum','apps/jq/jq.exe',['-n','[2,3,4]|add'],/^9\s*$/);
  test('Kleinian 160 x 160 PNG','apps/kleinian-groups/kleinian-cli.exe',['160','160','2','0','2','0','8','out.png'],/[\s\S]*/,()=>{
    const b=readFileSync(join(work,'out.png'));assert.equal(b.subarray(0,8).toString('hex'),'89504e470d0a1a0a');
    assert.equal(b.readUInt32BE(16),160);assert.equal(b.readUInt32BE(20),160);
  });
  for(const [title,path,args,pattern] of [
    ['ICK syntax','ick-glyphs.exe',[],/[\s\S]*/],
    ['MicroPython','micropython.exe',['-c','print(6*7)'],/^42\s*$/],
    ['MuJS','mujs.exe',['check.js'],/^42\s*$/],
    ['Billiard','billiard/billiard-test.exe',[],/PASS/],
    ['Hopf','hopf_fibration/hopf-math-test.exe',[],/hopf_math_test: ok/]
  ]){
    if(!existsSync(join(root,'native',path)))continue;
    if(title==='MuJS')writeFileSync(join(work,'check.js'),'print(6 * 7);\n');
    test(title,'native/'+path,args,pattern);
  }
} finally { rmSync(work,{force:true,recursive:true}) }
console.log(pass+' passed, '+fail+' failed. No network requests were made by these checks.');
process.exitCode=fail?1:0;
