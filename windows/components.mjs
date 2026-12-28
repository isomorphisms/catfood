import {spawnSync,execFileSync} from 'node:child_process';
import {resolve,join,basename} from 'node:path';
import {cpSync,readFileSync,writeFileSync,mkdirSync,readdirSync,existsSync,statSync} from 'node:fs';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';

const root=process.cwd(),out=resolve('_out'),target='x86_64-w64-mingw32';
const pins=readFileSync('windows/sources.tsv','utf8').trim().split(/\r?\n/).slice(1).map(l=>l.split('\t'));
const all=JSON.parse(readFileSync('windows/cases.json','utf8'));
const cases=process.env.CATFOOD_RECHECK?all.filter(c=>process.env.CATFOOD_RECHECK.split(',').includes(c.exe)):all;
assert.equal(new Set(cases.map(c=>c.exe)).size,cases.length);
const hash=p=>createHash('sha256').update(readFileSync(p)).digest('hex');
const save=(p,o)=>writeFileSync(join(out,p),JSON.stringify(o,null,2)+'\n');
const run=(cmd,args,cwd=root)=>execFileSync(cmd,args,{cwd,encoding:'utf8',timeout:200000,maxBuffer:16*1024*1024,stdio:['ignore','pipe','pipe']});
const git=(cwd,...args)=>run('git',args,cwd).trim();
const source=name=>{
  const [,repo,,sha]=pins.find(r=>r[0]===name);
  assert.match(sha,/^[a-f0-9]{40}$/);assert.match(repo,/^[\w.-]+\/[\w.-]+$/);
  const src=resolve('_sources',name);mkdirSync(src,{recursive:true});
  git(src,'init','-q');git(src,'config','core.autocrlf','false');
  git(src,'fetch','--no-tags','--depth=1','https://github.com/'+repo+'.git',sha);
  git(src,'checkout','--detach',sha);assert.equal(git(src,'rev-parse','HEAD'),sha);
  const product=join(out,name);
  mkdirSync(product,{recursive:true});
  for(const f of readdirSync(src).filter(n=>/^(license|copying|notice)([-.].+)?$/i.test(n)&&statSync(join(src,n)).isFile()))
    cpSync(join(src,f),join(product,f));
  if(name==='sent.idr')cpSync(join(src,'config.def.h'),join(src,'config.h'));
  return src;
};
const error=e=>String(e.stderr||e.message).trim().slice(-2500);
const report=[];
function compile(){
  const [cc,...flags]=process.argv.slice(3);
  assert.equal(cc,resolve('_stage','bin',target+'-gcc'));
  assert.equal(run(cc,['-dumpmachine']).trim(),target);
  const dir=resolve('_out','smoke');mkdirSync(dir,{recursive:true});
  for(const name of new Set(cases.map(c=>c.name).concat(!process.env.CATFOOD_RECHECK||process.env.CATFOOD_RECHECK.split(',').includes('libssh2')?['issh']:[]))){
    let src;
    try { src=source(name); }
    catch(e){report.push({name,state:'source error',reason:error(e)});console.error('SOURCE',name,error(e));continue}
    for(const c of cases.filter(r=>r.name===name)){
      const {exe,args}=c;
      const file=join(out,name,exe+'.exe');
      try {
        if(c.patch)git(src,'apply',resolve('windows',c.patch));
        run(cc,[...flags,'-Wl,--stack,33554432',...args,'-o',file],src);
        assert.match(run(target+'-objdump',['-f',file]),/file format pei-x86-64/);
        const imports=[...run(target+'-objdump',['-p',file]).matchAll(/DLL Name:\s+(\S+)/g)].map(m=>m[1]);
        report.push({...c,state:'built',sha256:hash(file),imports});
        console.log('BUILT',name,exe,imports.join(' '));
      }catch(e){report.push({...c,state:'compile error',reason:error(e)});console.error('COMPILE',name,exe,error(e).slice(0,450))}
    }
    if(name==='issh'){
      try{
        const build=resolve('_ssh2'),dest=join(out,'issh','sdk');
        run('cmake',['-S',src,'-B',build,'-DCMAKE_SYSTEM_NAME=Windows','-DCMAKE_C_COMPILER='+cc,'-DCMAKE_C_FLAGS='+flags.join(' '),'-DCRYPTO_BACKEND=WinCNG','-DBUILD_EXAMPLES=OFF','-DBUILD_TESTING=OFF','-DBUILD_SHARED_LIBS=ON','-DBUILD_STATIC_LIBS=ON','-DCMAKE_BUILD_TYPE=Release','-DCMAKE_INSTALL_PREFIX='+dest]);
        run('cmake',['--build',build,'--parallel','3','--target','install']);
        const dll=readdirSync(dest,{recursive:true}).find(p=>p.endsWith('.dll'));assert.ok(dll);
        const file=join(dest,dll);assert.match(run(target+'-objdump',['-f',file]),/pei-x86-64/);
        report.push({name,exe:'libssh2',state:'sdk',sha256:hash(file),dll});
      }catch(e){report.push({name,exe:'libssh2',state:'compile error',reason:error(e)});console.error('SDK',error(e))}
    }
    for(const p of ({'learn-toki-pona':['quizzes.txt'],ib:['tests/fixtures/ib-html/example.prepaint'],'ai-ci':['android-signing/tests/cases.tsv','android-signing/identities.tsv','incidents/2026-10-holomorphic-generated-test-proxy','c-source/tests/good.c','stage-verdict/tests','tests/semantic-oracles/meta-corpus/dispositions.tsv','ike/tests/fixtures/good.tsv','followers/jobs','followers/receipts','equality/tests/ragged-signal.txt']}[name]||[])){
      if(existsSync(join(src,p)))cpSync(join(src,p),join(dir,name,p),{recursive:true,dereference:true});
    }
    save('compile.json',report);
  }
  save('compile.json',report);
  console.log('CROSS',report.filter(x=>['built','sdk'].includes(x.state)).length,'of',report.length);
  if(report.some(r=>r.state.endsWith('error')))process.exitCode=1;
}
function test(){
  assert.equal(process.platform,'win32');assert.equal(process.arch,'x64');
  const targets=JSON.parse(readFileSync(join(out,'compile.json'),'utf8')).filter(c=>c.state==='built');
  for(const target of targets){
    const recipe=cases.find(r=>r.name===target.name&&r.exe===target.exe);
    assert.ok(recipe,'Missing recipe for '+target.exe);
    assert.deepEqual(recipe.args,target.args);assert.deepEqual(recipe.run,target.run);
    target.expected=recipe.expected;
  }
  for(const [name,exe,args,expected] of [['ick','ick-glyphs',[]],['mujs','mujs',['test.js'],'42'],['mujs','mujs-pp',['test.js'],'print'],['micropython','micropython',['-c','print(6*7)'],'42']]){
    const file=join(out,exe+'.exe');
    if(existsSync(file))targets.unshift({name,exe,run:args,expected,global:true,sha256:hash(file)});
  }
  for(const c of targets){
    const {name,exe,expected}=c;
    const file=join(out,c.global?'':name,exe+'.exe');
    const cwd=join(out,'smoke',name);mkdirSync(cwd,{recursive:true});
    if(name==='mujs')writeFileSync(join(cwd,'test.js'),'print(6 * 7);\n');
    try{
      assert.equal(hash(file),c.sha256);
      if(c.run===null){report.push({name,exe,state:'link only'});continue}
      if(exe==='ike-win64'){
        writeFileSync(join(cwd,'hello.txt'),'test\n');
        writeFileSync(join(cwd,'Ikefile'),'probe depends on hello.txt\n    echo WINDOWS_IKE_OK\n');
      }
      const r=spawnSync(file,c.run,{cwd,timeout:45000,encoding:'utf8',maxBuffer:32*1024*1024});
      const log=(r.stdout||'')+'\n'+(r.stderr||'');
      if(exe==='billiard-scene'||exe==='billiard-explorer-scene'||exe==='indras-launcher-icon')writeFileSync(join(cwd,exe+(name==='billiard'?'.txt':'.xml')),r.stdout||'');
      let ok=!r.error&&r.status===0&&(!expected||log.includes(expected));
      if(exe==='flower-stitch')ok=ok&&/<svg/.test(readFileSync(join(cwd,'stitches.svg'),'utf8'));
      if(exe==='flower-material-geometry')ok=ok&&/^v /m.test(readFileSync(join(cwd,'material.obj'),'utf8'));
      if(exe==='ike-win64'){
        assert.ok(ok,log);
        const ins=join(cwd,'input.txt'),final=join(cwd,'output.txt');
        writeFileSync(join(cwd,'Ikefile'),'output.txt depends on input.txt\n    copy /Y input.txt output.txt > NUL\n');
        writeFileSync(ins,'first\n');run(file,['output.txt'],cwd);assert.equal(readFileSync(final,'utf8'),'first\n');
        assert.equal(run(file,['output.txt'],cwd).trim(),'');
        writeFileSync(ins,'second\n');
        run('pwsh.exe',['-NoProfile','-Command',"$t = [DateTime]::UtcNow.Date; (Get-Item output.txt).LastWriteTimeUtc = $t.AddMilliseconds(100); (Get-Item input.txt).LastWriteTimeUtc = $t.AddMilliseconds(200)"],cwd);
        run(file,['output.txt'],cwd);assert.equal(readFileSync(final,'utf8'),'second\n');
        writeFileSync(join(cwd,'Ikefile'),'error depends on input.txt\n    exit /b 7\n');
        const failure=spawnSync(file,['error'],{cwd,encoding:'utf8'});
        assert.equal(failure.status,1);assert.match(failure.stderr,/7/);
      }
      const entry={name,exe,state:ok?'pass':'fail',status:r.status,summary:r.error?.message||(log.length>500?log.slice(0,160)+' ... '+log.trim().slice(-275):log.trim())};
      report.push(entry);console.log(entry.state,exe,ok?'':entry.summary);
    }catch(e){report.push({name,exe,state:'fail',summary:error(e)});console.log('FAIL',exe,error(e))}
    save('windows-tests.json',report);
  }
  save('windows-tests.json',report);
  console.log('WIN32',report.filter(x=>x.state==='pass').length,'passed',report.length,'built');
  if(report.some(r=>r.state==='fail')||!report.length)process.exitCode=1;
}
if(process.argv[2]==='build')compile();else if(process.argv[2]==='test')test();else throw Error('mode');
